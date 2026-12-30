import CodingAgentKit
import Foundation

extension HuntWar {
    mutating func update(_ index: Int, _ tile: WallTile, at time: Double) {
        let old = agents[index].hero.tile, was = agents[index].hero.stance
        agents[index].hero.tile = tile
        agents[index].hero.leaving = nil
        if old.chip != tile.chip || old.crest != tile.crest { agents[index].hero.guise = ColosseumGuise(tile, palette: palette) }
        if let was = old.contextShare, let now = tile.contextShare, was - now >= ColosseumWar.compacted { push(index, ColosseumOrder(step: nil, move: .heal, outcome: .done)) }
        follow(index, at: time)
        let stance = ColosseumStance(tile.state)
        guard stance != was else { return }
        agents[index].hero.stance = stance
        agents[index].hero.stanceSince = time
        if !stance.stands, agents[index].hero.act.move == .chant { agents[index].hero.act.ends = min(agents[index].hero.act.ends, time) }
        guard !isStill, reels != nil else { return }
        switch stance {
        case .victory where was.stands && tiger.isUp: finish(index, at: time)
        case .knockout: owe(index, at: time)
        default: break
        }
    }

    /// Reads what became of each call since the last time.
    mutating func follow(_ index: Int, at time: Double) {
        let steps = agents[index].hero.tile.steps, before = agents[index].hero.known
        agents[index].hero.known = Dictionary(steps.map { ($0.id, $0.outcome) }, uniquingKeysWith: { first, _ in first })
        for step in steps.reversed() where step.kind != .question {
            let was = before[step.id]
            guard was != step.outcome else { continue }
            if step.outcome == .running {
                push(index, ColosseumOrder(step: step, move: ColosseumMove(step), outcome: .running))
            } else if step.outcome == .failed {
                agents[index].hero.queue.removeAll { $0.step?.id == step.id }
                if agents[index].hero.act.step == step.id { agents[index].hero.act = RaidAct() }
                owe(index, at: time)
            } else if agents[index].hero.act.step == step.id, agents[index].hero.act.move == .chant {
                agents[index].hero.act.ends = time
                agents[index].hero.queue.insert(ColosseumOrder(step: step, move: agents[index].hero.act.call, outcome: step.outcome), at: 0)
            } else if let waiting = agents[index].hero.queue.firstIndex(where: { $0.step?.id == step.id }) {
                agents[index].hero.queue[waiting].step = step
                agents[index].hero.queue[waiting].outcome = step.outcome
            } else {
                push(index, ColosseumOrder(step: step, move: ColosseumMove(step), outcome: step.outcome))
            }
        }
        let listed = agents[index].hero.known, act = agents[index].hero.act
        agents[index].hero.queue.removeAll { order in order.outcome == .running && order.step.map { listed[$0.id] == nil } ?? false }
        if act.move == .chant, act.ends == .infinity, act.step.map({ listed[$0] == nil }) ?? true { agents[index].hero.act.ends = time }
    }

    private mutating func push(_ index: Int, _ order: ColosseumOrder) {
        guard !isStill else { return }
        agents[index].hero.queue.append(order)
        if agents[index].hero.queue.count > ColosseumFighter.queueCap { agents[index].hero.queue.removeFirst() }
    }

    /// Something of its failed: the tiger gets it.
    private mutating func owe(_ index: Int, at time: Double) {
        guard !isStill, reels != nil else { return agents[index].hero.hurt = time }
        agents[index].owes = agents[index].owes ?? time
    }

    /// Finds an agent something to do once it is done with the last thing.
    mutating func plan(_ index: Int) {
        let act = agents[index].hero.act
        guard agents[index].hero.leaving == nil, clock >= act.ends, agents[index].slip == nil else { return }
        if act.move == .dash {
            agents[index].hero.act = RaidAct()
            return withdraw(index)
        }
        if let order = agents[index].hero.queue.first, agents[index].hero.stance.stands || order.outcome != .running {
            agents[index].hero.queue.removeFirst()
            return take(order, index)
        }
        if act.move != .ready { agents[index].hero.act = RaidAct() }
        guard agents[index].hero.stance == .fighting, clock >= agents[index].rests, tiger.isUp else { return }
        steady(index)
    }

    /// Whether it is next to the tiger, or free to run there, so that it may strike from close by.
    private func isNear(_ index: Int) -> Bool {
        guard field.isLine else { return true }
        let mine = agents[index].x - tiger.at.x
        return !agents.indices.contains { other in
            let theirs = agents[other].x - tiger.at.x
            return other != index && agents[other].hero.leaving == nil && theirs * mine > 0 && abs(theirs) < abs(mine)
        }
    }

    /// Words are coming in: it strikes now from close by and now from where it is.
    private mutating func steady(_ index: Int) {
        let isHunted = tiger.target == agents[index].id && tiger.mood == .chasing
        let dashes = agents.filter { $0.hero.act.move == .dash }.count
        agents[index].rests = clock + 1.0 + Double(chance()) * 1.8
        guard !isHunted || chance() < 0.4 else { return }
        if !isHunted, dashes < 2, chance() < 0.62, isNear(index), tiger.mood != .leaping, tiger.mood != .swatting {
            return cut(index, times: 1 + Int(chance() * 2.4), weight: 0.32, step: nil)
        }
        shoot(index)
    }

    private mutating func shoot(_ index: Int) {
        let hero = agents[index].hero, seed = agents[index].hero.nextSeed(), from = agents[index].gait.at
        let lands = clock + 0.16 + 0.22 + 0.05 * Double((tiger.at - from).long)
        agents[index].hero.act = RaidAct(move: .shoot, call: .jab, gear: .staff, element: hero.element, begins: clock, lands: [lands], ends: clock + 0.8, seed: seed, spot: from)
        strikes.append(
            RaidStrike(
                kind: .bolt, element: hero.element, begins: clock + 0.16, lands: lands, from: from + RaidPlace(0, 0.55, 0.1), to: tiger.mark(seed), tint: hero.guise.glow, amount: 1,
                weight: 0.26, seed: seed))
    }

    /// In, as many cuts as it is asked for, and out again.
    private mutating func cut(_ index: Int, times: Int, weight: Double, step: AgentStep?) {
        let hero = agents[index].hero, seed = agents[index].hero.nextSeed(), from = agents[index].gait.at
        let first = clock + 0.20 + 0.075 * Double((tiger.at - from).long), lands = (0..<times).map { first + Double($0) * 0.19 }
        agents[index].start = from
        agents[index].hero.act = RaidAct(
            move: .dash, step: step?.id, call: step == nil ? .rest : .strike, gear: .sword, element: hero.element, begins: clock, lands: lands, ends: (lands.last ?? first) + 0.14,
            seed: seed, spot: beside(index))
        for (n, moment) in lands.enumerated() {
            let isLast = n == times - 1
            strikes.append(
                RaidStrike(
                    kind: .cut, element: hero.element, begins: moment - 0.10, lands: moment, from: from, to: tiger.mark(seed), tint: hero.guise.glow, amount: 1,
                    weight: isLast && step != nil ? max(weight, 0.7) : weight, seed: seed &+ UInt64(n), isGreat: isLast && step != nil))
        }
    }

    /// Where it strikes from: at the flank of the tiger that it is on.
    private func beside(_ index: Int) -> RaidPlace {
        let at = agents[index].gait.at, side: Float = at.x < tiger.at.x ? -1 : 1
        return field.holds(tiger.at + RaidPlace(side * HuntField.long * 0.52, 0, field.isLine ? 0.02 : (at.z > tiger.at.z ? 0.40 : -0.30)), half: 0.4)
    }

    /// Everything it has, for a turn that ended well.
    private mutating func finish(_ index: Int, at time: Double) {
        let hero = agents[index].hero, seed = agents[index].hero.nextSeed(), lands = time + 1.0, from = agents[index].gait.at
        agents[index].slip = nil
        agents[index].hero.queue.removeAll()
        agents[index].hero.act = RaidAct(move: .release, call: .cast, gear: .staff, element: .light, begins: time, lands: [lands], ends: lands + 0.5, seed: seed, spot: from)
        strikes.append(
            RaidStrike(
                kind: .meteor, element: .light, begins: time + 0.1, lands: lands, from: from, to: tiger.mark(seed), tint: hero.guise.glow, amount: 1, weight: 1, seed: seed, isGreat: true))
    }

    /// Takes up a call: held for as long as it is out, let go of when it is back.
    private mutating func take(_ order: ColosseumOrder, _ index: Int) {
        let hero = agents[index].hero, seed = agents[index].hero.nextSeed(), from = agents[index].gait.at
        if order.move == .heal {
            agents[index].hero.act = RaidAct(move: .mend, call: .heal, gear: .globe, element: .light, begins: clock, lands: [clock + 0.3], ends: clock + 1.3, seed: seed, spot: from)
            agents[index].hero.mended = clock + 0.25
            return
        }
        let spell = order.step.map(ColosseumSpell.init) ?? .bolt, element: RaidElement
        switch (order.move, spell) {
        case (.cast, .trial): element = .fire
        case (.cast, .quake): element = .thunder
        case (.cast, .launch), (.study, _): element = .light
        case (.call, _): element = .ice
        default: element = hero.element
        }
        guard order.outcome != .running else {
            agents[index].hero.act = RaidAct(
                move: .chant, step: order.step?.id, call: order.move, spell: spell, gear: order.move.gear ?? .staff, element: element, begins: clock, ends: .infinity, seed: seed, spot: from)
            return
        }
        guard tiger.isUp else { return }
        agents[index].rests = max(agents[index].rests, clock + 1.6)
        switch order.move {
        case .strike, .jab:
            let written = (order.step?.added ?? 0) + (order.step?.removed ?? 0)
            guard isNear(index) else { return release(order, index, .bolt, element: element, weight: 0.62) }
            cut(index, times: order.move == .jab ? 1 : (written > 60 ? 4 : (written > 12 ? 3 : 2)), weight: 0.45, step: order.step)
        case .cast: release(order, index, spell == .launch ? .meteor : .beam, element: element, weight: 0.85)
        case .call: release(order, index, .meteor, element: element, weight: 0.8)
        case .scan, .study: release(order, index, .scan, element: element, weight: 0.3)
        case .summon, .build:
            agents[index].hero.act = RaidAct(
                move: .release, step: order.step?.id, call: order.move, gear: order.move.gear ?? .horn, element: .light, begins: clock, lands: [clock + 0.4], ends: clock + 0.9, seed: seed, spot: from)
        case .rest, .backfire, .heal, .arrive, .leap: break
        }
    }

    private mutating func release(_ order: ColosseumOrder, _ index: Int, _ kind: RaidStrike.Kind, element: RaidElement, weight: Double) {
        let hero = agents[index].hero, seed = agents[index].hero.nextSeed(), from = agents[index].gait.at, lands = clock + (kind == .scan ? 0.45 : 0.72)
        agents[index].hero.act = RaidAct(
            move: .release, step: order.step?.id, call: order.move, gear: order.move.gear ?? .staff, element: element, begins: clock, lands: [lands], ends: lands + 0.35, seed: seed, spot: from)
        strikes.append(
            RaidStrike(
                kind: kind, element: element, begins: clock + 0.1, lands: lands, from: from + RaidPlace(0, 0.75, 0.1), to: tiger.mark(seed), tint: hero.guise.glow, amount: 1, weight: weight,
                seed: seed, isGreat: weight > 0.8 && kind != .bolt))
    }

    /// Back out of reach after a blow of its own.
    private mutating func withdraw(_ index: Int) {
        let at = agents[index].gait.at, side: Float = at.x < tiger.at.x ? -1 : 1
        throwback(index, by: RaidPlace(side * (1.3 + 0.7 * chance()), 0, field.isLine ? 0 : (chance() - 0.5) * 1.6), lasts: 0.36, high: 0.38)
    }

    /// Sends it through the air to `by` from where it is.
    mutating func throwback(_ index: Int, by: RaidPlace, lasts: Double, high: Float, isPast: Bool = false) {
        let from = agents[index].gait.at
        agents[index].slip = HuntAgent.Slip(from: from, to: field.holds(from + by, half: 0.5), begins: clock, ends: clock + lasts, high: high, isPast: isPast)
    }

    /// Takes an agent on: through the air if it is, in to the tiger if it strikes, and else wherever it wants to be.
    mutating func run(_ index: Int, _ passed: Double) {
        let k = Float(passed), was = agents[index].gait.at, act = agents[index].hero.act
        if let slip = agents[index].slip {
            let share = Float(ColosseumMath.unit((clock - slip.begins) / (slip.ends - slip.begins)))
            var at = RaidPlace.mix(slip.from, slip.to, ColosseumFloat.mix(share, ColosseumFloat.out(share), 0.5))
            if slip.isPast { at.z -= 0.55 * ColosseumFloat.bump(share, 0, 1) }
            agents[index].gait.at = at
            agents[index].gait.up = slip.high * 4 * share * (1 - share)
            agents[index].gait.speed = (at - was) / max(0.001, k) * 0.5
            if share >= 1 {
                agents[index].slip = nil
                agents[index].gait.up = 0
                thuds.append(Thud(at: at, time: clock, size: 0.4))
            }
            return
        }
        if act.move == .dash, let first = act.lands.first, clock >= act.begins {
            let goal = beside(index), share = ColosseumFloat.smooth(Float((clock - act.begins - 0.05) / max(0.08, first - act.begins - 0.09)))
            agents[index].gait.at = .mix(agents[index].start, goal, share)
            agents[index].gait.speed = share < 1 ? (agents[index].gait.at - was) / max(0.001, k) : RaidPlace()
            return
        }
        let (wish, brisk) = agents[index].hero.leaving != nil ? (RaidPlace(), 1) : wish(index)
        agents[index].gait.speed = agents[index].gait.speed + (wish - agents[index].gait.speed) * (1 - exp(-k * brisk))
        agents[index].gait.at = agents[index].gait.at + agents[index].gait.speed * k
        if agents[index].hero.moved > -50, clock - agents[index].hero.joined < 1.2 { return }
        let held = field.holds(agents[index].gait.at, half: 0.5)
        if held.x != agents[index].gait.at.x { agents[index].gait.speed.x *= 0.3 }
        if held.z != agents[index].gait.at.z { agents[index].gait.speed.z *= 0.3 }
        agents[index].gait.at = held
    }

    /// Which way it wants to go now and how fast, and how soon it is on its way there.
    private func wish(_ index: Int) -> (RaidPlace, Float) {
        let one = agents[index], at = one.gait.at
        guard !one.isFixed else { return (RaidPlace(), 9) }
        func toward(_ goal: RaidPlace, most: Float, eager: Float = 2.6) -> RaidPlace {
            let to = goal - at, far = to.long
            return far < 0.05 ? RaidPlace() : to.way * min(most, far * eager)
        }
        let isHeld = one.hero.act.move == .chant || one.hero.act.move == .release || one.hero.stance == .meditating, slows: Float = isHeld ? 0.72 : 1
        guard one.isIn else { return (toward(field.isLine ? RaidPlace(at.x, 0, field.back * 0.6) : corner(index), most: 1.5), 5) }
        let isHunted = tiger.target == one.id && (tiger.mood == .chasing || tiger.mood == .stalking)
        if field.isLine { return (toward(post(index, isHunted: isHunted), most: isHunted ? 4.4 : 3.6, eager: isHunted ? 6 : 3) * slows, isHunted ? 11 : 6) }
        guard isHunted, tiger.mood == .chasing else { return (toward(stretch(index), most: 2.9) * slows, 5) }
        return (flight(at) * (4.6 * slows), 10)
    }

    /// Where an agent of a line stands: as far from the next one as there is room for on its side of the tiger.
    private func post(_ index: Int, isHunted: Bool) -> RaidPlace {
        let mine = agents[index].x - tiger.at.x, side: Float = mine < 0 ? -1 : 1, edge = field.reach(at: 0, half: 0.52)
        let row = agents.indices.filter { agents[$0].hero.leaving == nil && (agents[$0].x - tiger.at.x) * side > 0 }.sorted { abs(agents[$0].x - tiger.at.x) < abs(agents[$1].x - tiger.at.x) }
        let rank = Float(row.firstIndex(of: index) ?? 0), nearest = tiger.at.x + side * (HuntField.long * 0.5 + 0.75)
        let free = side > 0 ? max(0, edge - nearest) : max(0, nearest + edge), step = free / Float(max(1, row.count))
        let sway = 0.22 * sin(Float(clock.truncatingRemainder(dividingBy: 900)) * (1.1 + 0.2 * rank) + Float(agents[index].hero.seed % 60))
        return RaidPlace(nearest + side * step * (rank + (isHunted ? 0.95 : 0.45)) + sway, 0, 0)
    }

    /// Where one that is not hunted keeps itself on open ground: in a stretch of its own to one side of the tiger, nearer
    /// or further than whoever has the next, so that nobody stands before anybody. One there is no stretch left for goes
    /// round to the other side.
    private func stretch(_ index: Int) -> RaidPlace {
        let depths: [Float] = [0.16, 0.62, 0.34, 0.84], z = ColosseumFloat.mix(field.front, field.back, depths[agents[index].hero.slot % depths.count])
        let edge = field.reach(at: z, half: 0.55), clear = HuntField.long * 0.5 + 0.85
        func row(_ side: Float) -> [Int] {
            agents.indices.filter { agents[$0].isIn && (agents[$0].x - tiger.at.x) * side > 0 }.sorted { abs(agents[$0].x - tiger.at.x) < abs(agents[$1].x - tiger.at.x) }
        }
        func free(_ side: Float) -> Float { max(0, edge - side * tiger.at.x - clear) }
        var side: Float = agents[index].x < tiger.at.x ? -1 : 1, rank = Float(row(side).firstIndex(of: index) ?? 0), count = Float(max(1, row(side).count))
        if rank > 0, rank == count - 1, free(side) / count < 1.05, free(-side) / Float(row(-side).count + 1) > free(side) / count { (side, rank, count) = (-side, 0, Float(row(-side).count + 1)) }
        let step = min(2.3, free(side) / count), sway = 0.25 * sin(Float(clock.truncatingRemainder(dividingBy: 900)) * 1.2 + Float(agents[index].hero.seed % 60))
        let place = RaidPlace(tiger.at.x + side * (clear + step * (rank + 0.35)) + sway, 0, z)
        return field.holds(besideWaiting(place), half: 0.55)
    }

    /// The place next to it from which nobody hides one that waits for an answer.
    private func besideWaiting(_ place: RaidPlace) -> RaidPlace {
        guard let one = agents.first(where: { $0.isFixed && $0.hero.leaving == nil && abs($0.x - place.x) < 1.45 }) else { return place }
        let side: Float = one.x > field.reach(at: place.z, half: 2.0) ? -1 : (one.x < -field.reach(at: place.z, half: 2.0) ? 1 : (place.x < one.x ? -1 : 1))
        return RaidPlace(one.x + side * 1.45, 0, place.z)
    }

    /// Away from the tiger, and along the edge of the ground where there is no more of it.
    private func flight(_ at: RaidPlace) -> RaidPlace {
        let from = at - tiger.at, side: Float = abs(from.x) > 0.25 ? (from.x < 0 ? -1 : 1) : Float(tiger.facing)
        let room = field.reach(at: at.z, half: 0.5) - side * at.x, middle = ColosseumFloat.mix(field.back, field.front, 0.5)
        let deep: Float = at.z > middle ? -1 : 1, squeezed = 1 - ColosseumFloat.smooth((room - 0.3) / 1.4)
        return RaidPlace(side * (1 - squeezed * 0.8), 0, ColosseumFloat.mix(from.z > 0 ? 0.35 : -0.35, deep, squeezed)).way
    }

    /// The far edge of the ground, where whoever has no part in it stands.
    private func corner(_ index: Int) -> RaidPlace {
        let out = agents.indices.filter { !agents[$0].isIn && !agents[$0].isFixed && agents[$0].hero.leaving == nil }, rank = Float(out.firstIndex(of: index) ?? 0), reach = field.reach(at: field.back, half: 0.7)
        return RaidPlace(out.count == 1 ? reach * (agents[index].x < 0 ? -0.7 : 0.7) : -reach + 2 * reach * rank / Float(out.count - 1), 0, field.back)
    }

    /// Bends a body to how it runs: hop after hop, leaning the way it goes, its face to the tiger unless it flees from it.
    mutating func bend(_ index: Int, _ passed: Double) {
        let k = Float(passed), speed = agents[index].gait.speed, fast = (speed.x * speed.x + speed.z * speed.z * 0.5).squareRoot()
        let isFleeing = tiger.target == agents[index].id && tiger.mood == .chasing && fast > 1.2, run = ColosseumFloat.unit(fast / 2.6)
        if isFleeing, clock - agents[index].glanced > 0.7 + Double(agents[index].hero.seed % 6) * 0.12 { agents[index].glanced = clock }
        let isGlancing = isFleeing && clock - agents[index].glanced < 0.32
        let looks: Float = (isFleeing && !isGlancing) || (agents[index].hero.leaving == nil && !agents[index].isIn && fast > 0.6) ? speed.x : tiger.at.x - agents[index].x
        if looks * agents[index].gait.facing < -0.25, clock - agents[index].turned > 0.28, !agents[index].isFixed {
            agents[index].gait.facing = looks < 0 ? -1 : 1
            agents[index].turned = clock
        }
        agents[index].hero.place = agents[index].gait.at
        guard agents[index].slip == nil else {
            agents[index].gait.tilt += (ColosseumFloat.clamp(-speed.x * 0.10, -0.42, 0.42) - agents[index].gait.tilt) * (1 - exp(-k * 16))
            return agents[index].gait.stretch = 1.05
        }
        agents[index].gait.stride += k * (2.4 + 1.5 * run) * (run > 0.06 ? 1 : 0)
        let part = agents[index].gait.stride - agents[index].gait.stride.rounded(.down), hop = sin(part * .pi)
        agents[index].gait.up = 0.20 * run * hop
        agents[index].gait.stretch = 1 + run * (hop > 0.35 ? 0.06 : -0.09)
        agents[index].gait.tilt += (ColosseumFloat.clamp(speed.x * 0.055, -0.24, 0.24) - agents[index].gait.tilt) * (1 - exp(-k * 12))
    }

    /// Keeps everybody apart: in a line by never letting two of them come closer than each is wide, and elsewhere by
    /// pushing apart whoever would hide another.
    mutating func part(_ passed: Double) {
        if field.isLine { line() } else { spread(Float(passed)) }
    }

    private func isLoose(_ one: HuntAgent) -> Bool { one.slip?.isPast == true || one.hero.leaving != nil || (one.hero.moved > -50 && clock - one.hero.joined < 1.2) }

    private mutating func line() {
        let row = agents.indices.filter { !isLoose(agents[$0]) }.sorted { agents[$0].x < agents[$1].x }
        guard !row.isEmpty else { return }
        let edge = field.reach(at: 0, half: 0.50), gap = min(1.06, 2 * edge / Float(max(1, row.count - 1)))
        let isClose = tiger.mood == .leaping || tiger.mood == .swatting
        func give(_ index: Int) -> Float { agents[index].isIn ? (agents[index].hero.act.move == .dash || isClose ? 0.95 : 1.45) : 0 }
        for _ in 0..<4 {
            for index in row where give(index) > 0 {
                let off = agents[index].x - tiger.at.x, side: Float = off < 0 ? -1 : 1
                if abs(off) < give(index) { agents[index].gait.at.x = ColosseumFloat.clamp(tiger.at.x + side * give(index), -edge, edge) }
            }
            for (a, b) in zip(row, row.dropFirst()) where agents[b].x - agents[a].x < gap {
                let short = (gap - (agents[b].x - agents[a].x)) / 2
                agents[a].gait.at.x = max(-edge, agents[a].x - short)
                agents[b].gait.at.x = min(edge, agents[b].x + short)
            }
        }
    }

    /// How far from one another two of them stand clear of each other: across, and in depth, which is seen from so low
    /// that it takes twice as much.
    private static let apart = SIMD2<Float>(1.35, 2.6)

    /// Where the tiger has left the agents on one side of it less ground than it takes to tell them apart, the one next to
    /// it jumps over to the other side.
    mutating func vault() {
        guard field.isLine, tiger.isUp, !agents.contains(where: { $0.slip?.isPast == true }) else { return }
        let edge = field.reach(at: 0, half: 0.5), clear: Float = 1.45, each: Float = 0.98
        func row(_ side: Float) -> [Int] {
            agents.indices.filter { agents[$0].hero.leaving == nil && (agents[$0].x - tiger.at.x) * side > 0 }.sorted { abs(agents[$0].x - tiger.at.x) < abs(agents[$1].x - tiger.at.x) }
        }
        for side: Float in [-1, 1] {
            let here = row(side), there = row(-side)
            guard here.count > 1, edge - side * tiger.at.x < clear + Float(here.count - 1) * each, edge + side * tiger.at.x > clear + Float(there.count) * each else { continue }
            guard let index = here.first(where: { !agents[$0].isFixed && agents[$0].slip == nil && agents[$0].hero.act.move != .dash && agents[$0].owes == nil }) else { continue }
            return throwback(index, by: RaidPlace(-side * (abs(agents[index].x - tiger.at.x) + 1.7), 0, 0), lasts: 0.44, high: 0.30, isPast: true)
        }
    }

    /// Whether there is next to no ground behind it to give way over, seen from the tiger.
    func isAtEnd(_ index: Int) -> Bool {
        let at = agents[index].gait.at, side: Float = at.x < tiger.at.x ? -1 : 1
        return field.reach(at: at.z, half: 0.5) - side * at.x < 0.5
    }

    /// Lets go of whoever the tiger has had at an end of the ground for a moment: every step back from there is into the
    /// wall, so it goes round behind the tiger instead.
    mutating func free() {
        for index in agents.indices {
            let to = agents[index].gait.at - tiger.at
            guard tiger.isUp, agents[index].hero.leaving == nil, !agents[index].isFixed, abs(to.x) < 2, abs(to.z) < 1.4, isAtEnd(index) else {
                agents[index].pressed = nil
                continue
            }
            let since = agents[index].pressed ?? clock
            agents[index].pressed = since
            guard clock - since > 0.45, agents[index].owes == nil, agents[index].slip == nil, agents[index].hero.act.move != .dash, tiger.mood != .leaping else { continue }
            pass(index)
        }
    }

    /// Has it jump round behind the tiger to the ground on its other side.
    mutating func pass(_ index: Int) {
        let to = agents[index].gait.at - tiger.at, side: Float = to.x < 0 ? -1 : 1
        agents[index].pressed = nil
        agents[index].rests = max(agents[index].rests, clock + 0.8)
        throwback(index, by: RaidPlace(-side * (abs(to.x) + 2.3), 0, 0), lasts: 0.46, high: 0.30, isPast: true)
    }

    private mutating func spread(_ passed: Float) {
        let k = 1 - exp(-passed * 26), there = agents.indices.filter { !isLoose(agents[$0]) }
        for (n, a) in there.enumerated() {
            for b in there.dropFirst(n + 1) {
                let off = agents[b].gait.at - agents[a].gait.at, far = SIMD2(off.x / Self.apart.x, off.z / Self.apart.y), long = (far.x * far.x + far.y * far.y).squareRoot()
                guard long < 1 else { continue }
                let way = long > 0.02 ? far / long : SIMD2(1, 0), push = RaidPlace(way.x * Self.apart.x, 0, way.y * Self.apart.y) * ((1 - long) * 0.5 * k)
                let holdsA = agents[a].isFixed || agents[a].hero.act.move == .dash, holdsB = agents[b].isFixed || agents[b].hero.act.move == .dash
                if !holdsA { agents[a].gait.at = field.holds(agents[a].gait.at - push * (holdsB ? 2 : 1), half: 0.5) }
                if !holdsB { agents[b].gait.at = field.holds(agents[b].gait.at + push * (holdsA ? 2 : 1), half: 0.5) }
            }
            guard agents[a].hero.act.move != .dash, agents[a].slip == nil, !agents[a].isFixed, tiger.mood != .leaping else { continue }
            let off = agents[a].gait.at - tiger.at, far = SIMD2(off.x / 1.5, off.z / 1.1), long = (far.x * far.x + far.y * far.y).squareRoot()
            guard long < 1 else { continue }
            let way = long > 0.02 ? far / long : SIMD2(off.x < 0 ? -1 : 1, 0)
            agents[a].gait.at = field.holds(agents[a].gait.at + RaidPlace(way.x * 1.5, 0, way.y * 1.1) * ((1 - long) * k), half: 0.5)
        }
    }
}
