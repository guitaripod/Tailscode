import CodingAgentKit
import Foundation

/// What a fighter is at. Every one of them but resting stands for something its agent really did.
enum ColosseumMove: Sendable, Equatable {
    case rest
    /// An edit or a write: it leaps at a rival and cuts as often as the change was long.
    case strike
    /// A command: power gathered in a staff for as long as it runs, let go when it comes back.
    case cast
    /// A read or a search: a lens swept over the ground.
    case scan
    /// The web asked for something: a globe that calls a comet down.
    case call
    /// A helper sent for: a horn, and the gate it comes through.
    case summon
    /// The plan written over: a stone hammered on to the monument.
    case build
    /// A skill read up on: a tome.
    case study
    /// Any other call: one blow with the fist.
    case jab
    /// A call that failed: it goes off in the agent's own hands.
    case backfire
    /// The conversation was compacted: its strength comes back.
    case heal
    /// First seen: it comes down out of the sky.
    case arrive
    /// Called home, or to an island that was moved.
    case leap

    /// The move a step's call is told by.
    init(_ step: AgentStep) {
        switch step.kind {
        case .fileEdit?, .fileWrite?: self = .strike
        case .shell?: self = .cast
        case .fileRead?, .fileSearch?: self = .scan
        case .webSearch?, .webFetch?: self = .call
        case .subagent?, .workflow?: self = .summon
        case .taskTracking?: self = .build
        case .skill?: self = .study
        case .question?, .other?, nil: self = .jab
        }
    }

    /// How long it gathers itself before the call it stands for shows as running.
    var windup: Double {
        switch self {
        case .strike: return 0.38
        case .cast, .summon: return 0.45
        case .call: return 0.40
        case .scan, .build, .study: return 0.30
        case .jab: return 0.22
        case .rest, .backfire, .heal, .arrive, .leap: return 0
        }
    }

    /// What it holds.
    var gear: ColosseumGear? {
        switch self {
        case .strike: return .sword
        case .cast: return .staff
        case .scan: return .lens
        case .call: return .globe
        case .summon: return .horn
        case .build: return .hammer
        case .study: return .tome
        case .jab: return .glove
        case .rest, .backfire, .heal, .arrive, .leap: return nil
        }
    }

    var isCall: Bool { gear != nil }
}

/// The things a fighter works with, numbered as their shader names them.
enum ColosseumGear: Int, Sendable, Equatable {
    case sword = 0, staff, hammer, lens, horn, tome, globe, glove

    /// Width and height, in the fighter's own.
    var size: (width: Double, height: Double) {
        switch self {
        case .sword: return (0.40, 0.84)
        case .staff: return (0.40, 1.06)
        case .hammer: return (0.62, 0.86)
        case .lens: return (0.46, 0.70)
        case .horn: return (0.60, 0.56)
        case .tome: return (0.62, 0.50)
        case .globe: return (0.52, 0.52)
        case .glove: return (0.27, 0.27)
        }
    }

    /// How far up from its foot it is held.
    var grip: Double {
        switch self {
        case .sword: return 0.12
        case .staff: return 0.36
        case .hammer: return 0.22
        case .lens: return 0.14
        case .horn: return 0.30
        case .tome, .globe, .glove: return 0.5
        }
    }
}

/// What kind of command a cast is, which its blow is told by.
enum ColosseumSpell: Sendable, Equatable {
    case bolt
    /// Tests: the rival is tried by fire.
    case trial
    /// A build: the ground is struck.
    case quake
    /// A commit, a push, a release: it goes up into the sky.
    case launch

    init(_ step: AgentStep) {
        let words = (step.words + " " + (step.object ?? "")).lowercased()
        func has(_ needles: [String]) -> Bool { needles.contains { words.contains($0) } }
        if has(["git push", "git commit", "git tag", "gh release", "gh pr", "deploy", "publish"]) {
            self = .launch
        } else if has(["test", "pytest", "vitest", "jest", "spec", "lint", "check"]) {
            self = .trial
        } else if has(["build", "make", "cargo", "xcodebuild", "compile", "install", "docker"]) {
            self = .quake
        } else {
            self = .bolt
        }
    }
}

/// A jump from one place to another through one highest point, in the curve anything thrown takes.
struct ColosseumFlight: Sendable, Equatable {
    var from: ColosseumPoint
    var to: ColosseumPoint
    /// The highest it gets.
    var apex: Double
    /// Whether it goes from one row of islands to another, passing behind the ones between.
    var crosses: Bool

    var rise: Double { max(0.01, from.y - apex).squareRoot() }
    var fall: Double { max(0.01, to.y - apex).squareRoot() }
    /// When, `0...1`, it is highest.
    var crest: Double { rise / (rise + fall) }

    func at(_ k: Double) -> ColosseumPoint {
        let q = ColosseumMath.unit(k)
        let speed = rise + fall
        let off = q - crest
        return ColosseumPoint(x: from.x + (to.x - from.x) * q, y: apex + speed * speed * off * off)
    }

    /// Whether it is behind the islands then: on the way up to a higher one until it is over it, on
    /// the way down to a lower one from when it starts to fall.
    func isBehind(_ k: Double) -> Bool {
        guard crosses, k > 0, k < 1 else { return false }
        return to.y < from.y ? k < crest : k > crest
    }
}

/// Where a fighter stands and how it is bent at one moment, its feet being the point.
struct ColosseumPlace: Sendable, Equatable {
    var point: ColosseumPoint
    var facing: Double
    var wide = 1.0
    var tall = 1.0
    var tilt = 0.0
    var behind = false
    /// How fast it flies, `0` standing to `1`.
    var rush = 0.0
    /// The way it flies.
    var course = 0.0

    init(_ point: ColosseumPoint, facing: Double) {
        self.point = point
        self.facing = facing
    }

    init(_ flight: ColosseumFlight, _ k: Double, facing: Double) {
        let q = ColosseumMath.unit(k)
        point = flight.at(q)
        self.facing = facing
        let next = flight.at(q + 0.02), last = flight.at(q - 0.02)
        course = atan2(next.y - last.y, next.x - last.x)
        let air = sin(q * .pi)
        rush = air
        tall = 1 + 0.12 * air
        wide = 1 - 0.07 * air
        tilt = facing * 0.34 * air
        behind = flight.isBehind(q)
    }
}

/// One move, fixed when it begins: where from, at whom, and when. It has three parts: it gathers
/// itself, it holds for as long as the call it stands for is still out, and it lands when the answer
/// is back. Where the fighter is at any moment follows from this alone, so the fight is the same
/// fight at any frame rate.
struct ColosseumAct: Sendable, Equatable {
    enum Phase: Sendable, Equatable {
        /// `0...1` of the way gathered.
        case windup(Double)
        /// Seconds held.
        case hold(Double)
        /// Seconds since it was let go.
        case finish(Double)
    }

    var move: ColosseumMove
    var start: Double
    var windup: Double
    /// When it is let go; nil while its call is still out.
    var release: Double?
    /// When it is put aside for a newer call without having landed.
    var yields: Double?
    var from: ColosseumPoint
    var home: ColosseumPoint
    /// Where it lands beside its rival, or whom it aims at.
    var aim: ColosseumPoint
    /// The island aimed at; nil for its own monument.
    var target: Int?
    /// Whether what it throws passes behind the islands on its way: somebody is in between, or they
    /// stand in different rows.
    var passesBehind = false
    var facing: Double
    var out: ColosseumFlight?
    var back: ColosseumFlight?
    var flightTime = 0.34
    var blows = 1
    var spell = ColosseumSpell.bolt
    var step: String?
    var label: [ColosseumSaying] = []
    var seed: UInt64
    var size: Double
    /// Held bolts already thrown.
    var pulses = 0

    static let pulseEvery = 2.4

    /// Where the tip of what it holds is while power gathers in it.
    var hand: ColosseumPoint { home.offset(facing * size * 0.50, -size * 0.92) }

    /// How a staff is turned to point at whom it aims at: nothing straight up, a quarter turn level.
    var slant: Double {
        guard spell != .launch else { return 0.12 }
        return ColosseumMath.clamp(.pi / 2 - 0.2 + atan2(aim.y - hand.y, max(1, abs(aim.x - hand.x))), 0.12, 2.3)
    }

    /// Whether whoever does it is in the air on the way to its rival or back.
    func leaps(at time: Double) -> Bool {
        guard move == .strike || move == .jab, case .finish(let gone) = phase(at: time) else { return false }
        return gone < finish
    }

    var isHeld: Bool { release == nil && yields == nil && move.isCall }

    var finish: Double {
        switch move {
        case .strike, .jab: return flightTime * 2 + Self.blow * Double(blows) + 0.18
        case .cast: return 1.0
        case .scan, .study: return 0.80
        case .call: return 1.15
        case .summon: return 0.90
        case .build: return 1.0
        case .backfire: return 1.05
        case .heal: return 1.7
        case .arrive: return 1.0
        case .leap: return flightTime + 0.16
        case .rest: return 0
        }
    }

    static let blow = 0.21

    var end: Double {
        if let yields { return yields }
        if let release { return release + finish }
        return move == .rest || move.isCall ? .infinity : start + finish
    }

    func phase(at time: Double) -> Phase {
        if let release, time >= release { return .finish(time - release) }
        let u = time - start
        if move.isCall {
            return u < windup ? .windup(ColosseumMath.unit(u / max(0.001, windup))) : .hold(u - windup)
        }
        return .finish(max(0, u))
    }

    /// When each blow lands, in seconds after it was let go.
    var hits: [Double] {
        switch move {
        case .strike, .jab: return (0..<blows).map { flightTime + 0.06 + Self.blow * Double($0) }
        case .cast: return spell == .launch ? [] : [0.24, 0.42, 0.60]
        case .call: return [0.62]
        case .build: return [0.44]
        default: return []
        }
    }

    /// How far on its way home from a rival it is at `time`: under nothing while it is still there.
    func homeward(at time: Double) -> Double? {
        guard move == .strike || move == .jab, let release else { return nil }
        return (time - release - flightTime - Self.blow * Double(blows) - 0.10) / flightTime
    }

    /// Takes its island's ground for `way` further down than it was, its own end of any flight with it.
    mutating func settle(by way: Double) {
        home.y += way
        back?.to.y += way
        switch move {
        case .leap, .arrive: out?.to.y += way
        default:
            from.y += way
            out?.from.y += way
        }
        guard target == nil, move.isCall else { return }
        aim.y += way
        out?.to.y += way
        out?.apex += way
        back?.from.y += way
        back?.apex += way
    }

    /// How much of the way its island's ground goes it is taken along at `time`: all while its feet
    /// are on it, none beside a rival, and in the air as much as it is still, or already, home.
    func carried(at time: Double) -> Double {
        switch move {
        case .strike, .jab:
            guard target != nil, let release, time >= release else { return 1 }
            guard time >= release + flightTime else { return 1 - (time - release) / flightTime }
            return ColosseumMath.unit(homeward(at: time) ?? 1)
        case .leap: return ColosseumMath.unit((time - start) / flightTime)
        case .arrive: return pow(ColosseumMath.unit((time - start) / Self.fall), 2)
        default: return 1
        }
    }

    /// How long one takes to come down out of the sky.
    private static let fall = 0.44

    /// How hard it swings at `time`: `0` drawn back, `1` through, and which way it is going.
    func swing(at f: Double) -> (index: Int, share: Double)? {
        guard move == .strike || move == .jab else { return nil }
        let u = f - flightTime
        guard u >= -0.02, u < Self.blow * Double(blows) + 0.10 else { return nil }
        let index = min(blows - 1, max(0, Int(u / Self.blow)))
        return (index, ColosseumMath.unit((u - Double(index) * Self.blow) / 0.13))
    }

    func place(at time: Double) -> ColosseumPlace {
        var place = ColosseumPlace(from, facing: facing)
        let s = size
        switch move {
        case .rest:
            return place
        case .strike, .jab:
            switch phase(at: time) {
            case .windup(let k): crouch(&place, ColosseumMath.smooth(k))
            case .hold(let h): crouch(&place, 1 - 0.12 * sin(h * 5))
            case .finish(let f): place = assault(f)
            }
        case .cast:
            switch phase(at: time) {
            case .windup(let k):
                place.tall = 1 - 0.07 * sin(k * .pi)
            case .hold(let h):
                place.point.y -= s * 0.035 * (1 - cos(h * 2.6))
                place.tilt = -facing * 0.05
            case .finish(let f):
                let thrust = ColosseumMath.bump(f, 0, 0.75)
                place.point.x -= facing * s * 0.10 * ColosseumMath.bump(f, 0.10, 0.80)
                place.tilt = facing * 0.15 * thrust
                place.wide = 1 + 0.07 * thrust
                place.tall = 1 - 0.06 * thrust
            }
        case .scan:
            switch phase(at: time) {
            case .windup(let k): place.tilt = facing * 0.12 * ColosseumMath.smooth(k)
            case .hold(let h):
                place.tilt = facing * (0.12 + 0.04 * sin(h * 2.2))
                place.point.x += facing * s * 0.06 * sin(h * 1.1)
            case .finish(let f):
                place.tilt = facing * 0.12 * (1 - ColosseumMath.smooth(f / 0.5))
                place.point.y -= s * 0.12 * ColosseumMath.bump(f, 0.25, 0.65)
            }
        case .call:
            switch phase(at: time) {
            case .windup(let k): place.tall = 1 + 0.05 * k
            case .hold(let h): place.point.y -= s * 0.05 * abs(sin(h * 2.4))
            case .finish(let f):
                place.point.y -= s * 0.22 * ColosseumMath.bump(f, 0, 0.42)
                place.tilt = facing * 0.18 * ColosseumMath.bump(f, 0.30, 0.95)
            }
        case .summon:
            switch phase(at: time) {
            case .windup(let k): place.tilt = -facing * 0.16 * ColosseumMath.smooth(k)
            case .hold(let h): place.tilt = -facing * 0.05 * (1 + sin(h * 1.7))
            case .finish(let f):
                place.tilt = -facing * 0.18 * ColosseumMath.bump(f, 0, 0.7)
                place.tall = 1 + 0.06 * ColosseumMath.bump(f, 0, 0.5)
            }
        case .build:
            switch phase(at: time) {
            case .windup(let k): place.tilt = -facing * 0.14 * ColosseumMath.smooth(k)
            case .hold: place.tilt = -facing * 0.14
            case .finish(let f):
                place.point.y -= s * 0.42 * ColosseumMath.bump(f, 0.04, 0.46)
                let land = ColosseumMath.bump(f, 0.42, 0.66)
                place.tilt = facing * (0.20 * ColosseumMath.bump(f, 0.30, 0.80) - 0.14 * (1 - ColosseumMath.unit(f / 0.1)))
                place.tall = 1 - 0.14 * land
                place.wide = 1 + 0.12 * land
            }
        case .study:
            switch phase(at: time) {
            case .windup(let k): place.point.y -= s * 0.08 * ColosseumMath.smooth(k)
            case .hold(let h): place.point.y -= s * (0.08 + 0.03 * sin(h * 2.2))
            case .finish(let f): place.point.y -= s * 0.08 * (1 - ColosseumMath.smooth(f / 0.7)) + s * 0.10 * ColosseumMath.bump(f, 0, 0.5)
            }
        case .backfire:
            let f = max(0, time - start)
            let away = ColosseumMath.easeOut(f / 0.30) * (1 - ColosseumMath.smooth((f - 0.55) / 0.45))
            place.point.x -= facing * s * 0.42 * away
            place.point.y -= s * 0.34 * ColosseumMath.bump(f, 0, 0.34)
            place.tilt = -facing * (0.62 * ColosseumMath.bump(f, 0, 0.62) + 0.10 * sin(f * 22) * max(0, 1 - f))
        case .heal:
            let f = max(0, time - start)
            place.point.y -= s * 0.16 * sin(ColosseumMath.unit(f / finish) * .pi)
        case .arrive:
            place = landing(max(-1, time - start))
        case .leap:
            guard let out else { return place }
            let f = max(0, time - start)
            place = ColosseumPlace(out, f / flightTime, facing: facing)
            settle(&place, f - flightTime)
        }
        return place
    }

    private func crouch(_ place: inout ColosseumPlace, _ k: Double) {
        place.point.x -= facing * size * 0.07 * k
        place.tall = 1 - 0.11 * k
        place.wide = 1 + 0.08 * k
        place.tilt = facing * 0.07 * k
    }

    /// Out to the rival, the blows, and home again.
    private func assault(_ f: Double) -> ColosseumPlace {
        guard let out, let back else { return ColosseumPlace(from, facing: facing) }
        if f < flightTime { return ColosseumPlace(out, f / flightTime, facing: facing) }
        let stay = Self.blow * Double(blows) + 0.10
        let u = f - flightTime
        if u < stay {
            var place = ColosseumPlace(aim, facing: facing)
            let lunge = hits.reduce(0) { max($0, ColosseumMath.bump(f, $1 - 0.07, $1 + 0.11)) }
            place.point.x += facing * size * 0.12 * lunge
            place.wide = 1 + 0.10 * lunge
            place.tall = 1 - 0.06 * lunge
            place.tilt = facing * 0.20 * lunge
            return place
        }
        var place = ColosseumPlace(back, (u - stay) / flightTime, facing: facing)
        if place.rush > 0 { place.tilt = -facing * 0.22 * place.rush }
        settle(&place, u - stay - flightTime)
        return place
    }

    private func landing(_ f: Double) -> ColosseumPlace {
        guard let out else { return ColosseumPlace(home, facing: facing) }
        let fall = Self.fall
        var place = ColosseumPlace(home, facing: facing)
        if f < fall {
            let k = max(0, f) / fall
            place.point = ColosseumPoint(x: home.x, y: out.from.y + (home.y - out.from.y) * k * k)
            place.tall = 1.10
            place.wide = 0.95
            place.rush = 1
            place.course = .pi / 2
            return place
        }
        settle(&place, f - fall)
        return place
    }

    /// The squash of a landing, `f` seconds after it.
    private func settle(_ place: inout ColosseumPlace, _ f: Double) {
        guard f >= 0 else { return }
        let squash = ColosseumMath.bump(f, -0.02, 0.18)
        place.tall = 1 - 0.18 * squash
        place.wide = 1 + 0.15 * squash
        place.rush = 0
    }
}
