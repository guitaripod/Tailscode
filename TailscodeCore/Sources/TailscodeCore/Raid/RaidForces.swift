import CodingAgentKit
import Foundation

/// A session that is part of the army, and which place it has in it.
struct RaidMuster: Sendable, Equatable {
    var slot: Int
    var tile: WallTile
}

/// What a hero is in the middle of.
struct RaidAct: Sendable, Equatable {
    enum Move: Sendable, Equatable {
        /// On guard, and doing no more than breathing.
        case ready
        /// Runs in, cuts as often as `lands` says, and is back.
        case dash
        /// Lets something fly from where it stands.
        case shoot
        /// Holds its power for a call that is still out.
        case chant
        /// What it held comes down.
        case release
        /// Everything it has at once.
        case finisher
        /// It gets its strength back.
        case mend
    }

    var move: Move = .ready
    /// The call it stands for, and what kind that is; nil for a blow that is only struck because words
    /// are coming in.
    var step: String?
    var call: ColosseumMove = .rest
    var spell: ColosseumSpell = .bolt
    var gear: ColosseumGear = .sword
    var element: RaidElement = .thunder
    var begins = -99.0
    var lands: [Double] = []
    var ends = -99.0
    var seed: UInt64 = 0
    /// Where on the ground it strikes from.
    var spot = RaidPlace()

    /// How far through it is, `0...1`; held things stay at nothing.
    func share(at time: Double) -> Double { ends > begins && ends.isFinite ? ColosseumMath.unit((time - begins) / (ends - begins)) : 0 }
}

/// One session in the army.
struct RaidHero: Sendable {
    let id: String
    let seed: UInt64
    var slot: Int
    @ColosseumBoxed var tile: WallTile
    @ColosseumBoxed var guise: ColosseumGuise
    var stance: ColosseumStance
    var stanceSince: Double
    var known: [String: AgentOutcome]
    var queue: [ColosseumOrder] = []
    var act = RaidAct()
    var motion: FaceMotion
    /// How far round the wheel its colours are turned, for whoever wears the face that another one has.
    var dye: Float = 0
    var joined: Double
    var leaving: Double?
    var health: ColosseumEase?
    /// Where it stands, where it came from and since when it has been on its way.
    var place: RaidPlace
    var from: RaidPlace
    var moved: Double
    /// When a boss's blow last landed on it, which is a call that failed.
    var hurt = -99.0
    /// When it last got its strength back.
    var mended = -99.0
    /// How it goes where it is held to no place in a line, which then says where it is; nil where it is.
    var gait: RaidGait?
    private var counter: UInt64 = 0

    init(_ muster: RaidMuster, guise: ColosseumGuise, at place: RaidPlace, from: RaidPlace, _ time: Double) {
        id = muster.tile.id
        seed = ColosseumMath.seed(muster.tile.id)
        slot = muster.slot
        tile = muster.tile
        self.guise = guise
        stance = ColosseumStance(muster.tile.state)
        stanceSince = time
        known = Dictionary(muster.tile.steps.filter { $0.outcome != .running }.map { ($0.id, $0.outcome) }, uniquingKeysWith: { first, _ in first })
        motion = FaceMotion(seed: muster.tile.sessionID, area: .arena, bare: true)
        joined = time
        health = muster.tile.contextShare.map { ColosseumEase(1 - $0) }
        self.place = place
        self.from = from
        moved = time
    }

    mutating func nextSeed() -> UInt64 {
        counter &+= 1
        return seed &+ counter &* 0x9E37_79B9_7F4A_7C15
    }

    /// How hard it hits, by what it thinks with.
    var might: Double { 1 + Double(guise.heft) * 0.14 + (guise.power ? 0.2 : 0) }

    /// Whether its session is getting anything done.
    var isBusy: Bool { stance == .fighting || stance == .meditating || stance == .tending }

    /// The element its blows are made of, which is only how they look: the maker's own colour, nearest.
    var element: RaidElement {
        let c = guise.glow
        if guise.power { return .light }
        if c.x > 0.75, c.y > 0.62, c.z > 0.5 { return .light }
        if c.x > c.y, c.x > c.z { return c.z > c.y * 1.25 ? .dark : .fire }
        if c.z >= c.y { return c.y > 0.55 ? .ice : .thunder }
        return .wind
    }

    static let walks = 0.55

    /// Where its feet are on their way to its place, `0...1` of it done.
    func spot(at time: Double) -> (place: RaidPlace, share: Double) {
        let k = ColosseumMath.unit((time - moved) / Self.walks)
        return (.mix(from, place, Float(ColosseumMath.smooth(k))), k)
    }
}

/// One of the sub-agents, as a soldier behind the session that sent for it.
struct RaidSoldier: Sendable, Equatable {
    enum Arm: Int, Sendable, CaseIterable { case footman, lancer, mage, archer }

    var id: String
    var seed: UInt64
    var hero: String
    var arm: Arm
    var tint: SIMD3<Float>
    /// Whether anything has come from it lately.
    var isAwake: Bool
    var place: RaidPlace
    var from: RaidPlace
    var moved: Double
    var since: Double
    var leaving: Double?

    static let walks = 0.7

    /// Whether a worker is one of these: a sub-agent that is not through yet.
    static func serves(_ worker: WallWorker) -> Bool { worker.kind != .background && !worker.state.isFinished }

    func spot(at time: Double) -> (place: RaidPlace, share: Double) {
        let k = ColosseumMath.unit((time - moved) / Self.walks)
        return (.mix(from, place, Float(ColosseumMath.smooth(k))), k)
    }

    /// Whether it strikes where it stands or from afar.
    var isNear: Bool { arm == .footman || arm == .lancer }
}

/// All of one hero's soldiers striking on one beat.
struct RaidVolley: Sendable, Equatable {
    var hero: String
    var begins: Double
    var lands: Double
    var seed: UInt64
}

/// Something of the army's on its way to the boss, and what it does there.
struct RaidStrike: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case cut, bolt, arrows, orb, meteor, pillar, beam, scan, finisher
    }

    var kind: Kind
    var element: RaidElement
    var begins: Double
    var lands: Double
    var from: RaidPlace
    var to: RaidPlace
    var tint: SIMD3<Float>
    /// What it takes, before what a broken boss doubles; nothing for one that only shows.
    var amount: Double
    /// How heavy it is to look at and to hear, `0...1`.
    var weight: Double
    var seed: UInt64
    /// What was taken once it had landed.
    var took: Double?
    var isGreat = false
}

/// A blow of the boss's: when its name appears, when it lands and what it does.
struct RaidCast: Sendable, Equatable {
    var attack: RaidAttack
    var begins: Double
    var lands: [Double]
    var ends: Double
    var seed: UInt64
    /// Where it comes down.
    var spots: [RaidPlace]
    /// How large each of those is.
    var radius: Float

    func share(at time: Double) -> Double { ColosseumMath.unit((time - begins) / max(0.01, (lands.first ?? ends) - begins)) }
}

/// Something that throws soldiers about.
struct RaidKnock: Sendable, Equatable {
    var time: Double
    var at: RaidPlace
    var radius: Float
    var force: Float
    /// Straight out of the pit rather than away from its middle.
    var isPush = false
}

/// What the army got done while a boss stood, all of it counted and none of it made up.
struct RaidSpoils: Sendable, Equatable {
    var calls = 0
    var files = 0
    var commands = 0
    var turns = 0
    /// The most hands there were at once: sessions and their sub-agents.
    var hands = 0
    var seconds = 0.0
}
