import AppKit
import TailscodeCore

/// The agent lifted out of the window's title while it transforms, as on the phone: a face a few
/// times the title's springs out to stand over the focused pane, powers up through the whole show
/// there with its new level's name called out on the blow, and flies back into the title as the
/// level settles. The title's own face hides meanwhile, and nothing here takes a click, so typing
/// carries on underneath. A climb while one is out sends it home at once and lifts the next.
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
    }

    private final class Lifted {
        let stage: NSView
        weak var source: AgentFaceView?

        init(stage: NSView, source: AgentFaceView) {
            self.stage = stage
            self.source = source
        }

        func land() {
            stage.removeFromSuperview()
            source?.alphaValue = 1
        }
    }

    private static var current: Lifted?

    /// Whether a face is out of its title now, for the harness.
    static var isLifted: Bool { current != nil }

    /// Whether `view` is the glass a lifted face stands on, which the window's knock leaves alone.
    static func isStage(_ view: NSView) -> Bool { view is LiftStageView }

    /// Lifts `face` out over `frame`, the window's content or whatever stands for it, to a spot in its
    /// pane.
    static func play(_ face: Face, move: PowerMoment, in frame: NSView) {
        current?.land()
        current = nil
        guard frame.window != nil, face.view.window === frame.window, !face.view.isHiddenOrHasHiddenAncestor else { return }
        let overlay = LiftStageView(frame: frame.bounds)
        overlay.autoresizingMask = [.width, .height]
        frame.addSubview(overlay, positioned: .above, relativeTo: nil)
        let from = overlay.convert(face.view.convert(face.view.bounds, to: nil), from: nil)
        let area = overlay.convert(face.pane.convert(face.pane.bounds, to: nil), from: nil)
        let side = FaceLift.side(width: area.width, height: area.height)
        let size = AgentFaceView.Size.stage(side)
        let margin = size.whole * FaceLift.margin
        let pace = TransformationStage.pace
        let lifted = AgentFaceView(size: size)
        lifted.translatesAutoresizingMaskIntoConstraints = true
        lifted.pace = pace
        lifted.show(face.before, icon: face.icon, seed: face.seed)
        let spot = CGPoint(x: area.midX, y: min(max(from.maxY, area.minY) + 24 + size.whole / 2 + margin / 2, area.midY))
        let box = CGRect(x: spot.x - size.whole / 2, y: spot.y - size.whole / 2, width: size.whole, height: size.whole)
        let stage = FlippedStage(frame: box.insetBy(dx: -size.bleed, dy: -size.bleed - 40))
        stage.wantsLayer = true
        lifted.frame = CGRect(x: size.bleed, y: size.bleed + 40, width: size.whole, height: size.whole)
        stage.addSubview(lifted)
        let name = callout(move, under: lifted.frame, margin: margin, dark: frame.effectiveAppearance.isDark)
        if let name { stage.addSubview(name) }
        overlay.addSubview(stage)
        overlay.layer?.speed = Float(pace)
        lifted.show(face.after, icon: face.icon, seed: face.seed)
        face.view.alphaValue = 0
        let held = Lifted(stage: overlay, source: face.view)
        current = held
        fly(stage, from: CGPoint(x: from.midX, y: from.midY), to: spot, shrunk: from.width / size.whole, duration: move.duration)
        if let name { shout(name, move) }
        DispatchQueue.main.asyncAfter(deadline: .now() + move.duration / pace) {
            guard current === held else { return }
            held.land()
            current = nil
        }
    }

    /// Springs the stage out of the title to its spot, past its size and back, holds it there
    /// through the show and flies it home, quickening as it goes in. AppKit keeps a view's layer
    /// anchored at its corner, so each sampled moment is one transform that scales about the face's
    /// middle and carries it to where it stands then.
    private static func fly(_ stage: NSView, from home: CGPoint, to spot: CGPoint, shrunk: CGFloat, duration d: Double) {
        let middle = CGPoint(x: stage.bounds.midX, y: stage.bounds.midY)
        let samples = 90
        let moments = (0...samples).map { d * Double($0) / Double(samples) }
        let transforms = moments.map { time -> NSValue in
            let (share, scale) = FaceLift.flight(at: time, duration: d, shrunk: Double(shrunk))
            let at = CGPoint(
                x: home.x + (spot.x - home.x) * CGFloat(share), y: home.y + (spot.y - home.y) * CGFloat(share))
            var transform = CATransform3DMakeTranslation(at.x - spot.x + middle.x, at.y - spot.y + middle.y, 0)
            transform = CATransform3DScale(transform, CGFloat(scale), CGFloat(scale), 1)
            transform = CATransform3DTranslate(transform, -middle.x, -middle.y, 0)
            return NSValue(caTransform3D: transform)
        }
        let flight = CAKeyframeAnimation(keyPath: "transform")
        flight.values = transforms
        flight.duration = d
        flight.calculationMode = .linear
        flight.fillMode = .both
        flight.isRemovedOnCompletion = false
        stage.layer?.add(flight, forKey: "lift")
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
    /// as the face flies home: `FaceLift.shouted`'s frames handed to the render server in one go.
    private static func shout(_ name: NSTextField, _ move: PowerMoment) {
        guard let layer = name.layer else { return }
        let middle = CGPoint(x: name.bounds.midX, y: name.bounds.midY)
        let frames = FaceLift.shouted(over: move)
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
