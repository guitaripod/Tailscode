import Foundation

extension ColosseumWar {
    /// The rival a fighter turns on: of the two nearest that stand, which one the move's own seed
    /// says, somebody it can reach straight across before somebody it cannot. Nil when it is alone.
    func rival(of index: Int, seed: UInt64) -> Int? {
        guard let isle = isle(fighters[index].slot) else { return nil }
        let id = fighters[index].id
        let near = fighters
            .filter { $0.id != id && $0.leaving == nil && $0.stance.stands }
            .compactMap { other -> (slot: Int, far: Double)? in
                guard let ground = self.isle(other.slot) else { return nil }
                let across = abs(ground.home.x - isle.home.x), down = abs(ground.home.y - isle.home.y)
                return (other.slot, across + down * 1.5)
            }
            .sorted { $0.far == $1.far ? $0.slot < $1.slot : $0.far < $1.far }
        guard !near.isEmpty else { return nil }
        return near[near.count > 1 && ColosseumMath.chance(seed, 3) < 0.38 ? 1 : 0].slot
    }

    /// Whether what one throws at another passes behind the islands: they stand in different rows, or
    /// somebody else is between them.
    func covered(from isle: ColosseumLayout.Isle, to other: ColosseumLayout.Isle) -> Bool {
        guard abs(isle.ground - other.ground) < 4 else { return true }
        let low = min(isle.home.x, other.home.x), high = max(isle.home.x, other.home.x)
        return layout?.isles.contains {
            $0.slot != isle.slot && $0.slot != other.slot && abs($0.ground - isle.ground) < 4 && $0.home.x > low && $0.home.x < high
        } ?? false
    }

    /// Where a blow from `point` meets the shield of whoever lives on `isle`.
    func shield(of isle: ColosseumLayout.Isle, from point: ColosseumPoint) -> ColosseumPoint {
        let middle = isle.home.offset(0, -isle.size * 0.52)
        let far = max(1, middle.distance(to: point))
        return ColosseumPoint.mix(middle, point, min(1, isle.size * 0.56 / far))
    }

    func flight(from: ColosseumPoint, to: ColosseumPoint, on isle: ColosseumLayout.Isle, crosses: Bool) -> ColosseumFlight {
        let up = to.y < from.y - 1
        let ground = up ? to : from
        let roof = isle.size * 1.02
        let stage = up ? isle.stage : (stage(at: from) ?? isle.stage)
        let apex = max(min(from.y, to.y) - isle.size * 0.72, stage.y + roof)
        return ColosseumFlight(from: from, to: to, apex: min(apex, min(ground.y, min(from.y, to.y)) - 4), crosses: crosses)
    }

    private func stage(at point: ColosseumPoint) -> ColosseumRect? {
        layout?.isles.first { $0.stage.contains(point) }?.stage
    }

    /// Points a move at somebody: a rival, or for an agent alone its own monument.
    mutating func aim(_ index: Int, at time: Double) {
        var act = fighters[index].act
        guard let isle = isle(fighters[index].slot) else { return }
        let size = isle.size
        act.target = nil
        act.passesBehind = false
        let wants = act.move == .strike || act.move == .jab || act.move == .cast || act.move == .call
        if wants, let slot = rival(of: index, seed: act.seed), let ground = self.isle(slot) {
            act.target = slot
            act.passesBehind = covered(from: isle, to: ground)
            if act.move == .strike || act.move == .jab {
                let level = abs(isle.ground - ground.ground) < 4
                let side = level ? (isle.home.x < ground.home.x ? -1.0 : 1.0) : ground.facing
                let off = size * (0.86 + 0.16 * ColosseumMath.chance(act.seed, 5))
                let edge = size * 0.46
                let x = ColosseumMath.clamp(ground.home.x + side * off, ground.cell.x + edge, ground.cell.maxX - edge)
                act.aim = ColosseumPoint(x: x, y: ground.back(0.12))
                act.facing = ground.home.x >= x ? 1 : -1
                act.flightTime = level ? 0.36 : 0.48
                act.out = flight(from: isle.home, to: act.aim, on: ground, crosses: !level)
                act.back = flight(from: act.aim, to: isle.home, on: isle, crosses: !level)
            } else {
                act.facing = abs(ground.home.x - isle.home.x) < size * 0.5 ? isle.facing : (ground.home.x >= isle.home.x ? 1 : -1)
                act.aim = shield(of: ground, from: act.hand)
            }
        } else if wants {
            let post = isle.monument
            let side: Double = post.x < isle.home.x ? -1 : 1
            act.facing = side
            if act.move == .strike || act.move == .jab {
                act.aim = ColosseumPoint(x: post.x - side * size * 0.66, y: isle.back(0.12))
                act.flightTime = 0.28
                act.out = flight(from: isle.home, to: act.aim, on: isle, crosses: false)
                act.back = flight(from: act.aim, to: isle.home, on: isle, crosses: false)
            } else {
                act.aim = post.offset(0, -min(size * 0.5, isle.stage.height * 0.35))
            }
        }
        setAct(index, act)
    }

    /// Lays out what a move throws about from the moment it is let go.
    mutating func stage(_ index: Int) {
        let act = fighters[index].act
        let size = act.size
        let glow = fighters[index].guise.glow
        let start = act.release ?? act.start
        guard let isle = isle(fighters[index].slot) else { return }
        let dust = Light(0.62, 0.56, 0.50)
        switch act.move {
        case .strike, .jab:
            spark(.dust, start, 0.6, at: act.home, size: size * 0.8, tint: dust)
            let body = act.aim.offset(act.facing * size * 0.46, -size * 0.50)
            for (n, hit) in act.hits.enumerated() {
                let when = start + hit
                if act.move == .strike {
                    spark(.slash, when - 0.06, 0.34, at: body, size: size * 1.30, tint: glow, dir: act.facing, seed: UInt64(n))
                }
                spark(.impact, when, 0.42, at: body.offset(0, size * (0.10 - 0.12 * Double(n))), size: size * (0.7 + 0.15 * Double(n)), tint: glow,
                    dir: act.facing, seed: act.seed &+ UInt64(n))
                shock(when, at: body.offset(0, size * 0.4), 0.55 + 0.2 * Double(n))
                if let target = act.target { strike(when, slot: target, from: act.aim, 0.75 + 0.12 * Double(n)) }
            }
            say(act.label, tint: glow, over: isle, at: start + (act.hits.first ?? 0), owner: index)
            if act.target != nil { cheer(start + (act.hits.first ?? 0) + 0.1, 0.12 + 0.10 * Double(act.blows), glow) }
            if act.blows > 2 { shake(at: start + (act.hits.last ?? 0), size * 0.035) }
            spark(.dust, start + act.finish - 0.16, 0.6, at: act.home, size: size * 0.8, tint: dust)
        case .cast:
            release(act, glow: glow, isle: isle, at: start)
        case .scan:
            let far = act.home.offset(act.facing * size * 1.75, -size * 0.42)
            spark(.runes, start, 0.75, at: far, to: act.home.offset(0, -size * 0.7), size: size, tint: glow, seed: act.seed)
            say(act.label, tint: glow, over: isle, at: start + 0.12, x: act.home.x + act.facing * size * 0.7)
        case .call:
            let ground = act.target.flatMap { self.isle($0) }
            let to = ground.map { $0.home.offset(0, -$0.size * 0.45) } ?? act.aim
            let from = ColosseumPoint(x: to.x - act.facing * size * 1.9, y: -size * 0.4)
            spark(.comet, start + 0.17, 0.45, at: from, to: to, size: size, tint: glow, dir: act.facing, seed: act.seed, behind: true)
            spark(.impact, start + 0.62, 0.55, at: to, size: size * 1.2, tint: glow, dir: act.facing, seed: act.seed)
            spark(.ring, start + 0.62, 0.7, at: (ground ?? isle).home, size: size, tint: glow)
            spark(.embers, start + 0.62, 1.1, at: to, size: size, tint: glow, seed: act.seed)
            shock(start + 0.62, at: to, 1)
            shake(at: start + 0.62, size * 0.03)
            cheer(start + 0.72, 0.3, glow)
            if let target = act.target { strike(start + 0.62, slot: target, from: from, 1) }
            say(act.label, tint: glow, over: isle, at: start + 0.62)
        case .summon:
            let gate = Self.gate(isle)
            spark(.ring, start + 0.1, 0.7, at: gate, size: size, tint: glow)
            spark(.embers, start + 0.1, 1.0, at: gate.offset(0, -size * 0.4), size: size, tint: glow, seed: act.seed)
            say(act.label, tint: glow, over: isle, at: start + 0.1)
        case .build:
            spark(.ring, start + 0.44, 0.6, at: act.home, size: size * 0.9, tint: glow)
            spark(.dust, start + 0.44, 0.7, at: act.home, size: size, tint: dust)
            shock(start + 0.44, at: act.home, 0.9)
            say(act.label, tint: glow, over: isle, at: start + 0.44)
        case .study:
            spark(.runes, start, 0.85, at: act.home.offset(act.facing * size * 0.5, -size * 0.4), to: act.home.offset(0, -size * 1.0),
                size: size, tint: glow, seed: act.seed)
            say(act.label, tint: glow, over: isle, at: start + 0.1)
        case .backfire:
            let hands = act.home.offset(act.facing * size * 0.36, -size * 0.52)
            let red = Light(1.0, 0.36, 0.22)
            spark(.burst, start, 0.8, at: hands, size: size * 0.9, tint: red, seed: act.seed)
            spark(.embers, start, 1.0, at: hands, size: size, tint: red, seed: act.seed)
            shock(start, at: act.home, 0.9)
            shake(at: start, size * 0.035)
            say(act.label, tint: red, over: isle, at: start + 0.05)
        case .heal:
            spark(.mend, start, act.finish, at: act.home, size: size, tint: Light(0.55, 1.0, 0.62))
            spark(.ring, start + 0.1, 0.9, at: act.home, size: size, tint: Light(0.55, 1.0, 0.62))
        case .rest, .arrive, .leap:
            break
        }
    }

    /// Where helpers come through: behind the fighter's back.
    static func gate(_ isle: ColosseumLayout.Isle) -> ColosseumPoint {
        let x = isle.home.x - isle.facing * isle.size * 1.02
        let half = isle.size * 0.42
        return ColosseumPoint(x: ColosseumMath.clamp(x, isle.cell.x + half, isle.cell.maxX - half), y: isle.back(0.62))
    }

    /// A command's power let go straight at a rival, or up into the sky for work that was sent off.
    private mutating func release(_ act: ColosseumAct, glow: Light, isle: ColosseumLayout.Isle, at start: Double) {
        let size = act.size
        let hand = act.hand
        if act.spell == .launch {
            let sky = ColosseumPoint(x: act.home.x + act.facing * size * 0.5, y: isle.cell.y - min(isle.cell.y, isle.stage.height * 0.2))
            spark(.rocket, start + 0.08, 1.7, at: hand, to: sky, size: size, tint: glow, seed: act.seed, behind: true)
            spark(.dust, start + 0.08, 0.7, at: act.home, size: size, tint: Light(0.7, 0.66, 0.62))
            say(act.label, tint: glow, over: isle, at: start + 0.35)
            return
        }
        guard let target = act.target, let ground = self.isle(target) else {
            spark(.beam, start + 0.10, 0.62, at: hand, to: act.aim, size: size * 0.8, tint: glow, dir: act.facing, seed: act.seed)
            spark(.impact, start + 0.24, 0.5, at: act.aim, size: size * 0.7, tint: glow, dir: act.facing, seed: act.seed)
            say(act.label, tint: glow, over: isle, at: start + 0.24)
            return
        }
        spark(.beam, start + 0.10, 0.66, at: hand, to: act.aim, size: size, tint: glow, dir: act.facing, seed: act.seed, behind: act.passesBehind)
        for (n, hit) in act.hits.enumerated() {
            spark(.impact, start + hit, 0.40, at: act.aim, size: size * (0.85 - 0.12 * Double(n)), tint: glow, dir: act.facing, seed: act.seed &+ UInt64(n))
            strike(start + hit, slot: target, from: hand, 1 - 0.15 * Double(n))
        }
        shock(start + 0.24, at: ground.home, 1)
        cheer(start + 0.34, 0.4, glow)
        switch act.spell {
        case .trial:
            spark(.flames, start + 0.30, 1.4, at: ground.home, size: ground.size, tint: Light(1.0, 0.56, 0.20), seed: act.seed)
        case .quake:
            spark(.ring, start + 0.24, 0.9, at: ground.home, size: ground.size * 1.3, tint: glow)
            spark(.dust, start + 0.26, 0.9, at: ground.home, size: ground.size * 1.3, tint: Light(0.62, 0.56, 0.50))
            shake(at: start + 0.24, size * 0.05)
        default:
            spark(.ring, start + 0.26, 0.6, at: ground.home, size: ground.size, tint: glow)
        }
        say(act.label, tint: glow, over: isle, at: start + 0.24)
    }

    /// While a command runs, its staff lets a small bolt go every so often, at somebody else once the
    /// one it was meant for is gone.
    mutating func pulse(_ index: Int, to time: Double) {
        var act = fighters[index].act
        guard act.move == .cast, act.release == nil, !isStill else { return }
        let first = act.start + act.windup + 1.1
        let until = min(time, act.yields ?? .infinity)
        guard until >= first else { return }
        let due = Int((until - first) / ColosseumAct.pulseEvery) + 1
        guard due > act.pulses else { return }
        if let target = act.target, fighter(in: target)?.stance.stands != true {
            aim(index, at: time)
            act = fighters[index].act
        }
        let glow = fighters[index].guise.glow
        for n in max(act.pulses, due - 2)..<due {
            let when = first + Double(n) * ColosseumAct.pulseEvery
            let seed = act.seed &+ UInt64(100 + n)
            spark(.bolt, when, 0.42, at: act.hand, to: act.aim, size: act.size * 0.8, tint: glow, dir: act.facing, seed: seed, behind: act.passesBehind)
            spark(.impact, when + 0.40, 0.3, at: act.aim, size: act.size * 0.42, tint: glow, dir: act.facing, seed: seed)
            if let target = act.target { strike(when + 0.40, slot: target, from: act.hand, 0.45) }
        }
        setPulses(index, due)
    }

    /// Says what a blow was over whoever dealt it, so words are never read as somebody else's, and
    /// clear of anything else being said there.
    mutating func say(
        _ sayings: [ColosseumSaying], tint: Light, over isle: ColosseumLayout.Isle, at time: Double, x: Double? = nil, owner: Int? = nil
    ) {
        for (n, saying) in sayings.enumerated() {
            let side = sayings.count == 1 ? 0 : (n == 0 ? -1.0 : 1.0)
            say(saying, tint: tint, over: isle, start: time + Double(n) * 0.10, duration: 1.6, scale: 1, x: x, side: side, owner: owner)
        }
    }

    mutating func say(
        _ saying: ColosseumSaying, tint: Light = Light(1, 1, 1), over isle: ColosseumLayout.Isle, start: Double, duration: Double,
        scale: Double, x: Double? = nil, side: Double = 0, owner: Int? = nil
    ) {
        guard !isStill, let measure = measure(of: saying.text) else { return }
        let wide = measure.width * scale, high = measure.height * scale
        let aside = side * (wide * 0.5 + isle.size * 0.10), above = -isle.size * 1.06 - high * 0.2
        var at = ColosseumPoint(x: aside, y: above)
        if owner == nil {
            at = ColosseumPoint(
                x: ColosseumMath.clamp((x ?? isle.home.x) + aside, isle.cell.x + wide / 2, max(isle.cell.x + wide / 2, isle.cell.maxX - wide / 2)),
                y: isle.home.y + above)
        }
        let id = owner.map { fighters[$0].id }
        let callout = { (at: ColosseumPoint) in
            ColosseumCallout(
                saying: saying, tint: tint, owner: id, at: at, start: start, duration: duration, scale: scale, drift: side * high * 0.8, width: wide,
                height: high)
        }
        for _ in 0..<5 {
            let box = box(of: callout(at), at: start)
            guard callouts.contains(where: { $0.start + $0.duration > start && self.box(of: $0, at: max(start, $0.start)).intersects(box) }) else { break }
            at.y -= high * 1.02
        }
        let roof = isle.cell.y - isle.stage.height * 0.02 + high * 1.4
        at.y = max(at.y, owner == nil ? roof : roof - isle.home.y)
        add(callout(at))
    }

    /// Where whoever a callout goes with stands then, and how much of the words shows: while it
    /// passes from one row to another they go out where it was and come on where it will be, so they
    /// never cross anything that is read.
    func stand(of callout: ColosseumCallout, at time: Double) -> (point: ColosseumPoint, share: Double) {
        guard let owner = callout.owner else { return (ColosseumPoint(x: 0, y: 0), 1) }
        guard let act = fighters.first(where: { $0.id == owner && $0.leaving == nil })?.act else { return (ColosseumPoint(x: 0, y: 0), 0) }
        if let k = act.homeward(at: time), act.back?.crosses == true, k > 0, k < 1 {
            return k < 0.5 ? (act.aim, 1 - k * 2) : (act.home, k * 2 - 1)
        }
        return (act.place(at: time).point, 1)
    }

    /// The box a callout's words take on the screen then, kept inside its edges.
    func box(of callout: ColosseumCallout, at time: Double) -> ColosseumRect {
        let stand = stand(of: callout, at: time).point
        var box = callout.box(at: time).shifted(stand.x, stand.y)
        if let wide = layout?.screen.width { box.x = ColosseumMath.clamp(box.x, 4, max(4, wide - 4 - box.width)) }
        box.y = max(2, box.y)
        return box
    }
}

extension ColosseumWar {
    mutating func setAct(_ index: Int, _ act: ColosseumAct) { fighters[index].act = act }
    mutating func setPulses(_ index: Int, _ count: Int) { fighters[index].act.pulses = count }
    func measure(of text: String) -> ColosseumMeasure? { measures[text] }

    mutating func add(_ callout: ColosseumCallout) {
        callouts.append(callout)
        if callouts.count > 14 { callouts.removeFirst(callouts.count - 14) }
    }

    mutating func spark(
        _ kind: ColosseumSpark.Kind, _ start: Double, _ duration: Double, at a: ColosseumPoint, to b: ColosseumPoint? = nil,
        size: Double, tint: Light, dir: Double = 1, seed: UInt64 = 0, behind: Bool = false
    ) {
        guard !isStill else { return }
        sparks.append(
            ColosseumSpark(kind: kind, start: start, duration: duration, a: a, b: b ?? a, size: size, tint: tint, dir: dir, seed: seed, isBehind: behind))
        if sparks.count > ColosseumSpark.cap { sparks.removeFirst(sparks.count - ColosseumSpark.cap) }
    }

    mutating func strike(_ time: Double, slot: Int, from: ColosseumPoint, _ strength: Double) {
        guard !isStill else { return }
        blows.append(ColosseumBlow(time: time, slot: slot, from: from, strength: strength))
        if blows.count > 40 { blows.removeFirst(blows.count - 40) }
    }

    mutating func shock(_ time: Double, at point: ColosseumPoint, _ strength: Double) {
        guard !isStill else { return }
        shocks.append(ColosseumShock(time: time, at: point, strength: strength * (fight == .gentle ? 0.6 : 1)))
        if shocks.count > 12 { shocks.removeFirst(shocks.count - 12) }
    }

    mutating func cheer(_ time: Double, _ strength: Double, _ tint: Light) {
        guard !isStill else { return }
        cheers.append(ColosseumCheer(start: time, strength: strength * (fight == .gentle ? 0.6 : 1), tint: tint, seed: time.bitPattern))
        if cheers.count > 6 { cheers.removeFirst(cheers.count - 6) }
    }

    mutating func shake(at time: Double, _ amount: Double) {
        guard fight == .lively else { return }
        shakes.append((time, amount))
        if shakes.count > 8 { shakes.removeFirst(shakes.count - 8) }
    }

    /// The face of a fighter, and of one of its helpers, at `time`, whoever `cast` has a page of standing as that.
    mutating func face(_ index: Int, at time: Double, dark: Bool, from cast: ColosseumCast) -> FaceFrame {
        let pose: FacePose = fighters[index].act.move == .backfire ? .error : fighters[index].stance.pose
        let crest = fighters[index].guise.crest?.wearing(.rest)
        return fighters[index].motion.frame(at: time, pose: pose, crest: crest, dark: dark, reduceMotion: isStill, light: fighters[index].guise.tier, stands: cast.has)
    }

    mutating func face(_ index: Int, helper: Int, at time: Double, dark: Bool, from cast: ColosseumCast) -> FaceFrame {
        let pose = fighters[index].helpers[helper].pose
        let crest = fighters[index].guise.crest?.wearing(.rest).bareheaded
        return fighters[index].helpers[helper].motion.frame(at: time, pose: pose, crest: crest, dark: dark, reduceMotion: isStill, light: fighters[index].guise.tier, stands: cast.has)
    }
}
