import CodingAgentKit
import Foundation

/// Everything there is to see of the hunt at one moment: the steppe under its broken moon, the agents and the tiger in the
/// grass of it, what either does to the other, and what is read.
struct HuntScene {
    typealias Light = SIMD3<Float>
    typealias Four = SIMD4<Float>

    var war = HuntWar()
    private(set) var sight = HuntSight()
    /// How it is to be looked at, which it goes over to whenever that changes on one and the same screen.
    private var aim = HuntSight()
    /// The raid's own hand, which draws an agent and whatever it throws wherever it is told that one stands.
    var hand = RaidScene()
    /// Whether the painting of the steppe is there to be drawn from.
    var hasLand = false
    /// How the tiger is drawn from the pictures that are there; nil while there are none.
    var showing: TigerStage.Showing?
    private var aside: Float = 0
    private var zoom: Float = 1
    private var at: Double?

    init() {
        hand.isBossless = true
        hand.stature = HuntField.agent
    }

    private var isStill: Bool { hand.isStill }
    private var time: Double { hand.time }

    /// The way of the wind and of what the moon lights in it.
    private static let firefly = Light(0.52, 1.0, 0.86), blade = Light(0.36, 0.72, 0.52)

    mutating func reset() {
        at = nil
        (aside, zoom) = (0, 1)
        sight = aim
    }

    /// Has it looked at as `aim` says from now on: at once if `cuts`, and else on the way of the next few frames.
    mutating func turn(to aim: HuntSight, cuts: Bool) {
        self.aim = aim
        if cuts || isStill { sight = aim }
        hand.isSpare = aim.isStrip
        hand.fire = aim.isStrip ? (war.agents.count > 3 ? 0.38 : 0.50) : 0.50
        hand.smoke = 0.06
        hand.might = aim.isStrip ? 0.55 : 0.78
    }

    /// Has the raid's hand know where everybody is now, and puts the camera where this moment is seen from: a little after
    /// the tiger, closer while it is in the air, and thrown about by what comes down.
    mutating func look(at time: Double) {
        hand.battle.stage = war.agents.isEmpty ? .camp : .fighting
        hand.battle.heroes = war.agents.map { agent in
            var hero = agent.hero
            hero.gait = agent.gait
            return hero
        }
        hand.faced = max(24, sight.near * 1.04)
        let passed = ColosseumMath.clamp(time - (at ?? time), 0, 0.2), lean = hand.board.lean
        sight = sight.nearing(aim, by: 1 - exp(-passed * 5))
        war.field = sight.field
        let isTarget = war.agents.first { $0.id == war.tiger.target }
        let goal = isStill ? 0 : war.tiger.at.x * 0.12 + (isTarget.map { Float($0.x) } ?? 0) * 0.05 + Float(lean.x) * 0.12, near: Float = isStill || sight.isStrip ? 1 : war.tiger.mood == .leaping ? 1.045 : war.tiger.mood == .chasing ? 1.02 : 1
        if at == nil {
            (aside, zoom) = (goal, near)
        } else {
            aside += (goal - aside) * Float(1 - exp(-passed * 1.6))
            zoom += (near - zoom) * Float(1 - exp(-passed * 3))
        }
        at = time
        hand.camera = sight.placed(aside: aside, zoom: zoom)
        hand.camera.center += shaking(at: time) * hand.camera.sees(RaidPlace()).unit
    }

    private func shaking(at time: Double) -> SIMD2<Float> {
        guard !isStill, !sight.isStrip else { return SIMD2() }
        var out = SIMD2<Float>()
        func add(_ moment: Double, _ force: Float, _ seed: Float) {
            let age = Float(time - moment)
            guard age >= 0, age < 0.34 else { return }
            out += SIMD2(sin(age * 88 + seed) * 0.35, cos(age * 101 + seed * 2)) * (force * exp(-age * 15) * hand.flares)
        }
        for (n, thud) in war.thuds.enumerated() where thud.size > 0.8 { add(thud.time, 0.035, Float(n)) }
        for strike in war.strikes where strike.weight > 0.5 { add(strike.lands, 0.04 * Float(strike.weight), Float(strike.seed % 7)) }
        for claw in war.claws where claw.lands { add(claw.time, 0.05, Float(claw.seed % 5)) }
        return out
    }

    /// Lays the whole of `time` on the canvas.
    mutating func draw(at time: Double) {
        hand.time = time
        hand.canvas.clear()
        hand.fires.removeAll(keepingCapacity: true)
        steppe()
        shadows()
        for thud in war.thuds { stir(thud) }
        crowd()
        for strike in war.strikes where time >= strike.begins { hand.draw(strike) }
        for claw in war.claws { draw(claw) }
        air()
        hand.words()
    }

    /// What the steppe is drawn by, wherever it is drawn: its painting, how it lies and how the ground goes by.
    private var lay: (a: Four, b: Four) {
        let camera = hand.camera, rest = sight.camera, closer = rest.focal / camera.focal, land = sight.land
        return (
            Four(land.heart.x, land.heart.y, sight.grain.x * closer, sight.grain.y * closer),
            Four(camera.eye.x / camera.eye.y, camera.eye.y, sight.sinks * closer, 0)
        )
    }

    private static let land: RaidCanvas.Textures = (.steppe, .light, .grit)

    private mutating func steppe() {
        guard hasLand else { return }
        let size = hand.camera.size, (a, b) = lay, horizon = min(max(0, hand.camera.center.y.rounded()), size.y), glow = 0.10 + 0.07 * (0.5 + 0.5 * Float(sin(time * 0.7)) * hand.live)
        for (program, top, foot) in [(ColosseumProgram.heaven, 0, horizon), (.steppe, horizon, size.y)] where foot > top {
            hand.canvas.stand(
                .back, program, .replace, textures: Self.land, size.x / 2, (top + foot) / 2, size.x, foot - top, seed: hand.live, t: hand.camera.focal,
                color: Four(sight.isStrip ? 0.42 : 0.66, glow, 0, sight.isStrip ? 0.92 : 1), a: a, b: b)
        }
    }

    /// The dark under the tiger, which is softer and lighter the higher it is off the ground.
    private mutating func shadows() {
        guard showing != nil else { return }
        let tiger = war.tiger, near = max(0, 1 - tiger.up / 1.6), long = HuntField.long
        hand.canvas.lie(.ground, .shade, at: tiger.at, long * (1.15 + 0.3 * tiger.up), 0.85 + 0.4 * tiger.up, tint: Light(), alpha: 0, dark: 0.82 * (0.35 + 0.65 * near))
    }

    /// How near one of the crowd is drawn: in a line whoever waits for somebody is in front of the tiger, whatever it does.
    private func front(_ one: (index: Int, z: Float)) -> Float {
        one.z + (sight.isStrip && one.index >= 0 && war.agents[one.index].hero.stance == .frozen ? 1 : 0)
    }

    /// The agents and the tiger with the grass each stands in, the farthest first.
    private mutating func crowd() {
        var order = hand.battle.heroes.indices.map { (index: $0, z: war.agents[$0].gait.at.z) }
        if showing != nil { order.append((-1, war.tiger.at.z + 0.02)) }
        for one in order.sorted(by: { front($0) < front($1) }) {
            if one.index < 0 {
                tiger()
                tufts(at: war.tiger.at, wide: HuntField.long * 1.02, count: 3, high: 0.36, alpha: max(0, 1 - war.tiger.up * 2.5), seed: 3)
            } else {
                hand.hero(one.index)
                let agent = war.agents[one.index]
                tufts(at: agent.gait.at, wide: 1.05, count: 1, high: 0.32, alpha: agent.hero.leaving == nil ? max(0, 1 - agent.gait.up * 1.6) : 0, seed: Int(agent.hero.seed % 89))
            }
        }
    }

    private mutating func tiger() {
        guard let showing else { return }
        let tiger = war.tiger, feet = hand.camera.sees(tiger.at + RaidPlace(0, tiger.up, 0)), unit = feet.unit * HuntField.tiger
        let spans = [showing.from, showing.to].map(\.span), low = pointwiseMin(spans[0].low, spans[1].low), high = pointwiseMax(spans[0].high, spans[1].high)
        let middle = (low + high) / 2, half = (high - low) / 2
        hand.canvas.stand(
            .army, .tiger, .over, textures: (.tiger, .light, .pelt), feet.x + middle.x * unit, feet.y + middle.y * unit, half.x * 2 * unit, half.y * 2 * unit,
            kind: showing.follows ? 1 : 0, seed: Float(showing.reach), t: unit, color: Four(0.9, tiger.flash * hand.flares, middle.x, 1),
            a: Four(half.x, half.y, middle.y, Float(showing.share)), b: Four(lowHalf: showing.from.across, highHalf: showing.to.across))
        let heart = hand.camera.sees(tiger.at + RaidPlace(0, tiger.up + 0.6, 0))
        hand.canvas.lamp(heart.x, heart.y, feet.unit * 4.6, feet.unit * 3.2, tint: Light(1.0, 0.62, 0.34), gain: 0.07 + 0.35 * tiger.flash)
    }

    /// Blades of the same grass in front of whoever stands in it.
    private mutating func tufts(at place: RaidPlace, wide: Float, count: Int, high: Float, alpha: Float, seed: Int) {
        guard hasLand, alpha > 0.02 else { return }
        let (a, b) = lay, each = wide / Float(count)
        for n in 0..<count {
            let foot = hand.camera.sees(place + RaidPlace((Float(n) + 0.5) * each - wide / 2, 0, 0.16)), tall = foot.unit * high
            hand.canvas.stand(
                .army, .tuft, .over, textures: Self.land, foot.x, foot.y - tall * 0.42, foot.unit * each * 1.5, tall, kind: seed + n * 7, seed: hand.live, t: hand.camera.focal,
                color: Four(0, 0, 0, alpha), a: a, b: b)
        }
    }

    /// What something heavy throws up as it comes down in the grass: a ring that goes out through it, and torn blades.
    private mutating func stir(_ thud: HuntWar.Thud) {
        let age = Float(time - thud.time), seed = UInt64(bitPattern: Int64(thud.time * 1000))
        guard age >= 0, age < 0.8, !isStill else { return }
        let k = age / 0.8, wide = thud.size * (0.9 + 2.2 * ColosseumFloat.out(k))
        hand.canvas.lie(.ground, .wave, at: thud.at, wide, wide * 0.7, seed: Float(seed % 17), t: ColosseumFloat.out(k), tint: Self.blade, alpha: 0.42 * (1 - k) * thud.size)
        hand.sparks(at: thud.at + RaidPlace(0, 0.12, 0.1), tint: Self.blade * 0.7, size: 0.35 + 0.6 * thud.size, age: age, seed: seed, count: thud.size > 0.8 ? 14 : 5)
    }

    /// Four claws across whatever they caught, or across nothing.
    private mutating func draw(_ claw: HuntWar.Claw) {
        let age = Float(time - claw.time), t = (age + 0.05) / 0.30
        guard t > 0, age < 0.5 else { return }
        let at = hand.camera.sees(claw.at), size = at.unit * (claw.lands ? 1.5 : 1.15), tint = claw.lands ? Light(1, 0.46, 0.30) : Light(0.86, 0.96, 1)
        for n in 0..<3 where t < 1 {
            let off = (Float(n) - 1) * 0.17 * size
            hand.canvas.light(
                .over, .slash, at.x + off * claw.way, at.y + off * 0.5, size, size, turn: claw.way > 0 ? 0.9 : 2.24, seed: Float(claw.seed % 53) + Float(n), t: min(1, t + Float(n) * 0.05),
                tint: tint, alpha: claw.lands ? 0.95 : 0.42)
        }
        guard claw.lands else { return }
        hand.burst(at: claw.at, tint: Light(1, 0.52, 0.30), size: 0.8, age: Double(age), seed: claw.seed, great: false)
    }

    /// The fireflies of the steppe, between the hunt and the eye.
    private mutating func air() {
        guard !isStill else { return }
        let count: Float = sight.isStrip ? 14 : 60, reach = max(6, sight.field.reach(at: -2, half: 0) * 2.4)
        hand.canvas.put(
            .air, .mote, .glow, textures: (.frame, .light, .grit),
            ColosseumQuad(
                rect: Four(0, -1.6, reach, 7), m: Four(0, 0, 0.37, 0), color: Four(Self.firefly, 0.55), a: Four(0.022, count, 1, 6), b: Four(0.16, 0.10, 0.02, sight.isStrip ? 1.2 : 2.6)))
    }
}

extension TigerStage.Showing {
    /// Where on the sheet the tiger is drawn from: the rectangle of each picture there, and how far each lies from where it
    /// would be on its canvas, with that canvas' place on the ground at its beginning.
    var spots: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        let scale = SIMD2(1 / Float(sheet.x), 1 / Float(sheet.y)), a = from.origin, b = to.origin
        return (from.corners, to.corners, SIMD4(a.x, a.y, b.x, b.y), SIMD4(scale.x, scale.y, 0, 0))
    }
}

extension TigerStage.Showing.Picture {
    /// How many of its pixels a height of the tiger is, across and down, less than nothing across where it is turned round.
    var across: SIMD2<Float> { SIMD2(Float(grain * facing), Float(grain)) }

    /// The canvas' place on the ground, in pixels of this picture.
    private var ground: SIMD2<Float> { SIMD2(Float(TigerReel.anchor.x), Float(TigerReel.anchor.y)) * canvas }
    private var canvas: Float { isSmall ? 0.5 : 1 }

    fileprivate var corners: SIMD4<Float> { SIMD4(Float(place.x), Float(place.y), Float(place.x + box.width), Float(place.y + box.height)) }
    fileprivate var origin: SIMD2<Float> { ground + SIMD2(Float(place.x - box.x), Float(place.y - box.y)) }

    /// What it covers around the tiger's place on the ground, in the tiger's own heights as it is turned.
    var span: (low: SIMD2<Float>, high: SIMD2<Float>) {
        let one = (SIMD2(Float(box.x), Float(box.y)) - ground) / across, other = (SIMD2(Float(box.x + box.width), Float(box.y + box.height)) - ground) / across
        return (pointwiseMin(one, other), pointwiseMax(one, other))
    }
}
