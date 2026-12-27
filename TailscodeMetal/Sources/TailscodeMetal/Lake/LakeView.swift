#if canImport(UIKit) || canImport(AppKit)
#if canImport(UIKit)
import UIKit
public typealias LakeBaseView = UIView
#else
import AppKit
public typealias LakeBaseView = NSView
#endif
import MidgarCore
import QuartzCore
import TailscodeCore

/// The Journal's lake on screen, the same on an iPhone, an iPad and a Mac. It is told what the page
/// knows and what a finger does, and draws itself; it never waits for anybody and nobody for it. Until
/// its first frame is there a plain sky of the same tones stands in for it (``LakeDawn``).
@MainActor
public final class LakeView: LakeBaseView {
    /// How many pixels it is drawn in at the most: its trees are a few of them wide, and everything
    /// else in it is soft.
    private static let budget = 2_400_000.0
    private static var affordable = 1.0
    private static let leastAffordable = 0.3

    private let engine: LakeEngine?
    private var dawn: LakeDawn? = LakeDawn()
    private var hasStarted = false
    private var shown: (span: JournalSpan, lake: JournalLake)?
    private var weather: JournalWeather?
    private var drawnSize = CGSize.zero
    /// How much of its top lies under a bar.
    public var inset: CGFloat = 0 { didSet { if inset != oldValue { measure() } } }
    private var drawnInset: CGFloat = 0

    public static func prewarm() { LakeKit.prewarm() }
    public static var isSupported: Bool { LakeKit.screen != nil }

    public convenience init() { self.init(engine: LakeKit.screen.map { _ in LakeEngine() }) }

    init(engine: LakeEngine?) {
        self.engine = engine
        super.init(frame: .zero)
        #if canImport(UIKit)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        #else
            wantsLayer = true
            layerContentsRedrawPolicy = .never
        #endif
        metalLayer.device = LakeKit.screen
        metalLayer.pixelFormat = LakeKit.pixelFormat
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.contentsGravity = .resizeAspectFill
        if let dawn { metalLayer.addSublayer(dawn) }
        engine?.onFirstFrame = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.breakDay() } }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not available") }

    /// Its thread holds on to all it draws with until it is told to stop.
    deinit { engine?.stop() }

    #if canImport(UIKit)
        public override class var layerClass: AnyClass { CAMetalLayer.self }

        public override func didMoveToWindow() {
            super.didMoveToWindow()
            entered()
        }

        public override func layoutSubviews() {
            super.layoutSubviews()
            measure()
        }

        private var screenScale: CGFloat? { window?.screen.scale }
        private var screenRate: Int { window?.screen.maximumFramesPerSecond ?? 60 }
        private static let isHandheld = true
    #else
        public override func makeBackingLayer() -> CALayer { CAMetalLayer() }
        public override var isFlipped: Bool { true }

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            entered()
        }

        public override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            measure()
        }

        public override func layout() {
            super.layout()
            measure()
        }

        public override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private var screenScale: CGFloat? { window?.backingScaleFactor }
        private var screenRate: Int { window?.screen?.maximumFramesPerSecond ?? 60 }
        private static let isHandheld = false
    #endif

    private var metalLayer: CAMetalLayer {
        // swiftlint:disable:next force_cast
        layer as! CAMetalLayer
    }

    public var dress: LakeDress? {
        didSet {
            guard let dress, dress != oldValue else { return }
            dawn?.wear(dress)
            engine?.send { _, renderer, _ in renderer.dress = dress }
        }
    }

    /// Whether nobody can see it: it draws nothing for the moment and takes up where it left off.
    public var isUnseen = false { didSet { if isUnseen != oldValue { engine?.hide(isUnseen || window == nil) } } }

    /// Whether it holds still, for a person who asked the system for less motion.
    public var isStill = false {
        didSet {
            guard isStill != oldValue else { return }
            let isStill = isStill
            engine?.send { director, _, _ in director.isStill = isStill }
        }
    }

    /// Shows what is known of the page now.
    public func show(_ lake: JournalLake, of span: JournalSpan, weather: JournalWeather) {
        if shown?.lake != lake || shown?.span != span {
            let isSame = shown?.span == span
            shown = (span, lake)
            engine?.send { director, renderer, now in
                renderer.show(lake)
                director.show(lake, isSame: isSame, at: now)
            }
        }
        guard weather != self.weather else { return }
        self.weather = weather
        engine?.send { director, _, now in director.weather(weather, at: now) }
    }

    /// Words landed on the page.
    public func stroke() { engine?.send { director, _, now in director.stroke(at: now) } }

    /// A finger holds the sun at `x`, 0 to 1 across, or lets go of it.
    public func hold(_ x: Double?) { engine?.send { director, _, now in director.hold(x, at: now) } }

    /// Something touches the water at `point`.
    public func drop(at point: CGPoint, strength: Double = 1) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let x = Double(point.x / bounds.width), y = Double(point.y / bounds.height)
        engine?.send { director, _, now in director.drop(x: x, y: y, strength: strength, at: now) }
    }

    /// What it cost since this was last asked.
    public func tally() -> LakeTally { engine?.tally() ?? LakeTally() }

    private func entered() {
        measure()
        engine?.hide(isUnseen || window == nil)
    }

    /// The lake is there: what stood in for it goes.
    private func breakDay() {
        dawn?.leave()
        dawn = nil
    }

    private func measure() {
        dawn?.fill(bounds)
        guard let screenScale, bounds.width >= 1, bounds.height >= 1 else { return }
        let most = (Self.budget * Self.affordable / Double(bounds.width * bounds.height)).squareRoot()
        let scale = min(Double(screenScale), max(most, 0.8))
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if metalLayer.drawableSize != size { metalLayer.drawableSize = size }
        if drawnSize != bounds.size || drawnInset != inset {
            drawnSize = bounds.size
            drawnInset = inset
            let (width, height, inset) = (Double(bounds.width), Double(bounds.height), Double(inset))
            engine?.send { director, _, now in director.fit(width: width, height: height, inset: inset, at: now) }
        }
        begin()
    }

    private func begin() {
        guard !hasStarted, let engine else { return }
        hasStarted = true
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(powerChanged), name: name, object: nil)
        }
        engine.onStrain = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.economise() } }
        }
        applyCap()
        engine.start(on: metalLayer)
    }

    private func economise() {
        guard Self.affordable > Self.leastAffordable else { return }
        Self.affordable = max(Self.affordable * 0.65, Self.leastAffordable)
        measure()
    }

    /// The system says it on whichever thread it noticed on.
    @objc private nonisolated func powerChanged() {
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.applyCap() } }
    }

    private func applyCap() {
        engine?.cap(
            ColosseumPace.cap(
                min(120, screenRate), heat: .ofDevice, savesPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                isHandheld: Self.isHandheld))
    }
}
#endif
