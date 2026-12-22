import AppKit
import TailscodeCore

/// Plays a transformation: the trackpad knocks under a hand resting on it, the sound plays when it
/// is on (`MacAuraSpeaker`), the agent is lifted out of the window's title to power up over the
/// pane (`TransformationLift`), the prompt box throws its bolts at the impact and shudders for the
/// form that shakes the ground, for the god forms streaks of polished metal race round the
/// window's edge and slam together on the blow, and from the third form up the window's content
/// takes it. Every frame of the edge is the render server's: the streaks, the ring, the sparks and
/// the shudder are keyframe animations sampled once from Core's timeline when the moment starts,
/// so the app spends a moment setting it up and nothing while it runs, and the run is drawn at the
/// display's own rate rather than the activity tempo, because a streak this fast stutters at
/// anything less.
@MainActor
enum TransformationStage {
    /// `TAILSCODE_TRANSFORM_PACE=0.08` slows the lifted face so a screenshot can catch its show.
    static let pace = ProcessInfo.processInfo.environment["TAILSCODE_TRANSFORM_PACE"].flatMap(Double.init) ?? 1

    static func play(
        _ move: AuraTransformation, in window: NSWindow?, box: NSView?, aura: ComposerAura?, from old: AuraForm = .plain
    ) {
        MacHaptics.shared.play(move)
        MacAuraSpeaker.shared.play(move)
        aura?.flare(after: move.impact)
        guard ActivityPulse.motionAllowed else { return }
        if let window, let face = (window.windowController as? MainWindowController)?.liftedFace(from: old, to: move.form) {
            TransformationLift.play(face, move: move, in: window)
        }
        if let quake = move.quake, let box { shake(box, quake) }
        if let edge = move.edge, let window { run(edge, round: window, after: move.edgeStart, for: move.duration) }
        if let jolt = move.jolt, let content = window?.contentView { knock(content, jolt, after: move.impact) }
    }

    /// What a picked level does beyond the prompt box (`AuraShift`): the trackpad knocks at full
    /// strength, the sound plays when it is on, the god forms race the window's edge as they race
    /// the box's, and from the third form up the window takes the blow. The agent's face stays as it
    /// is until a message goes out at the level. The next pick takes its place.
    static func play(_ shift: AuraShift, in window: NSWindow) {
        MacHaptics.shared.play(shift)
        MacAuraSpeaker.shared.play(shift)
        picked?.removeFromSuperview()
        guard ActivityPulse.motionAllowed else { return }
        if let edge = shift.edge { picked = run(edge, round: window, after: 0, for: shift.duration) }
        if let jolt = shift.jolt, let content = window.contentView { knock(content, jolt, after: shift.swellAt) }
    }

    private static weak var picked: TransformationStageView?

    /// The window's content thrown down and back on the impact, everything but the edge's light,
    /// which stays on the window's corners.
    private static func knock(_ content: NSView, _ jolt: AuraTransformation.Jolt, after delay: Double) {
        let knock = CAKeyframeAnimation(keyPath: "transform.translation.y")
        let down: Double = content.isFlipped ? 1 : -1
        knock.values = (0...samples).map { down * jolt.offset(since: jolt.duration * Double($0) / Double(samples)) }
        knock.beginTime = CACurrentMediaTime() + delay
        knock.duration = jolt.duration
        knock.isAdditive = true
        for view in content.subviews where !(view is TransformationStageView) && !TransformationLift.isStage(view) {
            view.layer?.add(knock, forKey: "jolt")
        }
    }

    private static let samples = 60

    private static func shake(_ box: NSView, _ quake: AuraTransformation.Quake) {
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.values = (0...samples).map { quake.offset(at: quake.duration * Double($0) / Double(samples)) }
        shake.duration = quake.duration
        shake.isAdditive = true
        box.layer?.add(shake, forKey: "quake")
    }

    @discardableResult
    private static func run(
        _ edge: AuraTransformation.EdgeRun, round window: NSWindow, after delay: Double, for duration: Double
    ) -> TransformationStageView? {
        guard let content = window.contentView else { return nil }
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
            radius: max(0, cornerRadius(of: window) - inset))
        let place = EdgeRunStage.Place(
            loop: loop, inset: inset, bounds: bounds, origin: 0,
            height: stage.contentsAreFlipped() ? nil : bounds.height)
        EdgeRunStage.run(edge, on: place, into: stage, after: delay)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.1) { overlay.removeFromSuperview() }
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
