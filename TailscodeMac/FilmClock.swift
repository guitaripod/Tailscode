#if DEBUG
    import AppKit
    import ObjectiveC
    import QuartzCore
    import os

    /// The time the app reads while it is filmed. It does not run: it goes from one frame of the film to the next, sixty to a second,
    /// each time that `LiveFilm` has the one before, so a Mac that others keep busy only takes longer for a scene and leaves nothing
    /// out of it. Everything that moves goes with it: what Core Animation times through the layers of the windows, what a display
    /// link of the app draws through the time it is handed, the app's own clocks through `CACurrentMediaTime`, which this module has
    /// one of its own of, and the time of day through `FilmDay`. Until a scene leads it,
    /// every one of them reads the system's time. What AppKit steps through itself, as the origin of a scrolled page, keeps the
    /// system's: it counts from a time that nobody can slow for it.
    enum FilmClock {
        private struct Pace: Sendable {
            /// The app's time and the time of day at the first frame, and how many have come since.
            var from: (app: CFTimeInterval, day: TimeInterval)?
            var frames = 0
            /// The system's time at the last step.
            var stepped: CFTimeInterval = 0

            var passed: CFTimeInterval { Double(frames) / FilmClock.rate }

            func at(_ now: CFTimeInterval) -> CFTimeInterval { from.map { $0.app + passed } ?? now }
        }

        /// How many frames make a second.
        static let rate = 60.0
        /// The pace of the windows between two frames. At none at all Core Animation would never call an animation over.
        private static let crawl: Float = 0.001

        private static let pace = OSAllocatedUnfairLock(initialState: Pace())

        /// What the app's clocks read when the system's reads `now`.
        static func at(_ now: CFTimeInterval) -> CFTimeInterval { pace.withLock { $0.at(now) } }

        /// Whether a scene leads it.
        static var isLed: Bool { pace.withLock { $0.from != nil } }
        /// Which frame of the film it is now.
        static var frame: Int { pace.withLock { $0.frames } }

        /// Stops every clock at what it reads now, those of the windows that come up later too, and from here on goes from one
        /// frame to the next as `step` says.
        @MainActor static func lead() {
            guard !isLed else { return }
            let now = QuartzCore.CACurrentMediaTime()
            let day = Date().timeIntervalSince1970
            pace.withLock { $0 = Pace(from: (now, day), stepped: now) }
            FilmDay.stand(at: day)
            leadWindows()
            watch = CFRunLoopObserverCreateWithHandler(
                nil, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue, true, beforeCoreAnimation
            ) { _, _ in MainThread.call { leadWindows() } }
            CFRunLoopAddObserver(CFRunLoopGetMain(), watch, .commonModes)
        }

        /// Goes on to the next frame.
        @MainActor static func step() {
            let now = QuartzCore.CACurrentMediaTime()
            let day = pace.withLock { pace in
                pace.frames += 1
                pace.stepped = now
                return (pace.from?.day ?? 0) + pace.passed
            }
            FilmDay.stand(at: day)
            leadWindows()
            let due = waiting
            waiting = []
            for one in due { one.resume() }
        }

        /// Is over at the next frame.
        @MainActor static func next() async { await withCheckedContinuation { waiting.append($0) } }

        @MainActor private static var waiting: [CheckedContinuation<Void, Never>] = []
        @MainActor private static var watch: CFRunLoopObserver?

        /// Core Animation hands over what changed at two million, and a window that has just come up has to be led by then.
        private static let beforeCoreAnimation: CFIndex = 1_999_000

        /// A layer's own time is the app's: `at` written as Core Animation keeps it.
        @MainActor private static func leadWindows() {
            let (read, stepped) = pace.withLock { ($0.at(0), $0.stepped) }
            for window in NSApp.windows {
                guard let layer = (window.contentView?.superview ?? window.contentView)?.layer, layer.beginTime != stepped else { continue }
                layer.timeOffset = read
                layer.beginTime = stepped
                layer.speed = crawl
            }
        }

        /// Has every display link that the app makes from here on hand out the app's time in place of the system's, and only once for
        /// each frame of the film (`FilmBeat`).
        static func prepare() { _ = links }

        private static let links: Void = {
            for (told, slowed) in [
                (#selector(getter: CADisplayLink.timestamp), #selector(CADisplayLink.filmTimestamp)),
                (#selector(getter: CADisplayLink.targetTimestamp), #selector(CADisplayLink.filmTargetTimestamp)),
            ] {
                guard let a = class_getInstanceMethod(CADisplayLink.self, told), let b = class_getInstanceMethod(CADisplayLink.self, slowed)
                else { continue }
                method_exchangeImplementations(a, b)
            }
            typealias Make = @convention(c) (AnyObject, Selector, AnyObject, Selector) -> CADisplayLink
            let asked = NSSelectorFromString("displayLinkWithTarget:selector:")
            for maker in [NSView.self, NSWindow.self, NSScreen.self] as [AnyClass] {
                guard let told = class_getInstanceMethod(maker, asked) else { continue }
                let own = unsafeBitCast(method_getImplementation(told), to: Make.self)
                let made: @convention(block) (AnyObject, AnyObject, Selector) -> CADisplayLink = { maker, target, action in
                    guard Bundle(for: type(of: target)) == .main else { return own(maker, asked, target, action) }
                    let isWhole = target is FilmBeat || target is FilmLeader
                    let link = isWhole ? own(maker, asked, target, action) : own(maker, asked, FilmBeat(target, action), #selector(FilmBeat.beat))
                    link.isTheApps = true
                    return link
                }
                method_setImplementation(told, imp_implementationWithBlock(made))
            }
        }()
    }

    /// What leads the clock, and so has to be told of every refresh of the display.
    protocol FilmLeader: AnyObject {}

    /// Hands a display link on once for each frame of the film. The display refreshes several times until a frame is written, and the
    /// app would draw all of it again each time, on a clock that stands still.
    private final class FilmBeat: NSObject {
        private let target: AnyObject
        private let action: Selector
        private var frame: Int?

        init(_ target: AnyObject, _ action: Selector) {
            self.target = target
            self.action = action
        }

        @objc func beat(_ link: CADisplayLink) {
            let now = FilmClock.isLed ? FilmClock.frame : nil
            guard now == nil || now != frame else { return }
            frame = now
            _ = target.perform(action, with: link)
        }
    }

    extension CADisplayLink {
        nonisolated(unsafe) private static let mark = malloc(1)!

        fileprivate var isTheApps: Bool {
            get { objc_getAssociatedObject(self, Self.mark) != nil }
            set { objc_setAssociatedObject(self, Self.mark, newValue ? true : nil, .OBJC_ASSOCIATION_RETAIN) }
        }

        @objc fileprivate func filmTimestamp() -> CFTimeInterval { isTheApps ? FilmClock.at(filmTimestamp()) : filmTimestamp() }
        @objc fileprivate func filmTargetTimestamp() -> CFTimeInterval {
            isTheApps ? FilmClock.at(filmTargetTimestamp()) : filmTargetTimestamp()
        }
    }

    /// Core Animation's time at the pace the app is filmed at. It has the name of the system's so that every clock in this module
    /// reads it, and in a debug build that films nothing it is the system's.
    func CACurrentMediaTime() -> CFTimeInterval { FilmClock.at(QuartzCore.CACurrentMediaTime()) }
#endif
