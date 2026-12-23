import CodingAgentKit
import Foundation

/// The whole of a raid, worked out from what the army's sessions do and the time alone: who stands where,
/// what each of them is at, what the boss does about it, and how much of it is left. Everything it plans
/// falls on the beat of what is playing, and everything it has planned stays as planned, so a moment looks
/// the same however often it is asked for.
struct RaidBattle: Sendable {
    enum Stage: Sendable, Equatable {
        /// Nobody is at work, and the boss is sealed.
        case camp
        case entering
        case fighting
        /// Nothing is left of it, and somebody is about to end it.
        case finishing
        case falling
        /// It was not dead.
        case rising
        case spoils
    }

    /// A bomb that was set, and how far the army has got with it.
    struct Bomb: Sendable, Equatable {
        var at: RaidPlace
        var set: Double
        var blows: Double
        var left = 1.0
        /// When it went off or was put out.
        var ended: Double?
        var isOut = false
    }

    /// A blow of the boss's that a failed call called down on somebody.
    struct Lash: Sendable, Equatable {
        var hero: String
        var begins: Double
        var lands: Double
        var seed: UInt64
    }

    internal(set) var stage = Stage.camp
    /// When the stage began, and when it is over.
    internal(set) var since = 0.0
    internal(set) var until = Double.infinity
    internal(set) var boss = RaidBoss.regression
    internal(set) var traits = RaidBoss.regression.traits
    /// How many times the round of them has been gone through.
    internal(set) var round = 0
    /// What is left of the boss, and of its patience, each `0...1`.
    internal(set) var life = 1.0
    internal(set) var gauge = 0.0
    internal(set) var phase = 0
    internal(set) var phaseAt = -99.0
    internal(set) var broken: (from: Double, to: Double) = (-99, -99)
    internal(set) var dark: (from: Double, to: Double) = (-99, -99)
    internal(set) var ward: (from: Double, to: Double) = (-99, -99)
    internal(set) var quarrel: (from: Double, to: Double) = (-99, -99)
    /// Until when the last of it cannot be taken, once it has come to that.
    internal(set) var held: Double?
    internal(set) var hasRisen = false
    /// Whether it comes in by breaking the seal it knelt under, in sight of everybody.
    internal(set) var isWoken = false
    /// How many steps closer it has come.
    internal(set) var nearness = 0
    internal(set) var bomb: Bomb?
    internal(set) var heroes: [RaidHero] = []
    internal(set) var soldiers: [RaidSoldier] = []
    internal(set) var volleys: [RaidVolley] = []
    internal(set) var strikes: [RaidStrike] = []
    internal(set) var casts: [RaidCast] = []
    internal(set) var lashes: [Lash] = []
    internal(set) var knocks: [RaidKnock] = []
    /// The last time a person called the army on.
    var rally: RaidRally?
    internal(set) var spoils = RaidSpoils()
    internal(set) var field = RaidField()
    /// When this boss was met, and how long it took to beat it.
    internal(set) var metAt = 0.0
    /// What is to be heard, in the order it was planned. Whoever plays it takes it away.
    var sounds: [RaidSoundCall] = []
    /// Whether nothing moves that does not have to.
    private(set) var isStill = false
    /// Whether what comes next is ready to be seen; it waits in the dark until it is.
    var isReady = true
    /// What comes after this one.
    var next: RaidBoss { hasDuck ? .duck : following }

    var palette = WallPalette(palette: AppTheme.farReach.dark)
    var seed: UInt64 = 1
    /// Everybody there may be, in turn.
    var line: [RaidBoss] = RaidBoss.round
    var nextCast = 0.0
    var nextVolley: [String: Double] = [:]
    private var last = -1.0
    /// Whether the score was ever asked for anything.
    private var hasTheme = false
    /// Whether it was seen kneeling under its seal when last anybody looked.
    private(set) var isSealed = false
    var fit = 1.0 / 4000
    private var turnOfCast = 0
    private var beeps = 0.0
    private(set) var kills = 0

    /// How far ahead of its moment anything is planned, so that whoever plays it has it in time.
    static let ahead = 0.22
    static let mostSoldiers = 240
    static let brokenBars = 4.0
    static let counts = 40.0
    /// How many beats after the first of a bar a seal breaks.
    static let breaks = 2.0

    mutating func chance(_ key: UInt64) -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return ColosseumMath.chance(seed, key)
    }

    private var hasDuck: Bool { boss != .duck && RaidBattle.wantsDuck(after: kills) && line.contains(.duck) == false && canDuck }
    var canDuck = false

    /// Whether the joke comes after `kills`: once in about nineteen.
    static func wantsDuck(after kills: Int) -> Bool { kills > 2 && ColosseumMath.chance(UInt64(kills), 0xD0C) < 0.053 }

    private var following: RaidBoss {
        guard let here = line.firstIndex(of: boss) else { return line.first ?? .regression }
        return line[(here + 1) % line.count]
    }

    /// How long after it begins to wake its seal breaks.
    var breaksIn: Double { max(0.1, (until - since) * Self.breaks / (Self.breaks + 5)) }
    var isBroken: Bool { last < broken.to && last >= broken.from }
    var isFighting: Bool { stage == .fighting }

    /// Whether anything flies, falls or strikes that is worth every frame a screen has.
    func isSwift(at time: Double) -> Bool { stage != .camp }

    /// Whether anything crosses even a small window: a blow on its way or just landed, a hero that runs, a spell coming
    /// down, or one boss giving way to the next.
    func isSwiftFromAfar(at time: Double) -> Bool {
        guard stage == .fighting else { return stage != .camp }
        return strikes.contains { time >= $0.lands - 0.16 && time < $0.lands + 0.14 } || lashes.contains { time >= $0.lands - 0.2 && time < $0.lands + 0.2 }
            || casts.contains { cast in cast.lands.contains { time > $0 - 0.3 && time < $0 + 0.2 } }
            || heroes.contains { $0.leaving != nil || (time >= $0.act.begins && ($0.act.move == .dash || $0.act.move == .finisher)) }
    }

    /// Begins where it was left.
    mutating func resume(_ record: RaidRecord) { resume(record.boss, life: record.life, round: record.round, kills: record.kills) }

    mutating func resume(_ boss: RaidBoss, life: Double, round: Int, kills: Int) {
        self.boss = boss
        traits = boss.traits
        self.life = ColosseumMath.clamp(life, 0.02, 1)
        self.round = round
        self.kills = kills
        phase = self.life > 2 / 3.0 ? 0 : (self.life > 1 / 3.0 ? 1 : 2)
        seed = ColosseumMath.seed(boss.rawValue) &+ UInt64(kills)
    }

    /// Goes on to `time`: what was planned lands, what is over goes, and what comes next is planned.
    mutating func advance(to time: Double, tempo: some RaidTempo) {
        defer {
            last = time
            isSealed = stage == .camp && isReady && !heroes.contains { $0.leaving == nil }
        }
        land(until: time, tempo: tempo)
        turn(at: time, tempo: tempo)
        guard stage != .camp else { return sweep(at: time) }
        if isFighting, isStill { wear(until: time) }
        if isFighting, !isStill {
            for index in heroes.indices { plan(index, at: time, tempo: tempo) }
            volley(at: time, tempo: tempo)
            menace(at: time, tempo: tempo)
            tick(at: time, tempo: tempo)
        } else {
            for index in heroes.indices where heroes[index].act.move != .finisher && time > heroes[index].act.ends { heroes[index].act = RaidAct() }
        }
        sweep(at: time)
    }

    /// Everything of the army's that has got there since the last time.
    private mutating func land(until time: Double, tempo: some RaidTempo) {
        for index in strikes.indices where strikes[index].took == nil && strikes[index].lands <= time {
            let strike = strikes[index]
            guard stage == .fighting || strike.kind == .finisher else {
                strikes[index].took = 0
                continue
            }
            var share = strike.amount * (isBroken ? 2 : 1) * (strike.isGreat ? 1.6 : 1)
            if time < ward.to, time >= ward.from { share *= 0.25 }
            strikes[index].took = share
            hit(share * fit, at: strike.lands, tempo: tempo)
        }
        for index in casts.indices {
            for (n, moment) in casts[index].lands.enumerated() where moment <= time && moment > last { strike(casts[index], n, at: moment, tempo: tempo) }
        }
        for lash in lashes where lash.lands <= time && lash.lands > last {
            if let index = heroes.firstIndex(where: { $0.id == lash.hero }) { heroes[index].hurt = lash.lands }
        }
    }

    /// Takes a share of the boss's life, and of its patience.
    private mutating func hit(_ share: Double, at time: Double, tempo: some RaidTempo) {
        guard share > 0, stage == .fighting else { return }
        if bomb != nil, bomb?.ended == nil {
            bomb!.left -= share / 0.20
            if bomb!.left <= 0 {
                bomb!.ended = time
                bomb!.isOut = true
                gauge += 0.5
                hear(.bombDefused, at: time)
            }
        }
        life -= share
        if boss == .legacy, life <= 0.012 {
            if held == nil {
                held = tempo.after(time, beats: 16)
                hear(.bossRoar(traits.family), at: tempo.next(after: time, division: 1), gain: 0.9)
            }
            if time < held ?? 0 { life = 0.012 }
        }
        if !isBroken {
            gauge += share / 0.30
            if gauge >= 1 { shatter(at: tempo.next(after: time, division: 2), tempo: tempo) }
        }
        let phase = life > 2 / 3.0 ? 0 : (life > 1 / 3.0 ? 1 : 2)
        if phase > self.phase, life > 0 {
            self.phase = phase
            phaseAt = time
            hear(.phaseChange, at: time)
            hear(.bossRoar(traits.family), at: tempo.next(after: time + 0.1, division: 1))
            sounds.append(.duck(5, at: time, attack: 0.02, hold: 0.5, release: 0.7))
            nextCast = max(nextCast, tempo.bar(after: time + 1))
            if phase == 2, traits.track != .ascension { play(.ascension, at: time, fade: 0.8) }
        }
        if life <= 0 { finish(at: time, tempo: tempo) }
    }

    /// The fight of somebody who asked for no movement: nothing is struck, and what is left of the boss goes down
    /// for as long as anybody is at work.
    private mutating func wear(until time: Double) {
        let hands = heroes.reduce(0.0) { $0 + ($1.leaving == nil && $1.stance.fights ? $1.might : 0) }
        life -= ColosseumMath.clamp(time - last, 0, 10) * hands * 34 * fit
        phase = life > 2 / 3.0 ? 0 : (life > 1 / 3.0 ? 1 : 2)
        if life <= 0 { settle(at: time) }
    }

    /// It is down, and what the army did is counted.
    private mutating func settle(at time: Double) {
        life = 0
        stage = .spoils
        since = time
        until = time + 7.4
        spoils.seconds = time - metAt
        kills += 1
    }

    /// Has everything stand where it is, or move again. What had been planned goes with the movement and so does
    /// the score, and a boss that was on its way down is down.
    mutating func stand(still: Bool, at time: Double, tempo: some RaidTempo) {
        guard still != isStill else { return }
        guard still else {
            isStill = false
            nextCast = tempo.bar(after: time + tempo.length(at: time) * 4)
            for index in heroes.indices { heroes[index].known = heroes[index].known.filter { $0.value != .running } }
            if hasTheme { play(theme, at: time) }
            return
        }
        sounds.append(.score(nil, at: time, entry: .nextBeat, fade: 0.8, skipIntro: false))
        isStill = true
        clear()
        strikes = []
        volleys = []
        knocks = []
        for index in heroes.indices {
            heroes[index].act = RaidAct()
            heroes[index].queue = []
        }
        switch stage {
        case .finishing, .falling: settle(at: time)
        case .entering, .rising: until = time
        case .camp, .fighting, .spoils: break
        }
    }

    /// Nobody is left at work. One that was down already stays down: whoever comes next meets the one after it.
    mutating func rest(at time: Double) {
        if life <= 0 {
            if boss == .regression, !hasRisen, stage != .spoils {
                rise()
            } else {
                if stage != .spoils { kills += 1 }
                succeed(next, at: time)
            }
        }
        stage = .camp
        since = time
        until = .infinity
        casts = []
        bomb = nil
        strikes.removeAll { $0.took == nil }
        play(.camp, at: time, fade: 1.6, skipIntro: false)
    }

    /// Has the score ask for the camp when nobody was at work to begin with.
    mutating func hum(at time: Double) {
        if stage == .camp, !hasTheme { play(.camp, at: time, entry: .now) }
    }

    /// What is heard of where it stands.
    private var theme: RaidTrack {
        switch stage {
        case .camp: return .camp
        case .spoils: return .victory
        default: return phase == 2 ? .ascension : traits.track
        }
    }

    /// Has the score go to `track`. A fight that stands still has none.
    private mutating func play(_ track: RaidTrack, at time: Double, entry: RaidEntry = .nextBar, fade: Double = 0.7, skipIntro: Bool = true) {
        hasTheme = true
        guard !isStill else { return }
        sounds.append(.score(track, at: time, entry: entry, fade: fade, skipIntro: skipIntro))
    }

    /// It has had enough: down on its knees for some bars, and twice as easy to hurt.
    private mutating func shatter(at time: Double, tempo: some RaidTempo) {
        gauge = 0
        broken = (time, tempo.after(time, beats: Self.brokenBars * 4))
        casts.removeAll { ($0.lands.first ?? 0) > time }
        nextCast = tempo.bar(after: broken.to + 0.2)
        ward.to = min(ward.to, time)
        hear(.staggerBreak, at: time)
        sounds.append(.duck(6, at: time, attack: 0.01, hold: 0.35, release: 0.5))
    }

    /// Nothing is left of it. Whoever has the most to give gives it all at once, a bar from now.
    private mutating func finish(at time: Double, tempo: some RaidTempo) {
        life = 0
        stage = .finishing
        since = time
        casts.removeAll { ($0.lands.first ?? 0) > time }
        if let bomb, bomb.ended == nil {
            self.bomb?.ended = time
            self.bomb?.isOut = true
        }
        let begins = tempo.next(after: time + 0.15, division: 1), lands = tempo.after(begins, beats: 4)
        until = lands
        broken = (time, lands + 60)
        if let index = heroes.indices.filter({ heroes[$0].stance.stands && heroes[$0].leaving == nil }).max(by: { heroes[$0].might < heroes[$1].might }) {
            finisher(index, begins: begins, lands: lands)
        }
        hear(.limitCharge, at: begins)
        hear(.limitRelease, at: lands - 0.05)
        sounds.append(.duck(8, at: begins, attack: 0.2, hold: lands - begins, release: 0.6))
    }

    mutating func finisher(_ index: Int, begins: Double, lands: Double) {
        let hero = heroes[index], seed = heroes[index].nextSeed()
        heroes[index].act = RaidAct(
            move: .finisher, step: nil, call: .strike, spell: .bolt, gear: .sword, element: hero.element, begins: begins, lands: [lands], ends: lands + 0.9, seed: seed,
            spot: hero.place)
        strikes.append(
            RaidStrike(
                kind: .finisher, element: hero.element, begins: begins, lands: lands, from: hero.place, to: core, tint: hero.guise.glow, amount: 320 * hero.might, weight: 1,
                seed: seed, isGreat: true))
    }

    /// Where the middle of the boss is.
    var core: RaidPlace { RaidPlace(0, traits.hover + traits.tall * 0.52, 0.5) }

    /// Goes from one stage to the next.
    private mutating func turn(at time: Double, tempo: some RaidTempo) {
        guard time >= until else { return }
        switch stage {
        case .camp, .fighting: break
        case .entering, .rising:
            stage = .fighting
            since = until
            until = .infinity
            nextCast = tempo.bar(after: time + tempo.length(at: time) * 5)
        case .finishing:
            stage = .falling
            since = until
            let isOver = boss != .regression || hasRisen
            until = since + (isOver ? 3.4 : 3.0)
            hear(.bossDeath, at: since)
            guard isOver else { return }
            play(.victory, at: since + 0.9, entry: .nextBeat, fade: 0.5, skipIntro: false)
        case .falling where boss == .regression && !hasRisen:
            rise()
            gauge = 0
            broken = (-99, -99)
            stage = .rising
            since = until
            until = tempo.after(since, beats: 8)
            hear(.bossRoar(traits.family), at: tempo.after(since, beats: 4))
            play(.clash, at: since, fade: 0.3)
        case .falling: settle(at: until)
        case .spoils:
            guard isReady else { return until = time + 0.2 }
            enter(next, at: time, tempo: tempo)
        }
    }

    /// It was not dead.
    private mutating func rise() {
        hasRisen = true
        life = 0.36
        phase = 1
    }

    /// Has the army meet whoever is there: one that was hurt before fights on, one it was seen to be sealed
    /// under its circle breaks out of it, and any other comes in.
    mutating func meet(at time: Double, tempo: some RaidTempo) {
        let isHurt = life < 0.98, wakes = isSealed
        guard isHurt, !wakes else { return enter(boss, at: time, tempo: tempo, resumes: isHurt, wakes: wakes) }
        clear()
        stage = .fighting
        since = time
        until = .infinity
        nextCast = tempo.bar(after: time + tempo.length(at: time) * 5)
        play(theme, at: time)
    }

    /// Puts `boss` where the last one stood, whole.
    private mutating func succeed(_ boss: RaidBoss, at time: Double) {
        if let at = line.firstIndex(of: boss), at == 0, self.boss != boss { round += 1 }
        self.boss = boss
        traits = boss.traits
        life = 1
        phase = 0
        hasRisen = false
        spoils = RaidSpoils()
        metAt = time
    }

    /// Forgets all that was planned and set.
    private mutating func clear() {
        gauge = 0
        nearness = 0
        held = nil
        bomb = nil
        broken = (-99, -99)
        dark = (-99, -99)
        ward = (-99, -99)
        quarrel = (-99, -99)
        phaseAt = -99
        casts = []
        lashes = []
        nextVolley = [:]
        rally = nil
        turnOfCast = 0
        isWoken = false
    }

    /// Lets one of them in.
    mutating func enter(_ boss: RaidBoss, at time: Double, tempo: some RaidTempo, resumes: Bool = false, wakes: Bool = false) {
        if !resumes { succeed(boss, at: time) }
        clear()
        isWoken = wakes
        stage = .entering
        since = tempo.bar(after: time)
        play(theme, at: time, skipIntro: false)
        guard !isStill else {
            until = since
            return nextCast = until
        }
        let family = traits.family
        guard !wakes else {
            let breaks = tempo.after(since, beats: Self.breaks)
            hear(.shatter, at: breaks, gain: 0.9)
            knocks.append(RaidKnock(time: breaks, at: RaidPlace(), radius: 5, force: 0.7))
            hear(.bossRoar(family), at: tempo.after(since, beats: Self.breaks + 2))
            until = tempo.after(since, beats: Self.breaks + 5)
            return nextCast = until
        }
        switch traits.entrance {
        case .walks:
            for step in 1...6 { hear(.bossStep(family), at: tempo.after(since, beats: Double(step)), gain: 0.5 + 0.08 * Float(step)) }
            hear(.bossRoar(family), at: tempo.after(since, beats: 8))
        case .drops:
            let lands = tempo.after(since, beats: 4)
            hear(.bossSlam(family), at: lands)
            knocks.append(RaidKnock(time: lands, at: RaidPlace(), radius: 5, force: 0.9))
            hear(.bossRoar(family), at: tempo.after(since, beats: 7))
        case .rises, .descends:
            hear(.portal, at: since)
            hear(.bossRoar(family), at: tempo.after(since, beats: 7))
        }
        until = tempo.after(since, beats: 11)
        nextCast = until
    }

    private mutating func menace(at time: Double, tempo: some RaidTempo) {
        guard time >= nextCast - Self.ahead, time >= broken.to, time >= quarrel.to, life > 0 else { return }
        let moves = traits.moves(in: phase)
        let fresh = traits.attacks[min(phase, traits.attacks.count - 1)]
        let attack = turnOfCast % 3 == 2 || chance(1) < 0.34 ? fresh[Int(chance(2) * Double(fresh.count)) % fresh.count] : moves[turnOfCast % moves.count]
        turnOfCast += 1
        guard attack.trick != .bomb || bomb == nil || bomb?.ended != nil else { return }
        let begins = tempo.next(after: max(time + 0.04, nextCast - 0.05), division: 1)
        let first = tempo.after(begins, beats: attack.windup)
        let lands = (0..<attack.times).map { tempo.after(first, beats: Double($0) * (attack.times > 2 ? 1 : 1.5), division: 2) }
        let ends = tempo.after(lands.last ?? first, beats: 2)
        let seed = UInt64(chance(3) * 1e9)
        let (spots, radius) = reach(attack, seed: seed)
        casts.append(RaidCast(attack: attack, begins: begins, lands: lands, ends: ends, seed: seed, spots: spots, radius: radius))
        let quiet = heroes.contains { $0.isBusy && $0.leaving == nil } ? 1.0 : 3.0
        nextCast = tempo.bar(after: ends + tempo.length(at: time) * 4 * ([2.0, 1.4, 0.6][phase]) * quiet)
        hear(.bossCharge, at: begins, gain: attack.windup > 4 ? 0.9 : 0.6)
        if attack.form == .call || attack.form == .point { hear(.cast(attack.element), at: begins + (first - begins) * 0.4, gain: 0.8) }
        for moment in lands {
            switch attack.form {
            case .slam, .stomp, .lunge: hear(.bossSlam(traits.family), at: moment)
            case .sweep: hear(.swingHeavy, at: moment - 0.06, gain: 1, pitch: 0.8)
            case .roar: hear(.bossRoar(traits.family), at: moment - 0.12)
            case .call, .point, .breath: hear(.impact(attack.element), at: moment)
            }
        }
    }

    /// Where an attack comes down, and how large that is.
    private func reach(_ attack: RaidAttack, seed: UInt64) -> ([RaidPlace], Float) {
        let near = Float(nearness) * 0.25
        func chance(_ key: UInt64) -> Float { Float(ColosseumMath.chance(seed, key)) }
        switch attack.reach {
        case .ahead(let radius, let out): return ([RaidPlace((chance(1) - 0.5) * 0.8, 0, out + near)], radius)
        case .around(let radius): return ([RaidPlace(0, 0, near)], radius)
        case .lane(let width): return ([RaidPlace((chance(1) - 0.5) * field.half * 0.8, 0, field.line)], width)
        case .one(let radius):
            let taken = soldiers.isEmpty ? field.soldier(0, of: 1) : soldiers[Int(chance(2) * Float(soldiers.count)) % soldiers.count].place
            return ([taken], radius)
        case .rain(let count, let radius):
            return (
                (0..<count).map { n in
                    RaidPlace((chance(UInt64(n) * 2 + 3) * 2 - 1) * field.half, 0, field.front + (field.back - field.front) * chance(UInt64(n) * 2 + 4))
                }, radius
            )
        }
    }

    /// What happens where a blow comes down.
    private mutating func strike(_ cast: RaidCast, _ n: Int, at time: Double, tempo: some RaidTempo) {
        let force = cast.attack.force
        if cast.attack.trick == .push {
            knocks.append(RaidKnock(time: time, at: RaidPlace(), radius: 20, force: force, isPush: true))
        } else if case .lane(let width) = cast.attack.reach {
            for out in stride(from: field.front, through: field.back + 0.6, by: 0.8) {
                knocks.append(RaidKnock(time: time + Double(out) * 0.02, at: RaidPlace(cast.spots[0].x * out / field.line, 0, out), radius: width * 0.8, force: force))
            }
        } else {
            for (k, spot) in cast.spots.enumerated() {
                knocks.append(RaidKnock(time: time + (cast.spots.count > 1 ? Double(k) * 0.045 : 0), at: spot, radius: cast.radius, force: force))
            }
        }
        guard n == 0 else { return }
        switch cast.attack.trick {
        case .dark: dark = (time, tempo.after(time, beats: 18))
        case .ward: ward = (time, tempo.after(time, beats: 14))
        case .quarrel:
            quarrel = (time, tempo.after(time, beats: 16))
            nextCast = tempo.bar(after: quarrel.to)
            hear(.bossRoar(traits.family), at: tempo.next(after: time + 0.2, division: 1), gain: 0.8, pitch: 1.12)
        case .bomb:
            bomb = Bomb(at: cast.spots[0], set: time, blows: time + Self.counts)
            beeps = tempo.bar(after: time)
            hear(.bombPlant, at: time)
        case .near: nearness = min(4, nearness + 1)
        case .mend: life = min(1, life + 0.012)
        case .hide, .push, nil: break
        }
    }

    /// What goes on by itself: the bomb's count, and a boss at odds with itself.
    private mutating func tick(at time: Double, tempo: some RaidTempo) {
        if time < quarrel.to, time >= quarrel.from, last >= 0 { hit((time - last) * 0.011, at: time, tempo: tempo) }
        guard let bomb, bomb.ended == nil else { return }
        if time >= bomb.blows {
            self.bomb?.ended = time
            knocks.append(RaidKnock(time: time, at: bomb.at, radius: 9, force: 2))
            hear(.bombBlast, at: time)
            sounds.append(.duck(9, at: time, attack: 0.01, hold: 0.6, release: 1.2))
            sounds.append(.muffle(0.9, at: time, over: 0.05))
            sounds.append(.muffle(0, at: time + 1.1, over: 1.4))
            return
        }
        while beeps < time + Self.ahead, beeps < bomb.blows {
            hear(.bombBeep, at: max(beeps, time), gain: 0.55)
            let left = bomb.blows - beeps
            beeps = tempo.after(beeps, beats: left > 20 ? 4 : (left > 10 ? 2 : (left > 4 ? 1 : 0.5)), division: 2)
        }
    }

    /// Lets go of what nobody can see any more.
    private mutating func sweep(at time: Double) {
        strikes.removeAll { $0.lands < time - 1.6 }
        casts.removeAll { $0.ends < time - 1.2 }
        lashes.removeAll { $0.lands < time - 1 }
        knocks.removeAll { $0.time < time - 2.4 }
        volleys.removeAll { $0.lands < time - 1 }
        heroes.removeAll { $0.leaving.map { time - $0 > 1 } ?? false }
        soldiers.removeAll { $0.leaving.map { time - $0 > 1 } ?? false }
        if let ended = bomb?.ended, time - ended > 2 { bomb = nil }
    }

    mutating func hear(_ cue: RaidCue, at time: Double, gain: Float = 1, x: Float = 0, pitch: Float = 1) {
        guard !isStill else { return }
        sounds.append(.play(cue, at: time, gain: gain, pan: ColosseumFloat.clamp(x / max(1, field.half * 1.6), -0.8, 0.8), pitch: pitch))
    }
}

enum ColosseumFloat {
    static func clamp(_ x: Float, _ low: Float, _ high: Float) -> Float { min(max(x, low), high) }
}
