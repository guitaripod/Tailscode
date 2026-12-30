import CodingAgentKit
import Foundation

/// How one that is held to no place in a line goes: where it is, which way it looks, and what running does to it.
struct RaidGait: Sendable, Equatable {
    var at = RaidPlace()
    var speed = RaidPlace()
    var facing: Float = 1
    /// How many hops it has done.
    var stride: Float = 0
    var up: Float = 0
    var tilt: Float = 0
    /// How much taller it is than it stands, for the push before a hop and the give after it.
    var stretch: Float = 1
}

/// One agent in the hunt: what it is at, kept as the raid keeps it, and how it runs.
struct HuntAgent: Sendable {
    /// On its way through the air: out of the tiger's reach, back from a blow of its own, or thrown.
    struct Slip: Sendable, Equatable {
        var from: RaidPlace
        var to: RaidPlace
        var begins: Double
        var ends: Double
        var high: Float
        /// Whether it goes round behind the tiger, which nobody may stand in the way of.
        var isPast = false
    }

    var hero: RaidHero
    var gait = RaidGait()
    var slip: Slip?
    /// When it last turned round, and before when it strikes no blow that no call asks for.
    var turned = -9.0
    var rests = 0.0
    /// Since when the tiger has a blow for it that will land: a call or a turn of its that failed.
    var owes: Double?
    /// Since when the tiger has had it at an end of the ground, with nowhere left to run.
    var pressed: Double?
    /// Where it dashes in from.
    var start = RaidPlace()
    /// When it last turned its face back at the tiger as it runs from it.
    var glanced = -9.0

    var id: String { hero.id }
    var x: Float { gait.at.x }

    /// Whether the tiger hunts it, and it may hit back: its session is getting something done.
    var isIn: Bool { hero.leaving == nil && (hero.stance == .fighting || hero.stance == .meditating || hero.stance == .tending) }
    /// Whether it stays exactly where it is.
    var isFixed: Bool { hero.stance == .frozen || hero.stance == .knockout }
    var isBusy: Bool { slip != nil || hero.act.move == .dash || hero.act.move == .finisher }
}

/// The whole of the hunt: a tiger cub after the agents that are at work, and what they do about it. Every blow with weight
/// is a call an agent made, every hit the tiger lands is one that failed, and how they run in between is the hunt's own.
/// It is taken on by however long has passed, so it runs as smoothly as it is drawn.
struct HuntWar: Sendable {
    /// Something heavy that came down on the grass.
    struct Thud: Sendable, Equatable {
        var at: RaidPlace
        var time: Double
        var size: Float
    }

    /// The tiger's paw across something.
    struct Claw: Sendable, Equatable {
        var at: RaidPlace
        var time: Double
        var way: Float
        var lands: Bool
        var seed: UInt64
    }

    var agents: [HuntAgent] = []
    var tiger = HuntTiger()
    var strikes: [RaidStrike] = []
    var thuds: [Thud] = []
    var claws: [Claw] = []
    var field = HuntField()
    /// Nil until the films are there, without which there is no tiger and nothing to run from.
    var reels: TigerReels?
    private(set) var isStill = false
    private(set) var clock = 0.0
    private(set) var hasBegun = false
    private(set) var palette = WallPalette(palette: AppTheme.farReach.dark)
    private var seed: UInt64 = 7
    /// Since when nobody has been at work.
    private var idleSince: Double?
    /// How many steps the whole hunt holds still for the weight of a blow that landed.
    var hitStop = 0

    /// The longest step it takes at once, and the most it catches up on.
    private static let step = 1.0 / 60, most = 0.25

    mutating func chance() -> Float {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Float(ColosseumMath.chance(seed, 5))
    }

    mutating func draw() -> UInt64 {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return seed
    }

    /// Whether anybody is there for the tiger to be awake for.
    var isAwake: Bool { agents.contains { $0.isIn || ($0.hero.leaving == nil && $0.hero.stance == .frozen) } }
    func isIdle(for seconds: Double) -> Bool { idleSince.map { clock - $0 >= seconds } ?? false }

    /// Takes the films as soon as there are any. They are often there only after the first sessions are, and nothing of the
    /// hunt was seen before them, so everybody then stands where they would have stood with them.
    mutating func equip(_ films: TigerReels?) {
        guard reels == nil, let films else { return }
        reels = films
        if hasBegun { settle(at: clock) }
    }

    /// Takes in what the sessions are at now: who came and who went, what each asked for and what came of it.
    mutating func read(_ muster: [RaidMuster], palette: WallPalette, field: HuntField, still: Bool, at time: Double) {
        self.palette = palette
        let isElsewhere = hasBegun && field.isElsewhere(than: self.field), stops = still && !isStill
        self.field = field
        isStill = still
        let first = !hasBegun
        if first { clock = time }
        hasBegun = true
        let here = Set(muster.map(\.tile.id))
        for index in agents.indices where agents[index].hero.leaving == nil && !here.contains(agents[index].id) { agents[index].hero.leaving = time }
        for one in muster.sorted(by: { $0.slot < $1.slot }) {
            if let index = agents.firstIndex(where: { $0.id == one.tile.id }) {
                agents[index].hero.slot = one.slot
                update(index, one.tile, at: time)
            } else {
                join(one, first: first, at: time)
            }
        }
        dye()
        if first || isElsewhere || stops { settle(at: time) }
    }

    /// The colours of those who wear one and the same face, the first in its own.
    private static let dyes: [Float] = [0, 2.2, 4.0, 1.1, 3.1, 5.1]

    /// Has everybody who wears a face that somebody else has wear it in colours of its own, which it keeps for as long as
    /// both are there: sessions of one model are all one character, and nobody could tell them apart.
    private mutating func dye() {
        for index in agents.indices {
            let twins = agents.indices.filter { $0 != index && agents[$0].hero.leaving == nil && agents[$0].hero.guise.crest == agents[index].hero.guise.crest }
            guard twins.contains(where: { $0 < index && agents[$0].hero.dye == agents[index].hero.dye }) else { continue }
            let taken = Set(twins.map { agents[$0].hero.dye })
            agents[index].hero.dye = Self.dyes.first { !taken.contains($0) } ?? Self.dyes[index % Self.dyes.count]
        }
    }

    private mutating func join(_ one: RaidMuster, first: Bool, at time: Double) {
        let guise = ColosseumGuise(one.tile, palette: palette)
        var agent = HuntAgent(hero: RaidHero(one, guise: guise, at: RaidPlace(), from: RaidPlace(), time))
        agent.rests = time + 0.4 + Double(chance()) * 1.4
        let gate: Float = field.isLine ? (tiger.at.x > 0 ? -1 : 1) : (chance() < 0.5 ? -1 : 1), z = field.isLine ? 0 : ColosseumFloat.mix(field.back, field.front, 0.25 + 0.5 * chance())
        agent.gait.at = RaidPlace(gate * (field.reach(at: z, half: 0) + 0.8), 0, z)
        agent.gait.facing = -gate
        agents.append(agent)
        follow(agents.count - 1, at: time)
    }

    /// Has everybody stand where there is room for them, with nothing seen of the way there.
    private mutating func settle(at time: Double) {
        let there = agents.indices.filter { agents[$0].hero.leaving == nil }, count = there.count
        let gap = field.isLine ? count / 2 : 0
        for (n, index) in there.enumerated() {
            var place = RaidPlace()
            if field.isLine {
                let all = field.reach(at: 0, half: 0.55), left = gap, room = all - HuntField.long * 0.5 - 0.7
                place.x = n < left ? -all + (Float(n) + 0.5) / Float(max(1, left)) * room : all - (Float(count - n) - 0.5) / Float(max(1, count - left)) * room
                if left == 0 { place.x = all * 0.55 }
                if !agents[index].isIn { place.z = field.back * 0.6 }
            } else {
                let turn = Float(n) / Float(max(1, count)) * 2 * .pi + 0.5
                place = RaidPlace(cos(turn) * field.reach(at: -2, half: 0.6) * 0.82, 0, ColosseumFloat.mix(field.back, field.front, 0.5) + sin(turn) * (field.front - field.back) * 0.36)
            }
            agents[index].slip = nil
            agents[index].gait = RaidGait(at: field.holds(place, half: 0.5), facing: place.x > 0 ? -1 : 1)
            agents[index].hero.moved = -99
        }
        tiger.stand(at: field.isLine ? RaidPlace(count == 1 ? -field.reach(at: 0, half: 1.6) * 0.5 : 0, 0, 0) : RaidPlace(0, 0, ColosseumFloat.mix(field.back, field.front, 0.55)), isAwake: isAwake, reels: reels, time: time)
        clock = time
    }

    /// Goes on to `time`.
    mutating func advance(to time: Double) {
        guard hasBegun, reels != nil else {
            clock = time
            return noteIdle()
        }
        if tiger.isNew { settle(at: time) }
        guard !isStill else { return clock = time }
        if time - clock > Self.most { clock = time - Self.most }
        while clock < time - 0.000_1 {
            let passed = min(Self.step, time - clock)
            clock += passed
            go(passed)
        }
        strikes.removeAll { $0.lands < time - 1.6 }
        thuds.removeAll { $0.time < time - 1.2 }
        claws.removeAll { $0.time < time - 0.8 }
        agents.removeAll { $0.hero.leaving.map { time - $0 > 1 } ?? false }
    }

    private mutating func noteIdle() { idleSince = agents.contains(where: \.isIn) ? nil : idleSince ?? clock }

    private mutating func go(_ passed: Double) {
        if hitStop > 0 { hitStop -= 1; return }
        noteIdle()
        for index in agents.indices { plan(index) }
        hunt(passed)
        vault()
        free()
        for index in agents.indices { run(index, passed) }
        part(passed)
        for index in agents.indices { bend(index, passed) }
        land(passed)
    }

    /// Has what is on its way to the tiger go where the tiger is, and tells the tiger of what has come down.
    private mutating func land(_ passed: Double) {
        for index in strikes.indices where strikes[index].lands >= clock - passed {
            strikes[index].to = tiger.mark(strikes[index].seed)
            guard strikes[index].lands < clock else { continue }
            strikes[index].took = strikes[index].amount
            sting(strikes[index])
        }
    }

    /// Whether the way it is seen it is worth as many frames as the screen has.
    func isSwift(at time: Double) -> Bool {
        tiger.isSwift || strikes.contains { time > $0.begins - 0.05 && time < $0.lands + 0.4 } || agents.contains { $0.isBusy || abs($0.gait.speed.x) > 1.2 || time - $0.hero.hurt < 0.6 }
    }
}
