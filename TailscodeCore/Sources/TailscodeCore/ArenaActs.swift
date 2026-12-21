import CodingAgentKit
import Foundation

/// One move a fighter makes, fixed when it starts: where it leaves from, where it hits, where it
/// ends and when. Where the fighter is at any instant is worked out from this alone, so a frame
/// asked for at any rate lands on the same motion.
struct ArenaAct: Sendable, Equatable {
    var move: ArenaMove
    var start: Double
    var duration: Double
    var from: ArenaPoint
    var to: ArenaPoint
    /// Where a melee move lands beside its rival, a bolt or a volley lands on it, a scout runs to.
    var aim: ArenaPoint
    var target: String?
    /// Which way the fighter faces through the move: `1` right, `-1` left.
    var facing: Double = 1
    /// What the move worked on, said beside the hit.
    var label: String?
    var seed: UInt64

    var end: Double { start + duration }

    /// The moments the move connects, as seconds after it starts.
    var hits: [Double] {
        switch move {
        case .strike: return [0.4, 0.62, 0.86]
        case .jab: return [0.32]
        case .cast: return [0.85]
        case .volley: return [0.7]
        default: return []
        }
    }

    static func duration(of move: ArenaMove) -> Double {
        switch move {
        case .strike: return 1.45
        case .jab: return 0.85
        case .cast: return 1.35
        case .scout: return 1.0
        case .volley: return 1.4
        case .summon: return 1.3
        case .rally: return 1.0
        case .flare: return 1.0
        case .backfire: return 0.9
        case .heal: return 1.4
        case .drop: return 0.7
        default: return 1
        }
    }

    /// The move a step's call maps to; a call that failed always backfires.
    static func move(for step: AgentStep) -> ArenaMove {
        if step.outcome == .failed { return .backfire }
        switch step.kind {
        case .fileEdit?, .fileWrite?: return .strike
        case .shell?: return .cast
        case .fileRead?, .fileSearch?: return .scout
        case .webSearch?, .webFetch?: return .volley
        case .subagent?, .workflow?: return .summon
        case .taskTracking?: return .rally
        case .skill?: return .flare
        case .question?, .other?, nil: return .jab
        }
    }

    /// What a step's move says beside its hit: an edit's lines, else the thing it worked on.
    static func label(for step: AgentStep) -> String? {
        if let added = step.added, let removed = step.removed, added + removed > 0 {
            return "+\(added) \u{2212}\(removed)"
        }
        return step.object
    }

    /// Where the fighter stands, how it is bent, and which way it faces `elapsed` seconds into the
    /// move, for a face `size` points across.
    func place(at elapsed: Double, size: Double) -> ArenaPlace {
        let u = max(0, min(duration, elapsed))
        let dir = facing
        switch move {
        case .patrol:
            return walk(u, size: size)
        case .strike, .jab:
            let (leave, back) = move == .strike ? (0.32, 1.08) : (0.25, 0.5)
            if u < leave {
                return ArenaPlace.arc(from, aim, k: u / leave, height: size * 0.6, facing: dir)
            }
            if u < back {
                var lunge = 0.0
                for hit in hits { lunge += bump(u, hit - 0.06, hit + 0.08) }
                var place = ArenaPlace(point: aim.offset(dir * size * 0.14 * lunge, 0), facing: dir)
                place.scaleX = 1 + 0.12 * lunge
                place.scaleY = 1 - 0.08 * lunge
                place.tilt = dir * 0.18 * lunge
                return place
            }
            let k = (u - back) / (duration - back)
            return ArenaPlace.arc(aim, to, k: k, height: size * 0.4, facing: dir)
        case .cast:
            let charge = ArenaMath.smooth(u / 0.55) * (1 - bump(u, 0.55, 0.62))
            let recoil = bump(u, 0.55, 0.78)
            var place = ArenaPlace(point: from.offset(-dir * size * 0.1 * recoil, 0), facing: dir)
            place.scaleX = 1 + 0.08 * charge
            place.scaleY = 1 - 0.12 * charge
            return place
        case .scout:
            return ArenaPlace.arc(from, to, k: u / duration, height: size * 0.5, facing: dir)
        case .volley:
            let lift = bump(u, 0.05, 0.45) * size * 0.35
            return ArenaPlace(point: from.offset(0, -lift), facing: dir)
        case .summon, .heal:
            let rise = sin(min(1, u / duration) * .pi) * size * 0.12
            return ArenaPlace(point: from.offset(0, -rise), facing: dir)
        case .rally:
            let k = min(1, u / 0.35)
            return ArenaPlace(point: from.offset(0, -4 * size * 0.25 * k * (1 - k)), facing: dir)
        case .flare:
            let squash = bump(u, 0, 0.3)
            var place = ArenaPlace(point: from, facing: dir)
            place.scaleX = 1 + 0.1 * squash
            place.scaleY = 1 - 0.14 * squash
            return place
        case .backfire:
            let k = ArenaMath.smooth(u / 0.35)
            var place = ArenaPlace.arc(from, to, k: k, height: size * 0.2, facing: dir)
            place.tilt = -dir * 0.35 * sin(u * 18) * max(0, 1 - u / duration)
            return place
        case .drop:
            if u < 0.5 {
                let k = u / 0.5
                return ArenaPlace(point: ArenaPoint.mix(from, to, k * k), facing: dir)
            }
            let squash = bump(u, 0.5, 0.7)
            var place = ArenaPlace(point: to, facing: dir)
            place.scaleX = 1 + 0.18 * squash
            place.scaleY = 1 - 0.2 * squash
            return place
        default:
            return ArenaPlace(point: from, facing: dir)
        }
    }

    /// A walk across a ledge, in small hops, or a jump when the ledge changes.
    private func walk(_ u: Double, size: Double) -> ArenaPlace {
        let travel = max(0.001, duration)
        let k = ArenaMath.smooth(u / travel)
        let facing: Double = abs(to.x - from.x) > 1 ? (to.x > from.x ? 1 : -1) : self.facing
        if abs(from.y - to.y) > 1 {
            return ArenaPlace.arc(from, to, k: k, height: size * 0.9 + max(0, from.y - to.y) * 0.5, facing: facing)
        }
        let distance = abs(to.x - from.x)
        guard distance > 1 else { return ArenaPlace(point: from, facing: facing) }
        let steps = max(1, (distance / (size * 0.45)).rounded())
        let hop = abs(sin(.pi * steps * k))
        var place = ArenaPlace(point: ArenaPoint.mix(from, to, k).offset(0, -hop * size * 0.1), facing: facing)
        place.scaleY = 1 - 0.05 * (1 - hop)
        place.scaleX = 1 + 0.04 * (1 - hop)
        return place
    }

    private func bump(_ u: Double, _ a: Double, _ b: Double) -> Double {
        guard u > a, u < b else { return 0 }
        return sin((u - a) / (b - a) * .pi)
    }
}

/// Where a fighter is drawn and how it is bent at one instant.
struct ArenaPlace: Sendable, Equatable {
    var point: ArenaPoint
    var facing: Double
    var scaleX = 1.0
    var scaleY = 1.0
    var tilt = 0.0

    init(point: ArenaPoint, facing: Double) {
        self.point = point
        self.facing = facing
    }

    /// A jump from `a` to `b` reaching `height` above the higher end, stretched going up and
    /// squashed as it lands.
    static func arc(_ a: ArenaPoint, _ b: ArenaPoint, k: Double, height: Double, facing: Double) -> ArenaPlace {
        let q = max(0, min(1, k))
        let x = a.x + (b.x - a.x) * q
        let y = a.y + (b.y - a.y) * q - 4 * height * q * (1 - q)
        var place = ArenaPlace(point: ArenaPoint(x: x, y: y), facing: facing)
        let stretch = sin(q * .pi) * 0.12
        place.scaleX = 1 - stretch * 0.6
        place.scaleY = 1 + stretch
        return place
    }
}

enum ArenaMath {
    static func smooth(_ x: Double) -> Double {
        let v = min(1, max(0, x))
        return v * v * (3 - 2 * v)
    }

    static func unit(_ seed: UInt64, _ key: UInt64) -> Double {
        FaceScene.unit(seed, key, 0x5EED)
    }

    static func seed(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }

    /// `1` at `start`, falling to `0` over `length`, and `0` before it.
    static func fade(_ t: Double, from start: Double, over length: Double) -> Double {
        guard t >= start else { return 0 }
        return max(0, 1 - (t - start) / length)
    }
}
