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
        if let edge = move.edge, let window { run(edge, of: move, round: window) }
        if let jolt = move.jolt, let view = window?.rootViewController?.view { knock(view, jolt, after: move.impact) }
    }

    /// The window's content thrown down and back on the impact, under the edge's light, which stays
    /// where the screen's corners are.
    private static func knock(_ view: UIView, _ jolt: AuraTransformation.Jolt, after delay: Double) {
        let knock = CAKeyframeAnimation(keyPath: "transform.translation.y")
        knock.values = (0...samples).map { jolt.offset(since: jolt.duration * Double($0) / Double(samples)) }
        knock.beginTime = CACurrentMediaTime() + delay
        knock.duration = jolt.duration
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

    private static func run(_ edge: AuraTransformation.EdgeRun, of move: AuraTransformation, round window: UIWindow) {
        let bounds = window.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        let inset = CGFloat(edge.glowLine / 2)
        let loop = EdgeLoop(
            width: bounds.width - 2 * inset, height: bounds.height - 2 * inset,
            radius: max(0, cornerRadius(of: window) - inset))
        let stage = CALayer()
        stage.frame = bounds
        stage.zPosition = 10_000
        stage.speed = Float(pace)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        window.layer.addSublayer(stage)
        let now = stage.convertTime(CACurrentMediaTime(), from: nil) + move.edgeStart
        let times = (0...samples).map { edge.run * Double($0) / Double(samples) }
        let spans = times.enumerated().map { index, time in
            edge.span(at: time) ?? (index == 0 ? (0, 0) : (edge.reach, edge.reach))
        }
        for clockwise in [true, false] {
            let path = path(loop, inset: inset, clockwise: clockwise)
            let glow = streak(path, width: edge.glowLine, color: ComposerAura.ui(edge.glow, alpha: 0.3))
            glow.shadowColor = ComposerAura.ui(edge.glow).cgColor
            glow.shadowRadius = 10
            glow.shadowOpacity = 0.6
            glow.shadowOffset = .zero
            stage.addSublayer(glow)
            let metal = metal(edge, bounds: bounds, mask: streak(path, width: edge.line, color: .white), from: now)
            stage.addSublayer(metal)
            let hot = streak(path, width: edge.line * 1.3, color: ComposerAura.ui(edge.hot))
            hot.shadowColor = UIColor.white.cgColor
            hot.shadowRadius = 5
            hot.shadowOpacity = 1
            hot.shadowOffset = .zero
            stage.addSublayer(hot)
            for layer in [glow, metal.mask as? CAShapeLayer].compactMap({ $0 }) {
                follow(layer, spans: spans.map { ($0.0, $0.1) }, run: edge.run, from: now)
            }
            follow(hot, spans: spans.map { (max($0.0, $0.1 - 0.012), $0.1) }, run: edge.run, from: now)
            for spark in move.sparks {
                stage.addSublayer(glint(spark, at: now, loop: loop, inset: inset, clockwise: clockwise))
            }
        }
        let edgePath = path(loop, inset: inset, clockwise: true)
        let ringGlow = streak(edgePath, width: edge.glowLine, color: ComposerAura.ui(edge.glow, alpha: 0.35))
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
        DispatchQueue.main.asyncAfter(deadline: .now() + (move.duration + 0.1) / pace) { stage.removeFromSuperlayer() }
    }

    /// A line along `path` that shows nothing until its stroke is moved.
    private static func streak(_ path: CGPath, width: Double, color: UIColor) -> CAShapeLayer {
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
        metal.colors = edge.metal.map { ComposerAura.ui($0).cgColor }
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
        _ spark: (born: Double, at: Double), at now: CFTimeInterval, loop: EdgeLoop, inset: CGFloat, clockwise: Bool
    ) -> CALayer {
        let place = loop.point(at: spark.at, clockwise: clockwise)
        let dot = CALayer()
        dot.bounds = CGRect(x: 0, y: 0, width: 5, height: 5)
        dot.cornerRadius = 2.5
        dot.backgroundColor = UIColor.white.cgColor
        dot.shadowColor = UIColor.white.cgColor
        dot.shadowRadius = 4
        dot.shadowOpacity = 1
        dot.shadowOffset = .zero
        dot.position = CGPoint(x: CGFloat(place.x) + inset, y: CGFloat(place.y) + inset)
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
    private static func path(_ loop: EdgeLoop, inset: CGFloat, clockwise: Bool) -> CGPath {
        let path = CGMutablePath()
        let points = loop.points(from: 0, to: 1, clockwise: clockwise, step: 2)
        guard let first = points.first else { return path }
        path.move(to: CGPoint(x: CGFloat(first.x) + inset, y: CGFloat(first.y) + inset))
        for point in points.dropFirst() {
            path.addLine(to: CGPoint(x: CGFloat(point.x) + inset, y: CGFloat(point.y) + inset))
        }
        return path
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
