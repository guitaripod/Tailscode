import MidgarCore
import TailscodeCore
import UIKit

/// Plays a transformation (`PowerMoment`) as the person has it set: the hand feels it, the ear hears
/// it (`AuraSpeaker`), the agent is lifted out of the chat's header to power up where it can be seen
/// (`TransformationLift`), the prompt box throws its marks at the impact and shudders for a climb that
/// shakes the ground, light races round the window's edge and slams together on the blow, and the
/// window takes it. Which of these a level has is its style's to say, and which of them happen at all
/// the person's. Every frame of the edge is the compositor's: the streaks, the ring, the sparks and
/// the shudder are keyframe animations sampled once from Core's timeline when the moment starts, so
/// the interface's thread spends a moment setting it up and nothing while it runs, and the run is
/// drawn at the display's own rate rather than the activity tempo, because a streak this fast
/// stutters at anything less.
@MainActor
enum TransformationStage {
    /// What a power is played round: the window in a chat, the stage's own card in Settings.
    @MainActor
    struct Surface {
        /// What the light races round and the agent is lifted over.
        weak var frame: UIView?
        /// What takes the blow, under the light, which stays where the corners are.
        weak var content: UIView?
        let corners: CGFloat

        init(frame: UIView, content: UIView?, corners: CGFloat) {
            self.frame = frame
            self.content = content
            self.corners = corners
        }

        init(window: UIWindow) {
            self.init(
                frame: window, content: window.rootViewController?.view, corners: TransformationStage.cornerRadius(of: window))
        }
    }

    static func play(
        _ move: PowerMoment, on surface: Surface?, box: UIView?, aura: ComposerAura?,
        lift: TransformationLift.Face? = nil, over pane: UIView? = nil
    ) {
        let began = CACurrentMediaTime()
        defer {
            MidgarLog.info(
                "transform to \(move.tier) edge=\(move.edge != nil) lift=\(lift != nil && move.lifts) on=\(surface != nil) "
                    + "set up in \(Int((CACurrentMediaTime() - began) * 1000)) ms", category: .ui)
        }
        HapticEngine.shared.play(move)
        AuraSpeaker.shared.play(move.sound)
        if move.lifts { aura?.flare(after: move.impact) }
        aura?.keyboard?.flare(after: move.impact)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        if move.lifts, let lift, let pane, let frame = surface?.frame {
            TransformationLift.play(lift, move: move, over: pane, in: frame)
        }
        if let quake = move.quake, let box { shake(box, quake) }
        guard let surface else { return }
        if let edge = move.edge { run(edge, round: surface, after: move.edgeStart, for: move.duration) }
        if let jolt = move.jolt { knock(surface.content, jolt, after: move.impact) }
    }

    /// What a picked level does beyond the prompt box (`PowerShift`): the hand feels it at full
    /// strength, the ear hears it, light races the window's edge as it races the box's and the window
    /// takes the blow, each where the level has it and the person wants it. The agent's face stays as
    /// it is until a message goes out at the level. The next pick takes its place.
    static func play(_ shift: PowerShift, on surface: Surface) {
        MidgarLog.info(
            "pick \(shift.way) to \(shift.tier) lands at \(shift.swellAt) edge=\(shift.edge != nil) jolt=\(shift.jolt != nil) "
                + "beats=\(shift.beats(strength: AppPreferences.hapticIntensity).count)", category: .ui)
        HapticEngine.shared.play(shift)
        AuraSpeaker.shared.play(shift.sound)
        picked?.removeFromSuperlayer()
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        if let edge = shift.edge { picked = run(edge, round: surface, after: 0, for: shift.duration) }
        if let jolt = shift.jolt { knock(surface.content, jolt, after: shift.swellAt) }
    }

    private static weak var picked: CALayer?

    /// The window's content thrown down and back on the impact, under the edge's light, which stays
    /// where the screen's corners are.
    private static func knock(_ view: UIView?, _ jolt: PowerMoment.Jolt, after delay: Double) {
        guard let view else { return }
        let knock = CAKeyframeAnimation(keyPath: "transform.translation.y")
        knock.preferredFrameRateRange = MidgarFrameRate.motion.range()
        knock.values = (0...samples).map { jolt.offset(since: jolt.duration * Double($0) / Double(samples)) }
        knock.beginTime = CACurrentMediaTime() + delay / pace
        knock.duration = jolt.duration
        knock.speed = Float(pace)
        knock.isAdditive = true
        view.layer.add(knock, forKey: "jolt")
    }

    private static let samples = 60

    #if DEBUG
        /// `TAILSCODE_TRANSFORM_PACE=0.08` slows the edge run and the box's burst so a screenshot can
        /// catch them.
        static let pace = ProcessInfo.processInfo.environment["TAILSCODE_TRANSFORM_PACE"].flatMap(Double.init) ?? 1
    #else
        static let pace = 1.0
    #endif

    private static func shake(_ box: UIView, _ quake: PowerMoment.Quake) {
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.preferredFrameRateRange = MidgarFrameRate.motion.range()
        shake.values = (0...samples).map { quake.offset(at: quake.duration * Double($0) / Double(samples)) }
        shake.duration = quake.duration
        shake.isAdditive = true
        box.layer.add(shake, forKey: "quake")
    }

    @discardableResult
    private static func run(
        _ edge: PowerMoment.EdgeRun, round surface: Surface, after delay: Double, for duration: Double
    ) -> CALayer? {
        guard let frame = surface.frame, frame.bounds.width > 0, frame.bounds.height > 0 else { return nil }
        let bounds = frame.bounds
        let inset = CGFloat(edge.glowLine / 2)
        let loop = EdgeLoop(
            width: bounds.width - 2 * inset, height: bounds.height - 2 * inset, radius: max(0, surface.corners - inset))
        let place = EdgeRunStage.Place(
            loop: loop, inset: inset, bounds: bounds, origin: 0,
            dark: frame.traitCollection.userInterfaceStyle == .dark, leaping: -1)
        let stage = EdgeRunStage.run(edge, on: place, into: frame.layer, after: delay, zPosition: 10_000)
        let over = max(duration, delay + edge.over)
        DispatchQueue.main.asyncAfter(deadline: .now() + (over + 0.1) / pace) { stage.removeFromSuperlayer() }
        return stage
    }

    /// How round the window's corners are. iOS says this of no display, so it is read from what
    /// it does say: a window as big as a phone's screen that leaves room for the home indicator is
    /// on a screen with rounded corners, a little rounder than any it has had so a streak meant
    /// for one never runs off its curve, and an iPad's are gentler still, and a window of its own
    /// on one gentler again.
    static func cornerRadius(of window: UIWindow) -> CGFloat {
        guard window.safeAreaInsets.bottom > 0 else { return 0 }
        let screen = window.windowScene?.screen.bounds ?? window.bounds
        guard window.traitCollection.userInterfaceIdiom == .pad else {
            return min(window.bounds.width, window.bounds.height) * 0.15
        }
        return window.bounds.size == screen.size ? 18 : 10
    }
}
