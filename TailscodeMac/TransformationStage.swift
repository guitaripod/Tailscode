import AppKit
import MidgarCore
import TailscodeCore

/// Plays a transformation (`PowerMoment`) as the person has it set: the trackpad knocks under a hand
/// resting on it, the ear hears it (`MacAuraSpeaker`), the agent is lifted out of the window's title to
/// power up over the pane (`TransformationLift`), the prompt box throws its marks at the impact and
/// shudders for a climb that shakes the ground, light races round the window's edge and slams together
/// on the blow, and the window's content takes it. Which of these a level has is its style's to say,
/// and which of them happen at all the person's. Every frame of the edge is the render server's: the
/// streaks, the ring, the sparks and the shudder are keyframe animations sampled once from Core's
/// timeline when the moment starts, so the app spends a moment setting it up and nothing while it
/// runs, and the run is drawn at the display's own rate rather than the activity tempo, because a
/// streak this fast stutters at anything less.
@MainActor
enum TransformationStage {
    /// `TAILSCODE_TRANSFORM_PACE=0.08` slows the whole show so a screenshot can catch it.
    static let pace = ProcessInfo.processInfo.environment["TAILSCODE_TRANSFORM_PACE"].flatMap(Double.init) ?? 1

    /// What a power is played round: the window in a chat, the stage's own card in Settings. The light
    /// races round `frame` and the agent is lifted over it, and everything else in it takes the blow.
    @MainActor
    struct Surface {
        weak var frame: NSView?
        let corners: CGFloat

        init(frame: NSView, corners: CGFloat) {
            self.frame = frame
            self.corners = corners
        }

        init?(window: NSWindow) {
            guard let content = window.contentView else { return nil }
            self.init(frame: content, corners: TransformationStage.cornerRadius(of: window))
        }
    }

    static func play(
        _ move: PowerMoment, on surface: Surface?, box: NSView?, aura: ComposerAura?, lift: TransformationLift.Face? = nil
    ) {
        MacHaptics.shared.play(move)
        MacAuraSpeaker.shared.play(move.sound)
        if move.lifts { aura?.flare(after: move.impact) }
        guard ActivityPulse.motionAllowed else { return }
        if move.lifts, let lift, let frame = surface?.frame { TransformationLift.play(lift, move: move, in: frame) }
        if let quake = move.quake, let box { shake(box, quake) }
        guard let surface else { return }
        if let edge = move.edge { run(edge, round: surface, after: move.edgeStart, for: move.duration) }
        if let jolt = move.jolt { knock(surface.frame, jolt, after: move.impact) }
    }

    /// What a picked level does beyond the prompt box (`PowerShift`): the trackpad knocks at full
    /// strength, the ear hears it, light races the window's edge as it races the box's and the window
    /// takes the blow, each where the level has it and the person wants it. The agent's face stays as
    /// it is until a message goes out at the level. The next pick takes its place.
    static func play(_ shift: PowerShift, on surface: Surface) {
        MacHaptics.shared.play(shift)
        MacAuraSpeaker.shared.play(shift.sound)
        picked?.removeFromSuperview()
        guard ActivityPulse.motionAllowed else { return }
        if let edge = shift.edge { picked = run(edge, round: surface, after: 0, for: shift.duration) }
        if let jolt = shift.jolt { knock(surface.frame, jolt, after: shift.swellAt) }
    }

    private static weak var picked: TransformationStageView?

    /// The window's content thrown down and back on the impact, everything but the edge's light,
    /// which stays on the window's corners.
    private static func knock(_ content: NSView?, _ jolt: PowerMoment.Jolt, after delay: Double) {
        guard let content else { return }
        let knock = CAKeyframeAnimation(keyPath: "transform.translation.y")
        knock.preferredFrameRateRange = MidgarFrameRate.motion.range()
        let down: Double = content.isFlipped ? 1 : -1
        knock.values = (0...samples).map { down * jolt.offset(since: jolt.duration * Double($0) / Double(samples)) }
        knock.beginTime = CACurrentMediaTime() + delay / pace
        knock.duration = jolt.duration
        knock.speed = Float(pace)
        knock.isAdditive = true
        for view in content.subviews where !(view is TransformationStageView) && !TransformationLift.isStage(view) {
            view.layer?.add(knock, forKey: "jolt")
        }
    }

    private static let samples = 60

    private static func shake(_ box: NSView, _ quake: PowerMoment.Quake) {
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.preferredFrameRateRange = MidgarFrameRate.motion.range()
        shake.values = (0...samples).map { quake.offset(at: quake.duration * Double($0) / Double(samples)) }
        shake.duration = quake.duration
        shake.speed = Float(pace)
        shake.isAdditive = true
        box.layer?.add(shake, forKey: "quake")
    }

    @discardableResult
    private static func run(
        _ edge: PowerMoment.EdgeRun, round surface: Surface, after delay: Double, for duration: Double
    ) -> TransformationStageView? {
        guard let content = surface.frame else { return nil }
        let overlay = TransformationStageView(frame: content.bounds)
        overlay.autoresizingMask = [.width, .height]
        content.addSubview(overlay, positioned: .above, relativeTo: nil)
        let bounds = overlay.bounds
        guard let stage = overlay.layer, bounds.width > 0, bounds.height > 0 else {
            overlay.removeFromSuperview()
            return nil
        }
        let inset = CGFloat(edge.glowLine / 2)
        let loop = EdgeLoop(
            width: bounds.width - 2 * inset, height: bounds.height - 2 * inset,
            radius: max(0, surface.corners - inset))
        let place = EdgeRunStage.Place(
            loop: loop, inset: inset, bounds: bounds, origin: 0,
            height: stage.contentsAreFlipped() ? nil : bounds.height, dark: content.effectiveAppearance.isDark, leaping: -1)
        EdgeRunStage.run(edge, on: place, into: stage, after: delay)
        let over = max(duration, delay + edge.over)
        DispatchQueue.main.asyncAfter(deadline: .now() + (over + 0.1) / pace) { overlay.removeFromSuperview() }
        return overlay
    }

    /// How round the window's corners are. AppKit says this of no window, so it is read from what
    /// it does say: a window filling its screen has square corners, one with a toolbar the rounder
    /// corners macOS 26 gives it, and any other the plainer ones.
    private static func cornerRadius(of window: NSWindow) -> CGFloat {
        if window.styleMask.contains(.fullScreen) { return 0 }
        return window.toolbar == nil ? 16 : 26
    }
}

/// The glass the run is drawn on: above everything in the window and never in the way of a click.
final class TransformationStageView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
