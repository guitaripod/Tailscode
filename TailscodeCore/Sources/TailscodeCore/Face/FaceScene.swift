import Foundation

/// Everything a rig reads to pose a face at one instant: the time on the face's own clock, how far
/// it is into each pose, its seed, and the clocks that run at a pose's pace.
struct FaceScene: Sendable {
    let t: Double
    let weights: PoseWeights
    let seed: UInt64
    /// Beats run so far at the poses' tempos, the clock pieces and warps move to.
    let beat: Double
    /// How long the face has been done, for a celebration that ends.
    let doneAge: Double
    /// The level of power it stands at, none at rest and between two while it climbs, for a character with a light in it.
    var level = 0.0
    /// How much a finished face still celebrates: all of it for its first few seconds of being
    /// done, then none, so a list of finished agents rests content instead of bouncing for ever.
    var glee: Double { 1 - FaceScene.smooth((doneAge - FaceScene.celebration) / 0.8) }

    /// How long a face celebrates once it is done: three hops.
    static let celebration = 4.8

    func w(_ pose: FacePose) -> Double { weights[pose] }

    /// The latest of a run of moments about `every` seconds apart, each at its own seeded place in
    /// its window, so a blink or a glance comes when it comes without anything being kept.
    func event(_ key: UInt64, every: Double) -> FaceEvent {
        let window = floor(t / every)
        var index = Int(window)
        var start = Double(index) * every + FaceScene.unit(seed, key, UInt64(bitPattern: Int64(index))) * every * 0.85
        if start > t {
            index -= 1
            start = Double(index) * every + FaceScene.unit(seed, key, UInt64(bitPattern: Int64(index))) * every * 0.85
        }
        return FaceEvent(index: index, age: t - start, seed: seed, key: key)
    }

    /// How shut the eyes are, `0` open to `1` shut, now and then twice in a row.
    func blink() -> Double {
        let e = event(1, every: 3.6)
        var b = FaceScene.blinkShape(e.age)
        if e.r(0) < 0.22 { b = max(b, FaceScene.blinkShape(e.age - 0.27)) }
        return b
    }

    /// Where the eyes are looking, darting from one seeded spot to the next, a third of the time at
    /// the person.
    func glance(_ key: UInt64 = 2, every: Double = 1.6) -> (x: Double, y: Double) {
        let e = event(key, every: every)
        func spot(_ a: Double, _ b: Double) -> (Double, Double) {
            b < 0.35 ? (0, 0) : (a * 2 - 1, FaceScene.unitOf(a, b) * 1.2 - 0.75)
        }
        let from = spot(e.previous(0), e.previous(1)), to = spot(e.r(0), e.r(1))
        let k = FaceScene.smooth(e.age / 0.09)
        return (from.0 + (to.0 - from.0) * k, from.1 + (to.1 - from.1) * k)
    }

    static func blinkShape(_ age: Double) -> Double {
        guard age >= 0, age <= 0.2 else { return 0 }
        let v = age / 0.2
        return v < 0.35 ? smooth(v / 0.35) : 1 - smooth((v - 0.35) / 0.65)
    }

    static func smooth(_ x: Double) -> Double {
        let v = min(1, max(0, x))
        return v * v * (3 - 2 * v)
    }

    /// `1` between `a` and `b`, eased in and out over `edge`.
    static func bump(_ t: Double, _ a: Double, _ b: Double, _ edge: Double = 0.25) -> Double {
        guard t >= a, t <= b else { return 0 }
        return smooth(min((t - a) / edge, (b - t) / edge, 1))
    }

    /// A hop through its cycle `p` (`0..<1`) to `height`: a crouch, a stretch into the air, and a
    /// squash on landing, as the lift and the squash to apply.
    static func hop(_ p: Double, _ height: Double) -> (y: Double, sx: Double, sy: Double) {
        guard p >= 0, p < 1 else { return (0, 1, 1) }
        if p < 0.2 {
            let k = sin(p / 0.2 * .pi)
            return (0, 1 + 0.07 * k, 1 - 0.09 * k)
        }
        if p < 0.72 {
            let q = (p - 0.2) / 0.52
            let stretch = 0.08 * abs(2 * q - 1)
            return (-height * 4 * q * (1 - q), 1 - stretch * 0.6, 1 + stretch)
        }
        let q = (p - 0.72) / 0.28
        let k = sin(q * .pi) * (1 - q * 0.4)
        return (0, 1 + 0.09 * k, 1 - 0.11 * k)
    }

    static func unit(_ seed: UInt64, _ key: UInt64, _ index: UInt64) -> Double {
        var z = seed &+ key &* 0x9E37_79B9_7F4A_7C15 &+ index &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }

    static func unitOf(_ a: Double, _ b: Double) -> Double {
        unit(UInt64(a * 1e9), UInt64(b * 1e9), 7)
    }
}

/// One seeded moment: which it is, how long ago it began, and the numbers it drew.
struct FaceEvent: Sendable {
    let index: Int
    let age: Double
    let seed: UInt64
    let key: UInt64

    func r(_ n: UInt64) -> Double { FaceScene.unit(seed &+ n &* 7919, key &+ 101, UInt64(bitPattern: Int64(index))) }
    func previous(_ n: UInt64) -> Double {
        FaceScene.unit(seed &+ n &* 7919, key &+ 101, UInt64(bitPattern: Int64(index - 1)))
    }
}

/// How far a face is into each pose, held in one register: a face is posed many times a second, and
/// nothing about that is worth asking for memory.
struct PoseWeights: Sendable, Equatable {
    var all = SIMD8<Double>()

    init() {}

    /// Wholly in one pose.
    init(_ pose: FacePose) { all[pose.rawValue] = 1 }

    subscript(pose: FacePose) -> Double { all[pose.rawValue] }

    var total: Double { all.sum() }

    /// The same, adding up to one.
    var shares: PoseWeights {
        var shares = self
        shares.all /= total
        return shares
    }

    /// Eases toward `pose` alone by `ease` of the way.
    mutating func lean(toward pose: FacePose, by ease: Double) { all += (PoseWeights(pose).all - all) * ease }
}

/// A set of named dials a rig poses with, mixed across poses by how far the face is into each. Every
/// one of them is a stored `Double` and it has nothing else, so a set is a row of numbers and is
/// mixed as one.
protocol FaceDials: BitwiseCopyable {
    init()
}

extension FaceDials {
    /// How many dials there are.
    static var count: Int { MemoryLayout<Self>.size / MemoryLayout<Double>.size }

    /// Every dial at nought, for a sum to begin from.
    static var none: Self {
        var none = Self()
        none.each { _, _ in 0 }
        return none
    }

    /// Sets every dial to what `value` makes of its place in the row and what it says now.
    mutating func each(_ value: (Int, Double) -> Double) {
        withUnsafeMutableBytes(of: &self) { bytes in
            let row = bytes.bindMemory(to: Double.self)
            for place in row.indices { row[place] = value(place, row[place]) }
        }
    }

    /// Adds `share` of what `other` says to every dial.
    mutating func add(_ other: Self, _ share: Double) {
        withUnsafeBytes(of: other) { bytes in
            let row = bytes.bindMemory(to: Double.self)
            each { $1 + row[$0] * share }
        }
    }
}

extension FaceDials {
    /// What `pose` says, with a finished face's celebration settling into rest as its glee runs
    /// out, its eyes left smiling where it has `happy` eyes.
    static func settled(
        _ pose: FacePose, scene: FaceScene, happy: ((inout Self) -> Void)?, _ one: (FacePose) -> Self
    ) -> Self {
        guard pose == .done, scene.glee < 1 else { return one(pose) }
        var rest = one(.idle)
        happy?(&rest)
        guard scene.glee > 0 else { return rest }
        var mixed = none
        mixed.add(one(.done), scene.glee)
        mixed.add(rest, 1 - scene.glee)
        return mixed
    }
}

extension FaceScene {
    /// Mixes what `pose` says for every pose the face is any way into.
    func mix<D: FaceDials>(_ pose: (FacePose) -> D) -> D {
        var mixed = D.none, total = 0.0
        for index in 0..<FacePose.count {
            guard let one = FacePose(rawValue: index), w(one) > 0.002 else { continue }
            mixed.add(pose(one), w(one))
            total += w(one)
        }
        guard total > 0 else { return D() }
        mixed.each { $1 / total }
        return mixed
    }
}
