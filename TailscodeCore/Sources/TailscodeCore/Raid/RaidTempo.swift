import Foundation

/// The beat a fight is fitted to, in the fight's own seconds.
protocol RaidTempo {
    /// The first moment after `time` that falls on a beat cut into `division`.
    func next(after time: Double, division: Int) -> Double
    /// The first moment after `time` that a bar begins.
    func bar(after time: Double) -> Double
    /// How long a beat lasts at `time`.
    func length(at time: Double) -> Double
    /// How many beats there have been, and how far through this one it is.
    func count(at time: Double) -> Double
}

extension RaidTempo {
    /// The beat nearest to `beats` of them after `time`.
    func after(_ time: Double, beats: Double, division: Int = 1) -> Double {
        let length = length(at: time)
        return next(after: time + beats * length - length / Double(division) / 2, division: division)
    }
}

/// A beat nobody hears, for a fight without a mixer.
struct RaidMetronome: RaidTempo, Sendable {
    var beat = 60.0 / 164
    var origin = 0.0

    func next(after time: Double, division: Int) -> Double {
        let part = beat / Double(max(1, division))
        return origin + (((time - origin) / part + 1e-6).rounded(.down) + 1) * part
    }

    func bar(after time: Double) -> Double { origin + (((time - origin) / (beat * 4) + 1e-6).rounded(.down) + 1) * beat * 4 }

    func length(at time: Double) -> Double { beat }

    func count(at time: Double) -> Double { (time - origin) / beat }
}

/// A mixer's beat, told in the fight's own seconds.
struct RaidScoreTempo: RaidTempo {
    let clock: RaidClock
    /// What takes the fight's time to the host's.
    let ahead: Double

    func next(after time: Double, division: Int) -> Double { clock.nextBeat(after: time + ahead, division: division) - ahead }
    func bar(after time: Double) -> Double { clock.nextBar(after: time + ahead) - ahead }
    func length(at time: Double) -> Double { clock.beat(at: time + ahead).length }
    func count(at time: Double) -> Double { clock.beat(at: time + ahead).count }
}

/// Where an army has room to stand in front of what it fights.
struct RaidField: Sendable, Equatable {
    /// How far to either side of the middle anybody can be seen, where the heroes stand.
    var half: Float = 1.9
    /// How much further than that they may stand to the right, past the boss.
    var spill: Float = 0
    /// How far out the heroes stand, and whether they stand in two rows.
    var line: Float = 4.7
    var rows = 1
    /// The nearest to what is fought a soldier stands, and the furthest from it.
    var front: Float = 2.0
    var back: Float = 4.0
    /// How much wider than the heroes the soldiers stand, and how far to the side the middle of them is.
    var sweep: Float = 1
    var aside: Float = 0
    /// The most that is between two heroes.
    var gap: Float = 1.30
    /// How far from the boss the first of a line stands that all lies to one side of it; nothing for one round the middle.
    var lead: Float = 0
    /// How far such a line is turned, to lie across the glass.
    var turn: Float = 0
    /// The side reinforcements come from: `-1`, `1`, or both for `0`.
    var gate: Float = 0

    /// How far one row of heroes stands behind the other.
    static let deep: Float = 1.2

    /// Whether this is another screen's ground, which nobody can walk over from.
    func isElsewhere(than other: RaidField) -> Bool { rows != other.rows || gate != other.gate || abs(half - other.half) > 0.7 || abs(line - other.line) > 1.6 }

    /// How large a soldier is among `count` of them.
    static func size(of count: Int) -> Float { count <= 24 ? 0.50 : (count <= 80 ? 0.44 : 0.38) }

    func hero(_ place: Int, of count: Int) -> RaidPlace {
        let count = max(1, count), rows = count > 3 ? self.rows : 1
        guard lead == 0 else {
            let x = -lead - Float(count - 1 - min(place, count - 1)) * gap
            return RaidPlace(x * cos(turn) + line * sin(turn), 0, line * cos(turn) - x * sin(turn))
        }
        let across = (count + rows - 1) / rows, row = place / across, column = place % across
        let here = row == rows - 1 ? count - across * (rows - 1) : across
        let gap = min(self.gap, (2 * half + spill) / Float(max(across, 2))), over = max(0, Float(across) / 2 * gap - half)
        let x = (Float(column) - Float(here - 1) / 2) * gap + over
        let aside = rows > 1 ? (row == 0 ? -0.22 : 0.22) * gap : 0
        return RaidPlace(x + aside, 0, line + (rows > 1 ? (Float(row) - 0.62) * Self.deep : 0) - abs(x) * abs(x) * 0.045)
    }

    /// Where soldier `n` of `count` stands: behind the heroes first, who lead from the front, and before and
    /// between them once there are too many for that. In columns from left to right, so those of one hero stand
    /// together, on arcs that close round what is fought.
    func soldier(_ n: Int, of count: Int) -> RaidPlace {
        let count = max(1, count), gap = Self.size(of: count) * 0.86, step = gap * 0.95
        let behind = line + (rows > 1 ? 0.38 * Self.deep : 0) + 0.52, before = line - (rows > 1 ? 0.62 * Self.deep : 0) - 0.5
        let after = max(1, Int((back - behind) / step) + 1), ahead = max(0, Int((before - front) / step) + 1)
        let half = half * sweep, wide = max(3, Int(2 * half * 0.92 / gap))
        let ranks = min(after + ahead, max(count <= 6 ? 1 : 2, (count + wide - 1) / wide)), columns = (count + ranks - 1) / ranks
        let column = n / ranks, rank = n % ranks
        let seed = UInt64(n) &* 7919 &+ 13
        let off = RaidPlace(Float(ColosseumMath.chance(seed, 1)) - 0.5, 0, Float(ColosseumMath.chance(seed, 2)) - 0.5) * gap * 0.42
        let across = columns > 1 ? min(gap * (columns < wide ? 1.35 : 1), 2 * half * 0.92 / Float(columns - 1)) : 0
        let x = (Float(column) - Float(columns - 1) / 2) * across + (rank % 2 == 0 ? 0 : across * 0.4)
        let out = rank < after ? behind + Float(rank) * step : before - Float(rank - after) * step
        return RaidPlace(x + aside * min(1, Float(count) / 12), 0, max(1.5, max(0.2, out * out - x * x * (sweep > 1 ? 0.24 : 0.5)).squareRoot())) + off
    }

    /// Where one comes running in from.
    func gate(for seed: UInt64) -> RaidPlace {
        let side: Float = gate != 0 ? gate : (ColosseumMath.chance(seed, 5) < 0.5 ? -1 : 1)
        return RaidPlace(side * (half + 1.8), 0, line + 1.2 + Float(ColosseumMath.chance(seed, 6)))
    }
}
