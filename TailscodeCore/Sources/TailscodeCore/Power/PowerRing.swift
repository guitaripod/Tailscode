import Foundation

/// The light a prompt box wears at its chat's power: the face's own, worn quietly, as a band of
/// polished metal turning round the box's edge with a glow breathing under it, and small marks lit
/// along it now and then where the design has any. At rest there is none.
///
/// The ring itself never flashes: a whole border lighting up at once reads as an alarm, not as
/// power. Whatever is lit is a few points of the ring at a time, and a transformation lands as a
/// burst of those marks all the way round with the glow swelling under them.
public struct PowerRing: Sendable, Equatable {
    /// The bands of the metal round the edge, ending where they began so a turning gradient meets
    /// itself.
    public let metal: [FaceRGB]
    /// The light the box throws round itself.
    public let glow: FaceRGB
    /// How strongly the ring is lit at the height of its breath: a quiet echo of the face's light,
    /// never a frame louder than the words inside it.
    public internal(set) var strength: Double
    /// Seconds for one turn of the metal and for one breath of the glow, never a multiple of each
    /// other, so the two never lock into a beat.
    public let turn: Double
    public let breath: Double
    /// The dimmest the breath goes, as a share of `strength`.
    public let floor: Double
    /// How heavy its lines are drawn, 1 as a client draws them by itself.
    public internal(set) var weight = 1.0
    /// A mark's white-hot line and the light it throws round it.
    public let bolt: FaceRGB
    public let boltGlow: FaceRGB
    /// The marks lit along the ring at rest, each where and when it is lit in one `period`, which
    /// then begins again.
    public internal(set) var crackling: [RingMark]
    /// Seconds before the marks at rest repeat: long enough that nobody follows one round, and a
    /// multiple of neither the turn nor the breath.
    public let period: Double
    /// The marks a transformation throws all the way round the ring on its impact, counted from it.
    public internal(set) var burst: [RingMark]

    init(
        metal: [FaceRGB], glow: FaceRGB? = nil, strength: Double, turn: Double, breath: Double, floor: Double,
        bolt: FaceRGB, boltGlow: FaceRGB, crackling: [RingMark] = [], period: Double = 5.3, burst: [RingMark] = []
    ) {
        self.metal = metal
        self.glow = glow ?? metal[min(1, metal.count - 1)]
        self.strength = strength
        self.turn = turn
        self.breath = breath
        self.floor = floor
        self.bolt = bolt
        self.boltGlow = boltGlow
        self.crackling = crackling
        self.period = period
        self.burst = burst
    }

    /// Where the metal's bands stand and how brightly the ring burns `time` seconds in, read off the
    /// clock for a client that paints its own frames.
    public func sample(at time: Double) -> (phase: Double, glow: Double) {
        let phase = (time / turn).truncatingRemainder(dividingBy: 1)
        let breathing = (time / (breath * 2)).truncatingRemainder(dividingBy: 1)
        let eased = 0.5 - 0.5 * cos(breathing * 2 * .pi)
        return (phase < 0 ? phase + 1 : phase, strength * (floor + (1 - floor) * eased))
    }

    /// The marks alight `time` seconds in, each with how bright it is, for a client that paints its
    /// own frames.
    public func crackling(at time: Double) -> [(spark: RingMark, light: Double)] {
        guard !crackling.isEmpty else { return [] }
        let within = time - Foundation.floor(time / period) * period
        return crackling.compactMap { spark in
            let light = spark.light(at: within)
            return light > 0 ? (spark, light) : nil
        }
    }

    /// A mark's line and the light round it on a canvas that is `dark` or not: white-hot reads on
    /// a dark canvas, and on a light one the line takes the light's own colour, deepened, so it
    /// stays light rather than vanishing into the page.
    public func boltInk(dark: Bool) -> (line: FaceRGB, light: FaceRGB) {
        RingMark.ink(line: bolt, light: boltGlow, dark: dark)
    }

    /// When the last of a burst has gone out, counted from the impact.
    public var burstSeconds: Double { burst.map { $0.born + $0.life }.max() ?? 0 }
}

/// A few strokes of light on a ring or an edge, lit for a moment where they stand: a bolt of
/// lightning crawling along it, or whatever figure a design draws of its own.
public struct RingMark: Sendable, Equatable {
    /// When it is lit, in seconds from the start of whatever it belongs to.
    public let born: Double
    /// Where on the ring, as a share of the way round from the middle of the bottom.
    public let at: Double
    let figure: Figure
    /// How lit it is from the moment it is struck, ending dark.
    let flicker: [Light]

    enum Figure: Sendable, Equatable {
        /// A jagged line crawling `length` points along the ring across its edge, with a fork
        /// leaping `reach` points out of it when that is more than none.
        case bolt(length: Double, reach: Double, seed: Int)
        /// Lines of the design's own, each point so many points along the ring from where the mark
        /// stands and so many out of it.
        case lines([[SIMD2<Double>]])
    }

    struct Light: Sendable, Equatable {
        let since: Double
        let light: Double
    }

    /// How long it is alight.
    public var life: Double { flicker.last?.since ?? 0 }

    /// How lit it is `time` seconds into whatever it belongs to.
    public func light(at time: Double) -> Double {
        let since = time - born
        guard since >= 0, since < life else { return 0 }
        for (index, key) in flicker.enumerated().dropFirst() where since <= key.since {
            let previous = flicker[index - 1]
            let share = (since - previous.since) / max(key.since - previous.since, 1e-9)
            return previous.light + (key.light - previous.light) * share
        }
        return 0
    }

    /// Its flicker as keyframes over a loop of `period` seconds it was struck within, for a client
    /// that hands the flicker to its compositor: times as shares of the period, dark before and
    /// after.
    public func keys(period: Double) -> [(time: Double, light: Double)] {
        RingMark.keys(flicker, born: born, period: period)
    }

    static func keys(_ flicker: [Light], born: Double, period: Double) -> [(time: Double, light: Double)] {
        guard period > 0 else { return [] }
        let lead = max(0, born - 0.001) / period
        let lit = flicker.map { (min(1, (born + $0.since) / period), $0.light) }
        return [(0, 0), (lead, 0)] + lit + [(1, 0)]
    }

    /// The mark's lines on `loop`, each a run of points in the loop's own coordinates, for a mark
    /// whose place is counted from `origin`, a share of the way round. What leaps out of the edge
    /// leaps `leaping` times as far, which a client whose drawing ends at the edge turns inward with
    /// a negative share: lightning then forks into the box, and a figure stands whole inside it.
    public func strokes(on loop: EdgeLoop, from origin: Double = 0, leaping: Double = 1) -> [[(x: Double, y: Double)]] {
        guard loop.perimeter > 0 else { return [] }
        let at = origin + self.at
        switch figure {
        case .bolt(let length, let reach, let seed):
            return RingMark.bolt(at: at, length: length, reach: reach, seed: seed, on: loop, leaping: leaping)
        case .lines(let lines):
            let total = loop.perimeter
            let top = leaping < 0 ? lines.joined().map(\.y).max() ?? 0 : 0
            return lines.map { line in
                line.map { point in
                    let share = at + point.x / total, rise = (point.y - top) * abs(leaping)
                    let place = loop.point(at: share), out = loop.outward(at: share)
                    return (place.x + out.x * rise, place.y + out.y * rise)
                }
            }
        }
    }

    /// A line of white heat and the light round it, on a canvas that is `dark` or not.
    static func ink(line: FaceRGB, light: FaceRGB, dark: Bool) -> (line: FaceRGB, light: FaceRGB) {
        guard !dark else { return (line, light) }
        return (FaceRGB(light.red * 0.6, light.green * 0.6, light.blue * 0.6), light)
    }

    /// A number from 0 to 1 that is always the same for the same `index` and `salt`.
    static func unit(_ index: Int, _ salt: Int) -> Double {
        let x = sin(Double(index) * 12.9898 + Double(salt) * 78.233 + 0.5) * 43758.5453
        return x - Foundation.floor(x)
    }
}
