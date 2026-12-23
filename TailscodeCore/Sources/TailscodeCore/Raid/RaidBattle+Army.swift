import CodingAgentKit
import Foundation

extension RaidBattle {
    /// Takes in what the sessions are at now: who came and who went, what each of them asked for and what
    /// came of it.
    mutating func read(_ muster: [RaidMuster], palette: WallPalette, field: RaidField, at time: Double, tempo: some RaidTempo) {
        self.palette = palette
        let isElsewhere = self.field.isElsewhere(than: field)
        self.field = field
        let here = Dictionary(muster.map { ($0.tile.id, $0) }, uniquingKeysWith: { first, _ in first })
        for index in heroes.indices where heroes[index].leaving == nil && here[heroes[index].id] == nil { heroes[index].leaving = time }
        let first = heroes.isEmpty
        for one in muster.sorted(by: { $0.slot < $1.slot }) {
            if let index = heroes.firstIndex(where: { $0.id == one.tile.id }) {
                heroes[index].slot = one.slot
                update(index, one.tile, at: time, tempo: tempo)
            } else {
                let guise = ColosseumGuise(one.tile, palette: palette), seed = ColosseumMath.seed(one.tile.id)
                var hero = RaidHero(one, guise: guise, at: field.hero(one.slot, of: muster.count), from: field.gate(for: seed), time)
                if first || isStill { hero.moved = -99 }
                heroes.append(hero)
                follow(heroes.count - 1, at: time, tempo: tempo)
            }
        }
        let count = (muster.map(\.slot).max() ?? 0) + 1
        for index in heroes.indices where heroes[index].leaving == nil {
            let place = field.hero(heroes[index].slot, of: count)
            guard heroes[index].place != place else { continue }
            heroes[index].from = isElsewhere ? place : heroes[index].spot(at: time).place
            heroes[index].place = place
            heroes[index].moved = isElsewhere || isStill ? -99 : time
        }
        recruit(at: time, settles: first || isElsewhere)
        refit()
        let isEmpty = !heroes.contains { $0.leaving == nil }
        if stage != .spoils {
            spoils.hands = max(spoils.hands, heroes.filter { $0.leaving == nil }.count + soldiers.filter { $0.leaving == nil }.count)
        }
        if isEmpty {
            if stage == .camp { hum(at: time) } else { rest(at: time) }
        } else if !isEmpty, stage == .camp, isReady {
            meet(at: time, tempo: tempo)
            if metAt == 0 { metAt = time }
        }
    }

    /// How much of a boss one point of an army this strong takes: a fight is as long as it was meant to be
    /// whoever fights it, and shorter the more of them there are.
    private mutating func refit() {
        let hands = heroes.reduce(0.0) { $0 + ($1.leaving == nil && $1.stance.stands ? $1.might : 0) }
        let backed = Double(soldiers.filter { $0.isAwake && $0.leaving == nil }.count)
        let each = max(1, hands) * 34 + backed * 2.9
        let long = 54 + 76 / (1 + (max(0, hands - 1) + backed * 0.35) * 0.09)
        fit = 1 / (each * long)
    }

    private mutating func update(_ index: Int, _ tile: WallTile, at time: Double, tempo: some RaidTempo) {
        let old = heroes[index].tile
        heroes[index].tile = tile
        heroes[index].leaving = nil
        if old.chip != tile.chip || old.crest != tile.crest { heroes[index].guise = ColosseumGuise(tile, palette: palette) }
        if let share = tile.contextShare {
            if heroes[index].health == nil { heroes[index].health = ColosseumEase(1 - share) } else { heroes[index].health?.go(1 - share, at: time) }
        }
        if let was = old.contextShare, let now = tile.contextShare, was - now >= ColosseumWar.compacted {
            push(index, ColosseumOrder(step: nil, move: .heal, outcome: .done))
        }
        follow(index, at: time, tempo: tempo)
        let stance = ColosseumStance(tile.state)
        guard stance != heroes[index].stance else { return }
        let was = heroes[index].stance
        heroes[index].stance = stance
        heroes[index].stanceSince = time
        if !stance.stands, heroes[index].act.move == .chant { heroes[index].act.ends = min(heroes[index].act.ends, time) }
        let x = heroes[index].place.x
        switch stance {
        case .frozen: hear(.freeze, at: time, x: x)
        case .victory where was.stands:
            ended()
            guard isFighting, !isStill, life > 0.08 else { break }
            let begins = tempo.next(after: time + 0.1, division: 1), lands = tempo.after(begins, beats: 4)
            finisher(index, begins: begins, lands: lands)
            hear(.limitCharge, at: begins, gain: 0.7, x: x)
            hear(.limitRelease, at: lands - 0.05, gain: 0.9)
        case .victory, .bowing: ended()
        case .knockout:
            let id = heroes[index].id
            if !lashes.contains(where: { $0.hero == id && $0.begins > time }) { lash(index, at: time, tempo: tempo) }
        default: break
        }
        if was == .frozen, stance != .frozen { hear(.shatter, at: time, x: x) }
    }

    /// Counts a turn that ended well.
    private mutating func ended() {
        if stage != .spoils { spoils.turns += 1 }
    }

    /// Reads what became of each call since the last time.
    private mutating func follow(_ index: Int, at time: Double, tempo: some RaidTempo) {
        let steps = heroes[index].tile.steps, before = heroes[index].known
        heroes[index].known = Dictionary(steps.map { ($0.id, $0.outcome) }, uniquingKeysWith: { first, _ in first })
        for step in steps.reversed() where step.kind != .question {
            let was = before[step.id]
            guard was != step.outcome else { continue }
            if step.outcome == .running {
                push(index, ColosseumOrder(step: step, move: ColosseumMove(step), outcome: .running))
                continue
            }
            tally(step)
            if step.outcome == .failed {
                heroes[index].queue.removeAll { $0.step?.id == step.id }
                if heroes[index].act.step == step.id { heroes[index].act = RaidAct() }
                lash(index, at: time, tempo: tempo)
            } else if heroes[index].act.step == step.id, heroes[index].act.move == .chant {
                heroes[index].act.ends = time
                heroes[index].queue.insert(ColosseumOrder(step: step, move: heroes[index].act.call, outcome: step.outcome), at: 0)
            } else if let waiting = heroes[index].queue.firstIndex(where: { $0.step?.id == step.id }) {
                heroes[index].queue[waiting].step = step
                heroes[index].queue[waiting].outcome = step.outcome
            } else {
                push(index, ColosseumOrder(step: step, move: ColosseumMove(step), outcome: step.outcome))
            }
        }
        let listed = heroes[index].known
        heroes[index].queue.removeAll { order in order.outcome == .running && order.step.map { listed[$0.id] == nil } ?? false }
        if heroes[index].act.move == .chant, heroes[index].act.ends == .infinity, heroes[index].act.step.map({ listed[$0] == nil }) ?? true {
            heroes[index].act.ends = time
        }
    }

    private mutating func push(_ index: Int, _ order: ColosseumOrder) {
        guard !isStill else { return }
        heroes[index].queue.append(order)
        if heroes[index].queue.count > ColosseumFighter.queueCap { heroes[index].queue.removeFirst() }
    }

    /// Counts a call toward what was done while this one stood; what comes after it fell is the next one's.
    private mutating func tally(_ step: AgentStep) {
        guard stage != .falling || (boss == .regression && !hasRisen), stage != .spoils else { return }
        spoils.calls += 1
        switch step.kind {
        case .fileEdit?, .fileWrite?: spoils.files += 1
        case .shell?: spoils.commands += 1
        default: break
        }
    }

    /// A call that failed: the boss gets one in.
    private mutating func lash(_ index: Int, at time: Double, tempo: some RaidTempo) {
        guard !isStill else { return heroes[index].hurt = time }
        let begins = tempo.next(after: time + 0.05, division: 2), lands = tempo.after(begins, beats: 1)
        lashes.append(Lash(hero: heroes[index].id, begins: begins, lands: lands, seed: heroes[index].nextSeed()))
        hear(.swingHeavy, at: begins, gain: 0.7)
        hear(.impact(traits.element), at: lands, gain: 0.8, x: heroes[index].place.x)
    }

    /// A soldier for every sub-agent there is, and room for all of them.
    private mutating func recruit(at time: Double, settles: Bool) {
        var wanted: [RaidSoldier] = []
        let known = Dictionary(soldiers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for hero in heroes.filter({ $0.leaving == nil }).sorted(by: { $0.place.x < $1.place.x }) {
            for worker in hero.tile.workers where RaidSoldier.serves(worker) {
                guard wanted.count < Self.mostSoldiers else { break }
                var isAwake = true
                if case .quiet = worker.state { isAwake = false }
                let seed = ColosseumMath.seed(worker.id)
                var one = known[worker.id]
                    ?? RaidSoldier(
                        id: worker.id, seed: seed, hero: hero.id, arm: RaidSoldier.Arm(rawValue: Int(seed % 4)) ?? .footman, tint: hero.guise.glow, isAwake: isAwake,
                        place: RaidPlace(), from: field.gate(for: seed), moved: time, since: settles ? -99 : time)
                one.isAwake = isAwake
                one.tint = hero.guise.glow
                one.leaving = nil
                wanted.append(one)
            }
        }
        let count = wanted.count
        for n in wanted.indices {
            let place = field.soldier(n, of: count)
            guard wanted[n].place != place else { continue }
            let isNew = known[wanted[n].id] == nil
            wanted[n].from = isNew ? wanted[n].from : wanted[n].spot(at: time).place
            wanted[n].place = place
            wanted[n].moved = settles || isStill ? -99 : time + (isNew ? Double(n % 12) * 0.04 : 0)
        }
        let here = Set(wanted.map(\.id))
        let gone = soldiers.filter { !here.contains($0.id) }.map { one -> RaidSoldier in
            var one = one
            one.leaving = one.leaving ?? time
            return one
        }
        if !settles, wanted.contains(where: { known[$0.id] == nil }) { hear(.summon, at: time, gain: 0.7) }
        soldiers = wanted + gone
    }

    /// Finds a hero something to do once it is done with the last thing.
    mutating func plan(_ index: Int, at time: Double, tempo: some RaidTempo) {
        guard heroes[index].leaving == nil, time >= heroes[index].act.ends - Self.ahead else { return }
        let hero = heroes[index]
        let start = tempo.next(after: max(time + 0.05, min(hero.act.ends, time + Self.ahead) - 0.02), division: 2)
        if let order = hero.queue.first, hero.stance.stands || order.outcome != .running {
            heroes[index].queue.removeFirst()
            return take(order, index, at: start, tempo: tempo)
        }
        guard hero.stance == .fighting, hero.act.move != .finisher else {
            if hero.act.move != .ready, time >= hero.act.ends { heroes[index].act = RaidAct() }
            return
        }
        steady(index, at: start, tempo: tempo)
    }

    /// Words are coming in: blow after blow, now from where it stands and now from close by.
    private mutating func steady(_ index: Int, at start: Double, tempo: some RaidTempo) {
        let hero = heroes[index], seed = heroes[index].nextSeed(), x = hero.place.x
        let runs = heroes.filter { $0.act.move == .dash && $0.act.ends > start }.count
        if ColosseumMath.chance(seed, 1) < 0.46, runs < 2 {
            let first = tempo.after(start, beats: 1)
            cut(index, seed: seed, start: start, lands: [first, tempo.after(first, beats: 0.5, division: 2), tempo.after(first, beats: 1, division: 2)], step: nil,
                amount: 17, tempo: tempo)
            return
        }
        let lands = tempo.after(start, beats: 1.5, division: 2)
        heroes[index].act = RaidAct(
            move: .shoot, call: .jab, gear: .staff, element: hero.element, begins: start, lands: [lands], ends: tempo.after(start, beats: 2), seed: seed, spot: hero.place)
        let great = ColosseumMath.chance(seed, 4) < 0.12
        strikes.append(
            RaidStrike(
                kind: .bolt, element: hero.element, begins: start + 0.16, lands: lands, from: hero.place + RaidPlace(0, 0.42, -0.2), to: mark(seed), tint: hero.guise.glow,
                amount: 21 * hero.might, weight: great ? 0.55 : 0.3, seed: seed, isGreat: great))
        hear(.swingLight, at: start + 0.12, gain: 0.45, x: x)
        hear(great ? .hitHeavy : .hitLight, at: lands, gain: 0.6, x: x * 0.4)
    }

    /// Somewhere on the boss worth hitting.
    func mark(_ seed: UInt64) -> RaidPlace {
        let high = Float(0.30 + 0.42 * ColosseumMath.chance(seed, 21)), across = Float(ColosseumMath.chance(seed, 22)) - 0.5
        return RaidPlace(across * traits.tall * traits.wide * 0.30, traits.hover + traits.tall * high, 0.7)
    }

    /// In, as many cuts as there are moments for, and back.
    private mutating func cut(
        _ index: Int, seed: UInt64, start: Double, lands: [Double], step: AgentStep?, amount: Double, tempo: some RaidTempo
    ) {
        let hero = heroes[index], side: Float = hero.place.x < 0 ? -1 : 1
        let spot = RaidPlace(ColosseumFloat.clamp(hero.place.x * 0.5, -1.5, 1.5) + side * 0.25, 0, 1.55 + Float(ColosseumMath.chance(seed, 6)) * 0.4)
        let last = lands.last ?? start
        heroes[index].act = RaidAct(
            move: .dash, step: step?.id, call: step == nil ? .rest : .strike, gear: .sword, element: hero.element, begins: start, lands: lands,
            ends: tempo.after(last, beats: 1.5, division: 2), seed: seed, spot: spot)
        hear(.swingLight, at: max(start, (lands.first ?? start) - 0.10), gain: 0.6, x: spot.x)
        for (n, moment) in lands.enumerated() {
            let isLast = n == lands.count - 1, heavy = isLast && lands.count > 1
            let great = isLast && ColosseumMath.chance(seed, 7) < 0.2
            strikes.append(
                RaidStrike(
                    kind: .cut, element: hero.element, begins: moment - 0.10, lands: moment, from: spot + RaidPlace(0, 0.4, 0),
                    to: RaidPlace(spot.x * 0.5 + (Float(ColosseumMath.chance(seed, UInt64(n) + 30)) - 0.5) * 0.7, 0.9 + Float(n % 3) * 0.38, 0.95), tint: hero.guise.glow,
                    amount: amount * hero.might * (heavy ? 1.6 : 1), weight: great ? 0.9 : (heavy ? 0.6 : 0.32), seed: seed &+ UInt64(n), isGreat: great))
            hear(great ? .hitCritical : (heavy ? .hitHeavy : .hitLight), at: moment, gain: heavy ? 0.85 : 0.65, x: spot.x)
        }
    }

    /// Takes up a call: held for as long as it is out, let go of when it is back.
    private mutating func take(_ order: ColosseumOrder, _ index: Int, at start: Double, tempo: some RaidTempo) {
        let hero = heroes[index], seed = heroes[index].nextSeed(), x = hero.place.x
        if order.move == .heal {
            heroes[index].act = RaidAct(move: .mend, call: .heal, gear: .globe, element: .light, begins: start, lands: [start + 0.3], ends: start + 1.3, seed: seed, spot: hero.place)
            heroes[index].mended = start + 0.25
            hear(.heal, at: start + 0.2, x: x)
            return
        }
        let spell = order.step.map(ColosseumSpell.init) ?? .bolt, element = element(order.move, spell, hero)
        guard order.outcome != .running else {
            heroes[index].act = RaidAct(
                move: .chant, step: order.step?.id, call: order.move, spell: spell, gear: order.move.gear ?? .staff, element: element, begins: start, ends: .infinity, seed: seed,
                spot: hero.place)
            if order.move == .cast || order.move == .call { hear(.cast(element), at: start, gain: 0.55, x: x) }
            return
        }
        let written = Double((order.step?.added ?? 0) + (order.step?.removed ?? 0))
        switch order.move {
        case .strike:
            let count = written > 60 ? 5 : (written > 12 ? 4 : 3)
            let first = tempo.after(start, beats: 1)
            cut(index, seed: seed, start: start, lands: (0..<count).map { tempo.after(first, beats: Double($0) * 0.5, division: 2) }, step: order.step, amount: 30, tempo: tempo)
        case .jab:
            cut(index, seed: seed, start: start, lands: [tempo.after(start, beats: 1)], step: order.step, amount: 60, tempo: tempo)
        case .cast, .call, .scan, .study:
            let lands = tempo.after(start, beats: order.move == .scan ? 1 : 2)
            let kind: RaidStrike.Kind =
                order.move == .call ? .meteor : (order.move == .cast ? (spell == .launch ? .meteor : (spell == .bolt ? .beam : .pillar)) : .scan)
            let isHeavy = order.move == .cast || order.move == .call
            heroes[index].act = RaidAct(
                move: .release, step: order.step?.id, call: order.move, spell: spell, gear: order.move.gear ?? .staff, element: element, begins: start, lands: [lands],
                ends: tempo.after(lands, beats: 1), seed: seed, spot: hero.place)
            strikes.append(
                RaidStrike(
                    kind: kind, element: element, begins: start + 0.1, lands: lands, from: hero.place + RaidPlace(0, 0.75, -0.2),
                    to: kind == .pillar ? RaidPlace(0, 0, 0.4) : mark(seed), tint: hero.guise.glow, amount: (isHeavy ? 120 : 34) * hero.might, weight: isHeavy ? 0.85 : 0.3,
                    seed: seed, isGreat: isHeavy && ColosseumMath.chance(seed, 8) < 0.25))
            if isHeavy {
                hear(.impact(element), at: lands, gain: 0.9)
            } else {
                hear(.buff, at: start + 0.1, gain: 0.4, x: x)
                hear(.hitLight, at: lands, gain: 0.5)
            }
        case .summon, .build:
            heroes[index].act = RaidAct(
                move: .release, step: order.step?.id, call: order.move, gear: order.move.gear ?? .horn, element: .light, begins: start, lands: [start + 0.4],
                ends: tempo.after(start, beats: 2), seed: seed, spot: hero.place)
            hear(order.move == .summon ? .summon : .buff, at: start + 0.2, gain: 0.8, x: x)
        case .rest, .backfire, .heal, .arrive, .leap: break
        }
    }

    private func element(_ move: ColosseumMove, _ spell: ColosseumSpell, _ hero: RaidHero) -> RaidElement {
        switch (move, spell) {
        case (.cast, .trial): return .fire
        case (.cast, .quake): return .thunder
        case (.cast, .launch): return .light
        case (.call, _): return .ice
        case (.study, _): return .light
        default: return hero.element
        }
    }

    /// Has every hero's soldiers strike together, one hero's after another's.
    mutating func volley(at time: Double, tempo: some RaidTempo) {
        for n in heroes.indices where heroes[n].leaving == nil {
            if let due = nextVolley[heroes[n].id], time < due - Self.ahead { continue }
            let hero = heroes[n]
            let squad = soldiers.filter { $0.hero == hero.id && $0.leaving == nil && $0.isAwake && time - $0.since > 1 }
            guard !squad.isEmpty else { continue }
            let due = nextVolley[hero.id] ?? tempo.after(time, beats: Double(n) + 1)
            guard time >= due - Self.ahead else {
                nextVolley[hero.id] = due
                continue
            }
            let begins = max(due, time + 0.02), lands = tempo.after(begins, beats: 1)
            nextVolley[hero.id] = tempo.after(begins, beats: 4)
            let seed = heroes[n].nextSeed(), x = squad.reduce(0) { $0 + $1.place.x } / Float(squad.count)
            volleys.append(RaidVolley(hero: hero.id, begins: begins, lands: lands, seed: seed))
            let near = squad.filter(\.isNear), far = squad.filter { !$0.isNear }, share = 4.2 * Double(squad.count)
            var parts: [RaidStrike] = []
            func part(_ kind: RaidStrike.Kind, _ from: RaidPlace, _ k: Int, to: RaidPlace) {
                parts.append(
                    RaidStrike(
                        kind: kind, element: hero.element, begins: begins + (kind == .cut ? 0.14 : 0.10), lands: lands, from: from, to: to, tint: hero.guise.glow, amount: 0,
                        weight: 0.2, seed: seed &+ UInt64(k)))
            }
            for (k, one) in near.enumerated() where k % max(1, near.count / 3) == 0 && k / max(1, near.count / 3) < 3 {
                part(.cut, one.place, k, to: RaidPlace(one.place.x * 0.45, 0.5 + Float(k % 3) * 0.2, 1.0))
            }
            for (k, one) in far.enumerated() where k % max(1, far.count / 6) == 0 && k / max(1, far.count / 6) < 6 {
                part(one.arm == .archer ? .arrows : .orb, one.place + RaidPlace(0, 0.3, 0), 40 + k, to: mark(seed &+ UInt64(k)))
            }
            guard !parts.isEmpty else { continue }
            parts[parts.count - 1].amount = share
            strikes += parts
            hear(far.isEmpty ? .swingLight : .arrowLoose, at: begins + 0.08, gain: 0.35, x: x)
            hear(.volley, at: lands, gain: Float(0.35 + 0.4 * min(1, Double(squad.count) / 30)), x: x * 0.5)
        }
    }
}
