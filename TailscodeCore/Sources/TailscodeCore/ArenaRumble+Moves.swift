import Foundation

extension ArenaRumble {
    /// Starts `move` at `time` from `from`: picks the rival it aims at, fixes where it lands and
    /// ends, and lays out every hit, light and word the move makes on the clock.
    mutating func begin(_ index: Int, _ move: ArenaMove, step: AgentStep?, from: ArenaPoint, at time: Double) {
        let size = ground.size
        let id = fighters[index].id
        let current = fighters[index].act.place(at: time - fighters[index].act.start, size: size).facing
        let seed = fighters[index].nextSeed()
        var act = ArenaAct(
            move: move, start: time, duration: ArenaAct.duration(of: move), from: from, to: from, aim: from,
            target: nil, facing: current, label: step.flatMap(ArenaAct.label(for:)), seed: seed)
        let rival = rival(for: id, near: from, seed: seed, at: time)
        switch move {
        case .strike, .jab:
            if let rival {
                act.target = rival.id
                act.aim = ground.flank(rival.point, from: from)
                act.facing = rival.point.x >= act.aim.x ? 1 : -1
            } else {
                act.aim = onLedge(from.offset(current * size * 1.1, 0))
                act.facing = act.aim.x >= from.x ? 1 : -1
            }
        case .cast, .volley:
            let point = rival?.point ?? onLedge(from.offset(current * size * 2.2, 0))
            act.target = rival?.id
            act.aim = point.offset(0, -size * 0.5)
            act.facing = point.x >= from.x ? 1 : -1
        case .scout:
            act.to = scoutSpot(from: from, seed: seed)
            act.aim = act.to
            act.facing = act.to.x >= from.x ? 1 : -1
        case .backfire:
            act.to = onLedge(from.offset(-current * size * 0.45, 0))
        default:
            break
        }
        fighters[index].act = act
        fighters[index].pending = nil
        stage(act, by: id)
    }

    /// The other fighter nearest `point` that can be aimed at, one of the two nearest chosen by the
    /// move's seed so two neighbours do not fight only each other.
    func rival(for id: String, near point: ArenaPoint, seed: UInt64, at time: Double)
        -> (id: String, point: ArenaPoint)?
    {
        let others = fighters
            .filter { $0.id != id && $0.leaving == nil && $0.stance.standsIn }
            .map { (id: $0.id, point: $0.act.place(at: time - $0.act.start, size: ground.size).point) }
            .sorted { $0.point.distance(to: point) < $1.point.distance(to: point) }
        guard !others.isEmpty else { return nil }
        let pick = others.count > 1 && ArenaMath.unit(seed, 3) < 0.35 ? 1 : 0
        return others[pick]
    }

    /// `point` put down on the ledge under it, kept a face's width off either end.
    func onLedge(_ point: ArenaPoint) -> ArenaPoint {
        let index = ground.ledge(at: point)
        let ledge = ground.ledges[index]
        let inset = ground.size * 0.4
        return ArenaPoint(x: min(ledge.right - inset, max(ledge.left + inset, point.x)), y: ledge.y)
    }

    /// Somewhere a scout runs to: another ledge more often than not, else the far side of its own.
    func scoutSpot(from: ArenaPoint, seed: UInt64) -> ArenaPoint {
        let here = ground.ledge(at: from)
        var index = here
        if ArenaMath.unit(seed, 7) < 0.6 {
            index = (here + 1 + Int(ArenaMath.unit(seed, 8) * Double(ground.ledges.count - 1))) % ground.ledges.count
        }
        let ledge = ground.ledges[index]
        let inset = min(ground.size * 0.5, (ledge.right - ledge.left) * 0.2)
        let x = ledge.left + inset + ArenaMath.unit(seed, 9) * (ledge.right - ledge.left - inset * 2)
        return ArenaPoint(x: x, y: ledge.y)
    }

    /// The lights, hits and words a move makes, each fixed to its moment on the clock.
    mutating func stage(_ act: ArenaAct, by id: String) {
        let size = ground.size
        let s = act.start
        let dir = act.facing
        let body = act.aim.offset(0, -size * 0.5)
        switch act.move {
        case .strike, .jab:
            for (n, hit) in act.hits.enumerated() {
                let point = act.aim.offset(dir * size * 0.5, -size * 0.5)
                spark(.slash, start: s + hit - 0.04, duration: 0.3, at: point, size: size, role: .attack, dir: dir,
                    seed: act.seed &+ UInt64(n))
                land(act, at: s + hit, on: point, attacker: id)
            }
            if let label = act.label, let first = act.hits.first {
                say(label, at: body.offset(dir * size * 0.6, -size * 0.75), start: s + first, duration: 1.1,
                    role: .attack, weight: .hit)
            }
        case .cast:
            spark(.circle, start: s, duration: 0.7, at: act.from, size: size, role: .think)
            let hand = act.from.offset(dir * size * 0.38, -size * 0.6)
            spark(.bolt, start: s + 0.55, duration: 0.42, at: hand, to: act.aim, size: size, role: .think, seed: act.seed)
            land(act, at: s + 0.85, on: act.aim, attacker: id)
            if let label = act.label {
                say(label, at: act.aim.offset(0, -size * 0.7), start: s + 0.85, duration: 1.1, role: .think, weight: .hit)
            }
        case .scout:
            spark(.trail, start: s, duration: act.duration, at: act.from, to: act.to, size: size, role: .text)
            if let label = act.label {
                say(label, at: act.to.offset(0, -size * 1.35), start: s + 0.55, duration: 1.0, role: .text, weight: .hit)
            }
        case .volley:
            for n in 0..<7 {
                let spread = (ArenaMath.unit(act.seed, UInt64(20 + n)) * 2 - 1) * size * 0.9
                let top = ArenaPoint(x: act.aim.x + spread - dir * size * 0.6, y: -size * 0.3)
                let ground = ArenaPoint(x: act.aim.x + spread * 0.5, y: act.aim.y + size * 0.45)
                spark(.shard, start: s + 0.25 + Double(n) * 0.08, duration: 0.45, at: top, to: ground, size: size,
                    role: .attack, seed: act.seed &+ UInt64(n))
            }
            land(act, at: s + 0.7, on: act.aim, attacker: id)
            if let label = act.label {
                say(label, at: act.aim.offset(0, -size * 0.8), start: s + 0.7, duration: 1.1, role: .attack, weight: .hit)
            }
        case .summon:
            spark(.circle, start: s, duration: act.duration, at: act.from, size: size * 1.5, role: .think)
            spark(.ring, start: s + 0.6, duration: 0.5, at: act.from.offset(0, -size * 0.5), size: size, role: .think)
            if let label = act.label {
                say(label, at: act.from.offset(0, -size * 1.4), start: s + 0.5, duration: 1.2, role: .think, weight: .hit)
            }
        case .rally:
            spark(.banner, start: s + 0.3, duration: 2.6, at: act.from.offset(-dir * size * 0.6, 0), size: size,
                role: .heal, dir: dir)
        case .flare:
            spark(.flare, start: s + 0.2, duration: 0.8, at: act.from.offset(0, -size * 0.5), size: size, role: .think)
            if let label = act.label {
                say(label, at: act.from.offset(0, -size * 1.4), start: s + 0.3, duration: 1.1, role: .think, weight: .hit)
            }
        case .backfire:
            spark(.burst, start: s, duration: 0.5, at: act.from.offset(dir * size * 0.3, -size * 0.5), size: size,
                role: .fail, seed: act.seed)
            shake(at: s, amount: size * 0.03)
            if let label = act.label {
                say(label, at: act.from.offset(0, -size * 1.35), start: s + 0.05, duration: 1.2, role: .fail, weight: .hit)
            }
        case .heal:
            spark(.motes, start: s, duration: act.duration, at: act.from, size: size, role: .heal, seed: act.seed)
        default:
            break
        }
    }

    /// A hit landing on its target at `time`: the target blocks it and the light of the blow shows.
    private mutating func land(_ act: ArenaAct, at time: Double, on point: ArenaPoint, attacker: String) {
        spark(.impact, start: time, duration: 0.4, at: point, size: ground.size * 0.8, role: .attack, seed: act.seed)
        guard let target = act.target else { return }
        hits.append(ArenaHit(time: time, target: target, from: act.facing))
        if hits.count > 48 { hits.removeFirst(hits.count - 48) }
    }

    /// Moves a fighter on through every act that has ended by `time`, each next one starting the
    /// moment the last ended, so the fight is the same however often it is asked.
    mutating func advance(_ index: Int, to time: Double) {
        var turns = 0
        while fighters[index].act.end <= time, turns < 64 {
            turns += 1
            next(index, at: fighters[index].act.end)
        }
        guard turns == 64 else { return }
        let here = settle(fighters[index], at: time)
        fighters[index].act = ArenaFighter.rest(at: here, from: time, for: 0.5, seed: fighters[index].nextSeed())
    }

    private mutating func next(_ index: Int, at end: Double) {
        let fighter = fighters[index]
        let here = fighter.act.to
        let size = ground.size
        let facing = fighter.act.place(at: fighter.act.duration, size: size).facing
        if fighter.stance.fights, !still, let pending = fighter.pending {
            begin(index, pending.move, step: pending.step, from: here, at: end)
            return
        }
        fighters[index].pending = nil
        let seed = fighters[index].nextSeed()
        guard fighter.stance == .fighting, !still else {
            fighters[index].act = ArenaFighter.rest(at: here, from: end, for: 3600, seed: seed, facing: facing)
            return
        }
        let resting = fighter.act.move == .patrol && fighter.act.from == fighter.act.to
        if resting {
            let home = ground.home(fighter.slot)
            let spot = ground.spot(
                on: ground.ledge(at: home), around: home.x, reach: size * 1.3, unit: ArenaMath.unit(seed, 1))
            let jump = abs(spot.y - here.y) > 1 ? 0.55 : 0
            var act = ArenaFighter.rest(at: here, from: end, for: 0, seed: seed, facing: facing)
            act.to = spot
            act.aim = spot
            act.duration = max(0.35, abs(spot.x - here.x) / (size * 1.8)) + jump
            fighters[index].act = act
        } else {
            let rival = rival(for: fighter.id, near: here, seed: seed, at: end)
            let face = rival.map { $0.point.x >= here.x ? 1.0 : -1.0 } ?? facing
            fighters[index].act = ArenaFighter.rest(
                at: here, from: end, for: 0.5 + ArenaMath.unit(seed, 2) * 1.4, seed: seed, facing: face)
        }
    }

    /// Lets every hit whose moment has come land: its target braces against the side it came from.
    mutating func applyHits(at time: Double) {
        for index in hits.indices where !hits[index].applied && hits[index].time <= time {
            hits[index].applied = true
            guard let target = fighters.firstIndex(where: { $0.id == hits[index].target }) else { continue }
            fighters[target].guardAt = hits[index].time
            fighters[target].guardFrom = hits[index].from
        }
        hits.removeAll { $0.applied && $0.time < time - 1 }
    }

    /// Puts everyone back home on a ground cut for a new shape of screen, the fight in flight
    /// dropped, since nothing laid out for the old shape lands right on the new one.
    mutating func relayout(_ stage: ArenaStage, at time: Double) {
        ground = ArenaGround(stage: stage)
        sparks.removeAll()
        words.removeAll()
        hits.removeAll()
        for index in fighters.indices {
            let home = ground.home(fighters[index].slot)
            let facing: Double = home.x < stage.width / 2 ? 1 : -1
            fighters[index].pending = nil
            fighters[index].act = ArenaFighter.rest(
                at: home, from: time, for: fighters[index].stance == .fighting ? 0.3 : 3600,
                seed: fighters[index].nextSeed(), facing: facing)
        }
    }
}
