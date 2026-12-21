import AppKit
import TailscodeCore

/// The agent lifted out of the window's title while it transforms, as on the phone: a face a few
/// times the title's springs out to stand over the focused pane, powers up through the whole show
/// there with its new form's name called out on the blow, and flies back into the title as the
/// form settles. The title's own face hides meanwhile, and nothing here takes a click, so typing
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

    static func play(_ face: Face, move: AuraTransformation, in window: NSWindow) {
        current?.land()
        current = nil
        guard let content = window.contentView, face.view.window === window, !face.view.isHiddenOrHasHiddenAncestor
        else { return }
        let overlay = LiftStageView(frame: content.bounds)
        overlay.autoresizingMask = [.width, .height]
        content.addSubview(overlay, positioned: .above, relativeTo: nil)
        let from = overlay.convert(face.view.convert(face.view.bounds, to: nil), from: nil)
        let area = overlay.convert(face.pane.convert(face.pane.bounds, to: nil), from: nil)
        let side = FaceLift.side(width: area.width, height: area.height)
        let size = AgentFaceView.Size.stage(side)
        let pace = TransformationStage.pace
        let lifted = AgentFaceView(size: size)
        lifted.translatesAutoresizingMaskIntoConstraints = true
        lifted.pace = pace
        lifted.transforms = true
        lifted.show(face.before, icon: face.icon, seed: face.seed)
        let spot = CGPoint(x: area.midX, y: min(max(from.maxY, area.minY) + 24 + size.whole / 2 + size.bleed / 2, area.midY))
        let box = CGRect(x: spot.x - size.whole / 2, y: spot.y - size.whole / 2, width: size.whole, height: size.whole)
        let stage = FlippedStage(frame: box.insetBy(dx: -size.bleed, dy: -size.bleed - 40))
        stage.wantsLayer = true
        lifted.frame = CGRect(x: size.bleed, y: size.bleed + 40, width: size.whole, height: size.whole)
        stage.addSubview(lifted)
        let dark = window.effectiveAppearance.isDark
        let name = callout(move, under: lifted.frame, bleed: size.bleed, dark: dark)
        if let name { stage.addSubview(name) }
        overlay.addSubview(stage)
        overlay.layer?.speed = Float(pace)
        lifted.show(face.after, icon: face.icon, seed: face.seed)
        face.view.alphaValue = 0
        let held = Lifted(stage: overlay, source: face.view)
        current = held
        fly(stage, from: CGPoint(x: from.midX, y: from.midY), to: spot, shrunk: from.width / size.whole, duration: move.duration)
        if let name { shout(name, at: move.impact, duration: move.duration) }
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

    /// The form's name under the face, waiting unseen for the blow.
    private static func callout(_ move: AuraTransformation, under face: CGRect, bleed: CGFloat, dark: Bool) -> NSTextField? {
        guard let title = move.form.title else { return nil }
        let colors = move.form.callout(dark: dark)
        let label = NSTextField(labelWithString: title)
        label.font = MacTheme.Ramp.font(.formName)
        label.textColor = ComposerAura.color(colors.ink)
        label.alignment = .center
        label.wantsLayer = true
        let shadow = NSShadow()
        shadow.shadowColor = ComposerAura.color(colors.glow).withAlphaComponent(dark ? 0.9 : 0.35)
        shadow.shadowBlurRadius = dark ? 10 : 4
        shadow.shadowOffset = .zero
        label.shadow = shadow
        label.setAccessibilityElement(false)
        let fit = label.fittingSize
        label.frame = CGRect(
            x: face.midX - fit.width / 2 - 8, y: face.maxY - bleed / 4, width: fit.width + 16, height: fit.height)
        label.alphaValue = 0
        return label
    }

    /// The name slammed in on the blow, too big at first and settling to its size, held while the
    /// form blazes and gone as the face flies home, as `FaceLift.shout` samples it.
    private static func shout(_ name: NSTextField, at impact: Double, duration d: Double) {
        guard let layer = name.layer else { return }
        let middle = CGPoint(x: name.bounds.midX, y: name.bounds.midY)
        let samples = 60
        let moments = (0...samples).map { FaceLift.shout(at: d * Double($0) / Double(samples), impact: impact, duration: d) }
        let appear = CAKeyframeAnimation(keyPath: "opacity")
        appear.values = moments.map(\.alpha)
        let slam = CAKeyframeAnimation(keyPath: "transform")
        slam.values = moments.map { moment -> NSValue in
            var transform = CATransform3DMakeTranslation(middle.x, middle.y, 0)
            transform = CATransform3DScale(transform, CGFloat(moment.scale), CGFloat(moment.scale), 1)
            return NSValue(caTransform3D: CATransform3DTranslate(transform, -middle.x, -middle.y, 0))
        }
        for animation in [appear, slam] { animation.calculationMode = .linear }
        let group = CAAnimationGroup()
        group.animations = [appear, slam]
        group.duration = d
        group.fillMode = .both
        group.isRemovedOnCompletion = false
        layer.add(group, forKey: "shout")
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
