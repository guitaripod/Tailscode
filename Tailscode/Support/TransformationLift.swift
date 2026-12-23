import MidgarCore
import TailscodeCore
import UIKit

/// The agent lifted out of the chat's header while it transforms: a face a few times the
/// header's springs out to stand under it, powers up through the whole show there with its new
/// level's name called out on the blow, and flies back into the header as the level settles. The
/// header's own face hides meanwhile, so one agent is on screen at a time, and nothing here takes a
/// touch, so typing and scrolling carry on underneath. A climb while one is out sends it home at
/// once and lifts the next from the level just reached.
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

    /// Whether a face is out of its header now, for the tests.
    static var isLifted: Bool { current != nil }

    private static let out = FaceLift.out, back = FaceLift.back

    /// Lifts `face` out over `frame`, the window or whatever stands for it, to a spot in `pane`.
    static func play(_ face: Face, move: PowerMoment, over pane: UIView, in frame: UIView) {
        current?.land()
        current = nil
        guard let window = frame as? UIWindow ?? frame.window, face.view.window === window, !face.view.isHidden else {
            MidgarLog.info("no face lifted: it is not on the screen the power rises on", category: .ui)
            return
        }
        let from = face.view.convert(face.view.bounds, to: frame)
        let area = pane.convert(pane.bounds, to: frame)
        let side = FaceLift.side(width: area.width, height: frame.bounds.height)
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
        lifted.show(face.before, icon: face.icon, seed: face.seed)
        stage.addSubview(lifted)
        let name = callout(move, below: size, dark: frame.traitCollection.userInterfaceStyle == .dark)
        if let name { stage.addSubview(name) }
        let home = CGPoint(x: from.midX, y: from.midY)
        let spot = CGPoint(
            x: area.midX, y: min(from.maxY + 20 + size.whole * (0.5 + FaceLift.margin / 2), area.midY))
        stage.center = home
        stage.transform = CGAffineTransform(scaleX: from.width / size.whole, y: from.width / size.whole)
        frame.addSubview(stage)
        lifted.show(face.after, icon: face.icon, seed: face.seed)
        face.view.alpha = 0
        let held = Lifted(stage: stage, source: face.view)
        current = held
        fly(stage, from: home, to: spot, shrunk: from.width / size.whole, duration: move.duration)
        if let name { shout(name, move) }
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

    /// The level's name under the stage, waiting unseen for the blow.
    private static func callout(_ move: PowerMoment, below size: AgentFaceView.Size, dark: Bool) -> UILabel? {
        guard let called = Power.current.callout(move.tier, dark: dark) else { return nil }
        let label = UILabel()
        label.attributedText = called.lettered
        label.layer.shadowColor = ComposerAura.ui(called.glow).cgColor
        label.layer.shadowRadius = dark ? 10 : 4
        label.layer.shadowOpacity = dark ? 0.9 : 0.35
        label.layer.shadowOffset = .zero
        label.sizeToFit()
        label.center = CGPoint(x: size.whole / 2, y: size.whole * (1 - FaceLift.margin / 4) + label.bounds.height / 2)
        label.layer.opacity = 0
        label.isAccessibilityElement = false
        return label
    }

    /// The name called out on the blow as its style calls one, held while the level blazes and gone
    /// as the face flies home: `FaceLift.shouted`'s frames handed to the render server in one go.
    private static func shout(_ name: UILabel, _ move: PowerMoment) {
        let frames = FaceLift.shouted(over: move)
        let times = frames.map { NSNumber(value: min(1, max(0, $0.time / move.duration))) }
        let appear = CAKeyframeAnimation(keyPath: "opacity")
        appear.values = frames.map(\.alpha)
        appear.keyTimes = times
        let slam = CAKeyframeAnimation(keyPath: "transform.scale")
        slam.values = frames.map(\.scale)
        slam.keyTimes = times
        let group = CAAnimationGroup()
        group.animations = [appear, slam]
        group.duration = move.duration
        name.layer.add(group, forKey: "shout")
    }
}

extension PowerCallout {
    /// The name in its style's lettering, at the size and weight every name is called out at.
    @MainActor var lettered: NSAttributedString { lettered(Theme.Ramp.font(.tierName)) }

    /// The name in its style's lettering, cut from `set`.
    @MainActor func lettered(_ set: UIFont) -> NSAttributedString {
        var cut = set.fontDescriptor
        if lettering.isSerif { cut = cut.withDesign(.serif) ?? cut }
        var traits = cut.symbolicTraits
        if lettering.isItalic { traits.insert(.traitItalic) } else { traits.remove(.traitItalic) }
        cut = cut.withSymbolicTraits(traits) ?? cut
        let font = UIFont(descriptor: cut, size: set.pointSize)
        return NSAttributedString(
            string: title,
            attributes: [
                .font: font, .foregroundColor: ComposerAura.ui(ink), .tracking: font.pointSize * CGFloat(lettering.tracking),
            ])
    }
}
