import MidgarCore
import QuartzCore
import TailscodeCore

/// A lifted agent's journey (`FaceJourney`) and the light it throws on the page (`FaceWake`) as one set
/// of animations handed to the compositor when it sets out: the face's layer thrown out, held and
/// flown home by transforms, and under it a layer for each light, its outline, weight and strength
/// sampled from Core. The app spends a moment setting it up and nothing while it plays, so the flight
/// is smooth however busy the first turn of a chat is.
@MainActor
final class LiftFlight {
    private(set) var journey: FaceJourney
    private let stage: CALayer
    private let mover: CALayer
    /// The face's middle, from the point its layer is anchored at.
    private let middle: CGPoint
    private let dark: Bool
    private let began: CFTimeInterval
    private let homeward = CALayer()

    /// Sets `journey` off now in `stage`, whose coordinates it is laid out in, y down: `mover` stands
    /// where the face transforms, `middle` from its anchor to the face's middle, and the light goes
    /// under it.
    init(_ journey: FaceJourney, of mover: CALayer, middle: CGPoint = .zero, in stage: CALayer, dark: Bool) {
        self.journey = journey
        self.stage = stage
        self.mover = mover
        self.middle = middle
        self.dark = dark
        began = stage.convertTime(CACurrentMediaTime(), from: nil)
        let outward = CALayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [homeward, outward] { stage.insertSublayer(layer, at: 0) }
        light(outward, .out)
        light(homeward, .home)
        fly()
        CATransaction.commit()
    }

    /// The title's face now stands at `home`: what is left of the flight, and its light, ends there.
    func lands(at home: FaceJourney.Place) {
        guard hypot(home.x - journey.home.x, home.y - journey.home.y) > 0.5 || abs(home.side - journey.home.side) > 0.5
        else { return }
        journey.lands(at: home)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        homeward.sublayers?.forEach { $0.removeFromSuperlayer() }
        light(homeward, .home)
        fly()
        CATransaction.commit()
    }

    private func fly() {
        let times = journey.times(.out) + journey.times(.home).dropFirst()
        let stances = times.map(journey.stance)
        let flight = CAKeyframeAnimation(keyPath: "transform")
        flight.preferredFrameRateRange = MidgarFrameRate.motion.range()
        flight.values = stances.map { NSValue(caTransform3D: transform($0)) }
        play(flight, at: times, from: 0, to: journey.endsAt, on: mover, key: "lift")
        guard journey.from != journey.home else { return }
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = stances.map(\.alpha)
        play(fade, at: times, from: 0, to: journey.endsAt, on: mover, key: "fade")
    }

    /// The layer's own transform for the face to stand so: mapped about its middle, carried from where
    /// it transforms to where it stands.
    private func transform(_ stance: FaceStance) -> CATransform3D {
        let u = Double(middle.x), v = Double(middle.y)
        return CATransform3DMakeAffineTransform(
            CGAffineTransform(
                a: stance.a, b: stance.b, c: stance.c, d: stance.d,
                tx: u - (stance.a * u + stance.c * v) + stance.x - journey.stand.x,
                ty: v - (stance.b * u + stance.d * v) + stance.y - journey.stand.y))
    }

    private func light(_ under: CALayer, _ leg: FaceJourney.Leg) {
        let wake = FaceWake(journey, leg: leg, dark: dark)
        for flash in wake.flashes { under.addSublayer(glow(flash)) }
        for part in wake.parts { under.addSublayer(shape(part)) }
    }

    private func shape(_ part: FaceWake.Part) -> CAShapeLayer {
        let layer = CAShapeLayer()
        let times = Self.times(from: part.starts, to: part.ends)
        let lights = times.map(part.light)
        let isLine = part.isLine
        layer.fillColor = isLine ? nil : FacePainter.color(part.color, 1)
        layer.strokeColor = isLine ? FacePainter.color(part.color, 1) : nil
        layer.opacity = 0
        let path = CAKeyframeAnimation(keyPath: "path")
        path.preferredFrameRateRange = MidgarFrameRate.motion.range()
        path.values = lights.map { FacePainter.path($0.outline, .identity) }
        play(path, at: times, from: part.starts, to: part.ends, on: layer, key: "path")
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
        fade.values = lights.map(\.alpha)
        play(fade, at: times, from: part.starts, to: part.ends, on: layer, key: "fade")
        guard isLine else { return layer }
        let thin = CAKeyframeAnimation(keyPath: "lineWidth")
        thin.preferredFrameRateRange = MidgarFrameRate.motion.range()
        thin.values = lights.map(\.line)
        play(thin, at: times, from: part.starts, to: part.ends, on: layer, key: "line")
        return layer
    }

    private func glow(_ flash: FaceWake.Flash) -> CAGradientLayer {
        let times = Self.times(from: flash.starts, to: flash.ends)
        let glows = times.map(flash.glow), widest = glows.map(\.radius).max() ?? 0
        let layer = CAGradientLayer()
        layer.type = .radial
        layer.startPoint = CGPoint(x: 0.5, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 1)
        layer.locations = FacePainter.glowStops.map { NSNumber(value: Double($0.location)) }
        layer.colors = FacePainter.glowStops.map { FacePainter.color(flash.color, Double($0.share)) }
        layer.bounds = CGRect(x: 0, y: 0, width: 2 * widest, height: 2 * widest)
        layer.position = CGPoint(x: flash.x, y: flash.y)
        layer.opacity = 0
        let swell = CAKeyframeAnimation(keyPath: "transform.scale")
        swell.preferredFrameRateRange = MidgarFrameRate.motion.range()
        swell.values = glows.map { $0.radius / max(widest, 1) }
        play(swell, at: times, from: flash.starts, to: flash.ends, on: layer, key: "swell")
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.preferredFrameRateRange = MidgarFrameRate.motion.range()
        fade.values = glows.map(\.alpha)
        play(fade, at: times, from: flash.starts, to: flash.ends, on: layer, key: "fade")
        return layer
    }

    /// Sixty instants a second from `starts` to `ends`, which the compositor fills in between.
    private static func times(from starts: Double, to ends: Double) -> [Double] {
        let count = max(2, Int(((ends - starts) * 60).rounded(.up)))
        return (0...count).map { starts + (ends - starts) * Double($0) / Double(count) }
    }

    private func play(
        _ animation: CAKeyframeAnimation, at times: [Double], from starts: Double, to ends: Double, on layer: CALayer,
        key: String
    ) {
        animation.keyTimes = times.map { NSNumber(value: min(1, max(0, ($0 - starts) / (ends - starts)))) }
        animation.calculationMode = .linear
        animation.beginTime = began + starts
        animation.duration = ends - starts
        if layer === mover {
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
        }
        layer.add(animation, forKey: key)
    }
}
