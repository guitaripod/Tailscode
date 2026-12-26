import CoreGraphics
import Foundation
@preconcurrency import Metal
import MidgarCore
import QuartzCore
import TailscodeCore

/// What a portal wears: the theme's own colours, and those a picture left behind.
public struct PortalDress: Sendable, Equatable {
    public var accent: PresenceRGB
    public var ground: PresenceRGB
    public var ember: PresenceRGB
    public var isDark: Bool
    public var picture: [PresenceRGB]

    public init(accent: PresenceRGB, ground: PresenceRGB, ember: PresenceRGB, isDark: Bool, picture: [PresenceRGB] = []) {
        self.accent = accent
        self.ground = ground
        self.ember = ember
        self.isDark = isDark
        self.picture = picture
    }

    func inks(_ temper: PortalTemper) -> PortalInks {
        PortalInks(accent: accent, ground: ground, isDark: isDark, ember: ember, picture: picture, temper: temper)
    }
}

/// A portal's clockwork: a thread of its own draws a frame each time the display asks for one, as often as what
/// happens in it is worth, and none at all once nothing does. The interface's thread only leaves it errands, so
/// neither ever waits for the other.
final class PortalEngine: NSObject, CAMetalDisplayLinkDelegate, @unchecked Sendable {
    typealias Errand = (inout PortalDirector, PortalRenderer, Double) -> Void

    private struct Box {
        var cap = 120
        var isHidden = false
        var isStopped = false
        var link: CAMetalDisplayLink?
        var loop: CFRunLoop?
        var errands: [Errand] = []
        var dress: PortalDress?
        var flying = 0
        var tally = PortalTally()
        /// How much of the time between two frames the GPU has been at work lately, and over how many of them.
        var load = 0.0
        var weighed = 0
    }

    /// Past this much of it a frame is late as soon as the glass over it needs drawing too.
    private static let fullLoad = 0.66
    private static let weighing = 40
    /// The GPU has been at it for too long to keep up. Said on the thread the GPU answers on.
    var onStrain: (@Sendable () -> Void)?

    private let kit: PortalKit
    private let renderer: PortalRenderer
    private let lock = NSLock()
    private var box = Box()
    private var layer: CAMetalLayer?
    private var director: PortalDirector
    private var painted: (dress: PortalDress, temper: PortalTemper)?
    private var rate: Float = 0
    private var drawer: pthread_t?
    private var lastShown = 0.0
    private var lastAsked = 0.0
    private var patience = 2.0

    init?(seed: UInt64) {
        guard let kit = PortalKit.shared, let renderer = PortalRenderer(kit: kit) else { return nil }
        self.kit = kit
        self.renderer = renderer
        director = PortalDirector(seed: seed)
        super.init()
    }

    private func locked<Value>(_ body: (inout Box) -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return body(&box)
    }

    func start(on layer: CAMetalLayer) {
        nonisolated(unsafe) let layer = layer
        self.layer = layer
        let thread = Thread { [weak self] in self?.run(layer) }
        thread.name = "portal"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    private func run(_ layer: CAMetalLayer) {
        drawer = pthread_self()
        let isWanted = locked { box in
            if !box.isStopped { box.loop = CFRunLoopGetCurrent() }
            return !box.isStopped
        }
        guard isWanted else { return }
        follow(layer)
        CFRunLoopRun()
    }

    private func follow(_ layer: CAMetalLayer) {
        let link = CAMetalDisplayLink(metalLayer: layer)
        link.delegate = self
        link.preferredFrameLatency = 1
        locked { $0.link = link }
        rate = 0
        lastAsked = CACurrentMediaTime()
        paced(locked { $0.isHidden } ? .still : .full, link)
        link.add(to: .current, forMode: .common)
    }

    /// Starts the link again, or another in its place when it runs and yet has asked for nothing for a while, as
    /// they do now and then after a window has been away.
    private func resume(_ link: CAMetalDisplayLink, on layer: CAMetalLayer) {
        let now = CACurrentMediaTime()
        guard !link.isPaused, now - lastAsked > patience else {
            if link.isPaused { lastAsked = now }
            link.isPaused = false
            return
        }
        patience = min(patience * 2, 60)
        link.invalidate()
        follow(layer)
    }

    func stop() {
        let (loop, link) = locked { box in
            defer {
                box.isStopped = true
                box.link = nil
                box.loop = nil
                box.errands = []
            }
            return (box.loop, box.link)
        }
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) {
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

    func wear(_ dress: PortalDress) {
        locked { $0.dress = dress }
        wake()
    }

    /// Has something done to the portal just before its next frame, on the thread that draws it.
    func send(_ errand: @escaping Errand) {
        locked { $0.errands.append(errand) }
        wake()
    }

    /// What was drawn since this was last asked.
    func tally() -> PortalTally {
        locked { box in
            defer { box.tally = PortalTally() }
            return box.tally
        }
    }

    private func wake() {
        let (loop, link, isHidden) = locked { ($0.loop, $0.link, $0.isHidden) }
        guard let loop, let link else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            guard let self, let layer, !isHidden else { return link.isPaused = true }
            resume(link, on: layer)
        }
        CFRunLoopWakeUp(loop)
    }

    /// Draws the frame the display asks for. macOS and iOS 27 now and then ask from the main thread, whichever run
    /// loop the link is on: what is asked there is handed over to the thread that draws.
    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        if let drawer, pthread_equal(pthread_self(), drawer) != 0 { return draw(update, link) }
        guard let loop = locked({ $0.loop }) else { return }
        nonisolated(unsafe) let update = update
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [weak self] in self?.draw(update, link) }
        CFRunLoopWakeUp(loop)
    }

    private func draw(_ update: CAMetalDisplayLink.Update, _ link: CAMetalDisplayLink) {
        let now = update.targetPresentationTimestamp
        guard now > lastShown else { return }
        let gap = now - lastShown
        lastShown = now
        let began = CACurrentMediaTime()
        lastAsked = began
        patience = 2
        let (errands, dress, flying) = locked { box in
            defer { box.errands = [] }
            return (box.errands, box.dress, box.flying)
        }
        for errand in errands { errand(&director, renderer, now) }
        guard flying < 3, let commands = kit.queue.makeCommandBuffer() else { return }
        let frame = director.frame(at: now)
        if let dress, painted.map({ $0.dress != dress || $0.temper != frame.temper }) ?? true {
            painted = (dress, frame.temper)
            renderer.paint(dress.inks(frame.temper))
        }
        locked { $0.flying += 1 }
        let room = 1 / Double(max(rate, 1))
        commands.addCompletedHandler { [weak self] done in self?.finished(in: done.gpuEndTime - done.gpuStartTime, of: room) }
        renderer.encode(frame, into: update.drawable.texture, commands: commands)
        commands.present(update.drawable)
        commands.commit()
        let pace = director.pace(at: now)
        paced(locked { $0.isHidden } ? .still : renderer.isCrossing && pace < .steady ? .steady : pace, link)
        let took = CACurrentMediaTime() - began, due = 1 / Double(max(rate, 1))
        locked { box in
            box.tally.frames += 1
            box.tally.cpu += took
            if gap < 0.25, gap > due * 1.5 { box.tally.missed += Int((gap / due).rounded()) - 1 }
        }
    }

    /// Takes in what a frame took the GPU of the time there was for it.
    private func finished(in worked: Double, of room: Double) {
        let isStrained = locked { box in
            box.flying -= 1
            box.tally.gpu += worked
            box.tally.slowest = max(box.tally.slowest, worked)
            box.load += (worked / room - box.load) / Double(min(box.weighed + 1, Self.weighing))
            box.weighed += 1
            guard box.weighed >= Self.weighing, box.load > Self.fullLoad else { return false }
            box.weighed = 0
            return true
        }
        if isStrained { onStrain?() }
    }

    private func paced(_ pace: ColosseumPace, _ link: CAMetalDisplayLink) {
        let wanted = Float(pace.rate(most: max(1, locked { $0.cap }), calm: 30))
        if wanted != rate {
            rate = wanted
            link.preferredFrameRateRange = .single(wanted)
        }
        let rests = pace == .still && locked { $0.errands.isEmpty }
        if link.isPaused != rests { link.isPaused = rests }
    }
}

/// What a portal cost since it was last asked, in frames and seconds.
public struct PortalTally: Sendable {
    public var frames = 0
    /// How many refreshes went by without the frame they were due.
    public var missed = 0
    public var cpu = 0.0
    public var gpu = 0.0
    public var slowest = 0.0
}
