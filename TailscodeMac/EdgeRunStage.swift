import AppKit
import MidgarCore
import TailscodeCore

/// The streaks of an edge run drawn round any rounded rectangle: the window's edge when a
/// transformation lands (`TransformationStage`), the prompt box's when a level is picked
/// (`PowerShift`). Every frame is the render server's, keyframes sampled once from Core's timeline
/// when the run starts, so the app spends a moment setting it up and nothing while it runs, at the
/// display's own rate.
@MainActor
enum EdgeRunStage {
    /// Where a run goes: the edge as Core walks it, how far in from the bounds' corner it is drawn,
    /// where on it the streaks set out, as a share of the edge from the middle of its bottom, the
    /// height to turn each point over when the layer it is drawn in is not flipped, and the canvas it
    /// is drawn over. `leaping` is which way and how far a mark that leaps out of the edge goes: into
    /// the picture where the picture ends at the edge.
    struct Place {
        let loop: EdgeLoop
        let inset: CGFloat
        let bounds: CGRect
        let origin: Double
        let height: CGFloat?
        let dark: Bool
        var leaping = 1.0
    }

    private static let samples = 60

    /// Adds the whole run to `host`, its streaks leaving `delay` seconds from now at the harness's
    /// pace, and hands back the layer that holds it, for the caller to take away when it is over.
    @discardableResult
    static func run(
        _ edge: PowerMoment.EdgeRun, on place: Place, into host: CALayer, after delay: Double
    ) -> CALayer {
        let stage = CALayer()
        stage.frame = place.bounds
        stage.speed = Float(TransformationStage.pace)
        stage.opacity = Float(edge.light)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.addSublayer(stage)
        let now = stage.convertTime(CACurrentMediaTime(), from: nil) + delay
        let times = (0...samples).map { edge.run * Double($0) / Double(samples) }
        let spans = times.enumerated().map { index, time in
            edge.span(at: time) ?? (index == 0 ? (0, 0) : (edge.reach, edge.reach))
        }
        for clockwise in [true, false] {
            let path = path(place, clockwise: clockwise)
            let glow = streak(path, width: edge.glowLine, color: ComposerAura.color(edge.glow, alpha: 0.3))
            glow.shadowColor = ComposerAura.color(edge.glow).cgColor
            glow.shadowRadius = 10
            glow.shadowOpacity = 0.6
            glow.shadowOffset = .zero
            stage.addSublayer(glow)
            let metal = metal(edge, bounds: place.bounds, mask: streak(path, width: edge.line, color: .white), from: now)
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
            for spark in edge.sparks {
                stage.addSublayer(glint(spark, at: now, on: place, clockwise: clockwise))
            }
        }
        if edge.ring > 0 { ring(edge, on: place, in: stage, from: now) }
        write(edge, on: place, in: stage, from: now)
        CATransaction.commit()
        return stage
    }

    /// What the streaks leave written along the edge as they pass, where the design writes anything.
    private static func write(_ edge: PowerMoment.EdgeRun, on place: Place, in stage: CALayer, from now: CFTimeInterval) {
        let ink = edge.markInk(dark: place.dark), over = edge.over
        for mark in edge.marks {
            let layer = RingMarkLayer(ink, dark: place.dark, weight: max(1, edge.line / 2.5))
            layer.trace(
                mark, on: place.loop, from: place.origin, leaping: place.leaping, inset: place.inset, bounds: place.bounds,
                height: place.height)
            layer.add(RingMarkLayer.flicker(mark, period: over, start: now), forKey: "mark")
            stage.addSublayer(layer)
        }
    }

    /// The whole edge cracking with light the moment the streaks meet, fading over the run's ring.
    private static func ring(_ edge: PowerMoment.EdgeRun, on place: Place, in stage: CALayer, from now: CFTimeInterval) {
        let edgePath = path(place, clockwise: true)
        let ringGlow = streak(edgePath, width: edge.glowLine, color: ComposerAura.color(edge.glow, alpha: 0.35))
        let ring = metal(edge, bounds: place.bounds, mask: streak(edgePath, width: edge.line, color: .white), from: now)
        (ring.mask as? CAShapeLayer)?.strokeEnd = 1
        ringGlow.strokeEnd = 1
        let ringing = CAKeyframeAnimation(keyPath: "opacity")
        ringing.preferredFrameRateRange = MidgarFrameRate.motion.range()
        ringing.values = (0...samples).map { edge.ringing(at: edge.run + edge.ring * Double($0) / Double(samples)) }
        ringing.beginTime = now + edge.run
        ringing.duration = edge.ring
        for layer in [ringGlow, ring] {
            layer.opacity = 0
            stage.addSublayer(layer)
            layer.add(ringing, forKey: "ring")
        }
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

    /// The run's metal, bands of its colours turning about the middle, seen only through `mask`,
    /// so the streak shines and darkens as it passes them. The bands turn inside a frame the mask
    /// holds still, since a mask turns with the layer it masks.
    private static func metal(
        _ edge: PowerMoment.EdgeRun, bounds: CGRect, mask: CAShapeLayer, from start: CFTimeInterval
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
        sheen.preferredFrameRateRange = MidgarFrameRate.motion.range()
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
            move.preferredFrameRateRange = MidgarFrameRate.motion.range()
            move.values = values
            move.keyTimes = keyTimes
            move.beginTime = start
            move.duration = run
            line.add(move, forKey: key)
        }
    }

    private static func glint(
        _ spark: (born: Double, at: Double), at now: CFTimeInterval, on place: Place, clockwise: Bool
    ) -> CALayer {
        let dot = CALayer()
        dot.bounds = CGRect(x: 0, y: 0, width: 5, height: 5)
        dot.cornerRadius = 2.5
        dot.backgroundColor = NSColor.white.cgColor
        dot.shadowColor = NSColor.white.cgColor
        dot.shadowRadius = 4
        dot.shadowOpacity = 1
        dot.shadowOffset = .zero
        dot.position = point(place.loop.point(at: place.origin + spark.at, clockwise: clockwise), on: place)
        dot.opacity = 0
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.preferredFrameRateRange = MidgarFrameRate.motion.range()
        blink.values = [0, 1, 0]
        blink.keyTimes = [0, 0.2, 1]
        blink.beginTime = now + spark.born
        blink.duration = PowerMoment.glintLife
        dot.add(blink, forKey: "blink")
        return dot
    }

    /// The edge as one line from where the streaks set out and all the way round, every point of
    /// it Core's own (`EdgeLoop`), so a stroke's start and end are the shares the timeline speaks in.
    private static func path(_ place: Place, clockwise: Bool) -> CGPath {
        let path = CGMutablePath()
        let points = place.loop.points(from: place.origin, to: place.origin + 1, clockwise: clockwise, step: 2)
        guard let first = points.first else { return path }
        path.move(to: point(first, on: place))
        for walked in points.dropFirst() {
            path.addLine(to: point(walked, on: place))
        }
        return path
    }

    /// Core walks the edge with y growing downward and an unflipped layer grows it upward, so a
    /// place that is not flipped turns each point over its height and the run still sets off from
    /// the foot of the edge as it does on every other platform.
    private static func point(_ walked: (x: Double, y: Double), on place: Place) -> CGPoint {
        let down = CGFloat(walked.y) + place.inset
        return CGPoint(x: CGFloat(walked.x) + place.inset, y: place.height.map { $0 - down } ?? down)
    }
}
