import AppKit
import MidgarCore
import TailscodeCore

/// The agent lifted out of the window's title while it transforms, as on the phone: a face a few
/// times the title's springs out to stand over the focused pane, powers up through the whole show
/// there with its new level's name called out on the blow, and flies back into the title as the
/// level settles. A chat that begins calls its agent up in its base form to the middle of the empty
/// pane, and it flies home from there by a way of its own (`FaceJourney`, played by `LiftFlight`).
/// The title's own face hides meanwhile, and nothing here takes a click, so typing carries on
/// underneath. A climb while one is out sends it home at once and lifts the next.
@MainActor
enum TransformationLift {
    /// Who is lifted and from where: the title's face, the crest it wore before the climb and the
    /// one it climbed to, what it is doing, the conversation that keeps its motion its own, and
    /// the pane it powers up over.
    struct Face {
        let view: AgentFaceView
        let before: AgentCrest
        let after: AgentCrest
        let icon: ActivityIcon?
        let seed: String
        let pane: NSView
        /// The message box, which the face stands clear of.
        var box: NSView?
        /// Whether the chat begins with this message.
        var begins = false
        /// Whether the chat came into the window with the message, so that its agent rises out of the box
        /// rather than out of a title nobody has seen it in.
        var calledUp = false
    }

    @MainActor private final class Lifted {
        let stage: NSView
        let mover: NSView
        weak var source: AgentFaceView?
        let flight: LiftFlight

        init(stage: NSView, mover: NSView, source: AgentFaceView, flight: LiftFlight) {
            self.stage = stage
            self.mover = mover
            self.source = source
            self.flight = flight
        }

        /// The title may have moved while its agent was out, by a name given to the chat. The flight
        /// ends where it is now.
        func setOff() {
            guard let source, source.window === stage.window else { return }
            let title = TransformationLift.area(source, in: stage)
            flight.lands(at: .init(x: title.x + title.width / 2, y: title.y + title.height / 2, side: title.width))
        }

        /// The title's face stands on the toolbar's glass, over the page the double flies in, which would
        /// be seen through that glass for as long as it settled: the title's own is there from the touch
        /// on and takes the landing instead, while the light goes on under it.
        func touchDown() {
            guard let source else { return }
            mover.isHidden = true
            source.alphaValue = 1
            guard let layer = source.layer else { return }
            let journey = flight.journey, whole = journey.home.side / journey.stand.side
            let middle = CGPoint(x: source.bounds.midX, y: source.bounds.midY), frames = 44
            let recoil = CAKeyframeAnimation(keyPath: "transform")
            recoil.preferredFrameRateRange = MidgarFrameRate.motion.range()
            recoil.values = (0...frames).map { frame -> NSValue in
                let stance = journey.stance(at: journey.landsAt + FaceJourney.settle * Double(frame) / Double(frames))
                let map = CGAffineTransform(
                    a: stance.a / whole, b: stance.b / whole, c: stance.c / whole, d: stance.d / whole, tx: 0, ty: 0)
                let about = CGAffineTransform(translationX: -middle.x, y: -middle.y).concatenating(map)
                    .concatenating(CGAffineTransform(translationX: middle.x, y: middle.y))
                return NSValue(caTransform3D: CATransform3DMakeAffineTransform(about))
            }
            recoil.duration = FaceJourney.settle / TransformationStage.pace
            layer.add(recoil, forKey: "landing")
        }

        func land() {
            stage.removeFromSuperview()
            source?.alphaValue = 1
        }
    }

    private static var current: Lifted?

    /// Whether a face is out of its title now, for the harness.
    static var isLifted: Bool { current != nil }

    /// The journey of the face that is out now, for the harness.
    static var journey: FaceJourney? { current?.flight.journey }

    /// Whether `view` is the glass a lifted face stands on, which the window's knock leaves alone.
    static func isStage(_ view: NSView) -> Bool { view is LiftStageView }

    /// Lifts `face` out over `frame`, the window's content or whatever stands for it, to a spot in its
    /// pane.
    static func play(_ face: Face, move: PowerMoment, in frame: NSView) {
        land()
        guard frame.window != nil, face.view.window === frame.window, !face.view.isHiddenOrHasHiddenAncestor else { return }
        let overlay = LiftStageView(frame: frame.bounds)
        overlay.autoresizingMask = [.width, .height]
        frame.addSubview(overlay, positioned: .above, relativeTo: nil)
        let pane = area(face.pane, in: overlay)
        let size = AgentFaceView.Size.stage(FaceLift.side(width: pane.width, height: pane.height, begins: face.begins))
        let journey = FaceJourney(
            move, begins: face.begins, whole: size.whole, title: area(face.view, in: overlay), pane: pane,
            box: face.box.map { area($0, in: overlay) }, calledUp: face.calledUp, seed: face.seed)
        let margin = size.whole * FaceLift.margin
        let pace = TransformationStage.pace
        let dark = frame.effectiveAppearance.isDark
        let lifted = AgentFaceView(size: size)
        lifted.translatesAutoresizingMaskIntoConstraints = true
        lifted.pace = pace
        lifted.show(face.before, icon: face.icon, seed: face.seed)
        let box = CGRect(
            x: journey.stand.x - size.whole / 2, y: journey.stand.y - size.whole / 2, width: size.whole, height: size.whole)
        let stage = FlippedStage(frame: box.insetBy(dx: -size.bleed, dy: -size.bleed - 40))
        stage.wantsLayer = true
        lifted.frame = CGRect(x: size.bleed, y: size.bleed + 40, width: size.whole, height: size.whole)
        stage.addSubview(lifted)
        let name = callout(move, under: lifted.frame, margin: margin, dark: dark)
        if let name { stage.addSubview(name) }
        overlay.addSubview(stage)
        overlay.layer?.speed = Float(pace)
        lifted.show(face.after, icon: face.icon, seed: face.seed)
        guard let mover = stage.layer, let glass = overlay.layer else { return overlay.removeFromSuperview() }
        face.view.alphaValue = 0
        let flight = LiftFlight(
            journey, of: mover, middle: CGPoint(x: stage.bounds.midX, y: stage.bounds.midY), in: glass, dark: dark)
        let held = Lifted(stage: overlay, mover: stage, source: face.view, flight: flight)
        current = held
        if let name { shout(name, move, flight: journey.landsAt - journey.leavesAt) }
        after(journey.leavesAt / pace, held) { $0.setOff() }
        after(journey.landsAt / pace, held) { $0.touchDown() }
        after(journey.endsAt / pace, held) { _ in land() }
    }

    /// Sends the face that is out home at once.
    static func land() {
        current?.land()
        current = nil
    }

    private static func after(_ delay: Double, _ held: Lifted, _ work: @escaping @MainActor (Lifted) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak held] in
            guard let held, current === held else { return }
            work(held)
        }
    }

    private static func area(_ view: NSView, in overlay: NSView) -> FaceJourney.Area {
        let rect = overlay.convert(view.convert(view.bounds, to: nil), from: nil)
        return .init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }

    /// The level's name under the face, waiting unseen for the blow.
    private static func callout(_ move: PowerMoment, under face: CGRect, margin: CGFloat, dark: Bool) -> NSTextField? {
        guard let called = Power.current.callout(move.tier, dark: dark) else { return nil }
        let label = NSTextField(labelWithAttributedString: called.lettered)
        label.alignment = .center
        label.wantsLayer = true
        let shadow = NSShadow()
        shadow.shadowColor = ComposerAura.color(called.glow).withAlphaComponent(dark ? 0.9 : 0.35)
        shadow.shadowBlurRadius = dark ? 10 : 4
        shadow.shadowOffset = .zero
        label.shadow = shadow
        label.setAccessibilityElement(false)
        let fit = label.fittingSize
        label.frame = CGRect(
            x: face.midX - fit.width / 2 - 8, y: face.maxY - margin / 4, width: fit.width + 16, height: fit.height)
        label.alphaValue = 0
        return label
    }

    /// The name called out on the blow as its style calls one, held while the level blazes and gone
    /// as the face sets off home, `flight` seconds before it lands: `FaceLift.shouted`'s frames handed to
    /// the render server in one go.
    private static func shout(_ name: NSTextField, _ move: PowerMoment, flight: Double) {
        guard let layer = name.layer else { return }
        let middle = CGPoint(x: name.bounds.midX, y: name.bounds.midY)
        let frames = FaceLift.shouted(over: move, flight: flight)
        let appear = CAKeyframeAnimation(keyPath: "opacity")
        appear.values = frames.map(\.alpha)
        let slam = CAKeyframeAnimation(keyPath: "transform")
        slam.values = frames.map { frame -> NSValue in
            var transform = CATransform3DMakeTranslation(middle.x, middle.y, 0)
            transform = CATransform3DScale(transform, CGFloat(frame.scale), CGFloat(frame.scale), 1)
            return NSValue(caTransform3D: CATransform3DTranslate(transform, -middle.x, -middle.y, 0))
        }
        for animation in [appear, slam] {
            animation.calculationMode = .linear
            animation.keyTimes = frames.map { NSNumber(value: min(1, max(0, $0.time / move.duration))) }
        }
        let group = CAAnimationGroup()
        group.preferredFrameRateRange = MidgarFrameRate.motion.range()
        group.animations = [appear, slam]
        group.duration = move.duration
        group.fillMode = .both
        group.isRemovedOnCompletion = false
        layer.add(group, forKey: "shout")
    }
}

extension PowerCallout {
    /// The name in its style's lettering, at the size and weight every name is called out at.
    @MainActor var lettered: NSAttributedString {
        let set = MacTheme.Ramp.font(.tierName)
        var cut = set.fontDescriptor
        if lettering.isSerif { cut = cut.withDesign(.serif) ?? cut }
        var traits = cut.symbolicTraits
        if lettering.isItalic { traits.insert(.italic) } else { traits.remove(.italic) }
        cut = cut.withSymbolicTraits(traits)
        let font = NSFont(descriptor: cut, size: set.pointSize) ?? set
        return NSAttributedString(
            string: title,
            attributes: [
                .font: font, .foregroundColor: ComposerAura.color(ink), .tracking: font.pointSize * CGFloat(lettering.tracking),
            ])
    }
}

/// The glass the lifted face stands on: above everything in the window and never in the way of a
/// click.
private final class LiftStageView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The lifted face and its name, laid out with y growing downward like the face's own drawing.
private final class FlippedStage: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
