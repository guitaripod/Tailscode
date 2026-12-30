import Foundation
import MidgarCore
import QuartzCore
@preconcurrency import Metal
import TailscodeCore

#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// Whether a meter can be seen right now, as the view that holds it answers.
public enum MeterVisibility: Sendable, Equatable {
    /// On screen: drawn every frame its motion asks for.
    case seen
    /// In a window but not on screen (scrolled out of a list, under a hidden ancestor): not drawn,
    /// and looked at a couple of times a second so its motion resumes when it comes back.
    case away
    /// Nobody can see it and something will say when that changes (the window is covered, the app
    /// is behind another): not drawn and not looked at until the stage is woken.
    case hidden
}

/// One meter's Metal layer and everything it needs between frames: what it shows, how it is
/// dressed, where its body sits in the layer, and its motion. A view holds one, adds ``layer`` to its
/// own layer, places it whenever it lays out, and hands it each reading; ``MeterStage`` draws it.
@MainActor
public final class MeterSurface {
    public let layer = CAMetalLayer()
    public let shape: MeterShape

    /// How the meter is dressed; nothing is drawn until it has one.
    public var look: MeterLook? {
        didSet { if look != oldValue { invalidate() } }
    }

    public var marks = MeterMarks() {
        didSet { if marks != oldValue { invalidate() } }
    }

    /// Muted colours hush the motion along with the colour.
    public var calm = false {
        didSet { if calm != oldValue { invalidate() } }
    }

    /// Whether embers fly off the head. A meter too small to carry them turns them off.
    public var sparkles = true {
        didSet { if sparkles != oldValue { invalidate() } }
    }

    /// How far the tick reaches past a bar, in points.
    public var tickOverhang: Double = 4

    /// A ring's stroke, in points.
    public var ringThickness: Double = 10

    /// Whether the meter can be seen, asked every frame the stage draws.
    public var visibility: () -> MeterVisibility = { .seen }

    private(set) var motion: MeterMotion?
    private(set) var id: String?
    private var body: CGRect = .zero
    private var drawnSize: CGSize = .zero
    var dirty = true
    var lastTempo: MeterTempo = .rest
    var lastDrawn: TimeInterval?
    var sight: MeterVisibility = .hidden
    var sightAsked: TimeInterval?
    var enlisted = false
    private(set) var awaitingCommit = false
    #if canImport(UIKit)
        private var commitWatch: UIUpdateLink?
    #endif

    public init(shape: MeterShape) {
        self.shape = shape
        layer.device = MeterRenderer.shared?.device
        layer.pixelFormat = MeterRenderer.pixelFormat
        layer.framebufferOnly = true
        layer.isOpaque = false
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.maximumDrawableCount = 3
        layer.needsDisplayOnBoundsChange = false
        layer.actions = [
            "bounds": NSNull(), "position": NSNull(), "frame": NSNull(), "contents": NSNull(),
            "hidden": NSNull(), "opacity": NSNull(),
        ]
    }

    /// Whether this process can draw meters at all.
    public static var isAvailable: Bool { MeterRenderer.shared != nil }

    /// Where the head is drawn this instant.
    public var head: Double? { motion?.head }

    /// Shows `reading` for the window `id` stands for. A meter for a window never seen in this
    /// process charges up from empty; one for a window seen before starts where that one was and
    /// springs to the reading; the same meter given a new reading flashes what a rise added.
    public func show(_ reading: MeterReading, id: String) {
        let now = MeterStage.shared.now()
        if id != self.id || motion == nil {
            let start = MeterStage.shared.entrances ? MeterMemory.shared.start(for: id) : nil
            motion = MeterMotion(id: id, reading: reading, from: start)
            self.id = id
        } else if motion?.reading != reading {
            motion?.set(reading, at: now)
        } else {
            return
        }
        MeterMemory.shared.remember(reading.head, for: id)
        invalidate()
    }

    /// Places the layer at `frame` in its superlayer and the meter's body at `body` inside it, both
    /// in points, drawn at `scale` pixels per point. A meter whose size changed is redrawn before
    /// the layout's transaction commits, so it never shows a frame stretched from the old size.
    public func place(frame: CGRect, body: CGRect, scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if layer.frame != frame { layer.frame = frame }
        if layer.contentsScale != scale { layer.contentsScale = scale }
        let size = CGSize(
            width: max(1, (frame.width * scale).rounded()),
            height: max(1, (frame.height * scale).rounded()))
        if layer.drawableSize != size { layer.drawableSize = size }
        CATransaction.commit()
        let resized = size != drawnSize || self.body != body
        self.body = body
        if resized {
            MeterStage.shared.drawNow(self)
        }
    }

    /// Marks the frame just presented with the transaction as holding its drawable until that
    /// transaction commits, after which the meter may present one that way again. UIKit says when
    /// the commit happened: it comes with the display's next update, well after the run loop's next
    /// turn.
    func holdUntilCommitted() {
        awaitingCommit = true
        #if canImport(UIKit)
            if let host = layer.superlayer?.delegate as? UIView {
                let watch = commitWatch ?? makeCommitWatch(on: host)
                commitWatch = watch
                watch.isEnabled = true
                return
            }
        #endif
        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, false, Self.afterCoreAnimation
        ) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.awaitingCommit = false }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// Past the order Core Animation commits at.
    private static let afterCoreAnimation: CFIndex = 2_000_001

    #if canImport(UIKit)
        private func makeCommitWatch(on host: UIView) -> UIUpdateLink {
            let watch = UIUpdateLink(view: host)
            watch.addAction(to: .afterCATransactionCommit) { [weak self] link, _ in
                link.isEnabled = false
                self?.awaitingCommit = false
            }
            watch.requiresContinuousUpdates = true
            return watch
        }

        private func forgetCommitWatch() {
            commitWatch?.isEnabled = false
            commitWatch = nil
            awaitingCommit = false
        }
    #endif

    /// Joins the stage while the view is in a window; leaves it when it is not.
    public func setInWindow(_ inWindow: Bool) {
        if inWindow {
            MeterStage.shared.enlist(self)
            MeterStage.shared.drawNow(self)
        } else {
            MeterStage.shared.dismiss(self)
            #if canImport(UIKit)
                forgetCommitWatch()
            #endif
        }
    }

    /// Asks for a frame at the stage's next tick.
    public func invalidate() {
        dirty = true
        if enlisted { MeterStage.shared.wake() }
    }

    var canDraw: Bool {
        look != nil && motion != nil && body.width > 0 && body.height > 0
            && layer.drawableSize.width >= 1 && layer.drawableSize.height >= 1
    }

    /// The frame at `time` as the renderer takes it, and the tempo it asks for.
    func prepare(at time: TimeInterval, liveliness: MeterLiveliness) -> (MeterDraw, MeterTempo)? {
        guard let look, var motion, canDraw else { return nil }
        let quiet = calm && liveliness == .live ? .hushed : liveliness
        var frame = motion.frame(at: time, liveliness: quiet)
        self.motion = motion
        if !sparkles { frame.sparks = [] }
        let scale = Double(layer.contentsScale)
        let pixels = CGRect(
            x: body.minX * scale, y: body.minY * scale, width: body.width * scale,
            height: body.height * scale)
        let draw = MeterDraw(
            shape: shape, scale: scale, body: pixels, ringThickness: ringThickness * scale,
            tickOverhang: tickOverhang, frame: frame, marks: marks, look: look)
        drawnSize = layer.drawableSize
        return (draw, frame.tempo)
    }
}

/// The one clock every meter in the process draws on. Each tick it asks every meter in a window
/// whether it can be seen, steps the motion of those that can, and draws every one whose picture
/// changed into its own drawable within a single command buffer, committed once. The clock runs at
/// the fastest tempo a seen meter asks for: thirty frames for the ambient motion, the display's
/// rate while a reading springs, a couple a second while meters are only scrolled away, and not at
/// all once every one is at rest or nobody can see any of them.
@MainActor
public final class MeterStage {
    public static let shared = MeterStage()

    /// What one stage has done, for a bench to read.
    public struct Stats: Sendable, Equatable {
        public var ticks = 0
        public var draws = 0
        public var batches = 0
        /// Main-thread time spent in ticks, in seconds.
        public var busy: Double = 0
        /// GPU time of the batches that finished, in seconds.
        public var gpu: Double = 0
        public var gpuBatches = 0
        /// Main-thread time spent asking meters whether they are seen and stepping their motion.
        public var prepare: Double = 0
        /// The part of ``prepare`` spent asking meters whether they are seen.
        public var visibility: Double = 0
        /// Main-thread time spent waiting for drawables.
        public var acquire: Double = 0
        /// Main-thread time spent encoding and committing.
        public var encode: Double = 0
        /// Pixels shaded, summed over every drawable drawn.
        public var pixels = 0
    }

    public private(set) var stats = Stats()
    /// The rate the clock runs at now, in frames a second; 0 when it is stopped.
    public private(set) var rate = 0
    /// The clock the motion reads. A harness that must draw the same frame every time sets its own.
    public var now: () -> TimeInterval = { CACurrentMediaTime() }
    /// Whether a meter never seen before charges up from empty. A harness turns it off to draw each
    /// reading as it is.
    public var entrances = true
    /// A liveliness every meter takes instead of its own, for a bench or a picture.
    public var forcedLiveliness: MeterLiveliness? {
        didSet {
            guard forcedLiveliness != oldValue else { return }
            for entry in entries.values { entry.surface?.dirty = true }
            wake()
        }
    }
    /// Whether each batch's GPU time is read back into ``stats``, for a bench: a handler on every
    /// command buffer that nothing else needs.
    public var measuresGPU = false
    /// Called after every tick with what the tick drew, for a bench.
    public var onTick: ((Int) -> Void)?
    /// Whether the app itself asks every meter to hold still, beside the system's reasons: a
    /// desktop whose governor has stopped animation under load. Read whenever the stage hears the
    /// system's motion settings change, and by ``refreshStillness()``.
    public var stillWhen: (() -> Bool)? {
        didSet { refreshStillness() }
    }

    private struct Entry {
        weak var surface: MeterSurface?
    }

    private var entries: [ObjectIdentifier: Entry] = [:]
    private var link: CADisplayLink?
    private var linkTarget: LinkTarget?
    private var holdsStill = false
    private var observers: [NSObjectProtocol] = []
    private let gpuTotals = GPUTotals()

    private static let watchRate = 2
    private static let slowDrawable: Double = 50
    /// How long a meter's answer to whether it is seen is trusted. Asking walks its view's
    /// ancestors and cost more than drawing it did; a meter that scrolls out keeps moving a
    /// quarter of a second unseen, and one that scrolls in shows its last frame as long.
    private static let recheck: TimeInterval = 0.25

    private init() {
        holdsStill = Self.systemHoldsStill()
        observe()
    }

    /// Reads again whether every meter must hold still, and redraws them all if the answer changed.
    public func refreshStillness() {
        let still = Self.systemHoldsStill() || (stillWhen?() ?? false)
        guard still != holdsStill else { return }
        holdsStill = still
        for entry in entries.values { entry.surface?.dirty = true }
        wake()
    }

    /// Whether the system asks every meter to hold still: Reduce Motion, Low Power Mode, or a
    /// device running hot.
    public var isHoldingStill: Bool { holdsStill }

    public var enlistedCount: Int { entries.values.filter { $0.surface != nil }.count }

    func enlist(_ surface: MeterSurface) {
        entries[ObjectIdentifier(surface)] = Entry(surface: surface)
        surface.enlisted = true
        wake()
    }

    func dismiss(_ surface: MeterSurface) {
        entries[ObjectIdentifier(surface)] = nil
        surface.enlisted = false
        if entries.isEmpty { setRate(0) }
    }

    /// Starts the clock if it is stopped, and forgets whether each meter was seen, so the next tick
    /// asks again. Called whenever something a tick would draw changes, and by whatever hears that a
    /// hidden meter may be seen again.
    public func wake() {
        guard !entries.isEmpty else { return }
        for entry in entries.values { entry.surface?.sightAsked = nil }
        if rate < MeterTempo.ambient.framesPerSecond { setRate(MeterTempo.ambient.framesPerSecond) }
    }

    /// Clears what the stage has counted, for a bench that measures from here.
    public func resetStats() {
        stats = Stats()
        gpuTotals.reset()
    }

    private func liveliness(for surface: MeterSurface) -> MeterLiveliness {
        if let forcedLiveliness { return forcedLiveliness }
        return MeterLiveliness.resolve(calm: surface.calm, holdsStill: holdsStill)
    }

    /// Draws one meter now, inside the current transaction: for a meter that has just been laid out
    /// or has just appeared, which must not show a stale or empty frame for even one refresh.
    ///
    /// Only once a transaction: a frame presented with it keeps its drawable until the commit, so a
    /// list resizing a meter over and over in one layout pass used up all of them and the next ask
    /// waited a second for a commit that could not come. A later resize is drawn by the clock.
    func drawNow(_ surface: MeterSurface) {
        guard !surface.awaitingCommit else {
            surface.invalidate()
            return
        }
        let time = now()
        guard sight(of: surface, at: time, fresh: true) != .hidden, let renderer = MeterRenderer.shared,
            let (draw, tempo) = surface.prepare(at: time, liveliness: liveliness(for: surface)),
            let commands = renderer.queue.makeCommandBuffer()
        else {
            surface.invalidate()
            return
        }
        surface.layer.presentsWithTransaction = true
        defer { surface.layer.presentsWithTransaction = false }
        guard let drawable = timedDrawable(surface.layer) else {
            surface.invalidate()
            return
        }
        renderer.encode(draw, into: drawable.texture, commandBuffer: commands)
        commands.commit()
        commands.waitUntilScheduled()
        drawable.present()
        surface.holdUntilCommitted()
        stats.draws += 1
        surface.dirty = false
        surface.lastTempo = tempo
        surface.lastDrawn = time
        if tempo != .rest { wake() }
    }

    /// The layer's next drawable for a frame the main thread waits on, said in the log when the
    /// wait was long enough to be seen as a hitch.
    private func timedDrawable(_ layer: CAMetalLayer) -> CAMetalDrawable? {
        let start = CACurrentMediaTime()
        let drawable = layer.nextDrawable()
        let waited = (CACurrentMediaTime() - start) * 1000
        if waited > Self.slowDrawable {
            MidgarLog.info(
                "meter: waited \(Int(waited)) ms for a drawable\(drawable == nil ? " and got none" : "") "
                    + "on a \(Int(layer.drawableSize.width))x\(Int(layer.drawableSize.height)) layer",
                category: .ui)
        }
        return drawable
    }

    /// Whether `surface` can be seen, asked again once its last answer is ``recheck`` old or when
    /// `fresh` insists.
    private func sight(of surface: MeterSurface, at time: TimeInterval, fresh: Bool = false)
        -> MeterVisibility
    {
        if !fresh, let asked = surface.sightAsked, time >= asked, time - asked < Self.recheck {
            return surface.sight
        }
        let asking = CACurrentMediaTime()
        surface.sight = surface.visibility()
        surface.sightAsked = time
        stats.visibility += CACurrentMediaTime() - asking
        return surface.sight
    }

    /// One tick of the clock. A seen meter is drawn when it changed or its own tempo owes a frame
    /// at this tick; one that owes none keeps the clock at its tempo without being stepped.
    func tick() {
        let started = CACurrentMediaTime()
        let time = now()
        var wanted = MeterTempo.rest
        var watching = false
        var batch: [(MeterSurface, MeterDraw)] = []
        for (key, entry) in entries {
            guard let surface = entry.surface else {
                entries[key] = nil
                continue
            }
            switch sight(of: surface, at: time) {
            case .hidden:
                continue
            case .away:
                watching = true
                continue
            case .seen:
                break
            }
            guard
                surface.dirty
                    || surface.lastTempo.owesFrame(
                        at: time, lastDrawn: surface.lastDrawn, clockRate: rate)
            else {
                wanted = max(wanted, surface.lastTempo)
                continue
            }
            guard let (draw, tempo) = surface.prepare(at: time, liveliness: liveliness(for: surface))
            else { continue }
            wanted = max(wanted, tempo)
            batch.append((surface, draw))
            surface.lastTempo = tempo
        }
        stats.prepare += CACurrentMediaTime() - started
        draw(batch, at: time)
        stats.ticks += 1
        stats.busy += CACurrentMediaTime() - started
        let gpu = gpuTotals.read()
        stats.gpu = gpu.seconds
        stats.gpuBatches = gpu.batches
        if wanted != .rest {
            setRate(wanted.framesPerSecond)
        } else {
            setRate(watching ? Self.watchRate : 0)
        }
        onTick?(batch.count)
    }

    private func draw(_ batch: [(MeterSurface, MeterDraw)], at time: TimeInterval) {
        guard !batch.isEmpty, let renderer = MeterRenderer.shared,
            let commands = renderer.queue.makeCommandBuffer()
        else { return }
        var drawn = 0
        for (surface, draw) in batch {
            let asked = CACurrentMediaTime()
            let drawable = surface.layer.nextDrawable()
            let got = CACurrentMediaTime()
            stats.acquire += got - asked
            guard let drawable else { continue }
            renderer.encode(draw, into: drawable.texture, commandBuffer: commands)
            commands.present(drawable)
            stats.encode += CACurrentMediaTime() - got
            stats.pixels += drawable.texture.width * drawable.texture.height
            surface.dirty = false
            surface.lastDrawn = time
            drawn += 1
        }
        guard drawn > 0 else { return }
        let committing = CACurrentMediaTime()
        defer { stats.encode += CACurrentMediaTime() - committing }
        if measuresGPU {
            let totals = gpuTotals
            commands.addCompletedHandler { done in
                if done.gpuEndTime > done.gpuStartTime {
                    totals.add(done.gpuEndTime - done.gpuStartTime)
                }
            }
        }
        commands.commit()
        stats.draws += drawn
        stats.batches += 1
    }

    private func setRate(_ fps: Int) {
        guard fps != rate else { return }
        rate = fps
        guard fps > 0 else {
            link?.isPaused = true
            return
        }
        let link = link ?? makeLink()
        link?.preferredFrameRateRange = .single(Float(fps))
        link?.isPaused = false
    }

    private func makeLink() -> CADisplayLink? {
        let target = LinkTarget(self)
        #if canImport(UIKit)
            let made: CADisplayLink? = CADisplayLink(
                target: target, selector: #selector(LinkTarget.tick))
        #else
            let made: CADisplayLink? = (NSScreen.main ?? NSScreen.screens.first)?.displayLink(
                target: target, selector: #selector(LinkTarget.tick))
        #endif
        made?.preferredFrameRateRange = .single(Float(rate))
        made?.add(to: .main, forMode: .common)
        link = made
        linkTarget = target
        return made
    }

    private static func systemHoldsStill() -> Bool {
        let info = ProcessInfo.processInfo
        let hot = info.thermalState == .serious || info.thermalState == .critical
        #if canImport(UIKit)
            let reduce = UIAccessibility.isReduceMotionEnabled
        #else
            let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
        return reduce || info.isLowPowerModeEnabled || hot
    }

    /// Reduce Motion, Low Power Mode and the thermal state are posted from whichever thread noticed
    /// them; the stage hears them on the main queue, redraws every meter in its new stillness and
    /// starts the clock again for those that may move.
    private func observe() {
        var names: [(NotificationCenter, Notification.Name)] = [
            (.default, .NSProcessInfoPowerStateDidChange),
            (.default, ProcessInfo.thermalStateDidChangeNotification),
        ]
        #if canImport(UIKit)
            names.append((.default, UIAccessibility.reduceMotionStatusDidChangeNotification))
            names.append((.default, UIApplication.didBecomeActiveNotification))
        #else
            names.append(
                (
                    NSWorkspace.shared.notificationCenter,
                    NSWorkspace.accessibilityDisplayOptionsDidChangeNotification
                ))
            names.append((.default, NSApplication.didBecomeActiveNotification))
            names.append((.default, NSApplication.didChangeScreenParametersNotification))
        #endif
        for (center, name) in names {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    let screens = note.name.rawValue.contains("ScreenParameters")
                    MainActor.assumeIsolated { self?.systemChanged(screens: screens) }
                })
        }
    }

    private func systemChanged(screens: Bool) {
        holdsStill = Self.systemHoldsStill() || (stillWhen?() ?? false)
        if screens {
            link?.invalidate()
            link = nil
            let running = rate
            rate = 0
            setRate(running)
        }
        for entry in entries.values { entry.surface?.dirty = true }
        wake()
    }

    /// What the display link holds instead of the stage.
    private final class LinkTarget: NSObject {
        private weak var stage: MeterStage?

        init(_ stage: MeterStage) { self.stage = stage }

        @MainActor @objc func tick() { stage?.tick() }
    }

    /// The GPU time of finished batches, written from Metal's completion thread.
    private final class GPUTotals: @unchecked Sendable {
        private let lock = NSLock()
        private var seconds: Double = 0
        private var batches = 0

        func add(_ value: Double) {
            lock.lock()
            seconds += value
            batches += 1
            lock.unlock()
        }

        func read() -> (seconds: Double, batches: Int) {
            lock.lock()
            defer { lock.unlock() }
            return (seconds, batches)
        }

        func reset() {
            lock.lock()
            seconds = 0
            batches = 0
            lock.unlock()
        }
    }
}
