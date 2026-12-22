import Foundation

/// Lightning for a ring: bolts that crackle along it at rest, and a burst of them thrown all the
/// way round on a blow.
extension RingMark {
    /// How a spark of real lightning flickers: on, almost out, on again, fading.
    static let lightning = [
        Light(since: 0, light: 1), Light(since: 0.045, light: 1), Light(since: 0.05, light: 0.2),
        Light(since: 0.075, light: 0.2), Light(since: 0.08, light: 0.9), Light(since: 0.11, light: 0.9),
        Light(since: 0.15, light: 0),
    ]

    /// `rate` bolts a second over a `period` that repeats, spread so no two land on top of each
    /// other, their forks leaping `leap` times as far.
    static func crackling(rate: Double, over period: Double, leap: Double = 1) -> [RingMark] {
        guard rate > 0 else { return [] }
        let count = max(1, Int((rate * period).rounded()))
        let slot = period / Double(count)
        let latest = period - 0.15 - 0.01
        return (0..<count).map { index in
            let born = min(latest, max(0.01, slot * (Double(index) + 0.1 + 0.6 * unit(index, 1))))
            let forks = unit(index, 4) < 0.6
            return RingMark(
                born: born, at: (Double(index) * 0.382 + 0.2 * unit(index, 2)).truncatingRemainder(dividingBy: 1),
                figure: .bolt(
                    length: 16 + 16 * unit(index, 3), reach: forks ? (6 + 6 * unit(index, 5)) * leap : 0, seed: index),
                flicker: lightning)
        }
    }

    /// `count` bolts thrown all the way round, struck within a tenth of a second of each other.
    static func burst(_ count: Int) -> [RingMark] {
        (0..<count).map { index in
            let seed = 101 + index
            let spread = (unit(seed, 7) - 0.5) * 0.7
            return RingMark(
                born: 0.01 + 0.09 * unit(seed, 6),
                at: ((Double(index) + 0.5 + spread) / Double(count)).truncatingRemainder(dividingBy: 1),
                figure: .bolt(length: 20 + 14 * unit(seed, 3), reach: 9 + 6 * unit(seed, 5), seed: seed),
                flicker: lightning)
        }
    }

    /// A bolt's lines on `loop`: the jagged crawl along the edge, then the fork leaping out of it.
    static func bolt(
        at: Double, length: Double, reach: Double, seed: Int, on loop: EdgeLoop, leaping: Double
    ) -> [[(x: Double, y: Double)]] {
        let half = length / 2 / loop.perimeter
        let joints = 5
        let crawl: [(x: Double, y: Double)] = (0...joints).map { joint in
            let share = at - half + 2 * half * Double(joint) / Double(joints)
            let place = loop.point(at: share), out = loop.outward(at: share)
            let side: Double = joint.isMultiple(of: 2) ? 1 : -1
            let jag = joint == 0 || joint == joints ? 0 : side * (1.5 + 3 * unit(seed, 10 + joint))
            return (place.x + out.x * jag, place.y + out.y * jag)
        }
        guard reach > 0 else { return [crawl] }
        let root = crawl[2], out = loop.outward(at: at)
        let kink = (unit(seed, 21) - 0.5) * 9
        let fork: [(x: Double, y: Double)] = [
            root,
            (root.x + out.x * reach * leaping * 0.5 - out.y * kink, root.y + out.y * reach * leaping * 0.5 + out.x * kink),
            (root.x + out.x * reach * leaping + out.y * kink * 0.4, root.y + out.y * reach * leaping - out.x * kink * 0.4),
        ]
        return [crawl, fork]
    }
}
