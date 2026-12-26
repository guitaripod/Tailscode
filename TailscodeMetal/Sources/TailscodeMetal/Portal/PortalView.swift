#if canImport(UIKit)
import MidgarCore
import QuartzCore
import TailscodeCore
import UIKit

/// The opening pictures come out of, on screen. A thread of its own draws it, at up to 120 frames a second while
/// something happens in it and not at all once nothing does. The client says what it knows, and hands over the
/// pictures; it never waits for either.
@MainActor
public final class PortalView: UIView {
    /// How many pixels it is drawn in at the most. What it is made of is soft, and the picture that comes out of
    /// it is the client's own to show sharp.
    private static let budget = 2_100_000.0
    /// The share of them this device's GPU keeps up with, found out as it draws.
    private static var affordable = 1.0
    private static let leastAffordable = 0.35
    private static let sketchSide = 512
    private static let pictureSide = 1600

    private let engine: PortalEngine?
    private let desk = DispatchQueue(label: "tailscode.portal.pictures", qos: .userInitiated)
    private var hasStarted = false
    private var reading = PortalReading()
    /// A picture is on its way to the GPU to come through: what is read meanwhile waits for it.
    private var isAwaiting = false
    private var landing = 0

    /// Builds what every one of them needs at a quiet moment, so the first studio opened never waits for it.
    public static func prewarm() { PortalKit.prewarm() }

    public static var isSupported: Bool { PortalKit.shared != nil }

    /// `seed` is the character it has until a render gives it another.
    public init(seed: UInt64) {
        engine = PortalEngine(seed: seed)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        metalLayer.device = PortalKit.shared?.device
        metalLayer.pixelFormat = PortalKit.pixelFormat
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        metalLayer.contentsGravity = .resizeAspectFill
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not available") }

    /// Its thread holds on to all it draws with until it is told to stop.
    deinit { engine?.stop() }

    public override class var layerClass: AnyClass { CAMetalLayer.self }

    private var metalLayer: CAMetalLayer {
        // swiftlint:disable:next force_cast
        layer as! CAMetalLayer
    }

    public var dress: PortalDress? {
        didSet { if let dress, dress != oldValue { engine?.wear(dress) } }
    }

    /// Whether nobody can see it: it draws nothing for the moment and takes up where it left off.
    public var isUnseen = false { didSet { if isUnseen != oldValue { engine?.hide(isUnseen) } } }

    /// Hands over what is known now.
    public func read(_ next: PortalReading) {
        guard next != reading else { return }
        reading = next
        guard !isAwaiting else { return }
        engine?.send { director, _, now in director.read(next, at: now) }
    }

    /// The machine's newest sketch, or nil for none.
    public func sketch(_ image: CGImage?) {
        let engine = engine
        desk.async {
            let picture = image.flatMap { PortalPicture($0, side: Self.sketchSide) }
            engine?.send { _, renderer, _ in renderer.sketch(picture) }
        }
    }

    /// The colours that fill the room, from a picture with none of its lines left, or nil for the bare ground.
    public func behind(_ image: CGImage?) {
        let engine = engine
        desk.async {
            let picture = image.flatMap { PortalPicture($0, side: 128) }
            engine?.send { _, renderer, _ in renderer.behind(picture) }
        }
    }

    /// Has `image` break through and end up in the frame that is read next, and says when that begins. What was
    /// read since the call is only taken in then, so nothing of the end is seen before the show.
    public func land(_ image: CGImage, begun: @escaping @MainActor () -> Void) {
        guard let engine else { return begun() }
        isAwaiting = true
        landing += 1
        let mine = landing
        desk.async {
            let picture = PortalPicture(image, side: Self.pictureSide, shrinks: true)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    guard let self, mine == landing else { return }
                    isAwaiting = false
                    let next = reading
                    engine.send { director, renderer, now in
                        renderer.finish(picture)
                        director.land(at: now)
                        director.read(next, at: now)
                    }
                    begun()
                }
            }
        }
    }

    /// The client shows the picture itself from now on, or there is no picture to come any more.
    public func handOver() {
        landing += 1
        let next = isAwaiting ? reading : nil
        isAwaiting = false
        engine?.send { director, renderer, now in
            director.hasten()
            renderer.finish(nil)
            renderer.sketch(nil)
            if let next { director.read(next, at: now) }
        }
    }

    /// Something strikes it at `point`.
    public func strike(_ point: CGPoint, strength: Double = 0.6) {
        let at = ColosseumPoint(x: Double(point.x), y: Double(point.y))
        engine?.send { director, _, now in director.strike(at, strength: strength, at: now) }
    }

    /// A finger goes through it at `velocity`; nil once it has left.
    public func touch(_ point: CGPoint?, velocity: CGPoint = .zero) {
        let at = point.map { ColosseumPoint(x: Double($0.x), y: Double($0.y)) }
        let going = ColosseumPoint(x: Double(velocity.x), y: Double(velocity.y))
        engine?.send { director, _, now in director.touch(at, going: going, at: now) }
    }

    /// What it cost since this was last asked.
    public func tally() -> PortalTally { engine?.tally() ?? PortalTally() }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        measure()
        engine?.hide(isUnseen || window == nil)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        measure()
    }

    private func measure() {
        guard let window, bounds.width >= 1, bounds.height >= 1 else { return }
        let most = (Self.budget * Self.affordable / Double(bounds.width * bounds.height)).squareRoot()
        let scale = min(Double(window.screen.scale), max(most, 0.8))
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if metalLayer.drawableSize != size { metalLayer.drawableSize = size }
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

    /// Draws in fewer pixels from now on, here and in every portal after this one.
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
                min(120, window?.screen.maximumFramesPerSecond ?? 120), heat: .ofDevice, savesPower: ProcessInfo.processInfo.isLowPowerModeEnabled, isHandheld: true))
    }
}
#endif
