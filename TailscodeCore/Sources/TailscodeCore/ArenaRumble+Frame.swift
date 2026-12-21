import Foundation

extension ArenaRumble {
    /// The arena at `time` on the client's steady clock, laid out on `stage`, in `palette`'s colours.
    /// `now` is the wall clock the roster's counters count from.
    public mutating func frame(at time: Double, stage: ArenaStage, palette: WallPalette, now: Date = Date())
        -> ArenaFrame
    {
        if stage != ground.stage { relayout(stage, at: time) }
        for index in fighters.indices { advance(index, to: time) }
        applyHits(at: time)
        prune(at: time)
        var frame = ArenaFrame.empty
        frame.stage = stage
        frame.headline = headline
        frame.ground = ground.paints(palette)
        var behind: [ArenaPaint] = []
        var front: [ArenaPaint] = []
        var callouts: [ArenaCallout] = []
        for index in fighters.indices {
            let fighter = fighterFrame(index, at: time)
            shadow(of: fighter, into: &behind)
            stancePaints(fighters[index], fighter, at: time, palette: palette, behind: &behind, front: &front,
                callouts: &callouts)
            frame.fighters.append(fighter)
        }
        for spark in sparks {
            if spark.isBehind {
                spark.paints(at: time, palette: palette, into: &behind)
            } else {
                spark.paints(at: time, palette: palette, into: &front)
            }
        }
        for line in words { callout(line, at: time, palette: palette, into: &callouts) }
        frame.behind = behind
        frame.front = front
        frame.callouts = callouts
        frame.roster = roster(at: time, palette: palette, now: now)
        let shake = shaking(at: time)
        frame.shakeX = shake.x
        frame.shakeY = shake.y
        frame.moving = !fighters.isEmpty || !sparks.isEmpty || !words.isEmpty
        return frame
    }

    private mutating func prune(at time: Double) {
        sparks.removeAll { $0.end < time }
        words.removeAll { $0.start + $0.duration < time }
        shakes.removeAll { $0.start + 0.35 < time }
        let gone = fighters.filter { ($0.leaving ?? .infinity) + 0.7 < time }
        guard !gone.isEmpty else { return }
        fighters.removeAll { ($0.leaving ?? .infinity) + 0.7 < time }
        for fighter in gone {
            for worker in fighter.tile.workers { minionMotions[worker.id] = nil }
        }
    }

    private mutating func fighterFrame(_ index: Int, at time: Double) -> ArenaFighterFrame {
        let size = ground.size
        let fighter = fighters[index]
        var place = fighter.act.place(at: time - fighter.act.start, size: size)
        let since = time - fighter.stanceSince
        let block = still ? 0 : ArenaMath.fade(time, from: fighter.guardAt, over: 0.3)
        place.point.x += fighter.guardFrom * size * 0.12 * block
        var alpha = 1.0
        let phase = Double(fighter.seed % 997) / 997 * 2 * .pi
        let sway = still ? 0.0 : 1.0
        switch fighter.stance {
        case .meditating:
            place.point.y -= size * 0.16 + sin(time * 2.1 + phase) * size * 0.04 * sway
        case .ghost:
            place.point.y -= size * 0.1 + sin(time * 1.3 + phase) * size * 0.05 * sway
            alpha = 0.38
        case .knockout:
            place.tilt = -place.facing * .pi / 2 * ArenaMath.smooth(since / 0.35)
            place.scaleY *= 1 - 0.1 * ArenaMath.smooth(since / 0.35)
        case .victory:
            alpha = 1 - fighter.tile.fade
        case .bowing:
            place.tilt = place.facing * 0.3 * ArenaMath.smooth(since / 0.5)
            alpha = max(0.35, 1 - fighter.tile.fade) * 0.75
        case .dazed:
            place.tilt = sin(time * 3.2 + phase) * 0.1 * sway
        case .fighting, .frozen, .guarding:
            break
        }
        if still { place.tilt = fighter.stance == .knockout ? -place.facing * .pi / 2 : 0 }
        if let leaving = fighter.leaving {
            let k = min(1, (time - leaving) / 0.6)
            alpha *= 1 - k
            if fighter.stance == .victory { place.point.y -= size * 1.5 * k * k }
        }
        let move: ArenaMove = fighter.act.move == .patrol ? fighter.stance.move : fighter.act.move
        let pose: FacePose = fighter.act.move == .backfire ? .error : fighter.stance.pose
        let face = fighters[index].motion.frame(
            at: time, pose: pose, crest: fighter.tile.crest, dark: dark, reduceMotion: still)
        return ArenaFighterFrame(
            id: fighter.id, slot: fighter.slot, x: place.point.x, y: place.point.y, size: size,
            facing: place.facing, scaleX: place.scaleX, scaleY: place.scaleY, tilt: place.tilt, alpha: alpha,
            pose: pose, crest: fighter.tile.crest, face: face, move: move,
            minions: minions(of: fighter, at: place, alpha: alpha, time: time))
    }

    /// The session's helpers at its back, hopping when it moves.
    private mutating func minions(of fighter: ArenaFighter, at place: ArenaPlace, alpha: Double, time: Double)
        -> [ArenaMinionFrame]
    {
        let workers = fighter.tile.workers.filter { $0.state != .finished }.prefix(3)
        guard !workers.isEmpty else { return [] }
        let size = ground.size
        let small = size * 0.42
        let floor = ground.ledges[ground.ledge(at: settle(fighter, at: time))].y
        let busy = fighter.act.move != .patrol
        let crest = fighter.tile.crest?.wearing(.plain)
        var out: [ArenaMinionFrame] = []
        for (n, worker) in workers.enumerated() {
            let phase = Double(n) * 1.7
            let hop = abs(sin(time * (busy ? 7 : 2.4) + phase)) * small * (busy ? 0.35 : 0.08)
            let x = place.point.x - place.facing * (size * 0.6 + small * 0.85 * Double(n))
            let y = min(floor, place.point.y + size * 0.05) - hop
            let pose: FacePose
            switch worker.state {
            case .working: pose = .working
            case .quiet: pose = .idle
            case .background(let stuck): pose = stuck ? .waiting : .working
            case .finished: pose = .done
            }
            var motion = minionMotions[worker.id] ?? FaceMotion(seed: worker.id)
            let face = motion.frame(at: time, pose: pose, crest: crest, dark: dark, reduceMotion: still)
            minionMotions[worker.id] = motion
            out.append(ArenaMinionFrame(
                id: worker.id, x: x, y: y, size: small, facing: place.facing, alpha: alpha, pose: pose, face: face))
        }
        return out
    }

    private func shadow(of fighter: ArenaFighterFrame, into out: inout [ArenaPaint]) {
        let under = ground.ledges
            .filter { fighter.x >= $0.left && fighter.x <= $0.right && $0.y >= fighter.y - 1 }
            .min { $0.y < $1.y }
        guard let ledge = under, fighter.alpha > 0.02 else { return }
        let height = max(0, ledge.y - fighter.y)
        let k = max(0.25, 1 - height / (fighter.size * 3))
        let centre = ArenaPoint(x: fighter.x, y: ledge.y)
        out.append(ArenaPaint(
            shape: .fill(ArenaPath.ellipse(centre, rx: fighter.size * 0.38 * k, ry: fighter.size * 0.07 * k, closed: false)),
            ink: .black, alpha: 0.4 * k * fighter.alpha))
    }

    /// What a fighter's state wears round it: the crystal of a wait, stars of a daze, the light of
    /// thinking, the shield that takes a hit.
    private func stancePaints(
        _ fighter: ArenaFighter, _ frame: ArenaFighterFrame, at time: Double, palette: WallPalette,
        behind: inout [ArenaPaint], front: inout [ArenaPaint], callouts: inout [ArenaCallout]
    ) {
        let size = frame.size
        let body = ArenaPoint(x: frame.x, y: frame.y - size * 0.52)
        let phase = Double(fighter.seed % 997) / 997 * 2 * .pi
        let block = ArenaMath.fade(time, from: fighter.guardAt, over: 0.35)
        if block > 0, fighter.stance != .frozen {
            let toward = -fighter.guardFrom
            let arc = ArenaPath.crescent(body, from: -0.9, to: 0.9, outer: size * 0.7, inner: size * 0.6, dir: toward)
            front.append(ArenaPaint(shape: .fill(arc), ink: palette.text, alpha: 0.75 * block))
        }
        switch fighter.stance {
        case .frozen:
            let overdue = { if case .needsYou(.overdue) = fighter.tile.state { return true } else { return false } }()
            let pulse = still ? 0.5 : 0.5 + 0.5 * sin(time * (overdue ? 6 : 2.4))
            let crystal = ArenaPath.crystal(body, size: size)
            front.append(ArenaPaint(shape: .fill(crystal), ink: palette.needs, alpha: 0.18 + 0.1 * pulse + 0.25 * block))
            front.append(ArenaPaint(
                shape: .stroke(crystal + [crystal[0]], width: max(1.5, size * 0.03)), ink: palette.needs.lifted(0.2),
                alpha: 0.75 + 0.25 * pulse))
            front.append(ArenaPaint(
                shape: .stroke([crystal[7].offset(size * 0.12, size * 0.08), crystal[6].offset(size * 0.1, size * 0.02)],
                    width: max(1, size * 0.02)), ink: .white, alpha: 0.5))
            behind.append(ArenaPaint(shape: .bloom(x: body.x, y: body.y, radius: size * 0.95), ink: palette.needs,
                alpha: 0.18 + 0.12 * pulse))
            let bob = still ? 0 : sin(time * 3 + phase) * size * 0.05
            callouts.append(ArenaCallout(
                text: "!", x: body.x, y: body.y - size * 0.95 + bob, size: size * 0.5, ink: palette.needs,
                alpha: 1, weight: .slam, tilt: 0))
        case .dazed:
            for n in 0..<3 {
                let angle = (still ? 0 : time * 2.6) + Double(n) / 3 * 2 * .pi
                let centre = ArenaPoint(x: body.x + cos(angle) * size * 0.36, y: body.y - size * 0.55 + sin(angle) * size * 0.1)
                front.append(ArenaPaint(
                    shape: .fill(ArenaPath.star(centre, points: 4, outer: size * 0.09, inner: size * 0.035, seed: 0)),
                    ink: palette.needs, alpha: 0.9))
            }
        case .meditating:
            behind.append(ArenaPaint(shape: .bloom(x: body.x, y: body.y, radius: size * 0.9), ink: palette.thinking,
                alpha: 0.22 + 0.08 * sin(time * 2.1 + phase)))
            guard !still else { break }
            for n in 0..<5 {
                let q = (time * 0.45 + Double(n) / 5 + phase).truncatingRemainder(dividingBy: 1)
                let x = body.x + sin(Double(n) * 2.3 + phase) * size * 0.45
                behind.append(ArenaPaint(
                    shape: .dot(x: x, y: frame.y - size * 1.4 * q, size: size * 0.06), ink: palette.thinking,
                    alpha: sin(q * .pi) * 0.8))
            }
        case .fighting, .guarding, .victory, .knockout, .bowing, .ghost:
            break
        }
    }

    private func callout(_ line: ArenaWords, at time: Double, palette: WallPalette, into out: inout [ArenaCallout]) {
        guard time >= line.start else { return }
        let p = (time - line.start) / line.duration
        guard p < 1 else { return }
        let alpha = min(1, p / 0.08) * min(1, (1 - p) / 0.3)
        let size = ground.size
        switch line.weight {
        case .hit:
            out.append(ArenaCallout(
                text: line.text, x: line.at.x, y: line.y(at: time, size: size), size: ArenaWords.hitSize(for: size),
                ink: line.role.ink(palette).lifted(0.25), alpha: alpha, weight: .hit, tilt: 0))
        case .slam:
            let pop = 1 + 0.7 * (1 - ArenaMath.smooth(p / 0.14))
            out.append(ArenaCallout(
                text: line.text, x: line.at.x, y: line.at.y, size: size * 0.42 * pop, ink: line.role.ink(palette),
                alpha: alpha, weight: .slam, tilt: -0.08))
        }
    }

    private func roster(at time: Double, palette: WallPalette, now: Date) -> [ArenaCard] {
        fighters.filter { $0.leaving == nil }.map { fighter in
            let tile = fighter.tile
            let name = tile.chip.map { chip in chip.effort.map { chip.name + " " + $0 } ?? chip.name }
                ?? tile.crest?.name ?? tile.title
            let moving = fighter.act.move != .patrol
            return ArenaCard(
                id: fighter.id, slot: fighter.slot, profileID: tile.profileID, sessionID: tile.sessionID, name: name,
                title: name == tile.title ? tile.words : tile.title, line: tile.words, status: tile.statusWord(at: now), health: fighter.health(at: time),
                ink: palette.ink(for: tile.state), crest: tile.crest, needsYou: tile.state.isNeedsYou,
                move: moving ? fighter.act.move : fighter.stance.move,
                flash: moving ? ArenaMath.fade(time, from: fighter.act.start, over: 0.6) : 0)
        }
    }
}
