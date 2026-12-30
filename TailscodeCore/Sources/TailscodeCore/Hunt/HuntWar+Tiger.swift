import Foundation

/// The tiger cub: where it is, what it is about to do, and the film that is on of it doing so.
struct HuntTiger: Sendable {
    enum Mood: Sendable, Equatable {
        case asleep, waking, lying
        /// On its feet, with its eyes on one of them.
        case ready
        case stalking, chasing, leaping, swatting, hurting, roaring, turning
    }

    /// A leap that has begun: where from and to, and how much of the film's own way that is.
    struct Leap: Sendable, Equatable {
        var from: RaidPlace
        var to: RaidPlace
        var hasLanded = false
    }

    var at = RaidPlace()
    var speed = RaidPlace()
    var facing = 1.0
    var up: Float = 0
    var mood = Mood.asleep
    var since = 0.0
    var until = 0.0
    /// Whom it is after, by its session.
    var target: String?
    var leap: Leap?
    /// Where it walks to when it is after nobody.
    var goal = RaidPlace()
    var play = TigerPlay()
    /// How brightly the last blow on it still shows, how many small ones it has taken, and when it last gave way to one.
    var flash: Float = 0
    var stings = 0
    var gave = -9.0
    /// Whether the paw of this swat has come down, and whether it has been put anywhere yet.
    var hasStruck = false
    /// Where it stood when it last ran or leapt anywhere worth the name, and how many swats it has given since.
    var stood: Float = 0
    var swats = 0
    /// The attack begun last, so the next one can be a different one.
    var lastAttack: TigerClip?
    /// Whether the swat now on is a wide sweep or a sharp pop.
    var sweep = false
    /// Since when it last roared of its own accord, so that is not every time.
    var roared = -9.0
    /// How bold it is: up when a blow lands on one of them, down when one lands on it.
    var temper: Float = 0.5
    /// Whether it has just turned round to whoever it is after.
    var hasTurned = false
    var isNew = true

    var isUp: Bool { mood != .asleep && mood != .lying && mood != .waking }
    var isSwift: Bool { play.clip.isSwift }

    /// How far into the films of a swat and a roar what they are for comes, in seconds of them.
    static let paw = 0.30, voice = 0.36

    /// Where a blow lands on it.
    func mark(_ seed: UInt64) -> RaidPlace {
        let along = Float(ColosseumMath.chance(seed, 21)) - 0.35, high = Float(ColosseumMath.chance(seed, 22))
        return at + RaidPlace(Float(facing) * along * HuntField.long * 0.55, up + HuntField.tiger * (0.42 + 0.30 * high), 0.12)
    }

    mutating func stand(at place: RaidPlace, isAwake: Bool, reels: TigerReels?, time: Double) {
        at = place
        speed = RaidPlace()
        up = 0
        leap = nil
        target = nil
        lastAttack = nil
        sweep = false
        temper = 0.5
        mood = isAwake ? .ready : .asleep
        since = time
        until = time + 0.5
        guard let reels else { return }
        isNew = false
        play.begin(isAwake ? .ready : .doze, facing: facing, skips: isAwake ? 0.4 : 0.8, of: reels, cuts: true)
    }
}

extension HuntWar {
    private func index(of id: String?) -> Int? { id.flatMap { id in agents.firstIndex { $0.id == id && $0.hero.leaving == nil } } }

    private mutating func be(_ mood: HuntTiger.Mood, for seconds: Double = .infinity) {
        tiger.mood = mood
        tiger.since = clock
        tiger.until = clock + seconds
    }

    private mutating func film(_ clip: TigerClip, skips: Double = 0) {
        guard let reels, tiger.play.clip != clip || !clip.isRound else { return }
        tiger.play.begin(clip, facing: tiger.facing, skips: skips, of: reels)
    }

    /// Takes the tiger on by `passed` seconds.
    mutating func hunt(_ passed: Double) {
        guard let reels else { return }
        let k = Float(passed)
        tiger.flash = max(0, tiger.flash - k * 4.5)
        var rate = 1.0, wish = RaidPlace(), brisk: Float = 9
        switch tiger.mood {
        case .asleep:
            if agents.contains(where: \.isIn) || agents.contains(where: { $0.hero.stance == .frozen && $0.hero.leaving == nil }) {
                film(.wake)
                be(.waking)
            }
        case .waking, .lying:
            guard tiger.play.isOver(of: reels) else { break }
            tiger.mood == .waking ? rest(0.3) : sleep()
        case .ready: ready()
        case .stalking:
            (wish, rate) = stalk(reels)
            brisk = 4
        case .chasing:
            (wish, rate) = chase(reels)
            brisk = 7
        case .leaping: return leap(passed, reels)
        case .swatting:
            rate = 1.25
            if !tiger.hasStruck, tiger.play.moment >= HuntTiger.paw { strike() }
            if tiger.play.isOver(of: reels) { rest(0.12) }
        case .hurting:
            brisk = 5
            if tiger.play.isOver(of: reels) { chance() < 0.4 ? roar() : rest(0.15) }
        case .roaring:
            if !tiger.hasStruck, tiger.play.moment >= HuntTiger.voice { shout() }
            if tiger.play.isOver(of: reels) { rest(0.1) }
        case .turning:
            rate = 1.35
            if tiger.play.isOver(of: reels) {
                tiger.facing = -tiger.facing
                tiger.hasTurned = true
                rest(0.02)
            }
        }
        tiger.speed = tiger.speed + (wish - tiger.speed) * (1 - exp(-k * brisk))
        tiger.at = field.holds(tiger.at + tiger.speed * k, half: HuntField.long * 0.5)
        tiger.play.go(passed, rate: rate, of: reels)
    }

    private mutating func rest(_ seconds: Double) {
        film(.ready)
        be(.ready, for: seconds)
    }

    private mutating func sleep() {
        film(.doze)
        be(.asleep)
        tiger.target = nil
    }

    /// On its feet with nothing begun: it looks for somebody, turns to them and goes.
    private mutating func ready() {
        guard clock >= tiger.until else { return }
        if abs(tiger.at.x - tiger.stood) > 1.2 { (tiger.stood, tiger.swats) = (tiger.at.x, 0) }
        guard agents.contains(where: \.isIn) else {
            if agents.contains(where: { $0.hero.stance == .frozen && $0.hero.leaving == nil }) { return prowl() }
            if isIdle(for: 5) {
                film(.down)
                be(.lying)
            }
            return
        }
        let turnedTo = tiger.hasTurned ? index(of: tiger.target).flatMap { agents[$0].isIn || agents[$0].owes != nil ? $0 : nil } : nil
        tiger.hasTurned = false
        guard let index = turnedTo ?? prey() else { return prowl() }
        tiger.target = agents[index].id
        let to = agents[index].gait.at - tiger.at
        if to.x * Float(tiger.facing) < -0.15 { return turn() }
        let isOwed = agents[index].owes != nil, isNear = abs(to.x) < 1.9 && abs(to.z) < 0.9
        let isThrong = agents.count { $0.isIn && ($0.gait.at - tiger.at).long < 2.6 } >= 3
        if !isOwed, isThrong, clock - tiger.roared > 7, chance() < 0.2 + 0.3 * tiger.temper { return roar() }
        if isNear, isOwed ? chance() < 0.4 : (!isRestless && (tiger.lastAttack != .swat || chance() < 0.35)) { return swat() }
        if !isOwed, !isRestless, chance() < 0.22 - 0.1 * tiger.temper, clock - tiger.gave > 3 {
            film(.stalk)
            return be(.stalking, for: 0.7 + Double(chance()) * 0.9)
        }
        film(.gallop)
        be(.chasing, for: field.isLine ? 1.5 : 2.4)
    }

    /// Whether it has swatted about itself from one spot for long enough, and goes for the open side now.
    private var isRestless: Bool { tiger.swats >= 2 }

    /// Whom it goes after: whoever it owes a blow, and else one near it that it was not after a moment ago. In a line that
    /// is always the next one on either side, for it never passes anybody.
    private mutating func prey() -> Int? {
        var there = agents.indices.filter { agents[$0].isIn || agents[$0].owes != nil }
        if field.isLine {
            func next(_ side: Float) -> Int? { there.filter { (agents[$0].x - tiger.at.x) * side > 0 }.min { abs(agents[$0].x - tiger.at.x) < abs(agents[$1].x - tiger.at.x) } }
            there = [next(-1), next(1)].compactMap { $0 }
        }
        if let owed = there.filter({ agents[$0].owes != nil }).min(by: { agents[$0].owes ?? 0 < agents[$1].owes ?? 0 }) { return owed }
        let scored = there.map { index -> (Int, Float) in
            let to = agents[index].gait.at - tiger.at
            var worth = to.long + (agents[index].id == tiger.target ? 1.8 : 0) + (to.x * Float(tiger.facing) < 0 ? 1.1 : 0) + chance() * 2.4
            if field.isLine { worth -= roomBeyond(index) * 0.5 }
            if isRestless { worth -= (field.reach(at: tiger.at.z, half: 0.5) - (to.x < 0 ? -1 : 1) * tiger.at.x) * 3 }
            return (index, worth)
        }
        return scored.min { $0.1 < $1.1 }?.0
    }

    /// How much ground there is behind one of a line for it to run over.
    private func roomBeyond(_ index: Int) -> Float { field.reach(at: 0, half: 0.5) - abs(agents[index].x) }

    /// Round and round, with nobody to be after.
    private mutating func prowl() {
        let z = field.isLine ? 0 : ColosseumFloat.mix(field.back, field.front, 0.35 + 0.5 * chance()), reach = field.reach(at: z, half: HuntField.long * 0.6)
        tiger.goal = RaidPlace((tiger.at.x > 0 ? -1 : 1) * reach * (0.3 + 0.7 * chance()), 0, z)
        tiger.target = nil
        if (tiger.goal.x - tiger.at.x) * Float(tiger.facing) < 0 { return turn() }
        film(.stalk)
        be(.stalking, for: 6)
    }

    private mutating func stalk(_ reels: TigerReels) -> (RaidPlace, Double) {
        let isAfter = index(of: tiger.target), goal = isAfter.map { agents[$0].gait.at } ?? tiger.goal, to = goal - tiger.at
        if clock >= tiger.until || to.x * Float(tiger.facing) < 0.1 || (isAfter != nil && abs(to.x) < 1.9) || (isAfter == nil && agents.contains(where: \.isIn)) {
            rest(isAfter == nil ? 0.9 : 0)
            return (RaidPlace(), 1)
        }
        let wish = RaidPlace(Float(tiger.facing) * 1.15, 0, ColosseumFloat.clamp(to.z, -0.5, 0.5))
        return (wish, stepping(1.15, .stalk, reels))
    }

    /// How fast a film of it going somewhere is run so that its paws keep up with the ground.
    private func stepping(_ pace: Float, _ clip: TigerClip, _ reels: TigerReels) -> Double {
        let own = max(0.1, reels[clip].pace * Double(HuntField.tiger)), now = Double(max(abs(tiger.speed.x), pace * 0.6))
        return ColosseumMath.clamp(now / own * (clip == .gallop ? 1.25 : 1), 0.55, 2)
    }

    private mutating func chase(_ reels: TigerReels) -> (RaidPlace, Double) {
        guard let index = index(of: tiger.target) else {
            rest(0.1)
            return (RaidPlace(), 1)
        }
        let to = agents[index].gait.at - tiger.at, ahead = to.x * Float(tiger.facing), isOwed = agents[index].owes != nil, age = clock - tiger.since
        if ahead < -0.5 {
            turn()
            return (RaidPlace(), 1)
        }
        let isCornered = field.isLine && roomBeyond(index) < 0.35 + 1.0 * Float(rank(index)), reach: Float = field.isLine ? 2.5 : 3.0
        if ahead < reach, abs(to.z) < 1.7, age > 0.45, isCornered || isOwed || age > (field.isLine ? 0.7 : 0.9) || ahead < 1.5 {
            pounce(on: index)
            return (tiger.speed, 1)
        }
        if clock >= tiger.until {
            if isOwed { pounce(on: index) } else { rest(0.25) }
            return (RaidPlace(), 1)
        }
        let fast: Float = field.isLine ? 5.2 : 5.6, way = Float(tiger.facing), deep = ColosseumFloat.clamp(to.z * 2.2, -0.62, 0.62) * fast
        let edge = field.reach(at: tiger.at.z, half: HuntField.long * 0.5) - way * tiger.at.x
        if edge < 0.05, ahead > 0.3 {
            rest(0.05)
            return (RaidPlace(), 1)
        }
        return (RaidPlace(way * fast * ColosseumFloat.unit(0.35 + edge), 0, field.isLine ? -tiger.at.z * 4 : deep), stepping(fast, .gallop, reels))
    }

    /// How many of a line stand between one and the end of it.
    private func rank(_ index: Int) -> Int {
        let side: Float = agents[index].x < tiger.at.x ? -1 : 1
        return agents.indices.filter { $0 != index && agents[$0].hero.leaving == nil && (agents[$0].x - agents[index].x) * side > 0 }.count
    }

    private mutating func turn() {
        film(.turn)
        be(.turning)
    }

    private mutating func roar() {
        tiger.hasStruck = false
        tiger.roared = clock
        tiger.lastAttack = .roar
        film(.roar)
        be(.roaring)
    }

    private mutating func swat() {
        tiger.hasStruck = false
        tiger.swats += 1
        tiger.lastAttack = .swat
        tiger.sweep = chance() < 0.4
        film(.swat)
        be(.swatting)
    }

    /// Off the ground and down on where one of them is, or was.
    private mutating func pounce(on index: Int) {
        guard let reels, let flight = reels[.leap].flight else { return }
        let to = agents[index].gait.at, way = Float(tiger.facing), isOwed = agents[index].owes != nil, long = HuntField.long * 0.42 * (0.8 + 0.5 * chance())
        var goal = RaidPlace(to.x - way * (isOwed ? long * 0.7 : (isRestless ? -0.6 : long)), 0, field.isLine ? 0 : to.z)
        goal.x = tiger.at.x + way * ColosseumFloat.clamp((goal.x - tiger.at.x) * way, 0.5, 4.2)
        tiger.leap = HuntTiger.Leap(from: tiger.at, to: field.holds(goal, half: HuntField.long * 0.5))
        tiger.lastAttack = .leap
        film(.leap, skips: max(0, flight.lowerBound - 0.10))
        be(.leaping)
        guard !isOwed else { return }
        dodge(index, way: way, in: 0.10 + (flight.upperBound - flight.lowerBound))
    }

    /// Out from under a leap that is on its way: on past the end of it, aside, or round behind the tiger where there is no
    /// ground left to run over.
    private mutating func dodge(_ index: Int, way: Float, in seconds: Double) {
        let act = agents[index].hero.act.move
        if act == .dash { agents[index].hero.act = RaidAct() }
        let at = agents[index].gait.at
        agents[index].rests = clock + seconds + 0.35
        if field.isLine {
            let isPast = roomBeyond(index) < 0.7 + Float(rank(index)) || chance() < 0.18
            let by = isPast ? -way * min(3.6, abs(at.x - tiger.at.x) + 2.1) : way * 1.2
            throwback(index, by: RaidPlace(by, 0, 0), lasts: isPast ? max(0.42, seconds) : max(0.34, seconds * 0.8), high: isPast ? 0.22 : 0.42, isPast: isPast)
        } else {
            let middle = ColosseumFloat.mix(field.back, field.front, 0.5), deep: Float = at.z > middle ? -1 : 1
            throwback(index, by: RaidPlace(way * 0.7 * (field.reach(at: at.z, half: 0.5) - way * at.x > 0.8 ? 1 : -1.4), 0, deep * 1.7), lasts: max(0.36, seconds * 0.9), high: 0.62)
        }
    }

    private mutating func leap(_ passed: Double, _ reels: TigerReels) {
        guard let leap = tiger.leap, let flight = reels[.leap].flight else { return rest(0.1) }
        let reel = reels[.leap], begin = max(0, flight.lowerBound - 0.10), first = reel.track(at: begin), end = reel.track(at: flight.upperBound + 0.08), now = reel.track(at: tiger.play.moment)
        let share = Float(ColosseumMath.unit((now.x - first.x) / max(0.01, end.x - first.x))), was = tiger.at
        tiger.at = .mix(leap.from, leap.to, share)
        tiger.up = Float(now.lift) * HuntField.tiger
        tiger.speed = (tiger.at - was) / Float(max(0.001, passed)) * 0.4
        tiger.play.go(passed, rate: 1, of: reels)
        if !leap.hasLanded, tiger.play.moment >= flight.upperBound {
            tiger.leap?.hasLanded = true
            thuds.append(Thud(at: tiger.at + RaidPlace(Float(tiger.facing) * 0.7, 0, 0.1), time: clock, size: 0.85 + 0.3 * chance()))
            hitStop = 3
            pay(reach: 1.7)
            if let after = index(of: tiger.target), agents[after].isIn {
                let to = agents[after].gait.at - tiger.at
                if abs(to.x) < 1.9, abs(to.z) < 0.9, chance() < 0.25 + 0.3 * tiger.temper { return swat() }
            }
        }
        guard tiger.play.moment >= flight.upperBound + 0.30 else { return }
        tiger.up = 0
        tiger.leap = nil
        rest(0.18 + Double(chance()) * 0.35 * (1.2 - Double(tiger.temper)))
    }

    /// The paw comes down: on whoever it owes a blow, and in front of whoever else is there, who jumps back.
    private mutating func strike() {
        tiger.hasStruck = true
        let way = Float(tiger.facing), isSweep = tiger.sweep, hit = pay(reach: 2.1)
        let reach: Float = isSweep ? 2.6 : 1.6, by: Float = isSweep ? 1.5 : 1.0, high: Float = isSweep ? 0.30 : 0.55, lasts = isSweep ? 0.50 : 0.32
        if !hit { claws.append(Claw(at: tiger.at + RaidPlace(way * HuntField.long * (isSweep ? 0.66 : 0.50), 0.85, 0.2), time: clock, way: way, lands: false, seed: draw())) }
        for index in agents.indices where agents[index].hero.leaving == nil && !agents[index].isFixed && agents[index].slip == nil {
            let to = agents[index].gait.at - tiger.at
            guard to.x * way > 0, abs(to.x) < reach, abs(to.z) < 1.0 else { continue }
            if agents[index].hero.act.move == .dash { agents[index].hero.act = RaidAct() }
            guard !isAtEnd(index) else {
                pass(index)
                continue
            }
            let jitter = Float(agents[index].hero.seed % 5) * 0.03
            throwback(index, by: RaidPlace(way * by, 0, field.isLine ? 0 : to.z * 0.5), lasts: lasts + Double(jitter), high: high + jitter)
        }
        if hit { hitStop = 2 }
    }

    /// Lands on one it owes a blow, if that is within reach, and tells whether it did.
    @discardableResult
    private mutating func pay(reach: Float) -> Bool {
        let way = Float(tiger.facing)
        guard let index = agents.indices.first(where: { index in
            let to = agents[index].gait.at - tiger.at
            return agents[index].owes != nil && abs(to.x) < reach + 0.6 && abs(to.z) < 1.4
        }) else { return false }
        agents[index].owes = nil
        agents[index].hero.hurt = clock
        agents[index].hero.act = RaidAct()
        agents[index].rests = clock + 1.4 - 0.4 * Double(tiger.temper)
        claws.append(Claw(at: agents[index].gait.at + RaidPlace(0, 0.55, 0.15), time: clock, way: way, lands: true, seed: draw()))
        if !agents[index].isFixed || agents[index].hero.stance == .knockout {
            let jitter = Float(agents[index].hero.seed % 5) * 0.04
            throwback(index, by: RaidPlace(way * (1.2 + 0.6 * chance()), 0, 0), lasts: 0.42 + Double(jitter), high: 0.6 + jitter)
        }
        tiger.temper = min(1, tiger.temper + 0.15)
        return true
    }

    /// Everybody near is blown back a step.
    private mutating func shout() {
        tiger.hasStruck = true
        for index in agents.indices where agents[index].isIn && agents[index].slip == nil && agents[index].hero.act.move != .dash {
            let to = agents[index].gait.at - tiger.at
            guard to.long < 3.2 else { continue }
            throwback(index, by: RaidPlace((to.x < 0 ? -1 : 1) * 0.8, 0, 0), lasts: 0.3, high: 0.16)
        }
    }

    /// A blow has come down on it: it shows, and it gives way to a heavy one or to many small ones.
    mutating func sting(_ strike: RaidStrike) {
        guard tiger.isUp, strike.kind != .scan else { return }
        tiger.flash = max(tiger.flash, 0.35 + 0.65 * Float(strike.weight))
        tiger.stings += 1
        tiger.temper = max(0, tiger.temper - 0.08)
        if strike.weight > 0.55 { hitStop = max(hitStop, 2) }
        let isHeavy = strike.weight > 0.55, isBusy = tiger.mood == .leaping || tiger.mood == .hurting || tiger.mood == .turning
        guard !isBusy, clock - tiger.gave > (isHeavy ? 1.6 : 3.2), isHeavy || tiger.stings >= 4 else { return }
        tiger.gave = clock
        tiger.stings = 0
        let way: Float = strike.from.x < tiger.at.x ? 1 : -1
        tiger.speed = RaidPlace(way * (isHeavy ? 3.4 : 2.2), 0, 0)
        film(.hurt)
        be(.hurting)
    }
}
