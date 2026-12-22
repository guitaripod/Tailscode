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
    /// How far out the first of the soldiers stands, and the last.
    var front: Float = 2.0
    var back: Float = 4.0
    /// The side reinforcements come from: `-1`, `1`, or both for `0`.
    var gate: Float = 0

    /// How far one row of heroes stands behind the other.
    static let deep: Float = 1.2

    /// Whether this is another screen's ground, which nobody can walk over from.
    func isElsewhere(than other: RaidField) -> Bool { rows != other.rows || gate != other.gate || abs(half - other.half) > 0.7 || abs(line - other.line) > 0.7 }

    /// How large a soldier is among `count` of them.
    static func size(of count: Int) -> Float { count <= 24 ? 0.50 : (count <= 80 ? 0.44 : 0.38) }

    func hero(_ place: Int, of count: Int) -> RaidPlace {
        let count = max(1, count), rows = count > 3 ? self.rows : 1
        let across = (count + rows - 1) / rows, row = place / across, column = place % across
        let here = row == rows - 1 ? count - across * (rows - 1) : across
        let gap = min(1.30, (2 * half + spill) / Float(max(across, 2))), over = max(0, Float(across) / 2 * gap - half)
        let x = (Float(column) - Float(here - 1) / 2) * gap + over
        let aside = rows > 1 ? (row == 0 ? -0.22 : 0.22) * gap : 0
        return RaidPlace(x + aside, 0, line + (rows > 1 ? (Float(row) - 0.62) * Self.deep : 0) - abs(x) * abs(x) * 0.045)
    }

    /// Where soldier `n` of `count` stands: in columns from left to right, so those of one hero stand
    /// together, the first of each column nearest to the fight.
    func soldier(_ n: Int, of count: Int) -> RaidPlace {
        let count = max(1, count), gap = Self.size(of: count) * 0.86
        let deep = max(1, Int((back - front) / (gap * 0.95)) + 1)
        let wide = max(3, Int(2 * half * 0.92 / gap))
        let rows = min(deep, max(count <= 6 ? 1 : 2, (count + wide - 1) / wide)), columns = (count + rows - 1) / rows
        let column = n / rows, row = n % rows
        let seed = UInt64(n) &* 7919 &+ 13
        let off = RaidPlace(Float(ColosseumMath.chance(seed, 1)) - 0.5, 0, Float(ColosseumMath.chance(seed, 2)) - 0.5) * gap * 0.42
        let step = columns > 1 ? min(gap * (columns < wide ? 1.35 : 1), 2 * half * 0.92 / Float(columns - 1)) : 0
        let x = (Float(column) - Float(columns - 1) / 2) * step + (row % 2 == 0 ? 0 : step * 0.4)
        let out = front + (back - front) * (Float(row) + 0.35) / Float(max(rows, 3))
        return RaidPlace(x, 0, max(front * 0.8, (max(0.2, out * out + 1.4 - x * x * 0.55)).squareRoot())) + off
    }

    /// Where one comes running in from.
    func gate(for seed: UInt64) -> RaidPlace {
        let side: Float = gate != 0 ? gate : (ColosseumMath.chance(seed, 5) < 0.5 ? -1 : 1)
        return RaidPlace(side * (half + 1.8), 0, line + 1.2 + Float(ColosseumMath.chance(seed, 6)))
    }
}
