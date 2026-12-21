import Foundation
@preconcurrency import Metal
import QuartzCore
import TailscodeCore

/// The arena's game loop, on a thread of its own: a `CAMetalDisplayLink` asks it for each frame at
/// the display's rate, and it reads the walls the interface posted, steps the fight, builds the
/// scene and encodes it, so the main thread only posts walls and lays out the roster.
final class ArenaEngine: NSObject, CAMetalDisplayLinkDelegate, @unchecked Sendable {
    struct Setting: Sendable {
        var stage = ArenaStage(width: 1, height: 1)
        var scale = 2.0
        var palette = AppTheme.fallback.dark
        var wall = WallPalette.current(theme: AppTheme.fallback)
        var still = false
        var dark = true
        var cap = 120
        var pace = 1.0
    }

    private let lock = NSLock()
    private var inbox: [(wall: AgentWall, at: Double)] = []
    private var setting = Setting()
    private var applied = 0
    private var asked = 0
    private var rumble = ArenaRumble()
    private var scene = ArenaScene()
    private var lastHUD = -1.0
    private let renderer: ArenaRenderer
    private let queue: MTLCommandQueue
    private var link: CAMetalDisplayLink?
    private var runLoop: CFRunLoop?
    private var lastHUDValue = ArenaHUD.empty
    private let publish: @Sendable (ArenaHUD) -> Void
    private let meter: (@Sendable (Double, Double) -> Void)?

    init?(device: MTLDevice, publish: @escaping @Sendable (ArenaHUD) -> Void, meter: (@Sendable (Double, Double) -> Void)?) {
        guard let renderer = ArenaRenderer(device: device), let queue = device.makeCommandQueue() else { return nil }
        self.renderer = renderer
        self.queue = queue
        self.publish = publish
        self.meter = meter
    }

    var gpuTally: (total: Double, frames: Int) { renderer.gpuTally }

    func post(_ wall: AgentWall, at time: Double) {
        lock.withLock { inbox.append((wall, time)) }
        wake()
    }

    func configure(_ change: (inout Setting) -> Void) {
        lock.withLock {
            change(&setting)
            asked += 1
        }
        wake()
    }

    /// Starts the loop on its own thread for `layer`.
    func start(on layer: CAMetalLayer) {
        let thread = Thread { [weak self] in
            guard let self else { return }
            let link = CAMetalDisplayLink(metalLayer: layer)
            link.delegate = self
            link.preferredFrameLatency = 1
            self.lock.withLock {
                self.link = link
                self.runLoop = CFRunLoopGetCurrent()
            }
            self.applyRate(link)
            link.add(to: .current, forMode: .default)
            CFRunLoopRun()
        }
        thread.name = "arena"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() {
        let (loop, link) = lock.withLock { (runLoop, self.link) }
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) {
            link?.invalidate()
            CFRunLoopStop(loop)
        }
        CFRunLoopWakeUp(loop)
        lock.withLock {
            self.link = nil
            runLoop = nil
        }
    }

    private func wake() {
        let (loop, link) = lock.withLock { (runLoop, self.link) }
        guard let loop, let link, link.isPaused else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue) { link.isPaused = false }
        CFRunLoopWakeUp(loop)
    }

    private func applyRate(_ link: CAMetalDisplayLink) {
        let cap = Float(max(1, lock.withLock { setting.cap }))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, cap), maximum: cap, preferred: cap)
    }

    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        let began = meter == nil ? 0 : CACurrentMediaTime()
        let (walls, setting, changed) = lock.withLock { () -> ([(wall: AgentWall, at: Double)], Setting, Bool) in
            let taken = inbox
            inbox.removeAll(keepingCapacity: true)
            let changed = asked != applied
            applied = asked
            return (taken, self.setting, changed)
        }
        if changed { applyRate(link) }
        rumble.still = setting.still
        rumble.dark = setting.dark
        for post in walls { rumble.read(post.wall, at: post.at, stage: setting.stage) }
        let time = update.targetPresentationTimestamp / setting.pace
        let frame = rumble.frame(at: time, stage: setting.stage, palette: setting.wall)
        scene.build(frame, palette: setting.palette, wall: setting.wall, scale: setting.scale)
        guard let buffer = queue.makeCommandBuffer() else { return }
        renderer.encode(scene, into: update.drawable.texture, commandBuffer: buffer, time: time)
        buffer.present(update.drawable)
        buffer.commit()
        if let meter { meter(CACurrentMediaTime() - began, renderer.lastGPUTime) }
        if time - lastHUD >= 0.125 {
            lastHUD = time
            let hud = frame.hud
            if hud != lastHUDValue {
                lastHUDValue = hud
                publish(hud)
            }
        }
        if !frame.moving, lock.withLock({ inbox.isEmpty }) { link.isPaused = true }
    }
}
