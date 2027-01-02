import CoreGraphics
import Foundation
@preconcurrency import Metal
import MidgarCore
import QuartzCore
import TailscodeCore

/// The Colosseum's clockwork on Apple's platforms: a thread of its own draws a frame each time the
/// display asks for one, as often as the world says it is worth. The interface's thread only posts
/// what it knows and is told what came of it.
final class ColosseumEngine: NSObject, CAMetalDisplayLinkDelegate, @unchecked Sendable {
    /// What the threads leave one another.
    private struct Box {
        var cap = 120
        /// Whether nobody can see it.
        var isHidden = false
        /// Whether it was let go of, which may come before its thread is ready.
        var isStopped = false
        var link: (any ColosseumClock)?
        var loop: CFRunLoop?
        /// How many frames the GPU still has to do.
        var flying = 0
        #if DEBUG
            /// How many frames were asked for from another thread than the one that draws.
            var strays = 0
        #endif
    }

    /// How often a world nobody fights in is drawn.
    private var calm: Int {
        #if os(macOS)
            return 60
        #else
            return 30
        #endif
    }

    let desk: ColosseumDesk
    /// How many times slower than life the world runs.
    let pace: Double
    /// Told the seconds a frame took on this thread and how long the GPU worked on the last ones, from
    /// this thread; nil reads no clock. Set before it starts.
    var meter: ColosseumMeter?
    var leavesOut: [ColosseumProgram] = []
    /// Whether it is a small window, which is drawn from the small pictures.
    private let isGlimpse: Bool
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let lock = NSLock()
    private var box = Box()
    private var layer: CAMetalLayer?
    private var renderer: ColosseumRenderer?
    private var rate: Float = 0
    private var alarm: CFRunLoopTimer?
    /// The thread that draws, the only one that may touch the world and the renderer.
    private var drawer: pthread_t?
    /// The moment the last frame was drawn for, as the display named it.
    private var lastShown = 0.0
    /// When the display last asked for a frame, or was last told to.
    private var lastAsked = 0.0
    /// How long a display that asks for nothing is waited for, longer each time in a row.
    private var patience = 2.0
    /// Told that the display had stopped asking and was made to start again.
    var stalled: (@Sendable () -> Void)?

    init?(device: MTLDevice, pace: Double, mixer: RaidMixer?, ledger: RaidLedger, isGlimpse: Bool = false) {
        guard let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        self.pace = pace
        self.isGlimpse = isGlimpse
        desk = ColosseumDesk(scribe: CoreTextScribe(), mixer: pace > 1 ? nil : mixer, ledger: ledger, clock: { CACurrentMediaTime() / pace })
        super.init()
        desk.world.budget = isGlimpse ? 1_250_000 : Self.budget(device)
        desk.reports.wake = { [weak self] in self?.wake() }
    }

    /// The most pixels a raid's fight is drawn in: as many as the screen has from the A14 on, fewer on what came
    /// before it, which runs hot over a phone's whole screen. `TAILSCODE_COLOSSEUM_BUDGET=<pixels>` sets another.
    private static func budget(_ device: MTLDevice) -> Double? {
        #if DEBUG
            if let asked = ProcessInfo.processInfo.environment["TAILSCODE_COLOSSEUM_BUDGET"].flatMap(Double.init) { return asked }
        #endif
        #if os(iOS) && !targetEnvironment(simulator)
            if device.supportsFamily(.apple7) { return nil }
            return device.supportsFamily(.apple6) ? 1_900_000 : 1_250_000
        #else
            return nil
        #endif
    }

    private func locked<Value>(_ body: (inout Box) -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return body(&box)
    }

    /// Starts drawing on `layer`, on a thread of its own. A small window has 33 ms and more for a frame, which the
    /// slow cores do for a fraction of the charge, and never in the way of whatever else is on the screen.
    func start(on layer: CAMetalLayer) {
        nonisolated(unsafe) let layer = layer
        self.layer = layer
        #if os(iOS)
            layer.presentsWithTransaction = isGlimpse
        #endif
        let thread = Thread { [weak self] in self?.run(layer) }
        thread.name = "colosseum"
        thread.qualityOfService = isGlimpse ? .default : .userInteractive
        thread.start()
    }

    private func run(_ layer: CAMetalLayer) {
        guard let made = try? ColosseumRenderer(device: device) else { return }
        made.lost = { [weak self] in self?.desk.lose() }
        renderer = made
        drawer = pthread_self()
        let isWanted = locked { box in
            if !box.isStopped { box.loop = CFRunLoopGetCurrent() }
            return !box.isStopped
        }
        guard isWanted else { return }
        follow(layer)
        CFRunLoopRun()
    }

    /// Has the display ask for frames from now on.
    private func follow(_ layer: CAMetalLayer) {
        let link = clock(for: layer)
        locked { $0.link = link }
        rate = 0
        lastAsked = CACurrentMediaTime()
        paced(locked { $0.isHidden } ? .still : .full, link)
        link.add(to: .current, forMode: .default)
    }

    /// What asks for the frames. A small window stands among marks and faces that move thirty times a second too, and a
    /// Metal display link shows its frames on whichever refresh it likes: where that is the one between theirs, the
    /// whole screen is put together sixty times a second for things that each move thirty times. So a small window goes
    /// by the beat of everything around it (`GlimpseClock`).
    private func clock(for layer: CAMetalLayer) -> any ColosseumClock {
        #if os(iOS)
            if isGlimpse { return GlimpseClock(.single(wanted(.full))) { [weak self] in self?.glimpse(at: $0, $1) } }
        #endif
        let link = CAMetalDisplayLink(metalLayer: layer)
        link.delegate = self
        link.preferredFrameLatency = 1
        link.preferredFrameRateRange = .single(wanted(.full))
        return link
    }

    /// A link that runs and yet asked for nothing for two seconds has died, as they do now and then
    /// when a window changes display or comes back from behind another: a new one takes its place.
    private func resume(_ link: any ColosseumClock, on layer: CAMetalLayer) {
        let now = CACurrentMediaTime()
        guard !link.isPaused, now - lastAsked > patience else {
            if link.isPaused { lastAsked = now }
            link.isPaused = false
            return
        }
        patience = min(patience * 2, 60)
        link.invalidate()
        follow(layer)
        stalled?()
    }

    func stop() {
        let (loop, link) = locked { box in
            defer {
                box.isStopped = true
                box.link = nil
                box.loop = nil
            }
            return (box.loop, box.link)
        }
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) {
            link?.invalidate()
            CFRunLoopStop(loop)
        }
        CFRunLoopWakeUp(loop)
    }

    func cap(_ frames: Int) {
        locked { $0.cap = frames }
        wake()
    }

    func hide(_ isHidden: Bool) {
        locked { $0.isHidden = isHidden }
        wake()
    }

    /// Draws again soon, however slow it had become.
    private func wake() {
        let (loop, link, isHidden) = locked { ($0.loop, $0.link, $0.isHidden) }
        guard let loop, let link else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            guard let self, let layer, !isHidden else { return link.isPaused = true }
            resume(link, on: layer)
        }
        CFRunLoopWakeUp(loop)
    }

    /// Draws the frame the display asks for. macOS 27 also asks from the main thread, whichever run loop the link is
    /// on, while the thread that draws may be in the middle of a frame: what is asked there is handed over to it.
    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        if let drawer, pthread_equal(pthread_self(), drawer) != 0 { return draw(update, link) }
        guard let loop = locked({ $0.loop }) else { return }
        #if DEBUG
            locked { $0.strays += 1 }
        #endif
        nonisolated(unsafe) let update = update
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in self?.draw(update, link) }
        CFRunLoopWakeUp(loop)
    }

    /// Draws a frame for the moment `update` names.
    private func draw(_ update: CAMetalDisplayLink.Update, _ link: CAMetalDisplayLink) {
        draw(for: update.targetPresentationTimestamp, link) { renderer, frame, commands in
            renderer.encode(frame, into: update.drawable.texture, commands: commands)
            commands.present(update.drawable)
        }
    }

    #if os(iOS)
        /// Draws a small window's frame and gives it back once the GPU has it in its queue, for the beat to hang.
        private func glimpse(at moment: Double, _ clock: GlimpseClock) -> (any CAMetalDrawable)? {
            var drawn: (any CAMetalDrawable)?
            draw(for: moment, clock) { [layer] renderer, frame, commands in
                guard let drawable = layer?.nextDrawable() else { return }
                renderer.encode(frame, into: drawable.texture, commands: commands)
                drawn = drawable
            }
            return drawn
        }
    #endif

    /// Draws a frame for `moment`, unless that moment has been drawn for already.
    private func draw(for moment: Double, _ link: any ColosseumClock, put: (ColosseumRenderer, ColosseumFrame, MTLCommandBuffer) -> Void) {
        guard moment > lastShown else { return }
        lastShown = moment
        let began = CACurrentMediaTime()
        lastAsked = began
        patience = 2
        guard let renderer else { return }
        guard !desk.recovers() else { return renderer.release() }
        guard let commands = queue.makeCommandBuffer() else { return }
        let flying = locked { box in
            box.flying += 1
            return box.flying
        }
        commands.addCompletedHandler { [weak self] _ in self?.locked { $0.flying -= 1 } }
        let pace = desk.draw(at: moment / pace, isBusy: flying > 2) { frame in
            put(renderer, leavesOut.reduce(frame) { $0.leaving(out: $1) }, commands)
        }
        commands.commit()
        if isGlimpse { commands.waitUntilScheduled() }
        paced(locked { $0.isHidden } ? .still : pace, link)
        if let meter { meter(CACurrentMediaTime() - began, renderer.gpuTime()) }
    }

    /// How many frames a second `pace` asks of the display.
    private func wanted(_ pace: ColosseumPace) -> Float {
        let most = max(1, locked { $0.cap })
        return Float(isGlimpse ? pace.rate(glimpsedAt: most) : pace.rate(most: most, calm: calm))
    }

    private func paced(_ pace: ColosseumPace, _ link: any ColosseumClock) {
        if let alarm { CFRunLoopTimerInvalidate(alarm) }
        alarm = nil
        let wanted = wanted(pace)
        if wanted != rate {
            rate = wanted
            link.preferredFrameRateRange = .single(wanted)
        }
        link.isPaused = pace < .calm
        guard pace == .drowsy else { return }
        let next = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + 1, 0, 0, 0) { [weak self] _ in
            guard let self, !locked({ $0.isHidden }) else { return }
            lastAsked = CACurrentMediaTime()
            link.isPaused = false
        }
        alarm = next
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), next, .defaultMode)
    }

    /// The world as it stands, drawn once more into a picture; it runs on the thread that draws.
    func picture(_ done: @escaping @Sendable (CGImage?) -> Void) {
        guard let loop = locked({ $0.loop }) else { return done(nil) }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            guard let self, let renderer else { return done(nil) }
            let room = ColosseumDarkroom(renderer: renderer, queue: queue)
            desk.world.draw(at: desk.now, trims: false) { room.expose($0) }
            done(room.image())
        }
        CFRunLoopWakeUp(loop)
    }

    #if DEBUG
    /// How many frames were asked for from another thread than the one that draws, so far.
    var strays: Int { locked { $0.strays } }

    /// Says how many bytes each texture takes that is kept on the GPU, the largest first.
    func keeps(_ done: @escaping @Sendable ([(name: String, bytes: Int)]) -> Void) {
        guard let loop = locked({ $0.loop }) else { return done([]) }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in done(self?.renderer?.held ?? []) }
        CFRunLoopWakeUp(loop)
    }

    /// Draws `frames` of the world for each of `leaving` as fast as the GPU takes them, whole and with
    /// those programs left out by turns, and says the milliseconds a frame took either way. A
    /// display's rate leaves the GPU time to slow its clock down until it is just quick enough, which
    /// hides what a frame costs; this gives it none, and turns about and a breath before each of
    /// `leaving` keep a warming chip out of it. Its own time goes on by a frame of 120 a second each, so what is
    /// drawn less often than that is drawn as often as it would be.
    func weigh(_ frames: Int, leaving: [[ColosseumProgram]], _ done: @escaping @Sendable ([(whole: Double, left: Double)]) -> Void) {
        guard let loop = locked({ $0.loop }) else { return done([]) }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            guard let self, let renderer else { return done([]) }
            let room = ColosseumDarkroom(renderer: renderer, queue: queue)
            var time = desk.now
            let expose = { (left: [ColosseumProgram], count: Int) in
                for _ in 0..<count {
                    time += 1.0 / 120
                    self.desk.world.draw(at: time) { frame in room.expose(left.reduce(frame) { $0.leaving(out: $1) }) }
                }
                room.finish()
            }
            let took = { (left: [ColosseumProgram]) -> Double in
                let began = CACurrentMediaTime()
                expose(left, frames)
                return (CACurrentMediaTime() - began) / Double(frames) * 1000
            }
            done(
                leaving.map { left in
                    Thread.sleep(forTimeInterval: 0.5)
                    expose([], 20)
                    let rounds = (0..<3).map { _ in (whole: took([]), left: took(left)) }
                    return (rounds.map(\.whole).min() ?? 0, rounds.map(\.left).min() ?? 0)
                })
        }
        CFRunLoopWakeUp(loop)
    }

    /// Draws the world `rate` times a second for `seconds` where nobody sees it, whatever the screen can show, and
    /// says of each frame how long it took the thread that draws, how long the GPU, and how long after it was due
    /// it was done.
    func hold(_ rate: Double, for seconds: Double, _ done: @escaping @Sendable ([ColosseumHeld]) -> Void) {
        guard let loop = locked({ $0.loop }) else { return done([]) }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
            guard let self, let renderer else { return done([]) }
            let room = ColosseumDarkroom(renderer: renderer, queue: queue), tally = ColosseumHolding()
            let first = CACurrentMediaTime() + 0.1, count = Int(rate * seconds)
            for index in 0..<count {
                let due = first + Double(index) / rate
                Thread.sleep(until: Date(timeIntervalSinceNow: due - CACurrentMediaTime()))
                let began = CACurrentMediaTime()
                desk.world.draw(at: due / pace) { frame in
                    room.expose(frame) { tally.note(index, gpu: $1 - $0, done: $1 - due) }
                }
                tally.note(index, cpu: CACurrentMediaTime() - began)
            }
            room.finish()
            Thread.sleep(forTimeInterval: 0.1)
            done(tally.held)
        }
        CFRunLoopWakeUp(loop)
    }
    #endif
}

#if DEBUG
/// One frame of a run at a set rate, in seconds.
struct ColosseumHeld: Sendable {
    var cpu = 0.0
    var gpu = 0.0
    var done = Double.infinity
}

/// Where the thread that draws and the GPU leave what a run at a set rate took.
private final class ColosseumHolding: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [Int: ColosseumHeld] = [:]

    func note(_ index: Int, cpu: Double) { lock.withLock { frames[index, default: .init()].cpu = cpu } }

    func note(_ index: Int, gpu: Double, done: Double) {
        lock.withLock {
            frames[index, default: .init()].gpu = gpu
            frames[index, default: .init()].done = done
        }
    }

    var held: [ColosseumHeld] { lock.withLock { frames.sorted { $0.key < $1.key }.map(\.value) } }
}
#endif

/// Told the seconds a frame took on the thread that draws, and how long the GPU worked on how many
/// frames since the last time.
public typealias ColosseumMeter = @Sendable (Double, (seconds: Double, frames: Int)) -> Void
