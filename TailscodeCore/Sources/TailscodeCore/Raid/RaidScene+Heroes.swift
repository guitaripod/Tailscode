import CodingAgentKit
import Foundation

/// A hero as it stands at one moment.
struct RaidBody {
    var place: RaidPlace
    /// How far off the ground its feet are.
    var up: Float = 0
    var size: Float
    var tilt: Float = 0
    var wide: Float = 1
    var tall: Float = 1
    /// Which way it looks across the screen: `1` right, `-1` left.
    var facing: Float = 1
    var alpha: Float = 1
    /// How drained of colour it is.
    var ghost: Float = 0
    var flash: Float = 0
    /// How fast it flies, `0...1`, and which way across the screen.
    var rush: Float = 0
    var course: Float = 0
    /// Its feet and a unit there, in pixels; set last.
    var feet = SIMD2<Float>()
    var unit: Float = 1

    /// A point `x` ahead and `y` up of its feet, in its own sizes, in pixels.
    func at(_ x: Float, _ y: Float) -> SIMD2<Float> {
        let dx = x * facing * size * unit * wide, dy = -y * size * unit * tall, s = sin(tilt), c = cos(tilt)
        return feet + SIMD2(dx * c - dy * s, dx * s + dy * c)
    }

    var middle: SIMD2<Float> { at(0, 0.5) }
    var pixels: Float { size * unit }
}

extension RaidScene {
    /// Where hero `index` has its feet on the floor now.
    func heroPlace(_ index: Int) -> RaidPlace { place(of: battle.heroes[index]) }

    private func place(of hero: RaidHero) -> RaidPlace {
        if let gait = hero.gait { return gait.at }
        let home = hero.spot(at: time).place, act = hero.act
        guard time >= act.begins, time < act.ends + 0.01, !isStill else { return home }
        switch act.move {
        case .dash:
            guard let first = act.lands.first, let last = act.lands.last else { return home }
            let out = ColosseumFloat.smooth(Float((time - act.begins - 0.03) / max(0.1, first - act.begins - 0.09)))
            let back = ColosseumFloat.smooth(Float((time - last - 0.14) / max(0.1, act.ends - last - 0.14)))
            return .mix(home, act.spot, out * (1 - back))
        case .finisher:
            guard let lands = act.lands.first else { return home }
            let out = ColosseumFloat.smooth(Float((time - lands + 0.16) / 0.16)), back = ColosseumFloat.smooth(Float((time - lands - 0.42) / 0.44))
            return .mix(home, RaidPlace(0, 0, 1.5), out * (1 - back))
        default: return home
        }
    }

    /// One session in the army: the fire of its effort, the thing it works with, its face and whatever its
    /// state wraps it in.
    mutating func hero(_ index: Int) {
        let hero = battle.heroes[index]
        let body = body(of: hero)
        guard body.alpha > 0.004 else { return }
        let near = max(0, 1 - body.up / (body.size * 1.7))
        canvas.lie(.ground, .shade, at: body.place, body.size * 1.15, body.size * 0.86, tint: Light(), alpha: 0, dark: 0.70 * near * body.alpha)
        circle(hero, body)
        aura(hero, body)
        rush(hero, body)
        tool(hero, body)
        face(hero, body)
        power(hero, body)
        let warmth: Float = hero.stance == .knockout ? 0.10 : 0.34
        canvas.lamp(body.middle.x, body.middle.y, body.pixels * 4.2, body.pixels * 3.4, tint: hero.guise.glow, gain: warmth * body.alpha * (1 - body.ghost))
        if hero.stance == .frozen { crystal(hero, body) }
    }

    private func body(of hero: RaidHero) -> RaidBody {
        let act = hero.act, (_, share) = hero.spot(at: time)
        var body = RaidBody(place: place(of: hero), size: heroSize)
        let t = Float(time.truncatingRemainder(dividingBy: 4000)), phase = Float(hero.seed % 628) / 100, since = Float(time - hero.stanceSince)
        let come = ColosseumFloat.smooth(since / 0.5)
        body.facing = hero.place.x > 0.15 ? -1 : 1
        if sight.isWide { body.facing = 1 }
        if let gait = hero.gait {
            body.facing = gait.facing
            body.up += gait.up
            body.tilt += gait.tilt
            body.tall *= gait.stretch
            body.wide *= 2 - gait.stretch
        }
        func breathe(_ rate: Float, _ deep: Float) {
            let breath = sin(t * rate + phase) * deep * live
            body.tall *= 1 + breath
            body.wide *= 1 - breath * 0.7
        }
        if share < 1 { body.up += 0.14 * abs(sin(Float(share) * 11)) * live }
        switch hero.stance {
        case .fighting, .tending:
            breathe(2.6, 0.020)
            let beat = Float(count - count.rounded(.down))
            body.up += 0.035 * max(0, sin(beat * .pi)) * live
            body.tilt += 0.03 * sin(t * 1.4 + phase) * live
        case .meditating:
            body.up += (0.13 + 0.03 * sin(t * 1.5 + phase) * live) * come * body.size
            breathe(1.5, 0.012)
        case .frozen: if hero.tile.state == .needsYou(.overdue) { body.tilt += 0.02 * sin(t * 31) * max(0, sin(t * 1.3)) * live }
        case .dazed:
            body.tilt += 0.11 * sin(t * 1.9 + phase) * come * live
            body.place.x += body.size * 0.04 * sin(t * 1.1 + phase) * come * live
        case .quiet:
            body.tall *= 1 - 0.05 * come
            body.wide *= 1 + 0.03 * come
            breathe(1.0, 0.016)
            body.ghost = 0.22 * come
        case .victory:
            let hop = max(0, 1 - since / 3.4)
            body.up += body.size * 0.32 * abs(sin(since * 5.4)) * hop.squareRoot() * live
            body.tilt += 0.12 * sin(since * 5.4) * hop * live
            breathe(2.2, 0.018)
        case .knockout:
            let k = ColosseumFloat.unit(since / 0.42), fall = k * k
            body.tilt = body.facing * 1.42 * fall
            body.up += body.size * (0.32 * fall + 0.42 * ColosseumFloat.bump(since, 0, 0.42) * live)
            body.ghost = 0.62 * come
        case .bowing:
            body.tilt += body.facing * 0.30 * come
            body.ghost = 0.30 * come
        case .ghost:
            body.up += body.size * (0.09 + 0.025 * sin(t * 0.9 + phase) * live) * come
            body.alpha = 1 - 0.58 * come
            body.ghost = come
        }
        if battle.stage == .spoils, hero.stance.stands, hero.stance != .frozen {
            body.up += body.size * 0.24 * abs(sin(t * 5.8 + phase)) * live
            body.tilt += 0.10 * sin(t * 5.8 + phase) * live
        }
        move(act, hero, &body)
        let hurt = Float(time - hero.hurt)
        if hurt >= 0, hurt < 0.6 {
            let k = exp(-hurt * 6)
            body.place.z += 0.42 * ColosseumFloat.bump(hurt, -0.02, 0.6) * live
            body.tilt += -body.facing * 0.5 * k * live
            body.up += 0.22 * ColosseumFloat.bump(hurt, 0, 0.4) * live
            body.flash = max(body.flash, 0.55 * max(0, 1 - hurt / 0.14))
        }
        if let leaving = hero.leaving {
            let k = Float(ColosseumMath.unit((time - leaving) / 0.8))
            body.up += body.size * 0.8 * k * k * live
            body.alpha *= 1 - ColosseumFloat.smooth(k)
            body.flash = max(body.flash, 0.7 * k)
        }
        if hero.joined > hero.moved { body.alpha *= Float(ColosseumMath.smooth((time - hero.joined) / 0.35)) }
        let seen = camera.sees(body.place + RaidPlace(0, body.up, 0))
        body.feet = SIMD2(seen.x, seen.y)
        body.unit = seen.unit
        return body
    }

    /// Bends a body to what it is in the middle of.
    private func move(_ act: RaidAct, _ hero: RaidHero, _ body: inout RaidBody) {
        guard !isStill, time >= act.begins, time < act.ends else { return }
        let age = Float(time - act.begins)
        switch act.move {
        case .ready: break
        case .dash:
            guard let first = act.lands.first, let last = act.lands.last else { return }
            let out = Float(first - act.begins), k = age / max(0.1, out), left = Float(time - last)
            let way: Float = act.spot.x >= hero.place.x ? 1 : -1
            if age < out {
                body.up += 0.34 * ColosseumFloat.bump(k, 0.05, 1)
                body.tilt += way * 0.34 * ColosseumFloat.bump(k, 0, 1.15)
                body.rush = ColosseumFloat.bump(k, 0.1, 1.05)
                body.course = -.pi / 2 + way * 0.35
            } else if left < 0.14 {
                let beat = Float(act.lands.last { time >= $0 }.map { time - $0 } ?? 0)
                body.tilt += way * 0.26 * exp(-beat * 9)
                body.wide *= 1 + 0.10 * exp(-beat * 14)
            } else {
                let k = (left - 0.14) / max(0.1, Float(act.ends - last) - 0.14)
                body.up += 0.46 * ColosseumFloat.bump(k, 0, 1)
                body.tilt += -way * 0.22 * ColosseumFloat.bump(k, 0, 1)
            }
        case .shoot:
            let go: Float = 0.16
            body.tilt += body.facing * (age < go ? -0.12 * ColosseumFloat.smooth(age / go) : 0.16 * exp(-(age - go) * 7))
            body.place.z += 0.07 * (age < go ? ColosseumFloat.smooth(age / go) : exp(-(age - go) * 6))
        case .chant:
            let come = ColosseumFloat.smooth(age / 0.5)
            body.up += (0.10 + 0.03 * sin(age * 2.1)) * come
            body.flash = max(body.flash, 0.05 * (1 + sin(age * 6)) * come * flares)
        case .release:
            let lands = Float((act.lands.first ?? act.begins) - act.begins)
            body.up += 0.30 * ColosseumFloat.bump(age, 0, max(0.3, lands + 0.1))
            body.tilt += body.facing * (age < lands * 0.6 ? -0.14 * ColosseumFloat.smooth(age / (lands * 0.6)) : 0.22 * exp(-(age - lands * 0.6) * 5))
            body.flash = max(body.flash, 0.16 * ColosseumFloat.bump(age, 0, lands) * flares)
        case .finisher:
            guard let moment = act.lands.first else { return }
            let lands = Float(moment - act.begins), rise = ColosseumFloat.smooth(age / 0.7), left = age - lands
            if left < 0 {
                body.up += 0.85 * rise * (1 - ColosseumFloat.smooth((left + 0.16) / 0.16) * 0.2)
                body.tilt += 0.03 * sin(age * 40) * rise
                body.flash = max(body.flash, 0.22 * rise * flares)
                body.rush = left > -0.16 ? 1 : 0
                body.course = -.pi / 2
            } else {
                body.up += 0.9 * ColosseumFloat.bump(left, -0.2, 0.86)
                body.flash = max(body.flash, 0.5 * exp(-left * 9) * flares)
            }
        case .mend:
            body.up += 0.10 * ColosseumFloat.bump(age, 0, 1.2)
            body.flash = max(body.flash, 0.28 * ColosseumFloat.bump(age, 0.1, 1.0))
        }
    }

    private mutating func face(_ hero: RaidHero, _ body: RaidBody) {
        let side = body.pixels * Float(ColosseumFaceSheet.room), at = body.middle, flipped = body.facing < 0, share = casting.share(in: sheet.cell(hero.slot))
        canvas.stand(
            .army, .face, .over, textures: (.faces, .light, .casting), at.x, at.y, side * body.wide, side * body.tall, turn: body.tilt, seed: share ?? 1, t: hero.dye,
            color: Four(1, 1, 1, body.alpha), a: sheet.region(sheet.cell(hero.slot), flipped: flipped), b: Four(share == nil ? max(0.6, body.pixels / 150) : -1, flipped ? -1 : 1, body.ghost, body.flash))
    }

    /// The circle under one that holds its power, or that gives all of it.
    private mutating func circle(_ hero: RaidHero, _ body: RaidBody) {
        let act = hero.act, age = Float(time - act.begins)
        if act.move == .chant || act.move == .finisher || act.move == .release, age >= 0, !isSpare {
            let left: Float = act.ends.isFinite ? ColosseumFloat.unit(Float(act.ends - time) / 0.4) : 1
            let wide = body.size * (act.move == .finisher ? 3.0 : 1.9)
            canvas.lie(
                .ground, .circle, at: body.place, wide, wide, seed: Float(hero.seed % 17), t: isStill ? 1 : ColosseumFloat.unit(age / 0.6), tint: act.element.glow * 0.7 + hero.guise.glow * 0.3,
                alpha: 0.62 * left * body.alpha)
        }
        if hero.id == chosen { canvas.lie(.ground, .ring, at: body.place, body.size * 1.7, body.size * 1.7, tint: hero.guise.glow * 0.6 + 0.4, alpha: body.alpha) }
    }

    /// The fire of an agent's effort, burning higher while it fights and thinks.
    private mutating func aura(_ hero: RaidHero, _ body: RaidBody) {
        guard let aura = hero.guise.aura else { return }
        var share: Float
        switch hero.stance {
        case .fighting: share = hero.act.move == .ready ? 0.80 : 1
        case .meditating, .victory: share = 1.05
        case .tending: share = 0.6
        case .frozen, .quiet: share = 0.42
        case .dazed: share = 0.34
        case .knockout, .bowing, .ghost: share = 0
        }
        if hero.act.move == .finisher { share = 1.4 }
        if let rally = battle.rally, share > 0.6, time < rally.lands + 0.5 { share = max(share, 1.3) }
        let come = Float(ColosseumMath.smooth((time - hero.stanceSince) / 0.6)), start = Float(ColosseumMath.smooth((time - hero.joined) / 0.5))
        let alpha = aura.alpha * share * (0.3 + 0.7 * come) * start * body.alpha * 0.74 * (1 - 0.34 * sight.crowd) * fire
        guard alpha > 0.01 else { return }
        let size = body.pixels, tall = size * (1.86 + 0.22 * aura.reach + (hero.act.move == .finisher ? 0.5 : 0)), wide = size * Float(ColosseumFireSheet.wide) * body.wide * 0.88
        canvas.stand(
            .army, .word, .over, textures: (.fires, .frame, .frame), body.feet.x + sin(body.tilt) * size * 0.4, body.feet.y + size * 0.16 - tall / 2, wide, tall,
            turn: body.tilt * 0.4, color: Four(Light(1, 1, 1) * (1.12 / smoke), min(1, alpha) * smoke), a: hearth.region(hero.slot))
        fires.append(
            hearth.quad(
                hero.slot, on: board.screen, seed: Double(hero.seed % 97) / 9, color: Four(aura.outer, 1),
                a: Four(aura.spiked, isStill ? 0.05 : aura.speed, min(1.25, 0.72 + 0.34 * aura.reach), tall / size), b: Four(aura.core, wide / size)))
        guard aura.bolts > 0, !isStill, share > 0.4 else { return }
        let turn = time * 3.1 + Double(hero.seed % 10), beat = floor(turn), key = hero.seed &+ UInt64(max(0, beat))
        guard turn - beat < 0.45, ColosseumMath.chance(hero.seed, UInt64(max(0, beat))) < 0.35 + 0.5 * aura.bolts else { return }
        for n in 0..<2 {
            let way = Float(ColosseumMath.chance(key, UInt64(n + 3))) * 6.28, reach = size * (0.42 + 0.20 * Float(ColosseumMath.chance(key, UInt64(n + 9))))
            canvas.light(
                .army, .bolt, body.middle.x + cos(way) * reach, body.middle.y + sin(way) * reach, size * 0.62, size * 0.24, turn: way + 1.3,
                seed: Float(beat.truncatingRemainder(dividingBy: 97)) + Float(n) * 7, tint: aura.outer, alpha: 0.9 * body.alpha * fire)
        }
    }

    /// Lines of light behind one that flies.
    private mutating func rush(_ hero: RaidHero, _ body: RaidBody) {
        guard body.rush > 0.05, !isStill else { return }
        let size = body.pixels, long = size * (0.8 + 1.4 * body.rush), way = SIMD2(cos(body.course), sin(body.course))
        for n in 0..<3 {
            let off = (Float(n) - 1) * size * 0.22, at = body.middle - way * (long * 0.52) + SIMD2(-way.y, way.x) * off
            canvas.light(
                .army, .streak, at.x, at.y, long * (n == 1 ? 1.2 : 0.8), size * (n == 1 ? 0.62 : 0.24), turn: body.course, tint: hero.guise.glow,
                alpha: (n == 1 ? 0.34 : 0.55) * body.rush * body.alpha)
        }
    }

    /// The thing it works with, held as what it is at asks for.
    private mutating func tool(_ hero: RaidHero, _ body: RaidBody) {
        let act = hero.act
        switch hero.stance {
        case .dazed, .knockout, .bowing, .ghost, .quiet: return
        default: break
        }
        let gear = act.move == .ready ? .sword : act.gear, grip = grip(gear, act, hero)
        let scale = body.pixels * (0.92 + 0.07 * hero.guise.heft), wide = Float(gear.size.width) * scale, tall = Float(gear.size.height) * scale
        let hand = body.at(Float(grip.x), Float(grip.y)), turn = (Float(grip.turn) + body.tilt * body.facing) * body.facing, rise = (0.5 - Float(gear.grip)) * tall
        canvas.stand(
            .army, .gear, .over, textures: (.frame, .light, .grit), hand.x + sin(turn) * rise, hand.y - cos(turn) * rise, wide * body.facing, tall, turn: turn, kind: gear.rawValue,
            color: Four(hero.guise.hue, body.alpha), a: Four(hero.guise.heft, Float(grip.glow) * (1 - body.ghost), 0, 0))
    }

    /// How it is held at this moment of what it is for.
    private func grip(_ gear: ColosseumGear, _ act: RaidAct, _ hero: RaidHero) -> ColosseumGrip {
        let age = time - act.begins, smooth = ColosseumMath.smooth
        let rest = ColosseumGrip(x: 0.42, y: 0.36, turn: gear == .sword ? 0.42 : 0.12)
        let high = ColosseumGrip(x: 0.10, y: 0.68, turn: -1.05, glow: 2.2), low = ColosseumGrip(x: 0.46, y: 0.38, turn: 1.85, glow: 2.4)
        if hero.stance == .victory || battle.stage == .spoils {
            return .mix(rest, ColosseumGrip(x: 0.30, y: 0.88, turn: 0.10, glow: 1.9), smooth((time - max(hero.stanceSince, battle.since)) / 0.35))
        }
        guard age >= 0, time < act.ends, !isStill else { return rest }
        switch act.move {
        case .ready: return rest
        case .dash:
            guard let first = act.lands.first, let last = act.lands.last else { return rest }
            if time < first - 0.09 { return .mix(rest, high, smooth(age / max(0.1, first - act.begins - 0.09))) }
            if time > last + 0.16 { return .mix(act.lands.count % 2 == 1 ? low : high, rest, smooth((time - last - 0.16) / 0.3)) }
            let turn = act.lands.lastIndex { time >= $0 - 0.09 } ?? 0, k = ColosseumMath.easeOut((time - act.lands[turn] + 0.09) / 0.17)
            return turn % 2 == 0 ? .mix(high, low, k) : .mix(low, high, k)
        case .shoot:
            let drawn = ColosseumGrip(x: 0.20, y: 0.52, turn: -0.5, glow: 1.9), out = ColosseumGrip(x: 0.50, y: 0.62, turn: 0.30, glow: 2.8)
            if age < 0.16 { return .mix(rest, drawn, smooth(age / 0.16)) }
            return .mix(.mix(drawn, out, ColosseumMath.easeOut((age - 0.16) / 0.12)), rest, smooth((age - 0.42) / 0.3))
        case .chant:
            let held = ColosseumGrip(x: 0.38, y: 0.62 + 0.02 * sin(age * 2.6), turn: 0.06 + 0.05 * sin(age * 1.7), glow: 1.9 + 0.6 * sin(age * 6))
            return .mix(rest, held, smooth(age / 0.35))
        case .release, .mend:
            let up = ColosseumGrip(x: 0.34, y: 0.94, turn: 0.04, glow: 3), left = act.ends - time
            return .mix(rest, up, smooth(age / 0.22) * smooth(left / 0.25))
        case .finisher:
            guard let lands = act.lands.first else { return rest }
            if time < lands - 0.09 { return .mix(rest, ColosseumGrip(x: 0.12, y: 1.0, turn: -0.35, glow: 3), smooth(age / 0.6)) }
            return .mix(.mix(high, low, ColosseumMath.easeOut((time - lands + 0.09) / 0.14)), rest, smooth((time - lands - 0.4) / 0.4))
        }
    }

    /// What gathers round one that holds its power or lets go of it.
    private mutating func power(_ hero: RaidHero, _ body: RaidBody) {
        let act = hero.act, age = Float(time - act.begins), size = body.pixels, tint = act.element.glow
        if time - hero.mended >= 0, time - hero.mended < 1.4 {
            let k = Float((time - hero.mended) / 1.4), alpha = sin(k * .pi) * body.alpha
            canvas.light(.army, .shaft, body.feet.x, body.feet.y - size * 1.1, size * 1.3, size * 2.4, seed: 3, tint: Light(0.5, 1, 0.62), alpha: 0.8 * alpha)
            for n in 0..<7 where !isStill {
                let x = (Float(ColosseumMath.chance(hero.seed, UInt64(n) + 60)) - 0.5) * size, y = size * (0.1 + 1.3 * ColosseumFloat.unit(k * 1.3 - Float(n) * 0.04))
                canvas.light(.army, .glint, body.feet.x + x, body.feet.y - y, size * 0.22, size * 0.22, tint: Light(0.7, 1, 0.75), alpha: alpha)
            }
        }
        guard age >= 0, !isStill else { return }
        let hand = body.at(0.40, 1.12)
        switch act.move {
        case .chant:
            let come = ColosseumFloat.smooth(age / 0.4), beat = 0.8 + 0.2 * sin(age * 7)
            canvas.light(.army, .glow, hand.x, hand.y, size * 0.9 * beat, size * 0.9 * beat, tint: tint, alpha: 0.75 * come)
            canvas.light(.army, .glint, hand.x, hand.y, size * 0.6 * beat, size * 0.6 * beat, tint: tint * 0.5 + 0.5, alpha: 0.7 * come)
            for n in 0..<5 {
                let k = (age * 0.7 + Float(n) * 0.2).truncatingRemainder(dividingBy: 1), way = Float(n) * 2.4 + age * 0.6, far = size * 0.95 * (1 - k)
                canvas.light(
                    .army, .glow, hand.x + cos(way) * far, hand.y + sin(way) * far * 0.7, size * 0.16, size * 0.16, tint: tint * 0.6 + 0.4, alpha: 0.9 * k * come)
            }
            canvas.lamp(hand.x, hand.y, size * 5, size * 4, tint: tint, gain: 0.30 * come * beat)
        case .release:
            let lands = Float((act.lands.first ?? act.begins) - act.begins), k = ColosseumFloat.bump(age, 0, lands + 0.15)
            canvas.light(.army, .glow, hand.x, hand.y, size * 1.7 * k, size * 1.7 * k, tint: tint, alpha: 0.9 * k)
            canvas.light(.army, .ring, hand.x, hand.y, size * 2.4 * ColosseumFloat.unit(age / 0.35), size * 2.4 * ColosseumFloat.unit(age / 0.35), tint: tint, alpha: 0.8 * max(0, 1 - age / 0.35), a: Four(0.04, 0, 0, 0))
            canvas.lamp(hand.x, hand.y, size * 7, size * 5, tint: tint, gain: 0.55 * k)
        case .finisher:
            guard let moment = act.lands.first, time < moment else { return }
            let left = Float(moment - time), k = ColosseumFloat.smooth(age / 0.8), glow = hero.guise.glow * 0.6 + 0.4
            canvas.light(.army, .shaft, body.middle.x, body.middle.y - size * 1.2, size * 2.2, size * 5.2, seed: 8, tint: glow, alpha: 0.75 * k * flares)
            canvas.light(.army, .glow, body.middle.x, body.middle.y, size * 3.6, size * 3.6, tint: hero.guise.glow, alpha: 0.7 * k * flares)
            for n in 0..<10 {
                let turn = (age * 1.1 + Float(n) * 0.1).truncatingRemainder(dividingBy: 1), way = Float(n) * 2.4, far = size * 2.6 * (1 - turn)
                canvas.light(
                    .army, .streak, body.middle.x + cos(way) * far, body.middle.y + sin(way) * far, size * 0.7, size * 0.10, turn: way + .pi, tint: glow, alpha: 0.9 * turn * k)
            }
            canvas.lamp(body.middle.x, body.middle.y, size * 14, size * 10, tint: hero.guise.glow, gain: 0.9 * k)
            if left < 0.5 { canvas.light(.army, .glint, hand.x, hand.y, size * 3 * (1 - left * 2), size * 3 * (1 - left * 2), tint: Light(1, 1, 1), alpha: flares) }
        default: break
        }
    }

    /// What an agent that waits on the person is held in, more cracked the longer it has waited.
    private mutating func crystal(_ hero: RaidHero, _ body: RaidBody) {
        guard time >= hero.stanceSince else { return }
        let size = body.pixels, grow = isStill ? 1 : Float(ColosseumMath.spring((time - hero.stanceSince) / 0.38)), tint = ColosseumScene.glow(board.palette.ink(for: hero.tile.state))
        let (waited, hurry): (Float, Float)
        switch hero.tile.state {
        case .needsYou(.overdue): (waited, hurry) = (1, 4.4)
        case .needsYou(.waiting): (waited, hurry) = (0.45, 2.8)
        default: (waited, hurry) = (0.08, 1.7)
        }
        let wide = size * 1.16 * (0.6 + 0.4 * grow), tall = size * 1.46 * grow, seed = Float(hero.seed % 97) / 31
        func shard(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ turn: Float, _ seed: Float, _ alpha: Float, _ line: Float, _ cracks: Float) {
            canvas.stand(
                .army, .crystal, .over, textures: (.frame, .light, .grit), x, y, w, h, turn: turn, seed: seed, color: Four(tint, alpha),
                a: Four(line, cracks, isStill ? 0 : hurry, 0))
        }
        shard(body.feet.x, body.feet.y + size * 0.03 - tall / 2, wide, tall, 0, seed, body.alpha, scale * 0.9, waited)
        for (n, side) in [Float(-1), 1].enumerated() {
            let high = tall * (n == 0 ? 0.40 : 0.30)
            shard(body.feet.x + side * wide * 0.50, body.feet.y + size * 0.05 - high / 2, high * 0.46, high, side * 0.30, seed + Float(n) + 1, body.alpha * 0.95, scale * 0.6, 0)
        }
    }
}
