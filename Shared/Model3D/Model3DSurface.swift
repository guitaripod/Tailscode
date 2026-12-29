import CodingAgentKit
import CodingAgentKitApple
import Foundation
import ImageIO
import Metal
import MidgarCore
import QuartzCore
import TailscodeCore

#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// One 3D model in a frame: Blender's own picture of it, which turns into the live model when a hand
/// or a pointer comes to it.
///
/// It draws only while something moves, at the size it has on the screen, and reads and builds
/// everything away from the main thread. It knows nothing of gestures or words: the view that holds it
/// says what a hand did, and is told what to say.
@MainActor
final class Model3DSurface: NeuralPlatformView {
    private(set) var file: FileReference?
    private(set) var held: Model3DShelf.Held?
    var backend: (any CodingAgentBackend)?
    /// The colour a part is lit with.
    var accent = SIMD3<Float>(0.4, 0.8, 0.5) { didSet { if accent != oldValue { redraw() } } }
    /// The live model is about to stand here, and it stands.
    var onWake: (() -> Void)?
    var onLive: (() -> Void)?
    var onSleep: (() -> Void)?
    var onPlaying: (() -> Void)?
    /// It left the view it opens on, or came back to it.
    var onMoved: (() -> Void)?
    /// The part under the pointer.
    var onLit: ((String?) -> Void)?
    /// It could not come to life, in words for whoever is looking.
    var onTrouble: ((String) -> Void)?

    private(set) var isPlaying = false
    private(set) var moment = 0.0
    private(set) var framesDrawn = 0
    private let still = CALayer()
    private let live = CAMetalLayer()
    private let clock = Clock()
    private var stage: Model3DStage?
    private var hand = Model3DHand(Model3DOrbit(camera: nil, size: nil, middle: nil))
    private var named: Set<String> = []
    private var lit: String?
    private var pointer: CGPoint?
    private var hasPointerMoved = false
    private var isStale = false
    private var isHeld = false
    private var isPosing = false
    private var isShown = false
    private var wasMoved = false
    /// Counts what it was asked to become, so an answer that comes late is let go.
    private var turn = 0
    private var waking: Task<Void, Never>?
    private var wokenAt: Double?
    private var stillSize = 0
    private var rests: Task<Void, Never>?

    var isLive: Bool { stage != nil }
    var isWaking: Bool { waking != nil }
    var isMoved: Bool { !hand.goal.isHome }
    var canPlay: Bool { (held?.facts.seconds ?? 0) > 0 }
    var partNames: [String] { stage?.cargo.names ?? [] }
    var orbit: Model3DOrbit { hand.goal }

    override init(frame: CGRect) {
        super.init(frame: frame)
        #if canImport(AppKit) && !canImport(UIKit)
            wantsLayer = true
            let root = layer ?? CALayer()
            layer = root
        #else
            let root = layer
            isUserInteractionEnabled = false
        #endif
        root.masksToBounds = true
        still.contentsGravity = .resizeAspect
        live.pixelFormat = Model3DWorkshop.colourFormat
        live.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        live.framebufferOnly = true
        live.isOpaque = false
        live.isHidden = true
        for layer in [still, live] {
            layer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull(), "opacity": NSNull()]
            root.addSublayer(layer)
        }
        clock.onTick = { [weak self] seconds in self?.step(seconds) ?? false }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    #if canImport(UIKit)
        override func layoutSubviews() {
            super.layoutSubviews()
            place()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            windowChanged()
        }

        private var pixels: CGFloat { max(1, traitCollection.displayScale) }
        private var isCalm: Bool { UIAccessibility.isReduceMotionEnabled }
        private var ground: CALayer { layer }
    #else
        override var isFlipped: Bool { true }

        override func layout() {
            super.layout()
            place()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            windowChanged()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            place()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        private var pixels: CGFloat { max(1, window?.backingScaleFactor ?? 2) }
        private var isCalm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        private var ground: CALayer { layer! }
    #endif

    private func windowChanged() {
        guard window != nil else { return clock.stop() }
        clock.host = self
        place()
        tick()
    }

    private func place() {
        still.frame = bounds
        live.frame = bounds
        live.contentsScale = pixels
        let size = CGSize(width: (bounds.width * pixels).rounded(), height: (bounds.height * pixels).rounded())
        showStill()
        guard size.width >= 1, size.height >= 1, live.drawableSize != size else { return }
        live.drawableSize = size
        redraw()
    }

    /// Stands a model here, as its picture. The same one again changes nothing.
    func show(_ file: FileReference, held: Model3DShelf.Held) {
        guard self.file.map(Model3DShelf.key) != Model3DShelf.key(file) || self.held != held else { return }
        sleep()
        self.file = file
        self.held = held
        moment = held.facts.moment ?? 0
        hand = Model3DHand(held.facts.orbit)
        stillSize = 0
        still.contents = nil
        wearBackdrop()
        showStill()
    }

    private func wearBackdrop() {
        let facts = held?.facts
        let behind = facts?.isClear == false ? facts?.backdrop : nil
        ground.backgroundColor = behind.map { CGColor(srgbRed: $0.x, green: $0.y, blue: $0.z, alpha: 1) }
        live.isOpaque = behind != nil
    }

    /// Blender's picture, read at the size it is shown at.
    private func showStill() {
        let wanted = Int((max(bounds.width, bounds.height) * pixels).rounded(.up))
        guard let url = held?.still, wanted > 0, stillSize == 0 || wanted > stillSize * 3 / 2 else { return }
        stillSize = wanted
        if let known = Model3DStill.known(url, wanted) {
            still.contents = known
            return
        }
        let turn = turn
        Task { [weak self] in
            guard let picture = await Model3DStill.read(url, widest: wanted), let self, self.turn == turn else { return }
            self.still.contents = picture
        }
    }

    /// The live model takes the picture's place, seen from the same spot, and glides from there to where
    /// it was last left.
    func wake() {
        guard stage == nil, waking == nil, let file, let held else { return }
        onWake?()
        let isHeld = isHeld
        raise(file, held: held, moment: moment) { [weak self] in
            guard let self else { return }
            self.hand.isCalm = self.isCalm
            guard !isHeld, !self.isHeld, self.hand.goal.isHome else { return }
            let left = Model3DPlaces.start(held.facts.orbit, for: file)
            self.hand = Model3DHand(self.isCalm ? left : held.facts.orbit, towards: left)
        }
    }

    /// The model after this one stands where this one stood, seen from the same side, once it is there:
    /// until then the one before it stays.
    func become(_ file: FileReference, held: Model3DShelf.Held) {
        guard stage != nil else { return show(file, held: held) }
        raise(file, held: held, moment: held.facts.moment ?? 0) { [weak self] in
            guard let self else { return }
            self.file = file
            self.held = held
            self.moment = held.facts.moment ?? 0
            self.hand.take(held.facts.orbit)
            self.stillSize = 0
            self.wearBackdrop()
            self.showStill()
            self.play(false)
        }
    }

    private func raise(
        _ file: FileReference, held: Model3DShelf.Held, moment: Double, ready: @escaping @MainActor () -> Void
    ) {
        turn += 1
        let turn = turn
        let backend = backend
        let name = MediaTileReading.name(of: file)
        let begun = CACurrentMediaTime()
        wokenAt = begun
        waking?.cancel()
        waking = Task { [weak self] in
            let outcome = await Self.made(file, facts: held.facts, moment: moment, backend: backend, name: name)
            guard let self, self.turn == turn, !Task.isCancelled else { return }
            self.waking = nil
            switch outcome {
            case .success(let stage):
                ready()
                self.stage = stage
                self.framesDrawn = 0
                self.lit = nil
                self.hasPointerMoved = self.pointer != nil
                self.onLive?()
                self.redraw()
            case .failure(let failure):
                self.wokenAt = nil
                self.onTrouble?(Model3DReading.words(failure, name: name))
            }
        }
    }

    nonisolated private static func made(
        _ file: FileReference, facts: Model3DShelf.Facts, moment: Double, backend: (any CodingAgentBackend)?, name: String
    ) async -> Result<Model3DStage, Model3DFailure> {
        await Task.detached(priority: .userInitiated) {
            do {
                let begun = CACurrentMediaTime()
                let url = try await Model3DShelf.shared.model(for: file, backend: backend)
                let fetched = CACurrentMediaTime()
                guard let workshop = Model3DWorkshop.shared,
                    let stage = Model3DStage(
                        try Model3DCargo(url, moment: moment), facts: facts, moment: moment, in: workshop)
                else { return .failure(.unreadable) }
                let took = "fetched in \(Int((fetched - begun) * 1000)) ms, built in \(Int((CACurrentMediaTime() - fetched) * 1000)) ms"
                MidgarLog.info("3D model \(name) \(took)", category: .performance)
                return .success(stage)
            } catch {
                MidgarLog.error("3D model \(name) did not come to life: \(error)", category: .ui)
                return .failure(error is GLBModel.Failure ? .unreadable : Model3DFailure(error))
            }
        }.value
    }

    /// Back to the picture, with nothing left on the graphics card.
    func sleep() {
        turn += 1
        waking?.cancel()
        waking = nil
        rests?.cancel()
        guard stage != nil || isShown else { return }
        stage = nil
        clock.stop()
        isPosing = false
        isHeld = false
        setLit(nil)
        if isPlaying {
            isPlaying = false
            onPlaying?()
        }
        held.map { hand = Model3DHand($0.facts.orbit) }
        noteMoved()
        isShown = false
        live.isHidden = true
        still.opacity = 1
        onSleep?()
    }

    private func redraw() {
        isStale = true
        tick()
    }

    private func tick() {
        guard stage != nil, window != nil else { return }
        clock.start()
    }

    /// One frame's worth of moving. Answers whether there is more to come.
    private func step(_ seconds: Double) -> Bool {
        guard let stage, window != nil else { return false }
        if hand.isMoving {
            _ = hand.step(seconds)
            isStale = true
            if !hand.isMoving { keepPlace() }
        }
        if isPlaying { advance(stage, by: seconds) }
        if hasPointerMoved, !isHeld, !isPlaying, let pointer {
            hasPointerMoved = false
            setLit(part(at: pointer))
        }
        if isStale { isStale = !draw(stage) }
        return isStale || isPlaying || hand.isMoving
    }

    /// Asks for the animation's next moment away from the main thread, and one at a time: a heavy figure
    /// moves less often, and the hand that turns it never waits.
    private func advance(_ stage: Model3DStage, by seconds: Double) {
        guard let length = held?.facts.seconds, length > 0 else { return }
        moment = (moment + seconds).truncatingRemainder(dividingBy: length)
        guard !isPosing else { return }
        isPosing = true
        let moment = moment
        Task { [weak self] in
            let poses = await Task.detached(priority: .userInitiated) { Poses(placed: stage.poses(at: moment)) }.value
            guard let self, self.stage === stage else { return }
            self.isPosing = false
            stage.stand(poses.placed)
            self.redraw()
        }
    }

    private struct Poses: @unchecked Sendable { let placed: [Model3DStage.Placed] }

    private func draw(_ stage: Model3DStage) -> Bool {
        guard live.drawableSize.width >= 1, let workshop = Model3DWorkshop.shared else { return true }
        live.device = workshop.device
        if live.isHidden { live.isHidden = false }
        guard let drawable = live.nextDrawable(), let buffer = workshop.queue.makeCommandBuffer() else { return false }
        stage.draw(hand.orbit, lit: lit, named: named, accent: accent, into: drawable.texture, by: buffer)
        if !isShown {
            isShown = true
            let turn = turn
            let lift: @Sendable () -> Void = { [weak self] in
                DispatchQueue.main.async { Self.onMain { self?.liftStill(turn) } }
            }
            #if targetEnvironment(simulator)
                buffer.addCompletedHandler { _ in lift() }
            #else
                drawable.addPresentedHandler { _ in lift() }
            #endif
        }
        buffer.present(drawable)
        buffer.commit()
        framesDrawn += 1
        if let woken = wokenAt, let file {
            wokenAt = nil
            let (width, height) = (Int(live.drawableSize.width), Int(live.drawableSize.height))
            MidgarLog.info(
                "3D model \(MediaTileReading.name(of: file)) live at \(width)x\(height) after \(Int((CACurrentMediaTime() - woken) * 1000)) ms",
                category: .performance)
        }
        return true
    }

    nonisolated private static func onMain(_ body: @MainActor () -> Void) {
        #if os(macOS)
            MainThread.call(body)
        #else
            MainActor.assumeIsolated { body() }
        #endif
    }

    /// The live model is on the glass, so the picture under it goes: what is left of it would show round
    /// the edges of a model that turns.
    private func liftStill(_ turn: Int) {
        guard self.turn == turn, isShown, still.opacity > 0 else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.duration = 0.18
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
        still.opacity = 0
        still.add(fade, forKey: "lift")
    }

    /// Runs `step` once a frame for as long as it answers yes. The display's clock holds on to what it
    /// calls, so it holds this and not the view.
    @MainActor
    private final class Clock: NSObject {
        var onTick: ((Double) -> Bool)?
        weak var host: NeuralPlatformView? { didSet { if host !== oldValue { stop() } } }
        private let holder = Holder()
        private var last: Double?

        private final class Holder: @unchecked Sendable {
            var link: CADisplayLink?
            deinit { link?.invalidate() }
        }

        func start() {
            if holder.link == nil {
                #if canImport(UIKit)
                    let link = CADisplayLink(target: Hand(self), selector: #selector(Hand.tick(_:)))
                #else
                    guard let link = host?.displayLink(target: Hand(self), selector: #selector(Hand.tick(_:))) else { return }
                #endif
                link.preferredFrameRateRange = MidgarFrameRate.motion.range()
                link.add(to: .main, forMode: .common)
                holder.link = link
            }
            guard holder.link?.isPaused == true || last == nil else { return }
            last = nil
            holder.link?.isPaused = false
        }

        func stop() {
            holder.link?.invalidate()
            holder.link = nil
            last = nil
        }

        private func tick(_ link: CADisplayLink) {
            let time = MidgarFilmPace.appTime(link.targetTimestamp)
            let seconds = last.map { time - $0 } ?? MidgarFilmPace.appTime(link.duration)
            last = time
            if onTick?(min(max(seconds, 0), 0.1)) != true {
                link.isPaused = true
                last = nil
            }
        }

        private final class Hand: NSObject {
            weak var clock: Clock?
            init(_ clock: Clock) { self.clock = clock }
            @MainActor @objc func tick(_ link: CADisplayLink) {
                guard let clock else { return link.invalidate() }
                clock.tick(link)
            }
        }
    }
}

extension Model3DSurface {
    /// The shorter side of the frame, which a drag is a share of.
    private var span: Double { Double(max(1, min(bounds.width, bounds.height))) }

    private func hold() {
        wake()
        isHeld = true
        setLit(nil)
    }

    private func moved() {
        noteMoved()
        redraw()
    }

    private func noteMoved() {
        guard isMoved != wasMoved else { return }
        wasMoved = isMoved
        onMoved?()
    }

    private func keepPlace() {
        guard let file else { return }
        Model3DPlaces.keep(hand.goal, for: file)
    }

    /// A finger or a held button went this far, in points.
    func drag(by step: CGSize) {
        hold()
        hand.turn(across: step.width / span, down: step.height / span, at: MidgarFilmPace.appTime(CACurrentMediaTime()))
        moved()
    }

    /// Two fingers, or a hand with shift held.
    func slide(by step: CGSize) {
        hold()
        let height = Double(max(1, bounds.height))
        hand.slide(across: step.width / height, down: step.height / height)
        moved()
    }

    func pinch(by factor: Double) {
        hold()
        hand.pinch(by: factor)
        moved()
    }

    func letGo() {
        isHeld = false
        hand.letGo(at: MidgarFilmPace.appTime(CACurrentMediaTime()))
        hasPointerMoved = pointer != nil
        keepPlace()
        moved()
    }

    /// A notch of a wheel.
    func zoom(by factor: Double) {
        wake()
        hand.zoom(by: factor)
        keepPlace()
        moved()
    }

    /// A press of an arrow key, or somebody turning it by voice.
    func nudge(across: Double, down: Double) {
        wake()
        hand.nudge(across: across, down: down)
        keepPlace()
        moved()
    }

    func goHome() {
        hand.goHome()
        keepPlace()
        moved()
    }

    /// Where the pointer rests, from the top left corner, or nil when it left. One that rests on the
    /// picture a moment brings it to life; one on its way past does not.
    func hover(at point: CGPoint?) {
        pointer = point
        hasPointerMoved = point != nil
        guard point != nil else {
            rests?.cancel()
            rests = nil
            return setLit(nil)
        }
        if stage != nil { return tick() }
        guard waking == nil, rests == nil else { return }
        rests = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard let self, !Task.isCancelled else { return }
            self.rests = nil
            if self.pointer != nil { self.wake() }
        }
    }

    private func setLit(_ name: String?) {
        guard name != lit else { return }
        lit = name
        onLit?(name)
        redraw()
    }

    func part(at point: CGPoint) -> String? {
        guard let stage, bounds.width > 0, bounds.height > 0 else { return nil }
        let (width, height) = (Double(bounds.width), Double(bounds.height))
        return stage.cargo.parts.hit(
            hand.orbit.ray(across: point.x / width, down: point.y / height, shape: width / height))
    }

    /// The names in the message being written, whose parts stay lit.
    func name(_ names: Set<String>) {
        guard names != named else { return }
        named = names
        redraw()
    }

    func play(_ isOn: Bool) {
        guard isOn != isPlaying, canPlay || !isOn else { return }
        if isOn { wake() }
        isPlaying = isOn
        setLit(nil)
        onPlaying?()
        tick()
    }
}

/// Blender's pictures as they are shown, the last few of them kept: a card scrolled back to has its
/// picture in the frame it comes in.
enum Model3DStill {
    nonisolated(unsafe) private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 24
        cache.totalCostLimit = 96 << 20
        return cache
    }()

    private static func key(_ url: URL, _ widest: Int) -> NSString { "\(widest) \(url.path)" as NSString }

    static func known(_ url: URL, _ widest: Int) -> CGImage? { cache.object(forKey: key(url, widest)) }

    static func read(_ url: URL, widest: Int) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: widest,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { return nil }
            cache.setObject(picture, forKey: key(url, widest), cost: picture.bytesPerRow * picture.height)
            return picture
        }.value
    }
}
