import TailscodeCore
import UIKit

/// The agent lifted out of the chat's header while it transforms: a face a few times the
/// header's springs out to stand under it, powers up through the whole show there with its new
/// form's name called out on the blow, and flies back into the header as the form settles. The
/// header's own face hides meanwhile, so one agent is on screen at a time, and nothing here takes a
/// touch, so typing and scrolling carry on underneath. A climb while one is out sends it home at
/// once and lifts the next from the form just reached.
@MainActor
enum TransformationLift {
    /// Who is lifted and from where: the header's face, the crest it wore before the climb and the
    /// one it climbed to, what it is doing, and the conversation that keeps its motion its own.
    struct Face {
        let view: AgentFaceView
        let before: AgentCrest
        let after: AgentCrest
        let icon: ActivityIcon?
        let seed: String
    }

    private final class Lifted {
        let stage: UIView
        weak var source: AgentFaceView?

        init(stage: UIView, source: AgentFaceView) {
            self.stage = stage
            self.source = source
        }

        func land() {
            stage.removeFromSuperview()
            source?.alpha = 1
        }
    }

    private static var current: Lifted?

    private static let out = FaceLift.out, back = FaceLift.back

    static func play(_ face: Face, move: AuraTransformation, over pane: UIView) {
        current?.land()
        current = nil
        guard let window = pane.window, face.view.window === window, !face.view.isHidden else { return }
        let from = face.view.convert(face.view.bounds, to: window)
        let area = pane.convert(pane.bounds, to: window)
        let side = FaceLift.side(width: area.width, height: window.bounds.height)
        let size = AgentFaceView.Size.stage(side)
        let pace = TransformationStage.pace
        let stage = UIView(frame: CGRect(x: 0, y: 0, width: size.whole, height: size.whole))
        stage.isUserInteractionEnabled = false
        stage.layer.zPosition = 9_000
        stage.layer.speed = Float(pace)
        let lifted = AgentFaceView(size: size)
        lifted.translatesAutoresizingMaskIntoConstraints = true
        lifted.frame = stage.bounds
        lifted.pace = pace
        lifted.transforms = true
        lifted.show(face.before, icon: face.icon, seed: face.seed)
        stage.addSubview(lifted)
        let name = callout(move, below: size, dark: window.traitCollection.userInterfaceStyle == .dark)
        if let name { stage.addSubview(name) }
        let home = CGPoint(x: from.midX, y: from.midY)
        let spot = CGPoint(
            x: area.midX, y: min(from.maxY + 20 + size.whole / 2 + size.bleed / 2, area.midY))
        stage.center = home
        stage.transform = CGAffineTransform(scaleX: from.width / size.whole, y: from.width / size.whole)
        window.addSubview(stage)
        lifted.show(face.after, icon: face.icon, seed: face.seed)
        face.view.alpha = 0
        let held = Lifted(stage: stage, source: face.view)
        current = held
        fly(stage, from: home, to: spot, shrunk: from.width / size.whole, duration: move.duration)
        if let name { shout(name, at: move.impact, duration: move.duration) }
        DispatchQueue.main.asyncAfter(deadline: .now() + move.duration / pace) {
            guard current === held else { return }
            held.land()
            current = nil
        }
    }

    /// Springs the stage out of the header to its spot, past its size and back, holds it there
    /// through the show and flies it home, quickening as it goes in: `FaceLift.flight`'s curve in
    /// the render server's own timing.
    private static func fly(_ stage: UIView, from home: CGPoint, to spot: CGPoint, shrunk: CGFloat, duration d: Double) {
        let travel = CAKeyframeAnimation(keyPath: "position")
        travel.values = [home, spot, spot, home].map { NSValue(cgPoint: $0) }
        travel.keyTimes = [0, out / d, (d - back) / d, 1].map { NSNumber(value: $0) }
        travel.timingFunctions = [
            CAMediaTimingFunction(controlPoints: 0.15, 0.85, 0.3, 1), CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(controlPoints: 0.55, 0, 0.85, 0.4),
        ]
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = [shrunk, 1.14, 0.96, 1, 1, shrunk].map { NSNumber(value: Double($0)) }
        grow.keyTimes = [0, 0.2 / d, 0.3 / d, 0.38 / d, (d - back) / d, 1].map { NSNumber(value: $0) }
        grow.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(controlPoints: 0.55, 0, 0.85, 0.4),
        ]
        let group = CAAnimationGroup()
        group.animations = [travel, grow]
        group.duration = d
        stage.layer.add(group, forKey: "lift")
    }

    /// The form's name under the stage, waiting unseen for the blow.
    private static func callout(_ move: AuraTransformation, below size: AgentFaceView.Size, dark: Bool) -> UILabel? {
        guard let title = move.form.title else { return nil }
        let colors = move.form.callout(dark: dark)
        let label = UILabel()
        label.text = title
        label.font = Theme.Ramp.font(.formName)
        label.textColor = ComposerAura.ui(colors.ink)
        label.layer.shadowColor = ComposerAura.ui(colors.glow).cgColor
        label.layer.shadowRadius = dark ? 10 : 4
        label.layer.shadowOpacity = dark ? 0.9 : 0.35
        label.layer.shadowOffset = .zero
        label.sizeToFit()
        label.center = CGPoint(x: size.whole / 2, y: size.whole + label.bounds.height / 2 - size.bleed / 4)
        label.layer.opacity = 0
        label.isAccessibilityElement = false
        return label
    }

    /// The name slammed in on the blow, too big at first and settling to its size, held while the
    /// form blazes and gone as the face flies home.
    private static func shout(_ name: UILabel, at impact: Double, duration d: Double) {
        let appear = CAKeyframeAnimation(keyPath: "opacity")
        appear.values = [0, 0, 1, 1, 0]
        appear.keyTimes = [0, impact / d, (impact + 0.05) / d, (d - back) / d, (d - back + 0.14) / d].map {
            NSNumber(value: min(1, $0))
        }
        let slam = CAKeyframeAnimation(keyPath: "transform.scale")
        slam.values = [1.8, 1.8, 0.94, 1, 1]
        slam.keyTimes = [0, impact / d, (impact + 0.12) / d, (impact + 0.2) / d, 1].map { NSNumber(value: $0) }
        slam.timingFunctions = [
            CAMediaTimingFunction(name: .linear), CAMediaTimingFunction(name: .easeIn),
            CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .linear),
        ]
        let group = CAAnimationGroup()
        group.animations = [appear, slam]
        group.duration = d
        name.layer.add(group, forKey: "shout")
    }
}
