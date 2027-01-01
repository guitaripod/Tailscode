import CoreGraphics
import Foundation
@preconcurrency import Metal
import MidgarCore
import QuartzCore
import TailscodeCore

#if os(macOS)
import AppKit
public typealias ColosseumPlatformView = NSView
#else
import UIKit
public typealias ColosseumPlatformView = UIView
#endif

/// The Colosseum on screen: a Metal layer an engine draws on from a thread of its own, at up to 120
/// frames a second, fewer in Low Power Mode or when the device runs warm and none while nobody can
/// see it. The client hands it what the tower reads, and lays its own invisible buttons where
/// `onControls` says there is something to press.
@MainActor
public final class ColosseumMetalView: ColosseumPlatformView {
    /// Told what there is to press and where, each time something was read.
    public var onControls: (([ColosseumControl]) -> Void)?
    /// Told when the world sets out, when it is all there is, and when it is gone.
    public var onStanding: ((ColosseumStanding) -> Void)?
    /// Told when the pane it leaves in is back over the small window it came out of.
    public var onLanded: (() -> Void)?
    /// Told what each frame cost, from the thread that draws; nil reads no clock. Set before it is in
    /// a window.
    public var meter: ColosseumMeter? { didSet { engine?.meter = meter } }
    /// Told, from the thread that draws, that the display had stopped asking for frames and was made to
    /// start again. Set before it is in a window.
    public var onStall: (@Sendable () -> Void)? { didSet { engine?.stalled = onStall } }
    /// Programs left out of every frame, for weighing what each costs. Set before it is in a window.
    public var leavesOut: [ColosseumProgram] = [] { didSet { engine?.leavesOut = leavesOut } }

    public private(set) var controls: [ColosseumControl] = []
    public private(set) var standing: ColosseumStanding?
    /// The most frames a second it asks for.
    public var maxFramesPerSecond: Int { didSet { if maxFramesPerSecond != oldValue { applyCap() } } }
    /// Where a folding screen bends, in the view's points.
    public var fold: ColosseumScreen.Fold? { didSet { if fold != oldValue { measure() } } }
    /// The strip down one side that a camera keeps.
    public var rail: ColosseumScreen.Rail? { didSet { if rail != oldValue { measure() } } }
    /// The client's own buttons the world draws in the top corner, first one innermost.
    public var tools: [ColosseumControl.Kind] = [] { didSet { if tools != oldValue { measure() } } }
    /// How far the window's own buttons reach into the top left corner, in the view's points.
    public var corner = 0.0 { didSet { if corner != oldValue { measure() } } }
    /// How much larger than usual the person reads.
    public var textScale = 1.0 { didSet { if textScale != oldValue { measure() } } }
    /// What to keep clear of along each edge; the system's own keep-out where the client says nothing.
    public var insets: ColosseumScreen.Insets? { didSet { if insets != oldValue { measure() } } }

    /// How round its corners are, in the view's points. They are cut in the drawing itself: a display that shows the
    /// layer as it is, past everything the system does to it, would show square ones.
    public var round = 0.0 {
        didSet {
            guard round != oldValue else { return }
            let round = round
            if round > 0 { metalLayer.isOpaque = false }
            engine?.desk.touch { world, _ in world.trim(to: round) }
        }
    }

    /// How much of its foot fades to nothing, in the view's points. It is drawn so, because a mask would have the system
    /// draw every frame once more.
    public var melt = 0.0 {
        didSet {
            guard melt != oldValue else { return }
            let melt = melt
            if melt > 0 { metalLayer.isOpaque = false }
            engine?.desk.touch { world, _ in world.melt(melt) }
        }
    }

    private let engine: ColosseumEngine?
    private let isGlimpse: Bool
    private var hasStarted = false
    private var latest: ColosseumReading?
    private var screen = ColosseumScreen(width: 1, height: 1)
    private var observers: [NSObjectProtocol] = []
    /// How many refreshes of the screen a turn of the device is still away.
    private var ticksToTurn = 0

    public static var isSupported: Bool { MTLCreateSystemDefaultDevice() != nil }

    /// Builds what it is drawn with at a quiet moment, so the first way in never waits for it.
    public static func prewarm() {
        DispatchQueue.global(qos: .utility).async {
            guard let device = MTLCreateSystemDefaultDevice() else { return }
            try? ColosseumRenderer.warm(device)
        }
    }

    public override convenience init(frame: CGRect) { self.init(frame: frame, pace: 1) }

    /// `pace` is how many times slower than life the whole world runs, for a recording that is played
    /// back that much faster (`MidgarFilmPace` in the app). The raid is heard through `mixer`, but for one that
    /// is slowed, and how far it has come is kept in `ledger`. One that is a `glimpse` is a small window among other
    /// things: nothing in it is read or pressed, and it is drawn from less and less often.
    public init(frame: CGRect, pace: Double, mixer: RaidMixer? = nil, ledger: RaidLedger = RaidLedger(), glimpse: Bool = false) {
        RaidShelf.open()
        let device = MTLCreateSystemDefaultDevice()
        isGlimpse = glimpse
        maxFramesPerSecond = glimpse ? 30 : 120
        engine = device.flatMap { ColosseumEngine(device: $0, pace: max(1, pace), mixer: mixer, ledger: ledger, isGlimpse: glimpse) }
        super.init(frame: frame)
        #if os(macOS)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        #else
        isUserInteractionEnabled = false
        #endif
        metalLayer.device = device
        metalLayer.pixelFormat = ColosseumPipelines.plain
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = false
        metalLayer.contentsGravity = .resizeAspectFill
        engine?.desk.reports.controls = { [weak self] controls in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.offer(controls) } }
        }
        engine?.desk.reports.landed = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.onLanded?() } }
        }
        engine?.desk.reports.standing = { [weak self] standing in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.stand(standing) } }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not available") }

    #if os(macOS)
    public override func makeBackingLayer() -> CALayer { CAMetalLayer() }
    public override var isFlipped: Bool { true }
    public override var isOpaque: Bool { false }
    public override func hitTest(_ point: NSPoint) -> NSView? { nil }
    #else
    public override class var layerClass: AnyClass { CAMetalLayer.self }
    #endif

    private var metalLayer: CAMetalLayer {
        // swiftlint:disable:next force_cast
        layer as! CAMetalLayer
    }

    /// Hands over what is known now.
    public func show(
        wall: AgentWall, hour: AgentHour?, theme: AppTheme, style: ColosseumStyle, answers: ColosseumAnswers = ColosseumAnswers(), now: Date = Date()
    ) {
        latest = ColosseumReading(wall: wall, hour: hour, theme: theme, screen: screen, style: style, now: now, answers: answers.all)
        post()
    }

    private func post() {
        guard var reading = latest, screen.width > 1, screen.height > 1 else { return }
        reading.screen = screen
        latest = reading
        begin()
        engine?.desk.read(reading)
    }

    private func offer(_ controls: [ColosseumControl]) {
        self.controls = controls
        onControls?(controls)
    }

    /// Lets the world in out of `origin`, in the view's points: the button that was pressed.
    /// Where that is a small `window` onto the world, showing `still`, the world is a pane that grows out of it.
    public func enter(from origin: CGRect?, of window: ColosseumPort? = nil, showing still: CGImage? = nil, fades: Bool) {
        glance(still)
        engine?.desk.enter(from: origin.map(ColosseumRect.init), of: window, fades: fades)
    }

    /// Has the world painted where nobody sees it, for an `enter` out of `window` that may come any moment.
    public func ready(on origin: CGRect, of window: ColosseumPort) { engine?.desk.ready(on: ColosseumRect(origin), of: window) }

    /// The small window the world is on its way into shows `still` by now.
    public func glance(_ still: CGImage?) { if let still = still.flatMap(ColosseumStill.init) { engine?.desk.touch { world, _ in world.glance(still) } } }

    /// Draws the world back into `origin`, or puts it out where it is; `onStanding` says when it is gone.
    public func leave(to origin: CGRect?, of window: ColosseumPort? = nil, fades: Bool) {
        metalLayer.isOpaque = false
        engine?.desk.leave(to: origin.map(ColosseumRect.init), of: window, fades: fades)
    }

    /// Follows a finger that opens or closes it, `openness` being how far open that is and `aside` how
    /// far the globe was carried.
    public func hold(_ openness: Double, aside: CGPoint = .zero, from origin: CGRect? = nil, of window: ColosseumPort? = nil) {
        metalLayer.isOpaque = false
        let rect = origin.map(ColosseumRect.init), carried = ColosseumPoint(x: Double(aside.x), y: Double(aside.y))
        engine?.desk.turn { passage, now in passage.hold(openness, aside: carried, from: rect, of: window, at: now) }
    }

    /// Lets go of it at the speed the finger had, in opennesses and in points a second.
    public func release(opening: Bool, speed: Double, flung: CGPoint = .zero) {
        let thrown = ColosseumPoint(x: Double(flung.x), y: Double(flung.y))
        engine?.desk.turn { passage, now in passage.release(opening: opening, speed: speed, flung: thrown, at: now) }
    }

    private func stand(_ standing: ColosseumStanding) {
        self.standing = standing
        metalLayer.isOpaque = standing == .open && round == 0 && melt == 0
        onStanding?(standing)
    }

    /// How far open it is now.
    public var openness: Double { engine?.desk.openness ?? 0 }

    /// The control under the pointer, by its id.
    public func hover(_ id: String?) { engine?.desk.touch { world, _ in world.hover(id) } }
    /// The control being pressed, and whether it is an approval that has to be held from now on.
    public func press(_ id: String?, holds: Bool = false) { engine?.desk.touch { world, now in world.press(id, held: holds ? now : nil) } }
    /// Tells the world how far the view leans, `-1...1` each way, from any thread. It is taken in with
    /// the next frame and never asks for one.
    public var leans: @Sendable (Double, Double) -> Void {
        let world = engine?.desk.world
        return { x, y in world?.lean(x, y) }
    }
    /// Somebody is there, which brings the light back.
    public func stir() { engine?.desk.touch { $0.stir(at: $1) } }
    /// Calls the army of the raid on.
    public func rally() { engine?.desk.touch { world, _ in world.rally() } }
    /// Takes the raid up from where another view of it left it.
    public func rejoin() { engine?.desk.touch { world, _ in world.rejoin() } }
    /// Puts the view of the raid back.
    public func resetView() { engine?.desk.touch { world, _ in world.resetView() } }
    /// Whether the raid has what it needs of a controller, which it has for as long as somebody looks into it.
    public var isInHand = false { didSet { if isInHand != oldValue { engine?.desk.take(isInHand ? .shared : nil) } } }
    /// Goes dark until somebody stirs.
    public func rest() { engine?.desk.touch { $0.rest(at: $1) } }
    /// Whether it was sent dark by hand.
    public var isResting: Bool { engine?.desk.world.isResting ?? false }

    /// Whether nobody can see it: it draws nothing for the moment, with everything kept for when it does.
    public var isUnseen = false { didSet { engine?.hide(isUnseen) } }

    #if DEBUG
    /// The milliseconds a frame takes the GPU with nothing to wait for, whole and without the programs
    /// of each of `leaving`.
    func weigh(_ frames: Int, leaving: [[ColosseumProgram]]) async -> [(whole: Double, left: Double)] {
        guard let engine else { return [] }
        return await withCheckedContinuation { told in engine.weigh(frames, leaving: leaving) { told.resume(returning: $0) } }
    }

    var strays: Int { engine?.strays ?? 0 }

    /// How many bytes each texture takes that it keeps, the largest first.
    func keeps() async -> [(name: String, bytes: Int)] {
        guard let engine else { return [] }
        return await withCheckedContinuation { told in engine.keeps { told.resume(returning: $0) } }
    }

    func hold(_ rate: Double, for seconds: Double) async -> [ColosseumHeld] {
        guard let engine else { return [] }
        return await withCheckedContinuation { told in engine.hold(rate, for: seconds) { told.resume(returning: $0) } }
    }
    #endif

    /// The world as it stands, as a picture.
    public func picture(_ done: @escaping @Sendable (CGImage?) -> Void) {
        guard let engine else { return done(nil) }
        engine.picture(done)
    }

    /// Lets go of the threads and of everything the GPU keeps for it. It does not start again.
    public func stop() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        engine?.stop()
    }

    private func begin() {
        guard !hasStarted, window != nil, screen.width > 1, latest != nil, let engine else { return }
        hasStarted = true
        observePower()
        applyCap()
        engine.start(on: metalLayer)
    }

    #if os(macOS)
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        measure()
    }

    public override func layout() {
        super.layout()
        measure()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        measure()
    }

    private var pixels: Double { Double(window?.backingScaleFactor ?? 2) }
    private var keepOut: ColosseumScreen.Insets {
        ColosseumScreen.Insets(top: safeAreaInsets.top, left: safeAreaInsets.left, bottom: safeAreaInsets.bottom, right: safeAreaInsets.right)
    }
    private static let isTouched = false
    #else
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        measure()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        keepLayerAtLifeSpeed()
        measure()
    }

    /// Runs the layer's clock at life speed inside a window that a recording has slowed: the world slows
    /// itself, and a display link on a slowed layer ticks that many times less often, which leaves holes
    /// in the motion.
    private func keepLayerAtLifeSpeed() {
        guard let engine, engine.pace > 1 else { return }
        let outside = sequence(first: layer.superlayer, next: { $0?.superlayer }).reduce(Float(1)) { $0 * ($1?.speed ?? 1) }
        let speed = outside > 0 ? 1 / outside : 1
        if layer.speed != speed { layer.speed = speed }
    }

    public override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        measure()
    }

    /// The glass is about to be turned: the world keeps its size until that is on the screen, or the
    /// new one would be seen for a moment on glass that still stands the old way.
    public func awaitTurn() {
        guard hasStarted, ticksToTurn == 0 else { return }
        ticksToTurn = 2
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = MidgarFrameRate.follow.range()
        link.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        ticksToTurn -= 1
        guard ticksToTurn <= 0 else { return }
        link.invalidate()
        ticksToTurn = 0
        measure()
    }

    private var pixels: Double { Double(window?.screen.scale ?? traitCollection.displayScale) }
    private var keepOut: ColosseumScreen.Insets {
        ColosseumScreen.Insets(top: safeAreaInsets.top, left: safeAreaInsets.left, bottom: safeAreaInsets.bottom, right: safeAreaInsets.right)
    }
    private static let isTouched = true
    #endif

    /// Takes in how large the glass is now, and lays the world out anew when that changed.
    private func measure() {
        guard window != nil, bounds.width >= 1, bounds.height >= 1, ticksToTurn == 0 else { return }
        let now = glass
        metalLayer.contentsScale = now.scale
        let size = CGSize(width: now.pixelWidth, height: now.pixelHeight)
        if metalLayer.drawableSize != size { metalLayer.drawableSize = size }
        guard now != screen else { return begin() }
        screen = now
        post()
    }

    /// The glass as it is now, whatever was laid out last.
    private var glass: ColosseumScreen {
        ColosseumScreen(
            width: Double(bounds.width), height: Double(bounds.height), scale: max(1, pixels), insets: insets ?? keepOut, fold: fold,
            rail: rail, tools: tools, corner: corner, textScale: textScale, touch: Self.isTouched,
            isGlimpse: isGlimpse)
    }

    /// Where the world says at its head how everybody is doing.
    public var header: CGRect { ColosseumLayout.make(screen: glass, slots: []).header.rect }

    private func applyCap() {
        engine?.cap(
            ColosseumPace.cap(
                maxFramesPerSecond, heat: .ofDevice, savesPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                isHandheld: Self.isTouched))
    }

    private func observePower() {
        guard observers.isEmpty else { return }
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.applyCap() }
                })
        }
    }
}

extension ColosseumRect {
    init(_ rect: CGRect) {
        self.init(x: Double(rect.minX), y: Double(rect.minY), width: Double(rect.width), height: Double(rect.height))
    }

    /// The same as the interface measures.
    public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
