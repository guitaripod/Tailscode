import CodingAgentKit
import Foundation

/// How an agent's state lets it stand.
enum ColosseumStance: Sendable, Equatable {
    case fighting
    /// Thinking: off the ground, gathering light.
    case meditating
    /// Waiting on the person: held in a crystal until somebody answers.
    case frozen
    /// Waiting on the provider: a storm over its head.
    case dazed
    /// Running, and nothing has come from it for a while.
    case quiet
    /// Only its background work goes on: it minds the engine.
    case tending
    case victory, knockout, bowing
    /// Its machine stopped answering.
    case ghost

    init(_ state: WallState) {
        switch state {
        case .working: self = .fighting
        case .thinking: self = .meditating
        case .needsYou: self = .frozen
        case .retrying: self = .dazed
        case .quiet: self = .quiet
        case .background(let stuck): self = stuck ? .dazed : .tending
        case .finished(.done): self = .victory
        case .finished(.failed): self = .knockout
        case .finished: self = .bowing
        case .away: self = .ghost
        }
    }

    /// Whether its calls are told by moves.
    var fights: Bool { self == .fighting || self == .meditating || self == .tending || self == .quiet }

    /// Whether a rival may aim at it.
    var stands: Bool {
        switch self {
        case .victory, .knockout, .bowing, .ghost: return false
        default: return true
        }
    }

    var pose: FacePose {
        switch self {
        case .fighting: return .working
        case .meditating: return .thinking
        case .frozen, .dazed: return .waiting
        case .quiet, .bowing, .tending: return .idle
        case .victory: return .done
        case .knockout: return .error
        case .ghost: return .asleep
        }
    }
}

/// A number that moves to where it is told over a while.
struct ColosseumEase: Sendable, Equatable {
    private(set) var from: Double
    private(set) var to: Double
    private(set) var since = -99.0
    var over: Double

    init(_ value: Double, over: Double = 0.8) {
        from = value
        to = value
        self.over = over
    }

    mutating func go(_ value: Double, at time: Double) {
        guard value != to else { return }
        from = self.value(at: time)
        to = value
        since = time
    }

    func value(at time: Double) -> Double { ColosseumMath.mix(from, to, ColosseumMath.smooth((time - since) / over)) }
    func moves(at time: Double) -> Bool { from != to && time - since < over }
}

/// One of a session's sub-agents, fighting at its side.
struct ColosseumHelper: Sendable {
    let id: String
    let seed: UInt64
    var worker: WallWorker
    /// Which of the places behind its agent it has.
    var place: Int
    var since: Double
    var leaving: Double?
    /// When it last turned to something new.
    var stirred = -9.0
    var motion: FaceMotion

    init(_ worker: WallWorker, place: Int, at time: Double) {
        id = worker.id
        seed = ColosseumMath.seed(worker.id)
        self.worker = worker
        self.place = place
        since = time
        motion = FaceMotion(seed: worker.id, area: .arena, bare: true)
    }

    var pose: FacePose {
        switch worker.state {
        case .working: return .working
        case .quiet: return .idle
        case .background(let stuck): return stuck ? .waiting : .working
        case .finished: return .done
        }
    }

    /// How much of it is there.
    func presence(at time: Double) -> Double {
        let come = ColosseumMath.unit((time - since) / 0.4)
        guard let leaving else { return come }
        return come * (1 - ColosseumMath.unit((time - leaving) / 0.6))
    }
}

/// The agent's plan as stones: how many there are, how many are laid, and when the last one was.
struct ColosseumMonument: Sendable, Equatable {
    static let most = 9
    private(set) var stones = 0
    private(set) var laid = 0
    private(set) var before = 0
    /// When the last stone was laid, and when the monument was begun or taken down.
    private(set) var laidAt = -99.0
    private(set) var since = -99.0
    private(set) var whole = false
    private var left = 0
    var text: String?

    /// Reads the plan. A tile stops telling a plan when its last item is done and when the plan is
    /// thrown away alike, so one that is gone was finished only if a single item was left of it;
    /// any other is taken down.
    mutating func read(_ plan: WallPlan?, at time: Double, first: Bool) {
        guard let plan, plan.total > 0 else {
            text = nil
            guard stones > 0, !whole else { return }
            guard left <= 1 else {
                self = ColosseumMonument()
                return
            }
            whole = true
            before = laid
            laid = stones
            laidAt = time
            return
        }
        left = plan.total - plan.done
        text = "\(plan.done)/\(plan.total)"
        let count = min(Self.most, plan.total)
        let done = plan.total <= Self.most ? plan.done : Int((Double(plan.done) / Double(plan.total) * Double(count)).rounded(.down))
        if count != stones || whole {
            stones = count
            since = first ? -99 : time
            before = done
            laid = done
            laidAt = first ? -99 : time
            whole = false
            return
        }
        guard done != laid else { return }
        before = laid
        laid = done
        laidAt = time
    }
}

/// A call waiting for its turn.
struct ColosseumOrder: Sendable, Equatable {
    var step: AgentStep?
    var move: ColosseumMove
    var outcome: AgentOutcome
}

/// One agent in the Colosseum, with everything the fight remembers about it.
struct ColosseumFighter: Sendable {
    let id: String
    let seed: UInt64
    var slot: Int
    @ColosseumBoxed var tile: WallTile
    @ColosseumBoxed var guise: ColosseumGuise
    var stance: ColosseumStance
    var stanceSince: Double
    var act: ColosseumAct
    var queue: [ColosseumOrder] = []
    /// How each call of the ones it lists stood when it was last read.
    var known: [String: AgentOutcome] = [:]
    var motion: FaceMotion
    var joined: Double
    var leaving: Double?
    var health: ColosseumEase?
    var garden = ColosseumGarden()
    /// Counts the times its garden grew, so its buffer is filled again only then.
    var gardenTurn = 0
    var monument = ColosseumMonument()
    var helpers: [ColosseumHelper] = []
    /// What it last worked with, still in its hand for a while.
    var gear: ColosseumGear?
    var gearAt = -99.0
    private var counter: UInt64 = 0

    static let queueCap = 3

    init(_ tile: WallTile, slot: Int, guise: ColosseumGuise, act: ColosseumAct, at time: Double) {
        id = tile.id
        seed = ColosseumMath.seed(tile.id)
        self.slot = slot
        self.tile = tile
        self.guise = guise
        stance = ColosseumStance(tile.state)
        stanceSince = time
        self.act = act
        motion = FaceMotion(seed: tile.sessionID, area: .arena, bare: true)
        joined = time
        health = tile.contextShare.map { ColosseumEase(1 - $0) }
    }

    mutating func nextSeed() -> UInt64 {
        counter &+= 1
        return seed &+ counter &* 0x9E37_79B9_7F4A_7C15
    }

    /// Whether it, or a helper of its, is on its way anywhere fast: in any part of a move but the hold,
    /// still taking up how it stands now, cheering, or coming and going.
    func isSwift(at time: Double) -> Bool {
        if leaving != nil || time - joined < 1 || time - stanceSince < (stance == .victory ? 3.4 : 0.7) { return true }
        if time - gearAt < 0.3 || time - monument.laidAt < 0.5 { return true }
        switch act.phase(at: time) {
        case .hold: break
        case .windup, .finish: if act.move != .rest { return true }
        }
        return helpers.contains { $0.leaving != nil || time - $0.since < 0.5 || time - $0.stirred < 0.42 }
    }

    var engines: [WallWorker] { tile.workers.filter { $0.kind == .background && !$0.state.isFinished } }

    /// The step still out that it was asked for last, which is what it is really doing.
    var running: AgentStep? { tile.steps.first { $0.outcome == .running && $0.kind != .question } }
}
