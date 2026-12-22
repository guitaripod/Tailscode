import MidgarCore
import TailscodeCore
import UIKit

/// Plays a transformation: the hand feels it, the ear hears it when the sounds are on
/// (`AuraSpeaker`), the agent is lifted out of the chat's header to power up where it can be seen
/// (`TransformationLift`), the prompt box throws its bolts at the impact and shudders for the form
/// that shakes the ground, for the god forms streaks of polished metal race round the window's edge
/// and slam together on the blow, and from the third form up the window takes it. Every frame of
/// the edge is the compositor's: the streaks, the ring, the sparks and the shudder are keyframe
/// animations sampled once from Core's timeline when the moment starts, so the interface's thread
/// spends a moment setting it up and nothing while it runs, and the run is drawn at the display's
/// own rate rather than the activity tempo, because a streak this fast stutters at anything less.
@MainActor
enum TransformationStage {
    static func play(
        _ move: AuraTransformation, in window: UIWindow?, box: UIView?, aura: ComposerAura?,
        lift: TransformationLift.Face? = nil, over pane: UIView? = nil
    ) {
        let began = CACurrentMediaTime()
        defer {
            MidgarLog.info(
                "transform to \(move.form) edge=\(move.edge != nil) lift=\(lift != nil) window=\(window != nil) "
                    + "set up in \(Int((CACurrentMediaTime() - began) * 1000)) ms", category: .ui)
        }
        HapticEngine.shared.play(move)
        AuraSpeaker.shared.play(move)
        aura?.flare(after: move.impact)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        if let lift, let pane { TransformationLift.play(lift, move: move, over: pane) }
        if let quake = move.quake, let box { shake(box, quake) }
        if let edge = move.edge, let window { run(edge, round: window, after: move.edgeStart, for: move.duration) }
        if let jolt = move.jolt, let view = window?.rootViewController?.view { knock(view, jolt, after: move.impact) }
    }

    /// What a picked level does beyond the prompt box (`AuraShift`): the hand feels it at full
    /// strength, the ear hears it when the sounds are on, the god forms race the window's edge as
    /// they race the box's, and from the third form up the window takes the blow. The agent's face
    /// stays as it is until a message goes out at the level. The next pick takes its place.
    static func play(_ shift: AuraShift, in window: UIWindow) {
        MidgarLog.info(
            "pick \(shift.way) to \(shift.form) lands at \(shift.swellAt) edge=\(shift.edge != nil) jolt=\(shift.jolt != nil) "
                + "beats=\(shift.beats(strength: AppPreferences.hapticIntensity).count)", category: .ui)
        HapticEngine.shared.play(shift)
        AuraSpeaker.shared.play(shift)
        picked?.removeFromSuperlayer()
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        if let edge = shift.edge { picked = run(edge, round: window, after: 0, for: shift.duration) }
        if let jolt = shift.jolt, let view = window.rootViewController?.view { knock(view, jolt, after: shift.swellAt) }
    }

    private static weak var picked: CALayer?

    /// The window's content thrown down and back on the impact, under the edge's light, which stays
    /// where the screen's corners are.
    private static func knock(_ view: UIView, _ jolt: AuraTransformation.Jolt, after delay: Double) {
        let knock = CAKeyframeAnimation(keyPath: "transform.translation.y")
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

    private static func shake(_ box: UIView, _ quake: AuraTransformation.Quake) {
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.values = (0...samples).map { quake.offset(at: quake.duration * Double($0) / Double(samples)) }
        shake.duration = quake.duration
        shake.isAdditive = true
        box.layer.add(shake, forKey: "quake")
    }

    @discardableResult
    private static func run(
        _ edge: AuraTransformation.EdgeRun, round window: UIWindow, after delay: Double, for duration: Double
    ) -> CALayer? {
        let bounds = window.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let inset = CGFloat(edge.glowLine / 2)
        let loop = EdgeLoop(
            width: bounds.width - 2 * inset, height: bounds.height - 2 * inset,
            radius: max(0, cornerRadius(of: window) - inset))
        let stage = EdgeRunStage.run(
            edge, on: EdgeRunStage.Place(loop: loop, inset: inset, bounds: bounds, origin: 0), into: window.layer,
            after: delay, zPosition: 10_000)
        DispatchQueue.main.asyncAfter(deadline: .now() + (duration + 0.1) / pace) { stage.removeFromSuperlayer() }
        return stage
    }

    /// How round the window's corners are. iOS says this of no display, so it is read from what
    /// it does say: a window as big as a phone's screen that leaves room for the home indicator is
    /// on a screen with rounded corners, a little rounder than any it has had so a streak meant
    /// for one never runs off its curve, and an iPad's are gentler still, and a window of its own
    /// on one gentler again.
    private static func cornerRadius(of window: UIWindow) -> CGFloat {
        guard window.safeAreaInsets.bottom > 0 else { return 0 }
        let screen = window.windowScene?.screen.bounds ?? window.bounds
        guard window.traitCollection.userInterfaceIdiom == .pad else {
            return min(window.bounds.width, window.bounds.height) * 0.15
        }
        return window.bounds.size == screen.size ? 18 : 10
    }
}
