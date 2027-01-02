import MidgarCore
import TailscodeCore
import UIKit

/// The light a chosen level burns with on the keyboard (`PowerBacklight`), in one part of it: a pool that
/// stands still under a person's typing, and on a blow a wave thrown from the key it landed on, with what
/// it strikes along its way. One of them lies on the row and one behind the keyboard under it, where the
/// system's glass lets it through, and both are placed alike, so they are one light cut in two. Everything
/// that moves is handed to the compositor once.
@MainActor
final class PowerDeckLight {
    /// The part of the keyboard a light lies on, in points from the row's corner, and how it ends there.
    struct Field {
        var area: CGRect
        /// How round the area's upper and lower corners are.
        var upper: CGFloat = 0
        var lower: CGFloat = 0
        /// The outline it is cut to where that is no such box.
        var outline: CGPath?
        /// Whether the light has gone out at the area's foot, where a keyboard nothing shines through begins.
        var fades = false
        /// The sides the light has gone out at, where the glass it shines through goes on and the light cannot.
        var dies = UIEdgeInsets.zero
    }

    let layer = CALayer()
    /// The ground the light falls on, cut to the area's lower corners inside the upper ones the layer
    /// itself is cut to.
    private let ground = CALayer()
    private let pool = CAGradientLayer()
    private let fall = CAGradientLayer()
    private let cut = CAShapeLayer()
    /// The light going out towards a side it cannot pass (`Field.dies`).
    private let ebb = CAGradientLayer()
    private var light: PowerBacklight?
    private var source = CGPoint.zero
    private var width: CGFloat = 0
    private var gain = 1.0
    /// The last wave thrown, and when it sets out by the clock.
    private weak var pending: CALayer?
    private var setsOut: CFTimeInterval = 0
    /// What a colour of the light is painted in here.
    private var tint: (FaceRGB) -> FaceRGB = { $0 }

    private static let samples = 48
    /// How far from a side it cannot pass the light begins to go out.
    private static let ebbing: CGFloat = 110

    init() {
        for clipped in [layer, ground] {
            clipped.masksToBounds = true
            clipped.cornerCurve = .continuous
        }
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        ground.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        pool.type = .radial
        pool.startPoint = CGPoint(x: 0.5, y: 0.5)
        pool.endPoint = CGPoint(x: 1, y: 1)
        pool.locations = PowerBacklight.falloff.map { NSNumber(value: $0.at) }
        pool.opacity = 0
        fall.colors = [1, 1, 0].map { UIColor(white: 0, alpha: $0).cgColor }
        fall.locations = [0, 0.5, 1]
        ebb.startPoint = CGPoint(x: 0, y: 0.5)
        ebb.endPoint = CGPoint(x: 1, y: 0.5)
        ground.addSublayer(pool)
        layer.addSublayer(ground)
    }

    /// Has the light go out softly towards the sides of `field` it cannot pass, over no more than a share of it.
    private func ebb(in field: Field) {
        let wide = field.area.width, over = min(Self.ebbing, wide * 0.24), steps = 8
        guard field.dies.left > 0 || field.dies.right > 0, wide > 0 else { return ground.mask = nil }
        let rise = (0...steps).map { step in
            let way = Double(step) / Double(steps)
            return (at: way * Double(over / wide), light: way * way * (3 - 2 * way))
        }
        let left = field.dies.left > 0 ? rise : [(0, 1)], right = field.dies.right > 0 ? rise : [(0, 1)]
        let stops = left + right.reversed().map { (1 - $0.at, $0.light) }
        ebb.frame = field.area
        ebb.locations = stops.map { NSNumber(value: $0.0) }
        ebb.colors = stops.map { UIColor(white: 0, alpha: $0.1).cgColor }
        ground.mask = ebb
    }

    /// Fits the light to `field` on a keyboard whose glass needs `gain` of it, painted as `tint` has each of
    /// its colours. With no field there is nothing of it here.
    func lay(_ field: Field?, gain: Double, tint: @escaping (FaceRGB) -> FaceRGB) {
        self.gain = gain
        self.tint = tint
        layer.isHidden = field == nil
        guard let field else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for part in [layer, ground] {
            part.frame = field.area
            part.bounds = field.area
        }
        layer.cornerRadius = field.upper
        ground.cornerRadius = field.lower
        cut.path = field.outline
        for part in [fall, cut] { part.frame = field.area }
        cut.bounds = field.area
        layer.mask = field.outline != nil ? cut : field.fades ? fall : nil
        ebb(in: field)
        CATransaction.commit()
        width = field.area.width
        stand(light, at: source, over: 0)
    }

    /// Burns `light` from `source`, gliding there from wherever the light is, or goes dark for nil.
    func stand(_ light: PowerBacklight?, at source: CGPoint, over duration: Double) {
        let shown = pool.presentation() ?? pool
        let before: [(key: String, value: Any?)] = [
            ("position", NSValue(cgPoint: shown.position)), ("bounds", NSValue(cgRect: shown.bounds)), ("colors", shown.colors),
            ("opacity", shown.opacity),
        ]
        let wasDark = shown.opacity < 0.02
        self.light = light
        self.source = source
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let light {
            let reach = max(1, CGFloat(light.reach) * width)
            pool.position = source
            pool.bounds = CGRect(x: 0, y: 0, width: 2 * reach, height: 2 * reach)
            pool.colors = colors(light)
        }
        pool.opacity = light == nil ? 0 : 1
        CATransaction.commit()
        guard duration > 0 else { return }
        for (key, value) in before where key == "opacity" || !wasDark {
            let glide = CABasicAnimation(keyPath: key)
            glide.preferredFrameRateRange = MidgarFrameRate.motion.range()
            glide.fromValue = value
            glide.duration = duration
            glide.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
            pool.add(glide, forKey: key)
        }
    }

    private func colors(_ light: PowerBacklight, times strength: Double = 1) -> [CGColor] {
        let glow = tint(light.glow)
        return PowerBacklight.falloff.map { glow.lit(through(min(1, light.strength * strength * $0.light))) }
    }

    /// A light as strong as it has to burn to be seen at `share` through the glass over it.
    private func through(_ share: Double) -> Double { 1 - pow(1 - share, gain) }

    /// The pool drawn in while the power gathers and thrown wide on the blow, `lands` seconds after the
    /// `delay` it waits for.
    func swell(after delay: Double = 0, lands: Double) {
        guard let light, !layer.isHidden else { return }
        let duration = lands + PowerBacklight.settle, now = pool.convertTime(CACurrentMediaTime(), from: nil)
        let times = (0...Self.samples).map { duration * Double($0) / Double(Self.samples) }
        let path = times.map { PowerBacklight.swell(at: $0, lands: lands) }
        let reach = CAKeyframeAnimation(keyPath: "transform.scale"), glow = CAKeyframeAnimation(keyPath: "colors")
        reach.preferredFrameRateRange = MidgarFrameRate.motion.range()
        reach.values = path.map(\.reach)
        glow.preferredFrameRateRange = MidgarFrameRate.motion.range()
        glow.values = path.map { colors(light, times: $0.light) }
        for (key, move) in [("swell", reach), ("glow", glow)] {
            move.beginTime = now + delay
            move.duration = duration
            pool.add(move, forKey: key)
        }
    }

    /// Throws the light's wave from under its key `delay` seconds from now, its lightning and its glitter
    /// struck as it passes them.
    func wave(after delay: Double) {
        guard let light, width > 0, !layer.isHidden else { return }
        let wave = light.wave, stage = CALayer(), whole = CGRect(x: ground.bounds.minX, y: 0, width: width, height: ground.bounds.maxY)
        let near = ground.bounds.insetBy(dx: -8, dy: -8)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ground.addSublayer(stage)
        let now = stage.convertTime(CACurrentMediaTime(), from: nil) + delay
        for born in wave.rings { stage.addSublayer(ring(light, at: now + born)) }
        let ink = wave.ink(dark: true)
        for spark in wave.sparks {
            let lines = spark.lines.map { $0.map(place) }
            guard lines.contains(where: { line in line.contains(where: near.contains) }) else { continue }
            let mark = RingMarkLayer((tint(ink.line), tint(ink.light)), dark: true, weight: 1.7)
            mark.lay(lines, in: whole)
            mark.add(RingMarkLayer.flicker(spark.keys(period: wave.over), over: wave.over, start: now), forKey: "spark")
            stage.addSublayer(mark)
        }
        CATransaction.commit()
        pending = stage
        setsOut = CACurrentMediaTime() + delay / TransformationStage.pace
        let gone = (delay + wave.over) / TransformationStage.pace + 0.1
        DispatchQueue.main.asyncAfter(deadline: .now() + gone) { stage.removeFromSuperlayer() }
    }

    /// Where a point Core gives as shares of the keyboard's width from the key stands on the ground.
    private func place(_ point: SIMD2<Double>) -> CGPoint {
        CGPoint(x: source.x + CGFloat(point.x) * width, y: source.y + CGFloat(point.y) * width)
    }

    /// One ring of the wave: a band of light, brightest just behind its front, spread by its scale.
    private func ring(_ light: PowerBacklight, at start: CFTimeInterval) -> CALayer {
        let ring = CAGradientLayer(), reach = CGFloat(PowerBacklight.Wave.way) * width, wave = light.wave, glow = tint(light.glow)
        ring.type = .radial
        ring.startPoint = CGPoint(x: 0.5, y: 0.5)
        ring.endPoint = CGPoint(x: 1, y: 1)
        let band: [(back: Double, color: CGColor)] = [
            (1, glow.lit(0)), (0.66, glow.lit(through(0.3))), (0.4, glow.lit(through(0.85))), (0.24, tint(light.hot).lit()),
            (0.12, glow.lit(through(0.7))), (0, glow.lit(0)),
        ]
        ring.locations = band.map { NSNumber(value: 1 - $0.back * wave.depth) }
        ring.colors = band.map(\.color)
        ring.bounds = CGRect(x: 0, y: 0, width: 2 * reach, height: 2 * reach)
        ring.position = source
        ring.opacity = 0
        let fronts = (0...Self.samples).map { wave.front(at: wave.run * Double($0) / Double(Self.samples)) }
        let spread = CAKeyframeAnimation(keyPath: "transform.scale"), fade = CAKeyframeAnimation(keyPath: "opacity")
        spread.preferredFrameRateRange = MidgarFrameRate.motion.range()
        spread.values = fronts.map { max(0.01, $0.out / PowerBacklight.Wave.way) }
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
        fade.values = fronts.map(\.light)
        for (key, move) in [("spread", spread), ("fade", fade)] {
            move.beginTime = start
            move.duration = wave.run
            ring.add(move, forKey: key)
        }
        return ring
    }

    /// Stops whatever a blow set going, for a finger already on the next key: the pool comes back to its size from
    /// the one it is seen at, and a wave that has yet to set out does not.
    func still() {
        if setsOut > CACurrentMediaTime() { pending?.removeFromSuperlayer() }
        guard pool.animation(forKey: "swell") != nil else { return }
        let size = pool.seen("transform.scale")
        for name in ["swell", "glow"] { pool.removeAnimation(forKey: name) }
        pool.bring("transform.scale", to: 1.0, from: size, by: DeckMotion.ease(0.2))
    }
}
