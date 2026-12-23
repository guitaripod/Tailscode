import CodingAgentKit
import Foundation

/// The agents at war, every move of it one of their real calls. An edit is a leap at a rival and as
/// many cuts as it was long, a command is power gathered in a staff until it comes back, a read a
/// lens swept over the ground, the web a comet called down, a helper sent for a gate opened, a
/// finished item of the plan a stone hammered on to its monument, and a call that failed goes off
/// in the agent's own hands. Rivals turn every blow aside, so nobody's standing is ever changed by
/// anybody else: a fighter is as strong as its model's window is free, it goes down only when its
/// own turn fails and wins only when its own turn ends well.
///
/// It is handed each page as it is composed and asked for the state of things at any later moment;
/// everything follows from the moves alone, so the same reads give the same war at any frame rate.
struct ColosseumWar: Sendable {
    typealias Light = SIMD3<Float>

    var fighters: [ColosseumFighter] = []
    var sparks: [ColosseumSpark] = []
    var callouts: [ColosseumCallout] = []
    var blows: [ColosseumBlow] = []
    var shocks: [ColosseumShock] = []
    var shakes: [(start: Double, amount: Double)] = []
    var cheers: [ColosseumCheer] = []
    private(set) var layout: ColosseumLayout?
    private(set) var fight = ColosseumStyle.Fight.lively
    var measures: [String: ColosseumMeasure] = [:]
    private var palette = WallPalette(palette: AppTheme.farReach.dark)
    private var hasRead = false

    init() {}

    var isStill: Bool { fight == .still }

    func fighter(in slot: Int) -> ColosseumFighter? { index(in: slot).map { fighters[$0] } }

    /// Where among the fighters the one in `slot` is, for whoever needs a thing or two of it in every
    /// frame: a whole one is a dozen lists and names, and taking it out copies the hold on each.
    func index(in slot: Int) -> Int? { fighters.firstIndex { $0.slot == slot && $0.leaving == nil } }
    func isle(_ slot: Int) -> ColosseumLayout.Isle? { layout?.isle(slot) }

    /// Takes a page composed at `time`. `lands` is when the islands it moved will be standing again,
    /// for whoever has to leap to one; the first page's newcomers come down from `enters` on, and have long stood where that is past.
    mutating func read(
        _ page: ColosseumPage, palette: WallPalette, fight: ColosseumStyle.Fight, at time: Double, lands: Double? = nil,
        enters: Double? = nil
    ) {
        advance(to: time)
        self.palette = palette
        self.fight = fight
        measures = page.callouts.mapValues(\.measure)
        let was = layout
        layout = page.layout
        let tiles = page.wall.tiles
        let here = Set(tiles.map(\.id))
        for index in fighters.indices where fighters[index].leaving == nil && !here.contains(fighters[index].id) {
            leave(index, at: time)
        }
        for index in fighters.indices where fighters[index].leaving == nil {
            guard let slot = page.seats.slot(of: fighters[index].id) else { continue }
            fighters[index].slot = slot
        }
        if let was, was.screen != page.layout.screen {
            reseat(at: time)
        } else if let was, was != page.layout {
            move(from: was, at: time, lands: lands ?? time)
        }
        var stagger = 0
        for tile in tiles {
            guard let slot = page.seats.slot(of: tile.id) else { continue }
            if let index = fighters.firstIndex(where: { $0.id == tile.id && $0.leaving == nil }) {
                update(index, tile, at: time)
            } else {
                let start = hasRead ? max(time, lands ?? time) : (enters ?? time) + Double(stagger) * 0.13
                join(tile, slot: slot, at: start, now: time)
                stagger += 1
            }
        }
        hasRead = true
    }

    mutating func advance(to time: Double) {
        guard layout != nil else { return }
        for index in fighters.indices {
            var turns = 0
            while fighters[index].act.end <= time, turns < 24 {
                turns += 1
                next(index, at: fighters[index].act.end)
            }
            if turns == 24 { rest(index, at: time) }
            pulse(index, to: time)
        }
        sparks.removeAll { $0.end < time }
        callouts.removeAll { $0.start + $0.duration < time }
        blows.removeAll { $0.time + ColosseumBlow.lasts < time }
        shocks.removeAll { $0.time + ColosseumShock.lasts < time }
        shakes.removeAll { $0.start + 0.4 < time }
        cheers.removeAll { $0.start + ColosseumCheer.lasts < time }
        fighters.removeAll { ($0.leaving ?? .infinity) + Self.goes < time }
        for index in fighters.indices {
            fighters[index].helpers.removeAll { ($0.leaving ?? .infinity) + 0.6 < time }
        }
    }

    /// Whether anything but breathing goes on, which decides how often it is worth drawing.
    func isLively(at time: Double) -> Bool {
        !sparks.isEmpty || !callouts.isEmpty || !blows.isEmpty
            || fighters.contains { $0.act.move != .rest || $0.leaving != nil || $0.stance == .fighting }
    }

    /// Whether anything goes on that moves so far between two frames that more of them are seen: a move
    /// on its way out or back, a blow, what it throws, somebody coming or going. One that only holds
    /// what it gathered, breathes or burns does not.
    func isSwift(at time: Double) -> Bool {
        if !shakes.isEmpty || blows.contains(where: { time >= $0.time - 0.02 && time - $0.time < 0.4 }) { return true }
        if sparks.contains(where: { $0.kind.isSwift && time >= $0.start }) { return true }
        if shocks.contains(where: { time - $0.time < 0.6 }) { return true }
        if callouts.contains(where: { time >= $0.start && time - $0.start < 0.5 }) { return true }
        return fighters.contains { $0.isSwift(at: time) }
    }

    /// The same in a small window, where somebody is as large as a fingertip: a blow as it lands, what is thrown while it
    /// flies, and whoever leaps, comes or goes. What gathers, spreads or fades there says as much in half the frames.
    func isSwiftFromAfar(at time: Double) -> Bool {
        blows.contains { time >= $0.time - 0.05 && time - $0.time < 0.22 }
            || sparks.contains { $0.kind.crosses && time >= $0.start && time - $0.start < 0.40 }
            || fighters.contains { $0.leaving != nil || time - $0.joined < 0.7 || $0.act.leaps(at: time) }
    }

    func shaking(at time: Double) -> (x: Double, y: Double) {
        var x = 0.0, y = 0.0
        for shake in shakes where time >= shake.start && time < shake.start + 0.4 {
            let fade = pow(1 - (time - shake.start) / 0.4, 2)
            x += sin((time - shake.start) * 69) * shake.amount * fade
            y += cos((time - shake.start) * 57) * shake.amount * fade * 0.6
        }
        return (x, y)
    }
}

extension ColosseumWar {
    private func resting(_ slot: Int, facing: Double? = nil, at time: Double, seed: UInt64) -> ColosseumAct {
        let isle = isle(slot)
        let home = isle?.home ?? ColosseumPoint(x: 0, y: 0)
        return ColosseumAct(
            move: .rest, start: time, windup: 0, from: home, home: home, aim: home, target: nil,
            facing: facing ?? isle?.facing ?? 1, seed: seed, size: isle?.size ?? 100)
    }

    private mutating func rest(_ index: Int, at time: Double) {
        fighters[index].act = resting(fighters[index].slot, at: time, seed: fighters[index].nextSeed())
    }

    /// Down out of the sky on to its island.
    private func arriving(on isle: ColosseumLayout.Isle, at start: Double, seed: UInt64) -> ColosseumAct {
        var act = resting(isle.slot, at: start, seed: seed)
        guard !isStill else { return act }
        act.move = .arrive
        let sky = ColosseumPoint(x: isle.home.x, y: -isle.size * 0.4)
        act.out = ColosseumFlight(from: sky, to: isle.home, apex: sky.y, crosses: false)
        return act
    }

    /// How long one that has gone is still on its island, which nobody else comes down on until then.
    private static let goes = 0.9

    private mutating func join(_ tile: WallTile, slot: Int, at start: Double, now time: Double) {
        guard let isle = isle(slot) else { return }
        let start = fighters.filter { $0.slot == slot }.compactMap(\.leaving).reduce(start) { max($0, $1 + Self.goes) }
        let act = arriving(on: isle, at: start, seed: ColosseumMath.seed(tile.id))
        var fighter = ColosseumFighter(tile, slot: slot, guise: ColosseumGuise(tile, palette: palette), act: act, at: start)
        for step in tile.steps { fighter.known[step.id] = step.outcome }
        fighter.monument.read(tile.brief.plan, at: start, first: true)
        if fighter.garden.read(tile.brief.files, room: ColosseumGarden.room(on: isle), at: start + 0.5, grown: false) {
            fighter.gardenTurn += 1
        }
        fighters.append(fighter)
        let index = fighters.count - 1
        gather(index, at: start + 0.5)
        guard !isStill else { return }
        shake(at: start + 0.44, isle.size * 0.03)
        spark(.ring, start + 0.44, 0.7, at: isle.home, size: isle.size, tint: fighter.guise.glow)
        spark(.dust, start + 0.42, 0.8, at: isle.home, size: isle.size, tint: Light(0.6, 0.55, 0.5))
        shock(start + 0.44, at: isle.home, 0.9)
    }

    private mutating func leave(_ index: Int, at time: Double) {
        fighters[index].leaving = time
        fighters[index].queue = []
        let facing = fighters[index].act.place(at: time).facing
        fighters[index].act = resting(fighters[index].slot, facing: facing, at: time, seed: fighters[index].nextSeed())
        guard !isStill, let isle = isle(fighters[index].slot) else { return }
        spark(.mend, time, 0.9, at: isle.home, size: isle.size, tint: fighters[index].guise.glow)
    }

    /// The glass is another size: everybody stands at once where their island is now, and takes a
    /// call that is still out up again from there.
    private mutating func reseat(at time: Double) {
        sparks.removeAll()
        callouts.removeAll()
        blows.removeAll()
        shocks.removeAll()
        for index in fighters.indices {
            guard let isle = isle(fighters[index].slot) else { continue }
            _ = fighters[index].garden.read(
                fighters[index].tile.brief.files, room: ColosseumGarden.room(on: isle), at: time, grown: true)
            fighters[index].gardenTurn += 1
            let act = fighters[index].act
            if act.move == .arrive {
                fighters[index].act = arriving(on: isle, at: act.start, seed: act.seed)
            } else if act.isHeld {
                fighters[index].act.from = isle.home
                fighters[index].act.home = isle.home
                fighters[index].act.size = isle.size
                aim(index, at: time)
            } else {
                next(index, at: time)
            }
        }
    }

    /// Everybody whose island is somewhere else now leaps to it; whoever's stayed fights on, and
    /// whoever's ground only stands higher or lower rides it there.
    private mutating func move(from was: ColosseumLayout, at time: Double, lands: Double) {
        let old = Dictionary(was.isles.map { ($0.slot, $0) }, uniquingKeysWith: { first, _ in first })
        let heaves = layout?.heaves(from: was) ?? false
        var stagger = 0.0
        for index in fighters.indices where fighters[index].leaving == nil || heaves {
            guard let isle = isle(fighters[index].slot) else { continue }
            let act = fighters[index].act
            guard old[isle.slot] != isle || act.home != isle.home else {
                if let target = act.target, old[target] != self.isle(target), !heaves || act.isHeld { settle(index, at: time) }
                continue
            }
            _ = fighters[index].garden.read(
                fighters[index].tile.brief.files, room: ColosseumGarden.room(on: isle), at: lands, grown: false)
            fighters[index].gardenTurn += 1
            guard !isStill else {
                rest(index, at: time)
                continue
            }
            if heaves, act.home == old[isle.slot]?.home {
                fighters[index].act.settle(by: isle.home.y - act.home.y)
                fighters[index].act.home = isle.home
                fighters[index].act.size = isle.size
                if act.isHeld { aim(index, at: time) }
                continue
            }
            guard fighters[index].leaving == nil else { continue }
            let here = act.place(at: time).point
            var leap = resting(isle.slot, facing: isle.home.x >= here.x ? 1 : -1, at: time + stagger, seed: fighters[index].nextSeed())
            leap.move = .leap
            leap.from = here
            leap.flightTime = max(0.42, lands - time)
            leap.out = flight(from: here, to: isle.home, on: isle, crosses: abs(here.y - isle.home.y) > isle.size * 0.4)
            fighters[index].act = leap
            fighters[index].queue = []
            spark(.dust, leap.start + leap.flightTime, 0.7, at: isle.home, size: isle.size, tint: Light(0.6, 0.55, 0.5))
            shock(leap.start + leap.flightTime, at: isle.home, 0.7)
            stagger += 0.05
        }
        guard !heaves else { return }
        sparks.removeAll { $0.start < time }
        callouts.removeAll()
        blows.removeAll()
    }

    /// A move aimed at an island that has gone somewhere else is let drop.
    private mutating func settle(_ index: Int, at time: Double) {
        let act = fighters[index].act
        guard act.move.isCall else { return }
        if act.isHeld {
            aim(index, at: time)
        } else {
            rest(index, at: time)
        }
    }

    private mutating func update(_ index: Int, _ tile: WallTile, at time: Double) {
        let old = fighters[index].tile
        fighters[index].tile = tile
        if old.chip != tile.chip || old.crest != tile.crest {
            fighters[index].guise = ColosseumGuise(tile, palette: palette)
        }
        if let share = tile.contextShare {
            if fighters[index].health == nil {
                fighters[index].health = ColosseumEase(1 - share)
            } else {
                fighters[index].health?.go(1 - share, at: time)
            }
        }
        let stones = fighters[index].monument.laid
        fighters[index].monument.read(tile.brief.plan, at: time, first: false)
        if fighters[index].monument.laid > stones { stoneLaid(index, at: time) }
        if let isle = isle(fighters[index].slot),
            fighters[index].garden.read(tile.brief.files, room: ColosseumGarden.room(on: isle), at: time, grown: isStill)
        {
            fighters[index].gardenTurn += 1
        }
        gather(index, at: time)
        let stance = ColosseumStance(tile.state)
        if stance != fighters[index].stance { change(index, to: stance, at: time) }
        if let was = old.contextShare, let now = tile.contextShare, was - now >= Self.compacted {
            order(index, ColosseumOrder(step: nil, move: .heal, outcome: .done), at: time)
        }
        follow(index, at: time)
    }

    /// How far a window has to empty at once to have been compacted.
    static let compacted = 0.2

    /// Reads what became of each call since the last time: one that is new is taken up, one that
    /// came back lands.
    private mutating func follow(_ index: Int, at time: Double) {
        let steps = fighters[index].tile.steps
        var known: [String: AgentOutcome] = [:]
        for step in steps { known[step.id] = step.outcome }
        let before = fighters[index].known
        fighters[index].known = known
        guard fighters[index].stance.fights, !isStill else { return }
        for step in steps.reversed() where step.kind != .question {
            let was = before[step.id]
            guard was != step.outcome else { continue }
            if step.outcome == .running {
                order(index, ColosseumOrder(step: step, move: ColosseumMove(step), outcome: .running), at: time)
            } else if fighters[index].act.step == step.id, fighters[index].act.isHeld {
                land(index, step, at: time)
            } else if let waiting = fighters[index].queue.firstIndex(where: { $0.step?.id == step.id }) {
                fighters[index].queue[waiting].step = step
                fighters[index].queue[waiting].outcome = step.outcome
            } else {
                order(index, ColosseumOrder(step: step, move: ColosseumMove(step), outcome: step.outcome), at: time)
            }
        }
    }

    /// Puts a call in line, and has a move that is only held or resting give way to it.
    private mutating func order(_ index: Int, _ order: ColosseumOrder, at time: Double) {
        guard !isStill else { return }
        fighters[index].queue.append(order)
        while fighters[index].queue.count > ColosseumFighter.queueCap {
            let drop = fighters[index].queue.firstIndex { $0.outcome != .running } ?? 0
            fighters[index].queue.remove(at: drop)
        }
        let act = fighters[index].act
        if act.move == .rest {
            next(index, at: max(time, act.start))
        } else if act.isHeld {
            fighters[index].act.yields = max(time, act.start + act.windup + 0.45)
        }
    }

    /// What a fighter turns to when its move is over: the next call in line, else the one of its
    /// calls that is still out, else nothing.
    private mutating func next(_ index: Int, at time: Double) {
        let fighter = fighters[index]
        guard fighter.leaving == nil, !isStill else { return rest(index, at: time) }
        guard fighter.stance.fights else {
            fighters[index].queue = []
            return rest(index, at: time)
        }
        if !fighter.queue.isEmpty {
            return begin(index, fighters[index].queue.removeFirst(), at: time)
        }
        if let step = fighter.running, fighter.stance == .fighting {
            return begin(index, ColosseumOrder(step: step, move: ColosseumMove(step), outcome: .running), at: time)
        }
        rest(index, at: time)
    }

    private mutating func begin(_ index: Int, _ order: ColosseumOrder, at time: Double) {
        let failed = order.outcome == .failed
        let move: ColosseumMove = failed ? .backfire : order.move
        var act = resting(fighters[index].slot, at: time, seed: fighters[index].nextSeed())
        act.move = move
        act.step = order.step?.id
        if let step = order.step {
            act.spell = ColosseumSpell(step)
            act.label = Self.sayings(for: step, monument: move == .build ? fighters[index].monument.text : nil)
            act.blows = move == .strike ? Self.blows(for: step) : 1
        }
        act.windup = move.windup * (order.outcome == .running ? 1 : 0.62)
        fighters[index].act = act
        if let gear = move.gear {
            fighters[index].gear = gear
            fighters[index].gearAt = time
        }
        aim(index, at: time)
        guard order.outcome != .running else { return }
        if move.isCall {
            fighters[index].act.release = time + act.windup
        }
        stage(index)
    }

    /// A held call came back.
    private mutating func land(_ index: Int, _ step: AgentStep, at time: Double) {
        guard step.outcome != .failed else {
            fighters[index].queue.insert(ColosseumOrder(step: step, move: .backfire, outcome: .failed), at: 0)
            fighters[index].act.yields = max(time, fighters[index].act.start + fighters[index].act.windup)
            return
        }
        let act = fighters[index].act
        if let target = act.target, !(fighter(in: target)?.stance.stands ?? false) { aim(index, at: time) }
        fighters[index].act.label = Self.sayings(for: step, monument: act.move == .build ? fighters[index].monument.text : nil)
        fighters[index].act.blows = act.move == .strike ? Self.blows(for: step) : 1
        fighters[index].act.release = max(time, act.start + act.windup + 0.12)
        stage(index)
    }

    /// One cut for a line or two, two for a paragraph, three for anything longer.
    static func blows(for step: AgentStep) -> Int {
        let lines = (step.added ?? 0) + (step.removed ?? 0)
        return lines <= 12 ? 1 : (lines <= 80 ? 2 : 3)
    }

    /// What a call's blow says: the lines it wrote and took out, else the thing it was about.
    static func sayings(for step: AgentStep, monument: String?) -> [ColosseumSaying] {
        if let monument { return [ColosseumSaying(text: monument, tone: .own)] }
        let object = step.object.map(short)
        if step.outcome == .failed { return object.map { [ColosseumSaying(text: $0, tone: .fail)] } ?? [] }
        var out: [ColosseumSaying] = []
        if let added = step.added, added > 0 { out.append(ColosseumSaying(text: "+\(added)", tone: .plus)) }
        if let removed = step.removed, removed > 0 { out.append(ColosseumSaying(text: "\u{2212}\(removed)", tone: .minus)) }
        if out.isEmpty, let object, !object.isEmpty { out.append(ColosseumSaying(text: object, tone: .own)) }
        return out
    }

    /// A command or a name as it is called out over the fight, where it is read in a second: whole
    /// words as far as they fit.
    static func short(_ object: String) -> String {
        let most = 26
        guard object.count > most else { return object }
        let cut = object.prefix(most)
        let whole = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return (whole.count >= 8 ? whole : cut).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }

    static var downWord: String { Localized.text("K.O.") }
    static var wonWord: String { Localized.text("Victory") }

    /// Everything the fight may come to say before the next page, so it is set beforehand.
    static func callouts(for wall: AgentWall) -> [String] {
        var out: [String] = []
        for tile in wall.tiles {
            for step in tile.steps.prefix(5) where step.outcome != .running {
                let plan = step.kind == .taskTracking ? tile.brief.plan.map { "\($0.done)/\($0.total)" } : nil
                out += sayings(for: step, monument: plan).map(\.text)
            }
            out += sayings(for: tile)
        }
        if !wall.tiles.isEmpty { out += [downWord, wonWord] }
        var seen: Set<String> = []
        return out.filter { seen.insert($0).inserted }
    }

    /// What a tile's call now out will say when it comes back, as far as it is known.
    private static func sayings(for tile: WallTile) -> [String] {
        guard let step = tile.steps.first(where: { $0.outcome == .running }) else { return [] }
        return step.object.map { [short($0)] } ?? []
    }

    /// What it does as its state changes: frozen, down, triumphant.
    private mutating func change(_ index: Int, to stance: ColosseumStance, at time: Double) {
        let was = fighters[index].stance
        fighters[index].stance = stance
        fighters[index].stanceSince = time
        guard let isle = isle(fighters[index].slot), !isStill else { return rest(index, at: time) }
        let size = isle.size
        let body = isle.home.offset(0, -size * 0.5)
        if !stance.fights {
            fighters[index].queue = []
            let here = fighters[index].act.place(at: time).point
            if here.distance(to: isle.home) > size * 0.5 {
                var act = resting(isle.slot, at: time, seed: fighters[index].nextSeed())
                act.move = .leap
                act.from = here
                act.out = flight(from: here, to: isle.home, on: isle, crosses: abs(here.y - isle.home.y) > size * 0.4)
                act.flightTime = 0.30
                fighters[index].act = act
                fighters[index].stanceSince = time + 0.30
            } else if fighters[index].act.move != .arrive {
                rest(index, at: time)
            }
        } else if fighters[index].act.isHeld, stance != .fighting, fighters[index].running == nil {
            rest(index, at: time)
        }
        let since = fighters[index].stanceSince
        if was == .frozen, stance != .frozen {
            spark(.shatter, time, 0.9, at: body, size: size, tint: glow(palette.needs))
            shake(at: time, size * 0.02)
        }
        switch stance {
        case .knockout:
            spark(.burst, since, 0.7, at: body, size: size, tint: glow(palette.failed), seed: fighters[index].nextSeed())
            say(ColosseumSaying(text: Self.downWord, tone: .fail), over: isle, start: since + 0.05, duration: 2.2, scale: 1.7)
            shake(at: since, size * 0.07)
            shock(since, at: isle.home, 1.2)
            cheer(since + 0.2, 0.4, glow(palette.failed))
        case .victory:
            cheer(since, 1, fighters[index].guise.glow)
            spark(.petals, since, 3.4, at: isle.home, size: size, tint: fighters[index].guise.glow, seed: fighters[index].nextSeed())
            say(ColosseumSaying(text: Self.wonWord, tone: .win), over: isle, start: since + 0.05, duration: 2.0, scale: 1.5)
        case .frozen:
            spark(.ring, since, 0.7, at: isle.home, size: size * 0.8, tint: glow(palette.needs))
            shock(since, at: isle.home, 0.5)
        default:
            break
        }
    }

    private func glow(_ ink: WallInk) -> Light { Light(Float(ink.red), Float(ink.green), Float(ink.blue)) }

    private mutating func stoneLaid(_ index: Int, at time: Double) {
        guard !isStill, let isle = isle(fighters[index].slot) else { return }
        spark(.dust, time + 0.42, 0.6, at: isle.monument, size: isle.unit * 90, tint: Light(0.7, 0.62, 0.55))
        spark(.ring, time + 0.42, 0.5, at: isle.monument, size: isle.unit * 80, tint: fighters[index].guise.glow)
    }

    /// Seats the helpers behind their agent, each in the place it first took.
    private mutating func gather(_ index: Int, at time: Double) {
        let workers = fighters[index].tile.workers.filter { $0.kind == .agent && !$0.state.isFinished }
        let live = Set(workers.map(\.id))
        for n in fighters[index].helpers.indices where fighters[index].helpers[n].leaving == nil {
            if !live.contains(fighters[index].helpers[n].id) { fighters[index].helpers[n].leaving = time }
        }
        for worker in workers {
            if let n = fighters[index].helpers.firstIndex(where: { $0.id == worker.id && $0.leaving == nil }) {
                let moved = fighters[index].helpers[n].worker.words != worker.words
                fighters[index].helpers[n].worker = worker
                if moved { dart(index, n, at: time) }
                continue
            }
            let taken = Set(fighters[index].helpers.map(\.place))
            guard let place = (0..<Self.helpersShown).first(where: { !taken.contains($0) }) else { continue }
            fighters[index].helpers.append(ColosseumHelper(worker, place: place, at: time))
        }
    }

    static let helpersShown = 5

    /// Where a helper stands: behind its agent, the first nearest; where the agent stands in the
    /// middle, on either side of it in turn, the side away from the monument first.
    static func post(_ place: Int, on isle: ColosseumLayout.Isle) -> ColosseumPoint {
        let small = isle.size * helperSize
        let near = isle.size * 0.50 + small * 0.52
        let isBetween = abs(isle.fighterShare - 0.5) < 0.05
        let side: Double = isBetween && place % 2 == 0 ? 1 : -1
        let row = isBetween ? place / 2 : place
        let x = isle.home.x + side * isle.facing * (near + small * 0.86 * Double(row))
        let edge = 22 * isle.unit + small * 0.5
        return ColosseumPoint(
            x: ColosseumMath.clamp(x, isle.cell.x + edge, isle.cell.maxX - edge), y: isle.back(row % 2 == 0 ? 0.18 : 0.46))
    }

    static let helperSize = 0.40

    /// A helper that turned to something new throws a dart of its own.
    private mutating func dart(_ index: Int, _ n: Int, at time: Double) {
        fighters[index].helpers[n].stirred = time
        guard !isStill, fighters[index].stance.stands, let isle = isle(fighters[index].slot) else { return }
        let seed = fighters[index].nextSeed()
        guard let rival = rival(of: index, seed: seed), let ground = self.isle(rival) else { return }
        let hand = Self.post(fighters[index].helpers[n].place, on: isle).offset(0, -isle.size * 0.24)
        let body = shield(of: ground, from: hand)
        spark(
            .bolt, time + 0.15, 0.40, at: hand, to: body, size: isle.size * 0.55, tint: fighters[index].guise.glow, seed: seed,
            behind: covered(from: isle, to: ground))
        strike(time + 0.55, slot: rival, from: hand, 0.35)
    }
}
