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
        if let edge = move.edge, let window { run(edge, of: move, round: window) }
        if let jolt = move.jolt, let content = window?.contentView { knock(content, jolt, after: move.impact) }
    }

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

    private static func run(_ edge: AuraTransformation.EdgeRun, of move: AuraTransformation, round window: NSWindow) {
        guard let content = window.contentView else { return }
        let overlay = TransformationStageView(frame: content.bounds)
        overlay.autoresizingMask = [.width, .height]
        content.addSubview(overlay, positioned: .above, relativeTo: nil)
        guard let stage = overlay.layer else {
            overlay.removeFromSuperview()
            return
        }
        let bounds = overlay.bounds
        guard bounds.width > 0, bounds.height > 0 else {
            overlay.removeFromSuperview()
            return
        }
        let inset = CGFloat(edge.glowLine / 2)
        let height = stage.contentsAreFlipped() ? nil : bounds.height
        let loop = EdgeLoop(
            width: bounds.width - 2 * inset, height: bounds.height - 2 * inset,
            radius: max(0, cornerRadius(of: window) - inset))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let now = CACurrentMediaTime() + move.edgeStart
        let times = (0...samples).map { edge.run * Double($0) / Double(samples) }
        let spans = times.enumerated().map { index, time in
            edge.span(at: time) ?? (index == 0 ? (0, 0) : (edge.reach, edge.reach))
        }
        for clockwise in [true, false] {
            let path = path(loop, inset: inset, height: height, clockwise: clockwise)
            let glow = streak(path, width: edge.glowLine, color: ComposerAura.color(edge.glow, alpha: 0.3))
            glow.shadowColor = ComposerAura.color(edge.glow).cgColor
            glow.shadowRadius = 10
            glow.shadowOpacity = 0.6
            glow.shadowOffset = .zero
            stage.addSublayer(glow)
            let metal = metal(edge, bounds: bounds, mask: streak(path, width: edge.line, color: .white), from: now)
            stage.addSublayer(metal)
            let hot = streak(path, width: edge.line * 1.3, color: ComposerAura.color(edge.hot))
            hot.shadowColor = NSColor.white.cgColor
            hot.shadowRadius = 5
            hot.shadowOpacity = 1
            hot.shadowOffset = .zero
            stage.addSublayer(hot)
            for layer in [glow, metal.mask as? CAShapeLayer].compactMap({ $0 }) {
                follow(layer, spans: spans.map { ($0.0, $0.1) }, run: edge.run, from: now)
            }
            follow(hot, spans: spans.map { (max($0.0, $0.1 - 0.012), $0.1) }, run: edge.run, from: now)
            for spark in move.sparks {
                stage.addSublayer(
                    glint(spark, at: now, loop: loop, inset: inset, height: height, clockwise: clockwise))
            }
        }
        let edgePath = path(loop, inset: inset, height: height, clockwise: true)
        let ringGlow = streak(edgePath, width: edge.glowLine, color: ComposerAura.color(edge.glow, alpha: 0.35))
        let ring = metal(edge, bounds: bounds, mask: streak(edgePath, width: edge.line, color: .white), from: now)
        (ring.mask as? CAShapeLayer)?.strokeEnd = 1
        ringGlow.strokeEnd = 1
        let ringing = CAKeyframeAnimation(keyPath: "opacity")
        ringing.values = (0...samples).map { edge.ringing(at: edge.run + edge.ring * Double($0) / Double(samples)) }
        ringing.beginTime = now + edge.run
        ringing.duration = edge.ring
        for layer in [ringGlow, ring] {
            layer.opacity = 0
            stage.addSublayer(layer)
            layer.add(ringing, forKey: "ring")
        }
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + move.duration + 0.1) { overlay.removeFromSuperview() }
    }

    /// A line along `path` that shows nothing until its stroke is moved.
    private static func streak(_ path: CGPath, width: Double, color: NSColor) -> CAShapeLayer {
        let line = CAShapeLayer()
        line.path = path
        line.fillColor = nil
        line.strokeColor = color.cgColor
        line.lineWidth = CGFloat(width)
        line.lineCap = .round
        line.lineJoin = .round
        line.strokeStart = 0
        line.strokeEnd = 0
        return line
    }

    /// The form's metal, bands of its colours turning about the window's middle, seen only through
    /// `mask`, so the streak shines and darkens as it passes them. The bands turn inside a frame the
    /// mask holds still, since a mask turns with the layer it masks.
    private static func metal(
        _ edge: AuraTransformation.EdgeRun, bounds: CGRect, mask: CAShapeLayer, from start: CFTimeInterval
    ) -> CALayer {
        let frame = CALayer()
        frame.frame = bounds
        let metal = CAGradientLayer()
        metal.type = .conic
        let side = hypot(bounds.width, bounds.height)
        metal.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        metal.position = CGPoint(x: bounds.midX, y: bounds.midY)
        metal.startPoint = CGPoint(x: 0.5, y: 0.5)
        metal.endPoint = CGPoint(x: 0.5, y: 0)
        metal.colors = edge.metal.map { ComposerAura.color($0).cgColor }
        frame.addSublayer(metal)
        mask.frame = bounds
        frame.mask = mask
        let sheen = CABasicAnimation(keyPath: "transform.rotation.z")
        sheen.fromValue = 0
        sheen.toValue = Double.pi / 2
        sheen.beginTime = start
        sheen.duration = edge.run + edge.ring
        metal.add(sheen, forKey: "sheen")
        return frame
    }

    private static func follow(_ line: CAShapeLayer, spans: [(Double, Double)], run: Double, from start: CFTimeInterval) {
        let keyTimes = (0...samples).map { NSNumber(value: Double($0) / Double(samples)) }
        for (key, values) in [("strokeStart", spans.map(\.0)), ("strokeEnd", spans.map(\.1))] {
            let move = CAKeyframeAnimation(keyPath: key)
            move.values = values
            move.keyTimes = keyTimes
            move.beginTime = start
            move.duration = run
            line.add(move, forKey: key)
        }
    }

    private static func glint(
        _ spark: (born: Double, at: Double), at now: CFTimeInterval, loop: EdgeLoop, inset: CGFloat,
        height: CGFloat?, clockwise: Bool
    ) -> CALayer {
        let place = loop.point(at: spark.at, clockwise: clockwise)
        let dot = CALayer()
        dot.bounds = CGRect(x: 0, y: 0, width: 5, height: 5)
        dot.cornerRadius = 2.5
        dot.backgroundColor = NSColor.white.cgColor
        dot.shadowColor = NSColor.white.cgColor
        dot.shadowRadius = 4
        dot.shadowOpacity = 1
        dot.shadowOffset = .zero
        dot.position = point(place, inset: inset, height: height)
        dot.opacity = 0
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [0, 1, 0]
        blink.keyTimes = [0, 0.2, 1]
        blink.beginTime = now + spark.born
        blink.duration = AuraTransformation.glintLife
        dot.add(blink, forKey: "blink")
        return dot
    }

    /// The window's edge as one line from the middle of its bottom, every point of it Core's own
    /// (`EdgeLoop`), so a stroke's start and end are the shares the timeline speaks in.
    private static func path(_ loop: EdgeLoop, inset: CGFloat, height: CGFloat?, clockwise: Bool) -> CGPath {
        let path = CGMutablePath()
        let points = loop.points(from: 0, to: 1, clockwise: clockwise, step: 2)
        guard let first = points.first else { return path }
        path.move(to: point(first, inset: inset, height: height))
        for place in points.dropFirst() {
            path.addLine(to: point(place, inset: inset, height: height))
        }
        return path
    }

    /// Core walks the edge with y growing downward and an unflipped layer grows it upward, so a
    /// stage that is not flipped turns each point over its `height` and the run still sets off
    /// from the foot of the window as it does on every other platform.
    private static func point(_ place: (x: Double, y: Double), inset: CGFloat, height: CGFloat?) -> CGPoint {
        let down = CGFloat(place.y) + inset
        return CGPoint(x: CGFloat(place.x) + inset, y: height.map { $0 - down } ?? down)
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
