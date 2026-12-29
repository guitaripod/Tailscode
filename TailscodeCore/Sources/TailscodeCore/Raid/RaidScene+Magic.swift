import Foundation

extension RaidScene {
    /// Something of the army's on its way to the boss, and what it does there.
    mutating func draw(_ strike: RaidStrike) {
        let age = Float(time - strike.lands), way = Float(ColosseumMath.unit((time - strike.begins) / max(0.02, strike.lands - strike.begins)))
        let great = strike.isGreat || strike.weight > 0.8, tint = strike.tint * 0.35 + strike.element.glow * 0.65
        switch strike.kind {
        case .cut: slash(strike, age: age, great: great)
        case .bolt:
            if age < 0 { comet(strike, way, size: great ? 0.62 : 0.44, high: 0.5, tint: tint) }
            burst(at: strike.to, tint: tint, size: great ? 1.3 : 0.8, age: Double(age), seed: strike.seed, great: great)
        case .orb:
            if age < 0 { comet(strike, way, size: 0.26, high: 0.8, tint: strike.tint) }
            burst(at: strike.to, tint: strike.tint, size: 0.46, age: Double(age), seed: strike.seed, great: false)
        case .arrows:
            if age < 0 { arrow(strike, way) }
            burst(at: strike.to, tint: Light(1, 0.9, 0.7), size: 0.34, age: Double(age), seed: strike.seed, great: false)
        case .meteor:
            meteor(strike, way, age: age, tint: tint)
        case .pillar: pillar(strike, way, age: age)
        case .beam:
            beam(from: strike.from + RaidPlace(0, 0.3, 0), to: strike.to, width: 0.52 * might, age: age, lasts: 0.42, tint: tint, seed: strike.seed)
            burst(at: strike.to, tint: tint, size: 1.5, age: Double(age), seed: strike.seed, great: true)
        case .scan:
            let a = camera.sees(strike.from), b = camera.sees(strike.to), dx = b.x - a.x, dy = b.y - a.y, long = (dx * dx + dy * dy).squareRoot()
            let k = ColosseumFloat.bump(Float(time - strike.begins), 0, Float(strike.lands - strike.begins) + 0.4)
            canvas.light(.over, .cone, (a.x + b.x) / 2, (a.y + b.y) / 2, long, long * 0.55, turn: atan2(dy, dx), seed: Float(strike.seed % 31), tint: tint, alpha: 0.32 * k * flares)
            burst(at: strike.to, tint: tint, size: 0.6, age: Double(age), seed: strike.seed, great: false)
        case .finisher: finisher(strike, age: age)
        }
    }

    /// A blade's arc over the boss, with the sparks it strikes off.
    private mutating func slash(_ strike: RaidStrike, age: Float, great: Bool) {
        let t = (age + 0.08) / 0.34
        guard t > 0, age < 0.7 else { return }
        let at = camera.sees(strike.to), seed = strike.seed, size = at.unit * (0.9 + 1.5 * Float(strike.weight))
        let turn = (Float(ColosseumMath.chance(seed, 51)) - 0.5) * 2.2 + (seed % 2 == 0 ? 0.5 : 2.6)
        if t < 1 {
            canvas.light(.over, .slash, at.x, at.y, size * 1.5, size * 1.5, turn: turn, seed: Float(seed % 61), t: t, tint: strike.tint * 0.86 + 0.14, alpha: 0.80)
            if great { canvas.light(.over, .slash, at.x, at.y, size * 1.9, size * 1.9, turn: turn + 2.2, seed: Float(seed % 47), t: max(0, t - 0.12), tint: strike.tint, alpha: 0.9) }
        }
        sparks(at: strike.to, tint: Light(1, 0.86, 0.58) * 0.6 + strike.tint * 0.4, size: 0.5 + 0.9 * Float(strike.weight), age: age, seed: seed, count: great ? 16 : 8)
        guard age >= 0, age < 0.22 else { return }
        let k = 1 - age / 0.22
        canvas.light(.over, .glint, at.x, at.y, size * (0.8 + 0.5 * (1 - k)), size * (0.8 + 0.5 * (1 - k)), turn: Float(seed % 7), tint: Light(1, 0.96, 0.86), alpha: k * flares)
        canvas.lamp(at.x, at.y, size * 4, size * 4, tint: strike.tint, gain: 0.5 * k * Float(strike.weight + 0.2))
    }

    /// The place something is that flies from one to another in a bow.
    private func bow(_ strike: RaidStrike, _ k: Float, high: Float) -> RaidPlace {
        .mix(strike.from, strike.to, k) + RaidPlace((Float(ColosseumMath.chance(strike.seed, 52)) - 0.5) * 1.6, high, 0) * (4 * k * (1 - k))
    }

    private mutating func comet(_ strike: RaidStrike, _ k: Float, size: Float, high: Float, tint: Light) {
        let now = camera.sees(bow(strike, k, high: high)), was = camera.sees(bow(strike, max(0, k - 0.16), high: high))
        let dx = now.x - was.x, dy = now.y - was.y, long = (dx * dx + dy * dy).squareRoot(), side = size * now.unit
        canvas.light(
            .over, .streak, now.x - dx * 0.42, now.y - dy * 0.42, max(side * 1.6, long * 1.5), side * 0.95, turn: atan2(dy, dx), tint: tint, alpha: 0.95)
        canvas.light(.over, .glow, now.x, now.y, side * 1.7, side * 1.7, tint: tint, alpha: 0.85)
        canvas.light(.over, .dot, now.x, now.y, side * 0.46, side * 0.46, tint: tint * 0.35 + 0.65, alpha: 1)
        canvas.lamp(now.x, now.y, side * 9, side * 8, tint: tint, gain: 0.32 * size)
    }

    private mutating func arrow(_ strike: RaidStrike, _ k: Float) {
        for n in 0..<3 {
            let late = max(0, k - Float(n) * 0.05), off = RaidPlace((Float(n) - 1) * 0.22, Float(n % 2) * 0.12, 0)
            let now = camera.sees(bow(strike, late, high: 1.1) + off), was = camera.sees(bow(strike, max(0, late - 0.05), high: 1.1) + off)
            canvas.light(
                .over, .streak, now.x, now.y, now.unit * 0.55, now.unit * 0.055, turn: atan2(now.y - was.y, now.x - was.x), tint: Light(1, 0.94, 0.78), alpha: late > 0 ? 0.95 : 0)
        }
    }

    /// Out of the sky, with a circle up there that it comes through.
    private mutating func meteor(_ strike: RaidStrike, _ k: Float, age: Float, tint: Light) {
        let side: Float = strike.seed % 2 == 0 ? -1 : 1, from = strike.to + RaidPlace(side * 2.6, 4.6, 0.4)
        if age < 0.2 {
            let gate = camera.sees(from), come = ColosseumFloat.unit(k * 2.2) * (1 - ColosseumFloat.unit(age / 0.2))
            canvas.light(.over, .portal, gate.x, gate.y, gate.unit * 2.4 * come, gate.unit * 1.1 * come, seed: 4, t: k, tint: tint, alpha: 0.85 * come)
        }
        if age < 0, k > 0.42 {
            let f = (k - 0.42) / 0.58, fall = f * f, now = camera.sees(.mix(from, strike.to, fall)), start = camera.sees(from), end = camera.sees(strike.to)
            let turn = atan2(end.y - start.y, end.x - start.x), side = now.unit * 0.95
            canvas.light(.over, .comet, now.x - cos(turn) * side * 1.1, now.y - sin(turn) * side * 1.1, side * 3.4, side * 1.3, turn: turn, seed: Float(strike.seed % 53), tint: tint, alpha: 1)
            canvas.light(.over, .glow, now.x, now.y, side * 2.4, side * 2.4, tint: tint, alpha: 0.8)
            canvas.lamp(now.x, now.y, side * 9, side * 8, tint: tint, gain: 0.6 * f)
        }
        burst(at: strike.to, tint: tint, size: 2.1, age: Double(age), seed: strike.seed, great: true)
    }

    /// The spell of a command that came back, by what it is made of: it comes up round the boss's feet or
    /// down on its head.
    private mutating func pillar(_ strike: RaidStrike, _ k: Float, age: Float) {
        let glow = strike.element.glow, foot = camera.sees(RaidPlace(0, 0, 0.5)), unit = foot.unit, high = battle.traits.tall + battle.traits.hover
        if age < 0 {
            let come = ColosseumFloat.smooth(k)
            canvas.light(.behind, .shaft, foot.x, foot.y - unit * high * 0.5, unit * 3.4 * come, unit * high * 1.1, seed: 2, tint: glow, alpha: 0.42 * come * flares)
            for n in 0..<8 {
                let turn = Float(n) * 0.785 + Float(time.truncatingRemainder(dividingBy: 100)) * 2, out = 2.6 * (1 - come * 0.5)
                let at = camera.sees(RaidPlace(cos(turn) * out, 0.2 + 1.4 * come * Float(ColosseumMath.chance(strike.seed, UInt64(n))), 0.5 + sin(turn) * out * 0.6))
                canvas.light(.over, .glow, at.x, at.y, at.unit * 0.3, at.unit * 0.3, tint: glow, alpha: come)
            }
            return
        }
        guard age < 1.1 else { return }
        let fade = 1 - ColosseumFloat.smooth((age - 0.45) / 0.6), rise = ColosseumFloat.out(age / 0.18)
        switch strike.element {
        case .fire:
            for n in 0..<7 {
                let turn = Float(n) * 0.9 + 0.3, out = Float(0.5 + 1.5 * ColosseumMath.chance(strike.seed, UInt64(n) + 5)), late = Float(n) * 0.03
                let at = camera.sees(RaidPlace(cos(turn) * out, 0, 0.5 + sin(turn) * out * 0.5)), tall = at.unit * (1.8 + 2.2 * Float(ColosseumMath.chance(strike.seed, UInt64(n) + 15)))
                let up = ColosseumFloat.out((age - late) / 0.24) * fade
                canvas.stand(
                    .over, .flame, .over, textures: (.frame, .light, .grit), at.x, at.y - tall * up / 2, at.unit * 1.3 * (0.5 + 0.5 * up), tall * up, seed: Float(n) * 3.1,
                    color: Four(1, 0.30, 0.05, 0.92 * fade), a: Four(1, 1, 0, 0), b: Four(1, 0.66, 0.16, 0))
                canvas.light(.over, .glow, at.x, at.y - tall * up * 0.4, at.unit * 2.2, tall * 1.1, tint: glow, alpha: 0.30 * up * flares)
            }
        case .ice:
            for n in 0..<8 {
                let turn = Float(n) * 0.785 + 0.2, out = Float(1.1 + 0.9 * ColosseumMath.chance(strike.seed, UInt64(n) + 5))
                let at = camera.sees(RaidPlace(cos(turn) * out, 0, 0.5 + sin(turn) * out * 0.55)), tall = at.unit * Float(1.0 + 1.7 * ColosseumMath.chance(strike.seed, UInt64(n) + 15))
                let up = ColosseumFloat.out((age - Float(n) * 0.018) / 0.12)
                canvas.stand(
                    .over, .crystal, .over, textures: (.frame, .light, .grit), at.x, at.y - tall * up / 2, tall * 0.42, tall * up, turn: cos(turn) * 0.34, seed: Float(n) + 2,
                    color: Four(glow, 0.95 * fade), a: Four(scale * 0.8, 0.2, 2, 0))
            }
        case .thunder:
            for n in 0..<4 {
                let beat = floor(age * 14) + Float(n) * 7, x = (Float(ColosseumMath.chance(strike.seed, UInt64(max(0, beat)))) - 0.5) * 2.4
                let foot = camera.sees(RaidPlace(x, Float(n) * 0.5, 0.6)), top = foot.y - unit * 7
                guard age < 0.5, n < 2 || age < 0.2 else { continue }
                canvas.light(.over, .bolt, foot.x + unit * 0.2, (foot.y + top) / 2, unit * 7, unit * 1.7, turn: .pi / 2 + (Float(n) - 1.5) * 0.10, seed: beat, tint: glow, alpha: (1 - age / 0.5) * 1.0)
            }
        case .wind:
            for n in 0..<5 {
                let y = Float(n) * high * 0.2 + 0.3, wide = unit * (1.8 + Float(n) * 0.5) * rise
                canvas.light(.over, .ring, foot.x, foot.y - y * unit, wide * 2, wide * 0.7, turn: 0.08 * Float(n % 2 == 0 ? 1 : -1), tint: glow, alpha: 0.8 * fade, a: Four(0.05, 0, 0, 0))
            }
        case .dark:
            canvas.light(.over, .portal, foot.x, foot.y - unit * high * 0.45, unit * 5.4 * rise, unit * 5.4 * rise, seed: 6, t: age, tint: glow, alpha: 0.9 * fade)
        case .light:
            for n in 0..<5 {
                let x = (Float(n) - 2) * 0.7, late = abs(Float(n) - 2) * 0.05, up = ColosseumFloat.out((age - late) / 0.12)
                let at = camera.sees(RaidPlace(x, 0, 0.5))
                canvas.light(.over, .shaft, at.x, at.y - at.unit * 3.4, at.unit * 1.2 * up, at.unit * 7, seed: Float(n), tint: glow, alpha: up * fade)
            }
        }
        burst(at: strike.to + RaidPlace(0, 1.5, 0.3), tint: glow, size: 1.9, age: Double(age), seed: strike.seed, great: true)
    }

    private mutating func beam(from: RaidPlace, to: RaidPlace, width: Float, age: Float, lasts: Float, tint: Light, seed: UInt64) {
        guard age > -0.12, age < lasts else { return }
        let a = camera.sees(from), b = camera.sees(to), dx = b.x - a.x, dy = b.y - a.y, long = (dx * dx + dy * dy).squareRoot()
        let k = ColosseumFloat.smooth((age + 0.12) / 0.10) * (1 - ColosseumFloat.smooth((age - lasts + 0.16) / 0.16)), unit = (a.unit + b.unit) / 2
        canvas.light(.over, .beam, (a.x + b.x) / 2, (a.y + b.y) / 2, long, unit * width * 2.2 * k, turn: atan2(dy, dx), seed: Float(seed % 37), tint: tint, alpha: 1, a: Four(1, 0, 0, 0))
        canvas.light(.over, .glow, a.x, a.y, a.unit * width * 3 * k, a.unit * width * 3 * k, tint: tint, alpha: 0.9 * k)
        canvas.lamp((a.x + b.x) / 2, (a.y + b.y) / 2, long * 1.5, long * 1.2, tint: tint, gain: 0.5 * k)
    }

    /// Everything somebody has, in one cut across the whole of the fight.
    private mutating func finisher(_ strike: RaidStrike, age: Float) {
        guard age > -0.02 else { return }
        let at = camera.sees(strike.to), unit = at.unit, tint = strike.tint * 0.6 + 0.4
        for n in 0..<5 {
            let late = age - Float(n) * 0.045, t = late / 0.40
            guard t > 0, t < 1 else { continue }
            canvas.light(
                .over, .slash, at.x, at.y, unit * (4.4 + Float(n) * 0.5), unit * (4.4 + Float(n) * 0.5), turn: Float(n) * 1.9 + 0.4, seed: Float(n) * 3, t: t, tint: tint, alpha: 1)
        }
        if age >= 0, age < 0.6 {
            let k = 1 - age / 0.6, wide = camera.size.x * 2.4
            canvas.light(.over, .streak, at.x, at.y, wide * (0.5 + 0.5 * ColosseumFloat.out(age / 0.1)), unit * 0.9 * k, turn: -0.42, tint: Light(1, 1, 1) * 0.5 + tint * 0.5, alpha: k)
            canvas.light(.over, .streak, at.x, at.y, wide * (0.5 + 0.5 * ColosseumFloat.out(age / 0.1)), unit * 0.9 * k, turn: .pi - 0.42, tint: Light(1, 1, 1) * 0.5 + tint * 0.5, alpha: k)
        }
        if age >= 0, age < 0.26, !isStill {
            canvas.stand(
                .veil, .veil, .over, textures: (.frame, .frame, .grit), camera.size.x / 2, camera.size.y / 2, camera.size.x, camera.size.y,
                color: Four(tint * 0.86, 0.42 * (1 - age / 0.26) * (1 - age / 0.26) * flares))
        }
        burst(at: strike.to, tint: strike.tint, size: 4.2, age: Double(age), seed: strike.seed, great: true)
    }

    /// Where something hit: a flash, a ring going out, sparks, and smoke for a great one.
    mutating func burst(at place: RaidPlace, tint: Light, size: Float, age: Double, seed: UInt64, great: Bool) {
        let age = Float(age)
        guard age >= 0, age < (great ? 1.3 : 0.7) else { return }
        let at = camera.sees(place), side = at.unit * size * might
        if age < 0.30 {
            let k = 1 - age / 0.30, open = 0.7 + 0.6 * ColosseumFloat.out(age / 0.12)
            canvas.light(.over, .glow, at.x, at.y, side * 2.4 * open, side * 2.4 * open, tint: tint, alpha: 0.95 * k * flares * might)
            canvas.light(.over, .glint, at.x, at.y, side * 1.9 * open, side * 1.9 * open, turn: Float(seed % 5), tint: tint * 0.4 + 0.6, alpha: k * flares * might)
            canvas.lamp(at.x, at.y, side * 6, side * 5, tint: tint, gain: min(1.1, 0.42 + 0.3 * size) * k * might)
        }
        if age < 0.46 {
            let k = age / 0.46, wide = side * (0.6 + 2.2 * ColosseumFloat.out(k))
            canvas.light(.over, .ring, at.x, at.y, wide, wide, tint: tint, alpha: 0.75 * (1 - k), a: Four(0.10 * (1 - k) + 0.02, 0, 0, 0))
        }
        sparks(at: place, tint: tint * 0.7 + 0.3, size: size, age: age, seed: seed, count: great ? 20 : 8)
        guard great, !isStill else { return }
        for n in 0..<5 {
            let key = seed &+ UInt64(n) &* 17, turn = Float(ColosseumMath.chance(key, 61)) * 6.28, out = ColosseumFloat.out(age / 0.9) * size * Float(0.3 + 0.5 * ColosseumMath.chance(key, 62))
            let grow = side * Float(0.6 + 0.4 * ColosseumMath.chance(key, 63)) * (0.5 + 0.8 * ColosseumFloat.out(age / 1.1)), alpha = 0.34 * ColosseumFloat.bump(age, -0.12, 1.25)
            canvas.stand(
                .over, .puff, .over, textures: (.frame, .light, .grit), at.x + cos(turn) * out * at.unit, at.y + sin(turn) * out * at.unit * 0.7 - age * at.unit * 0.3, grow, grow,
                turn: turn, seed: Float(key % 23), color: Four(0.20, 0.19, 0.21, alpha))
        }
    }

    /// Bits of light thrown out of a place, slowing and falling, each worked out from its number.
    mutating func sparks(at place: RaidPlace, tint: Light, size: Float, age: Float, seed: UInt64, count: Int) {
        guard age >= 0, age < 0.7, !isStill else { return }
        let at = camera.sees(place), unit = at.unit, slows = exp(-age * 5), swift = size.squareRoot()
        for n in 0..<count {
            let key = seed &+ UInt64(n) &* 31, turn = Float(ColosseumMath.chance(key, 71)) * 6.28, lasts = Float(0.28 + 0.40 * ColosseumMath.chance(key, 72)), k = age / lasts
            guard k < 1 else { continue }
            let speed = (1.1 + 2.6 * Float(ColosseumMath.chance(key, 73))) * swift, out = (1 - slows) / 5 * speed * 5 * 0.36
            let x = cos(turn) * out, y = sin(turn) * out * 0.9 - 0.25 * out + 2.2 * age * age
            let vx = cos(turn) * speed * slows, vy = sin(turn) * speed * 0.9 * slows + 4.4 * age, fast = (vx * vx + vy * vy).squareRoot()
            canvas.light(
                .over, .streak, at.x + x * unit, at.y + y * unit, unit * (0.07 + 0.10 * fast * 0.5), unit * 0.055, turn: atan2(vy, vx), tint: tint, alpha: (1 - k) * 1.0)
        }
    }

    /// What a boss's own move looks like: its power gathering, and what comes of it.
    mutating func draw(_ cast: RaidCast) {
        guard let first = cast.lands.first, !isStill else { return }
        let attack = cast.attack, glow = attack.element.glow, share = Float(cast.share(at: time)), age = Float(time - cast.begins)
        let isMouth = attack.form == .breath || attack.form == .roar
        let source = isMouth ? spot("head", RaidPlace(0, 0.02, 0.10)) : (attack.form == .stomp ? battle.core : (spot("handL") + spot("handR")) * 0.5)
        if time < first {
            let hands = isMouth || attack.form == .stomp ? [source] : [spot("handL"), spot("handR")], come = ColosseumFloat.smooth(age / 0.4)
            for hand in hands {
                let at = camera.sees(hand), side = at.unit * (0.5 + 1.0 * share * share)
                canvas.light(.over, .glow, at.x, at.y, side * 1.7, side * 1.7, tint: glow, alpha: 0.75 * come * flares)
                if attack.windup > 4 { canvas.light(.over, .glint, at.x, at.y, side * 1.8 * share, side * 1.8 * share, turn: age, tint: glow * 0.5 + 0.5, alpha: 0.8 * share) }
                for n in 0..<6 {
                    let k = (age * 0.8 + Float(n) / 6).truncatingRemainder(dividingBy: 1), way = Float(n) * 2.4 + 0.7, far = at.unit * 1.7 * (1 - k)
                    canvas.light(.over, .streak, at.x + cos(way) * far, at.y + sin(way) * far, at.unit * 0.34, at.unit * 0.05, turn: way + .pi, tint: glow, alpha: k * come)
                }
                canvas.lamp(at.x, at.y, at.unit * 6, at.unit * 5, tint: glow, gain: 0.5 * share)
            }
        }
        for (n, moment) in cast.lands.enumerated() where time >= moment - 0.3 && time < moment + 1.3 { land(cast, n, Float(time - moment), glow, source) }
    }

    private mutating func land(_ cast: RaidCast, _ n: Int, _ age: Float, _ glow: Light, _ source: RaidPlace) {
        let attack = cast.attack, seed = cast.seed &+ UInt64(n) &* 101
        switch attack.form {
        case .breath:
            let end = RaidPlace(cast.spots[0].x, 0.1, sight.field.line + 0.4)
            beam(from: source, to: end, width: 0.9 * attack.force, age: age, lasts: 0.62, tint: glow, seed: seed)
            burst(at: end, tint: glow, size: 2.0, age: Double(age), seed: seed, great: true)
        case .roar:
            guard age >= -0.02, age < 0.9 else { return }
            let at = camera.sees(source)
            for k in 0..<4 {
                let t = (age - Float(k) * 0.09) / 0.55
                guard t > 0, t < 1 else { continue }
                let wide = at.unit * (0.8 + 7.5 * ColosseumFloat.out(t))
                canvas.light(.over, .ring, at.x, at.y, wide, wide * 0.86, tint: glow, alpha: 0.55 * (1 - t) * flares, a: Four(0.05, 0, 0, 0))
            }
            burst(at: battle.core, tint: glow, size: 2.4, age: Double(age), seed: seed, great: false)
        case .call:
            for (k, spot) in cast.spots.enumerated() {
                let late = age - Float(k) * 0.045 * (cast.spots.count > 1 ? 1 : 0)
                if late > -0.26, late < 0, attack.trick == nil {
                    let f = 1 + late / 0.26, fall = f * f, top = spot + RaidPlace(0.9, 6, -0.6), now = camera.sees(.mix(top, spot, fall)), from = camera.sees(top), to = camera.sees(spot)
                    let turn = atan2(to.y - from.y, to.x - from.x), side = now.unit * 0.42
                    canvas.light(.over, .comet, now.x - cos(turn) * side, now.y - sin(turn) * side, side * 3.6, side * 1.2, turn: turn, seed: Float(k), tint: glow, alpha: 1)
                }
                if cast.spots.count > 1 {
                    burst(at: spot + RaidPlace(0, 0.15, 0), tint: glow, size: cast.radius * 1.1, age: Double(late), seed: seed &+ UInt64(k), great: k % 3 == 0)
                } else {
                    burst(at: battle.core, tint: glow, size: 2.6, age: Double(late), seed: seed, great: true)
                }
            }
        case .point:
            guard let spot = cast.spots.first else { return }
            if age > -0.2, age < 0 {
                let f = 1 + age / 0.2, now = camera.sees(.mix(source, spot, f)), was = camera.sees(.mix(source, spot, max(0, f - 0.2))), turn = atan2(now.y - was.y, now.x - was.x)
                canvas.light(.over, .comet, now.x, now.y, now.unit * 2.2, now.unit * 0.8, turn: turn, seed: 3, tint: glow, alpha: 1)
            }
            burst(at: spot + RaidPlace(0, 0.2, 0), tint: glow, size: max(1.4, cast.radius * 1.3), age: Double(age), seed: seed, great: true)
        case .slam, .stomp, .lunge:
            guard age >= 0, let spot = cast.spots.first else { return }
            dust(at: spot, wide: min(cast.radius, 2.6), age: age, seed: seed)
            burst(at: spot + RaidPlace(0, 0.2, 0), tint: glow, size: min(2.4, cast.radius * 0.8), age: Double(age), seed: seed, great: true)
        case .sweep:
            guard age > -0.12, age < 0.4, let spot = cast.spots.first else { return }
            let at = camera.sees(spot + RaidPlace(0, 0.7, 0)), wide = at.unit * cast.radius * 2.6
            canvas.light(.over, .slash, at.x, at.y, wide, wide * 0.62, turn: cast.seed % 2 == 0 ? 1.57 : 1.75, seed: 4, t: ColosseumFloat.unit((age + 0.12) / 0.46), tint: glow, alpha: 1)
            dust(at: spot, wide: cast.radius * 0.7, age: age, seed: seed)
        }
    }

    /// Dust thrown up all round where something heavy came down.
    private mutating func dust(at place: RaidPlace, wide: Float, age: Float, seed: UInt64) {
        guard age >= 0, age < 1.3 else { return }
        let stone = mood.stone * 0.55 + 0.06
        for n in 0..<9 {
            let key = seed &+ UInt64(n) &* 13, turn = Float(n) * 0.698 + Float(ColosseumMath.chance(key, 81)) * 0.5, out = wide * (0.55 + 0.75 * ColosseumFloat.out(age / 0.7))
            let at = camera.sees(place + RaidPlace(cos(turn) * out, 0.12 + age * 0.34, sin(turn) * out * 0.9)), side = at.unit * Float(0.8 + 0.6 * ColosseumMath.chance(key, 82)) * (0.5 + age)
            canvas.stand(
                .over, .puff, .over, textures: (.frame, .light, .grit), at.x, at.y - side * 0.3, side, side * 0.86, turn: turn, seed: Float(key % 29),
                color: Four(stone, 0.50 * ColosseumFloat.bump(age, -0.10, 1.25)))
        }
    }

    /// The blow a failed call called down: out of the boss's hand and on to whoever's call it was.
    mutating func draw(_ lash: RaidBattle.Lash) {
        guard !isStill, let index = battle.heroes.firstIndex(where: { $0.id == lash.hero }) else { return }
        let from = spot(lash.seed % 2 == 0 ? "handR" : "handL"), to = heroPlace(index) + RaidPlace(0, heroSize * 0.55, 0), glow = Light(1, 0.26, 0.16)
        let k = Float(ColosseumMath.unit((time - lash.begins) / max(0.05, lash.lands - lash.begins))), age = Float(time - lash.lands)
        if age < 0, k > 0.4 {
            let f = (k - 0.4) / 0.6, now = camera.sees(.mix(from, to, f * f)), was = camera.sees(.mix(from, to, max(0, f - 0.25) * max(0, f - 0.25)))
            canvas.light(
                .over, .comet, now.x, now.y, now.unit * 1.5, now.unit * 0.6, turn: atan2(now.y - was.y, now.x - was.x), seed: Float(lash.seed % 11), tint: glow, alpha: 1)
        }
        burst(at: to, tint: glow, size: 1.1, age: Double(age), seed: lash.seed, great: false)
    }
}
