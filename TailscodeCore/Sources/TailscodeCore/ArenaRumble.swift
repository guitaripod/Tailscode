import Foundation

/// The agents as fighters in an arena, every move one of their real calls: an edit is a combo, a
/// command a bolt, a read a dash, a failed call a move that blows up in the agent's own face. A
/// fighter's only health is the share of its model's window still free, a knockout is a turn that
/// failed, a victory one that finished, and one waiting on the person is held in a crystal until
/// someone answers. Rivals block every hit, so nobody's standing is ever changed by anybody else.
///
/// A client keeps one, hands it each wall the tower reads, and asks it for a frame on every tick of
/// its own clock; where everything is is worked out from the moves alone, so the same reads give the
/// same fight at any frame rate on every desk.
public struct ArenaRumble: Sendable {
    /// Hold everything still: no moves, no effects, only who is where and what state they are in.
    public var still = false
    /// Whether the faces are drawn on a dark canvas.
    public var dark = true

    var fighters: [ArenaFighter] = []
    var sparks: [ArenaSpark] = []
    var words: [ArenaWords] = []
    var hits: [ArenaHit] = []
    var shakes: [(start: Double, amount: Double)] = []
    var minionMotions: [String: FaceMotion] = [:]
    var headline = ""
    var ground = ArenaGround(stage: ArenaStage(width: 960, height: 540))
    var hasRead = false

    public init() {}

    public var isEmpty: Bool { fighters.isEmpty }

    /// Takes the wall the tower read at `time`: newcomers drop in, the ones gone leave, and every
    /// fighter whose newest call changed makes the move it maps to. Given the `stage` it will be drawn
    /// on, the moves it starts are laid out there from the first, rather than on a stage of its own
    /// until the first frame says otherwise.
    public mutating func read(_ wall: AgentWall, at time: Double, stage: ArenaStage? = nil) {
        if let stage, stage != ground.stage { relayout(stage, at: time) }
        headline = wall.headline
        let tiles = Array(wall.tiles.prefix(ArenaGround.slots))
        let ids = Set(tiles.map(\.id))
        for index in fighters.indices where fighters[index].leaving == nil && !ids.contains(fighters[index].id) {
            fighters[index].leaving = time
        }
        let first = !hasRead
        hasRead = true
        for tile in tiles {
            if let index = fighters.firstIndex(where: { $0.id == tile.id && $0.leaving == nil }) {
                update(index, with: tile, at: time)
            } else {
                join(tile, at: time, stagger: first)
            }
        }
    }

    private mutating func join(_ tile: WallTile, at time: Double, stagger: Bool) {
        let taken = Set(fighters.map(\.slot))
        guard let slot = (0..<ArenaGround.slots).first(where: { !taken.contains($0) }) else { return }
        var fighter = ArenaFighter(tile: tile, slot: slot, at: time)
        let home = ground.home(slot)
        let start = time + (stagger ? Double(slot) * 0.14 : 0)
        let state = ArenaStance(tile.state)
        fighter.stance = state
        if still {
            fighter.act = ArenaFighter.rest(at: home, from: start, for: 3600, seed: fighter.seed)
        } else {
            fighter.act = ArenaAct(
                move: .drop, start: start, duration: ArenaAct.duration(of: .drop),
                from: home.offset(0, -ground.stage.height - ground.size), to: home, aim: home, target: nil,
                facing: home.x < ground.stage.width / 2 ? 1 : -1, label: nil, seed: fighter.seed)
            spark(.ring, start: start + 0.5, duration: 0.55, at: home, size: ground.size, role: .text)
            shake(at: start + 0.5, amount: ground.size * 0.035)
        }
        fighters.append(fighter)
        fighters.sort { $0.slot < $1.slot }
    }

    private mutating func update(_ index: Int, with tile: WallTile, at time: Double) {
        let old = fighters[index].tile
        fighters[index].tile = tile
        fighters[index].health(to: tile.contextShare.map { 1 - $0 }, at: time)
        let stance = ArenaStance(tile.state)
        if stance != fighters[index].stance { change(index, to: stance, at: time) }
        if let was = old.contextShare, let now = tile.contextShare, was - now >= WallEvents.compactionDrop {
            queue(index, .heal, step: nil, at: time)
        }
        guard let step = tile.steps.first else { return }
        let key = ArenaFighter.key(step)
        guard key != fighters[index].lastStep else { return }
        let sameCall = fighters[index].lastStep?.hasPrefix(step.id + "|") ?? false
        fighters[index].lastStep = key
        if sameCall, step.outcome != .failed { return }
        guard fighters[index].stance.fights else { return }
        queue(index, ArenaAct.move(for: step), step: step, at: time)
    }

    /// What a fighter does as its state changes: frozen where it stands, knocked out, celebrating.
    private mutating func change(_ index: Int, to stance: ArenaStance, at time: Double) {
        let was = fighters[index].stance
        fighters[index].stance = stance
        fighters[index].stanceSince = time
        fighters[index].pending = nil
        let size = ground.size
        let here = settle(fighters[index], at: time)
        if fighters[index].act.move != .drop {
            let facing = fighters[index].act.place(at: time - fighters[index].act.start, size: size).facing
            fighters[index].act = ArenaFighter.rest(
                at: here, from: time, for: stance.fights ? 0.4 : 3600, seed: fighters[index].nextSeed(),
                facing: facing)
        }
        let body = here.offset(0, -size * 0.5)
        if was == .frozen, stance != .frozen {
            spark(.shatter, start: time, duration: 0.6, at: body, size: size, role: .needs)
        }
        switch stance {
        case .knockout:
            say(ArenaMove.knockout.title ?? "", at: body.offset(0, -size * 0.9), start: time, duration: 1.9, role: .fail)
            spark(.burst, start: time, duration: 0.5, at: body, size: size, role: .fail)
            shake(at: time, amount: size * 0.08)
        case .victory:
            say(ArenaMove.victory.title ?? "", at: body.offset(0, -size * 0.9), start: time, duration: 1.7, role: .heal)
            spark(.motes, start: time, duration: 1.6, at: here, size: size, role: .heal)
        case .frozen:
            spark(.ring, start: time, duration: 0.45, at: body, size: size * 0.8, role: .needs)
        default:
            break
        }
    }

    /// Starts `move` now when the fighter is only pacing, else keeps it for when its move ends.
    private mutating func queue(_ index: Int, _ move: ArenaMove, step: AgentStep?, at time: Double) {
        guard !still else { return }
        let act = fighters[index].act
        if act.move == .patrol || act.end <= time {
            let from = settle(fighters[index], at: time)
            begin(index, move, step: step, from: from, at: time)
        } else {
            fighters[index].pending = ArenaPending(move: move, step: step)
        }
    }

    /// Where a fighter can start a move from at `time`: where it is, put back on the ledge below it.
    func settle(_ fighter: ArenaFighter, at time: Double) -> ArenaPoint {
        let point = fighter.act.place(at: time - fighter.act.start, size: ground.size).point
        let index = ground.ledges.enumerated()
            .filter { point.x >= $0.element.left && point.x <= $0.element.right && $0.element.y >= point.y - 1 }
            .min { $0.element.y < $1.element.y }?.offset ?? 0
        let ledge = ground.ledges[index]
        return ArenaPoint(x: min(ledge.right - ground.size * 0.3, max(ledge.left + ground.size * 0.3, point.x)), y: ledge.y)
    }

    func shaking(at time: Double) -> (x: Double, y: Double) {
        var x = 0.0, y = 0.0
        for shake in shakes where time >= shake.start && time < shake.start + 0.35 {
            let fade = 1 - (time - shake.start) / 0.35
            x += sin((time - shake.start) * 71) * shake.amount * fade
            y += cos((time - shake.start) * 59) * shake.amount * fade * 0.6
        }
        return (x, y)
    }

    mutating func spark(
        _ kind: ArenaSpark.Kind, start: Double, duration: Double, at a: ArenaPoint, to b: ArenaPoint? = nil,
        size: Double, role: ArenaRole, dir: Double = 1, seed: UInt64 = 0
    ) {
        guard !still else { return }
        sparks.append(ArenaSpark(
            kind: kind, start: start, duration: duration, a: a, b: b ?? a, size: size, role: role, dir: dir, seed: seed))
        if sparks.count > ArenaSpark.cap { sparks.removeFirst(sparks.count - ArenaSpark.cap) }
    }

    mutating func say(
        _ text: String, at point: ArenaPoint, start: Double, duration: Double, role: ArenaRole,
        weight: ArenaCallout.Weight = .slam
    ) {
        guard !text.isEmpty else { return }
        let size = ground.size
        if weight == .hit, words.contains(where: { line in
            line.weight == .hit && line.text == text && line.start + line.duration > start
                && abs(line.at.x - point.x) < size * 2
        }) { return }
        var at = point
        let tall = ArenaWords.lineHeight(for: size) + 0.5
        for _ in 0..<6 {
            guard let above = words.first(where: { line in
                line.weight == weight && line.start + line.duration > start
                    && ArenaWords.overlap(line, text: text, at: at, start: start, size: size)
            }) else { break }
            let when = max(above.start, start)
            at.y = above.y(at: when, size: size) - tall + (when - start) * ArenaWords.rise(for: size, weight: weight)
        }
        words.append(ArenaWords(text: text, at: at, start: start, duration: duration, role: role, weight: weight))
        if words.count > 24 { words.removeFirst(words.count - 24) }
    }

    mutating func shake(at time: Double, amount: Double) {
        guard !still else { return }
        shakes.append((time, amount))
        if shakes.count > 8 { shakes.removeFirst(shakes.count - 8) }
    }
}

/// A move waiting for the one before it to end.
struct ArenaPending: Sendable, Equatable {
    var move: ArenaMove
    var step: AgentStep?
}

/// A hit landing on a rival at `time`, which it blocks.
struct ArenaHit: Sendable, Equatable {
    var time: Double
    var target: String
    var from: Double
    var applied = false
}

/// What a fighter's state lets it do, read from its tile's state.
enum ArenaStance: Sendable, Equatable {
    case fighting, meditating, frozen, dazed, guarding, victory, knockout, bowing, ghost

    init(_ state: WallState) {
        switch state {
        case .working: self = .fighting
        case .thinking: self = .meditating
        case .needsYou: self = .frozen
        case .retrying: self = .dazed
        case .quiet: self = .guarding
        case .background(let stuck): self = stuck ? .dazed : .fighting
        case .finished(.done): self = .victory
        case .finished(.failed): self = .knockout
        case .finished: self = .bowing
        case .away: self = .ghost
        }
    }

    /// Whether the fighter moves about and answers its calls with moves.
    var fights: Bool { self == .fighting || self == .meditating }

    /// Whether a rival may aim at it.
    var standsIn: Bool {
        switch self {
        case .fighting, .meditating, .frozen, .dazed, .guarding: return true
        case .victory, .knockout, .bowing, .ghost: return false
        }
    }

    var move: ArenaMove {
        switch self {
        case .fighting: return .patrol
        case .meditating: return .meditate
        case .frozen: return .frozen
        case .dazed: return .dazed
        case .guarding: return .guarding
        case .victory: return .victory
        case .knockout: return .knockout
        case .bowing: return .bow
        case .ghost: return .ghost
        }
    }

    var pose: FacePose {
        switch self {
        case .fighting: return .working
        case .meditating: return .thinking
        case .frozen, .dazed: return .waiting
        case .guarding: return .idle
        case .victory: return .done
        case .knockout: return .error
        case .bowing: return .idle
        case .ghost: return .asleep
        }
    }
}

/// One agent in the arena, with everything the fight remembers about it.
struct ArenaFighter: Sendable {
    let id: String
    let slot: Int
    let seed: UInt64
    var tile: WallTile
    var stance: ArenaStance
    var stanceSince: Double
    var act: ArenaAct
    var pending: ArenaPending?
    var lastStep: String?
    var motion: FaceMotion
    var guardAt = -9.0
    var guardFrom = 1.0
    var leaving: Double?
    var healthFrom: Double?
    var healthTo: Double?
    var healthAt = -9.0
    var counter: UInt64 = 0

    init(tile: WallTile, slot: Int, at time: Double) {
        id = tile.id
        self.slot = slot
        seed = ArenaMath.seed(tile.id)
        self.tile = tile
        stance = ArenaStance(tile.state)
        stanceSince = time
        act = ArenaFighter.rest(at: ArenaPoint(x: 0, y: 0), from: time, for: 0, seed: seed)
        lastStep = tile.steps.first.map(ArenaFighter.key)
        motion = FaceMotion(seed: tile.sessionID)
        healthTo = tile.contextShare.map { 1 - $0 }
        healthFrom = healthTo
    }

    static func key(_ step: AgentStep) -> String {
        step.id + "|" + String(describing: step.outcome)
    }

    static func rest(
        at point: ArenaPoint, from start: Double, for duration: Double, seed: UInt64, facing: Double = 1
    ) -> ArenaAct {
        ArenaAct(
            move: .patrol, start: start, duration: duration, from: point, to: point, aim: point, target: nil,
            facing: facing, label: nil, seed: seed)
    }

    mutating func nextSeed() -> UInt64 {
        counter &+= 1
        return seed &+ counter &* 0x9E37_79B9_7F4A_7C15
    }

    mutating func health(to value: Double?, at time: Double) {
        guard value != healthTo else { return }
        healthFrom = health(at: time) ?? value
        healthTo = value
        healthAt = time
    }

    func health(at time: Double) -> Double? {
        guard let to = healthTo else { return nil }
        let from = healthFrom ?? to
        return from + (to - from) * ArenaMath.smooth((time - healthAt) / 0.8)
    }
}
