import Foundation

/// What a wave strikes under a keyboard's keys: lightning running out from the key the blow landed on,
/// and points that glitter as the light passes them.
extension KeySpark {
    /// `count` bolts thrown from the key across the keyboard under it, `length` of its width long, the
    /// first of them straight down and the rest fanned out to both sides.
    static func lightning(_ count: Int, length: Double) -> [KeySpark] {
        (0..<count).map { index in
            let seed = 301 + index, side: Double = index.isMultiple(of: 2) ? 1 : -1
            let fan = Double((index + 1) / 2) / Double(max(1, count / 2))
            let angle = .pi / 2 + side * (0.12 + 1.15 * fan) * (index == 0 ? 0.6 : 1)
            let far = length * (0.75 + 0.35 * RingMark.unit(seed, 1))
            return KeySpark(
                born: 0.005 + 0.07 * RingMark.unit(seed, 2), lines: bolt(toward: angle, length: far, seed: seed),
                flicker: RingMark.lightning)
        }
    }

    /// A bolt's jagged way from the key toward `angle`, and the fork that leaves it half way.
    private static func bolt(toward angle: Double, length: Double, seed: Int) -> [[SIMD2<Double>]] {
        let ahead = SIMD2(cos(angle), sin(angle)), across = SIMD2(-ahead.y, ahead.x), joints = 9
        let trunk = (0...joints).map { joint -> SIMD2<Double> in
            let share = Double(joint) / Double(joints), side: Double = joint.isMultiple(of: 2) ? 1 : -1
            let jag = joint == 0 ? 0 : side * (0.012 + 0.03 * RingMark.unit(seed, 10 + joint))
            return ahead * (length * share) + across * jag
        }
        let root = trunk[joints / 2], lean: Double = RingMark.unit(seed, 31) < 0.5 ? 1 : -1
        let fork = (0...4).map { joint -> SIMD2<Double> in
            let share = Double(joint) / 4, side: Double = joint.isMultiple(of: 2) ? 1 : -1
            let jag = joint == 0 ? 0 : side * 0.014
            return root + (ahead * 0.7 + across * (0.6 * lean)) * (length * 0.32 * share) + across * jag
        }
        return [trunk, fork]
    }

    /// `count` points strewn under the keys, each struck as a ring of light that takes `run` seconds
    /// passes it and gone `life` seconds later.
    static func glitter(_ count: Int, run: Double, life: Double = 0.2) -> [KeySpark] {
        (0..<count).map { index in
            let seed = 401 + index
            let out = 0.12 + 0.88 * (Double(index) + 0.5 * RingMark.unit(seed, 1)) / Double(count)
            let angle = .pi * (0.04 + 0.92 * (Double(index) * 0.618 + 0.2 * RingMark.unit(seed, 2)).truncatingRemainder(dividingBy: 1))
            return KeySpark(
                born: PowerBacklight.Wave.passes(out, run: run), lines: [[SIMD2(out * cos(angle), out * sin(angle))]],
                flicker: [
                    RingMark.Light(since: 0, light: 0), RingMark.Light(since: life * 0.15, light: 1),
                    RingMark.Light(since: life, light: 0),
                ])
        }
    }
}
