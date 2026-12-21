import Foundation
@preconcurrency import Metal
import QuartzCore
import TailscodeCore

#if os(macOS)
import AppKit
public typealias ArenaPlatformView = NSView
#else
import UIKit
public typealias ArenaPlatformView = UIView
#endif

/// The arena on screen: a `CAMetalLayer` drawn by an `ArenaEngine` on its own thread at the
/// display's rate, up to 120 frames a second, slowed to 60 in Low Power Mode or when the device
/// runs hot and stopped while nothing moves. The client posts each wall the tower reads and lays
/// the roster out from `onHUD`.
@MainActor
public final class ArenaMetalView: ArenaPlatformView {
    /// Told the roster and where the fighters stand, a few times a second while they change.
    public var onHUD: ((ArenaHUD) -> Void)?

    /// Told the CPU seconds each frame took on the arena's thread and the last GPU seconds, from
    /// that thread; nil reads no clock.
    public nonisolated(unsafe) var meter: (@Sendable (Double, Double) -> Void)?

    /// The most frames a second the arena asks for.
    public var maxFramesPerSecond = 120 {
        didSet { applyCap() }
    }

    /// How many times slower than life the fight runs, for a recording that plays it back faster
    /// (`MidgarFilmPace` in the app); 1 everywhere else.
    public var pace: Double = 1 {
        didSet { current.pace = max(1, pace) }
    }

    /// Points along the top the client's chrome covers, which the ground is laid out below.
    public var chromeTop: CGFloat = 0 {
        didSet {
            guard abs(chromeTop - oldValue) >= 1 else { return }
            placeStage()
        }
    }

    public static var isSupported: Bool { MTLCreateSystemDefaultDevice() != nil }

    public private(set) var hud = ArenaHUD.empty
    private var engine: ArenaEngine?
    private var running = false
    private var observers: [NSObjectProtocol] = []

    public override init(frame: CGRect) {
        super.init(frame: frame)
        #if os(macOS)
        wantsLayer = true
        #endif
        metalLayer.device = MTLCreateSystemDefaultDevice()
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not available") }

    #if os(macOS)
    public override func makeBackingLayer() -> CALayer { CAMetalLayer() }
    public override var isFlipped: Bool { true }
    #else
    public override class var layerClass: AnyClass { CAMetalLayer.self }
    #endif

    private var metalLayer: CAMetalLayer {
        // swiftlint:disable:next force_cast
        layer as! CAMetalLayer
    }

    /// Hands the arena the wall the tower read just now.
    public func show(_ wall: AgentWall) {
        engine?.post(wall, at: CACurrentMediaTime() / current.pace)
        pending = engine == nil ? wall : nil
    }

    private var pending: AgentWall?

    /// The theme's palette for the faces and the wall's for the rest.
    public func paint(palette: Palette, wall: WallPalette, dark: Bool) {
        current.palette = palette
        current.wall = wall
        current.dark = dark
    }

    /// Holds the fight still: no moves, no effects, for Reduce Motion or a still style.
    public func hold(still: Bool) {
        current.still = still
    }

    private var current = ArenaEngine.Setting() {
        didSet {
            let value = current
            engine?.configure { $0 = value }
        }
    }

    /// The fighter under `point`, in the view's points, by the last places the arena told.
    public func fighter(at point: CGPoint) -> String? {
        hud.fighters.last { target in
            point.x >= target.box.x && point.x <= target.box.x + target.box.width && point.y >= target.box.y
                && point.y <= target.box.y + target.box.height
        }?.id
    }

    /// Starts the arena drawing; it stops itself when the view leaves its window.
    public func start() {
        guard !running else { return }
        running = true
        observePower()
        applyCap()
        startIfReady()
    }

    public func stop() {
        running = false
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        engine?.stop()
        engine = nil
    }

    #if os(macOS)
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        windowChanged()
    }

    public override func layout() {
        super.layout()
        resized()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resized()
    }

    private var screenScale: Double { Double(window?.backingScaleFactor ?? 2) }
    #else
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        windowChanged()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        keepLayerAtLifeSpeed()
        resized()
    }

    /// Runs the layer's clock at life speed inside a window a recording has slowed: the fight slows
    /// itself through `pace`, and a display link on a slowed layer ticks that many times less often,
    /// which leaves holes in the motion.
    private func keepLayerAtLifeSpeed() {
        guard current.pace > 1 else { return }
        var outside: Float = 1
        var above = layer.superlayer
        while let next = above {
            outside *= next.speed
            above = next.superlayer
        }
        let speed = outside > 0 ? 1 / outside : 1
        if layer.speed != speed { layer.speed = speed }
    }

    private var screenScale: Double { Double(window?.screen.scale ?? traitCollection.displayScale) }
    #endif

    private func windowChanged() {
        if window == nil {
            engine?.stop()
            engine = nil
        } else {
            startIfReady()
        }
    }

    private func resized() {
        let scale = screenScale
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        current.scale = scale
        placeStage()
        startIfReady()
    }

    private func placeStage() {
        let stage = ArenaStage(width: Double(bounds.width), height: Double(bounds.height), top: Double(chromeTop))
        if stage != current.stage { current.stage = stage }
    }

    private func startIfReady() {
        guard running, engine == nil, window != nil, bounds.width >= 1, bounds.height >= 1,
            let device = metalLayer.device
        else { return }
        let made = ArenaEngine(
            device: device,
            publish: { [weak self] hud in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.hud = hud
                        self.onHUD?(hud)
                    }
                }
            }, meter: meter)
        guard let made else { return }
        engine = made
        applyCap()
        let value = current
        made.configure { $0 = value }
        if let pending {
            made.post(pending, at: CACurrentMediaTime() / current.pace)
            self.pending = nil
        }
        made.start(on: metalLayer)
    }

    private func applyCap() {
        var cap = maxFramesPerSecond
        let info = ProcessInfo.processInfo
        if info.isLowPowerModeEnabled { cap = min(cap, 60) }
        switch info.thermalState {
        case .serious: cap = min(cap, 60)
        case .critical: cap = min(cap, 30)
        default: break
        }
        current.cap = cap
    }

    private func observePower() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            .NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification,
        ]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.applyCap() }
            })
        }
    }
}
