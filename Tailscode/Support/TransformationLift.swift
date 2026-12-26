import MidgarCore
import TailscodeCore
import UIKit

/// The agent lifted out of the chat's header while it transforms: a face a few times the
/// header's springs out to stand under it, powers up through the whole show there with its new
/// level's name called out on the blow, and flies back into the header as the level settles. A chat
/// that begins calls its agent up in its base form to the middle of the empty page, and it flies home
/// from there by a way of its own (`FaceJourney`, played by `LiftFlight`). The header's own face hides
/// meanwhile, so one agent is on screen at a time, and nothing here takes a touch, so typing and
/// scrolling carry on underneath. A climb while one is out sends it home at once and lifts the next
/// from the level just reached.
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
        /// The message box, which the face stands clear of.
        var box: UIView?
        /// Whether the chat begins with this message.
        var begins = false
        /// Whether the chat came onto the screen with the message, so that its agent rises out of the
        /// box rather than out of a header nobody has seen it in.
        var calledUp = false
    }

    @MainActor private final class Lifted {
        let stage: UIView
        weak var source: AgentFaceView?
        let flight: LiftFlight

        init(stage: UIView, source: AgentFaceView, flight: LiftFlight) {
            self.stage = stage
            self.source = source
            self.flight = flight
        }

        /// The header may have moved or grown while its agent was out: a chat still sliding in, a name
        /// given to it. The flight ends where the header is now.
        func setOff() {
            guard let source, source.window != nil else { return }
            let title = TransformationLift.title(source, in: stage)
            flight.lands(at: .init(x: title.x + title.width / 2, y: title.y + title.height / 2, side: title.width))
        }

        func land() {
            stage.removeFromSuperview()
            source?.alpha = 1
        }
    }

    private static var current: Lifted?

    /// Whether a face is out of its header now, for the tests.
    static var isLifted: Bool { current != nil }

    /// The journey of the face that is out now, for the tests.
    static var journey: FaceJourney? { current?.flight.journey }

    /// Lifts `face` out over `frame`, the window or whatever stands for it, to a spot in `pane`.
    static func play(_ face: Face, move: PowerMoment, over pane: UIView, in frame: UIView) {
        land()
        guard let window = frame as? UIWindow ?? frame.window, face.view.window === window, !face.view.isHidden else {
            face.view.alpha = 1
            MidgarLog.info("no face lifted: it is not on the screen the power rises on", category: .ui)
            return
        }
        let area = pane.convert(pane.bounds, to: frame)
        let size = AgentFaceView.Size.stage(
            FaceLift.side(width: area.width, height: frame.bounds.height, begins: face.begins))
        let journey = FaceJourney(
            move, begins: face.begins, whole: size.whole, title: title(face.view, in: frame), pane: .init(area),
            box: face.box.map { .init($0.convert($0.bounds, to: frame)) }, calledUp: face.calledUp, seed: face.seed)
        let pace = TransformationStage.pace
        let dark = frame.traitCollection.userInterfaceStyle == .dark
        let stage = UIView(frame: frame.bounds)
        stage.isUserInteractionEnabled = false
        stage.layer.zPosition = 9_000
        stage.layer.speed = Float(pace)
        let mover = UIView(frame: CGRect(x: 0, y: 0, width: size.whole, height: size.whole))
        mover.center = CGPoint(x: journey.stand.x, y: journey.stand.y)
        let lifted = AgentFaceView(size: size)
        lifted.translatesAutoresizingMaskIntoConstraints = true
        lifted.frame = mover.bounds
        lifted.pace = pace
        lifted.show(face.before, icon: face.icon, seed: face.seed)
        mover.addSubview(lifted)
        let name = callout(move, below: size, dark: dark)
        if let name { mover.addSubview(name) }
        stage.addSubview(mover)
        frame.addSubview(stage)
        lifted.show(face.after, icon: face.icon, seed: face.seed)
        face.view.alpha = 0
        let held = Lifted(
            stage: stage, source: face.view, flight: LiftFlight(journey, of: mover.layer, in: stage.layer, dark: dark))
        current = held
        if let name { shout(name, move, flight: journey.landsAt - journey.leavesAt) }
        MidgarLog.info(
            "lifted: begins=\(face.begins) called=\(face.calledUp) flight=\(journey.flight.route)", category: .ui)
        after(journey.leavesAt / pace, held) { $0.setOff() }
        after(journey.endsAt / pace, held) { _ in land() }
    }

    /// Sends the face that is out home at once.
    static func land() {
        current?.land()
        current = nil
    }

    /// Sends `face` home at once if it is the one that is out: its chat is leaving the screen.
    static func land(_ face: AgentFaceView) {
        if current?.source === face { land() }
    }

    private static func after(_ delay: Double, _ held: Lifted, _ work: @escaping @MainActor (Lifted) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak held] in
            guard let held, current === held else { return }
            work(held)
        }
    }

    /// Where `face` stands in `frame` and how large, as a lifted face of the same size would be drawn:
    /// a floating bar's fills more of its square than a stage's does.
    private static func title(_ face: AgentFaceView, in frame: UIView) -> FaceJourney.Area {
        let middle = face.convert(CGPoint(x: face.bounds.midX, y: face.bounds.midY), to: frame), side = face.drawnSide
        return .init(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side)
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
    /// as the face sets off home, `flight` seconds before it lands: `FaceLift.shouted`'s frames handed to the render server in one go.
    private static func shout(_ name: UILabel, _ move: PowerMoment, flight: Double) {
        let frames = FaceLift.shouted(over: move, flight: flight)
        let times = frames.map { NSNumber(value: min(1, max(0, $0.time / move.duration))) }
        let appear = CAKeyframeAnimation(keyPath: "opacity")
        appear.values = frames.map(\.alpha)
        appear.keyTimes = times
        let slam = CAKeyframeAnimation(keyPath: "transform.scale")
        slam.values = frames.map(\.scale)
        slam.keyTimes = times
        let group = CAAnimationGroup()
        group.preferredFrameRateRange = MidgarFrameRate.motion.range()
        group.animations = [appear, slam]
        group.duration = move.duration
        name.layer.add(group, forKey: "shout")
    }
}

extension FaceJourney.Area {
    init(_ rect: CGRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }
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
