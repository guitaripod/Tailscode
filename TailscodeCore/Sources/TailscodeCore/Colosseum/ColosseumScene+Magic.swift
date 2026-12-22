import CodingAgentKit
import Foundation

extension ColosseumScene {
    /// A call still out, for as long as it is: power that grows in the staff with every second, a
    /// lens swept over the ground, a star called for, a gate that stands open.
    mutating func hold(_ fighter: ColosseumFighter, _ body: ColosseumBody, on isle: ColosseumLayout.Isle) {
        guard let gear = fighter.gear else { return }
        let act = fighter.act
        let held: Double, come: Double
        switch act.phase(at: time) {
        case .windup(let k): (held, come) = (0, ColosseumMath.smooth(k))
        case .hold(let h): (held, come) = (h, 1)
        case .finish(let f):
            guard act.move == .cast || act.move == .summon || act.move == .scan else { return }
            (held, come) = (max(0, (act.release ?? time) - act.start - act.windup), 1 - ColosseumMath.smooth(f / (act.move == .summon ? 0.7 : 0.22)))
        }
        guard come > 0.01, !isStill else { return }
        let size = body.size, glow = fighter.guise.glow
        switch gear {
        case .staff: gather(fighter, body, held: held, come: come)
        case .lens:
            let from = body.at(0.56, 0.66)
            let sweep = 0.20 * sin(held * 1.9) + 0.10
            let long = size * 1.9
            let turn = body.place.facing > 0 ? sweep : .pi - sweep
            canvas.light(
                .light, .cone, from.x + cos(turn) * long / 2, from.y + sin(turn) * long / 2, long, size * 1.15, turn: turn, seed: Double(act.seed % 50),
                tint: glow, alpha: 0.95 * come)
            canvas.lamp(from.x + cos(turn) * long * 0.7, from.y + sin(turn) * long * 0.7, size * 2.6, size * 2.0, tint: glow, gain: 0.42 * come)
        case .globe:
            let orb = body.at(0.42, 0.86)
            canvas.light(.light, .glow, orb.x, orb.y, size * 1.1, size * 1.1, tint: glow, alpha: (0.45 + 0.12 * sin(held * 5)) * come)
            canvas.lamp(orb.x, orb.y, size * 3.4, size * 3.0, tint: glow, gain: 0.55 * come)
            for n in 0..<7 {
                let life = (held * 0.75 + Double(n) / 7).truncatingRemainder(dividingBy: 1)
                canvas.light(
                    .light, .glow, orb.x + sin(life * 7 + Double(n) * 2) * size * 0.16, orb.y - life * size * 1.4, size * 0.09, size * 0.09,
                    tint: glow, alpha: sin(life * .pi) * come)
            }
            let far = ColosseumPoint(x: act.aim.x - act.facing * size * 1.3, y: max(isle.stage.y + size * 0.1, orb.y - size * 1.7))
            let twinkle = size * (0.42 + 0.24 * (1 - exp(-held * 0.35))) * (1 + 0.12 * sin(held * 7))
            canvas.light(.farLight, .glint, far.x, far.y, twinkle, twinkle, turn: held * 0.6, tint: glow, alpha: come)
        case .horn:
            let gate = ColosseumWar.gate(isle)
            let tall = size * 1.16 * come
            canvas.light(
                .backLight, .portal, gate.x, gate.y - tall * 0.50, tall * 0.80, tall, seed: Double(act.seed % 40), tint: glow, alpha: 1.0 * come)
            canvas.lamp(gate.x, gate.y - tall * 0.5, size * 3.4, size * 3.0, tint: glow, gain: 0.60 * come)
            canvas.light(.backLight, .ring, gate.x, gate.y, size * 0.95, size * 0.24, tint: glow, alpha: 0.7 * come, a: Four(0.05, 0, 0, 0))
        case .tome:
            let page = body.at(0.44, 0.56)
            canvas.light(.light, .glow, page.x, page.y - size * 0.1, size * 0.95, size * 0.95, tint: glow, alpha: 0.32 * come)
            for n in 0..<8 {
                let life = (held * 0.42 + Double(n) / 8).truncatingRemainder(dividingBy: 1)
                let x = page.x + (ColosseumMath.chance(act.seed, UInt64(n)) - 0.5) * size * 0.5 + sin(life * 5) * size * 0.05
                canvas.light(
                    .light, .dot, x, page.y - life * size * 0.8, size * 0.055, size * 0.022, turn: Double(n % 3) * 0.5 - 0.5, tint: glow,
                    alpha: sin(life * .pi) * 0.9 * come)
            }
            canvas.lamp(page.x, page.y, size * 2.6, size * 2.2, tint: glow, gain: 0.45 * come)
        case .sword:
            let edge = body.at(-0.30, 1.05)
            for n in 0..<3 {
                let life = (held * 1.3 + Double(n) / 3).truncatingRemainder(dividingBy: 1)
                canvas.light(
                    .light, .glint, edge.x + sin(Double(n) * 2.2 + held) * size * 0.10, edge.y + life * size * 0.3, size * 0.22 * (1 - life), size * 0.22 * (1 - life),
                    tint: glow, alpha: (1 - life) * come)
            }
        case .hammer:
            let spot = isle.monument
            canvas.light(
                .backLight, .ring, spot.x, spot.y, isle.unit * 88, isle.unit * 22, tint: glow, alpha: (0.45 + 0.25 * sin(held * 4)) * come, a: Four(0.05, 0, 0, 0))
        case .glove:
            let fist = body.at(0.10, 0.44)
            canvas.light(.light, .glow, fist.x, fist.y, size * 0.7, size * 0.7, tint: glow, alpha: (0.40 + 0.1 * sin(held * 9)) * come)
        }
    }

    /// The power of a command that has not come back: a circle drawn on the ground and a ball of
    /// light at the staff's head, larger with every doubling of the time it has taken.
    private mutating func gather(_ fighter: ColosseumFighter, _ body: ColosseumBody, held: Double, come: Double) {
        let act = fighter.act, size = body.size, glow = fighter.guise.glow
        let hand = body.at(0.38, 1.06)
        let grown = min(1, 0.36 + 0.17 * log2(1 + held / 3))
        let ball = size * 0.86 * grown * come * (1 + 0.06 * sin(held * 8))
        canvas.light(
            .backLight, .circle, act.home.x, act.home.y, size * (0.98 + 0.26 * grown), size * (0.25 + 0.06 * grown), t: ColosseumMath.unit((held + 0.3) / 0.5), tint: glow,
            alpha: 0.85 * come)
        canvas.light(.light, .glow, hand.x, hand.y, ball * 2.1, ball * 2.1, tint: glow, alpha: 0.55 * come)
        canvas.light(.light, .dot, hand.x, hand.y, ball * 0.30, ball * 0.30, tint: glow * 0.6 + 0.4, alpha: 0.95 * come)
        for n in 0..<8 {
            let life = 1 - (held * 0.9 + Double(n) / 8).truncatingRemainder(dividingBy: 1)
            let turn = Double(n) * 2.4 + held * 2.2
            let reach = size * (0.10 + 0.62 * life)
            canvas.light(
                .light, .glow, hand.x + cos(turn) * reach, hand.y + sin(turn) * reach * 0.8, size * 0.075, size * 0.075, tint: glow, alpha: (1 - life) * come)
        }
        if grown > 0.45 {
            for n in 0..<2 {
                let turn = floor(held * 9 + Double(n) * 0.5) * 2.1 + Double(n) * 3.1
                canvas.light(
                    .light, .bolt, hand.x + cos(turn) * ball * 0.62, hand.y + sin(turn) * ball * 0.62, ball * 1.25, ball * 0.42, turn: turn, seed: Double(n) * 5 + 1,
                    tint: glow, alpha: 0.75 * come * grown)
            }
        }
        canvas.lamp(hand.x, hand.y, size * (3.2 + 2.2 * grown), size * (2.8 + 1.8 * grown), tint: glow, gain: (0.55 + 0.65 * grown) * come)
    }

    /// The shield of whoever a blow comes to, flaring on the side it comes from.
    mutating func draw(_ blow: ColosseumBlow) {
        guard let fighter = war.fighter(in: blow.slot), let isle = war.isle(blow.slot) else { return }
        let body = body(of: fighter, on: isle)
        guard !body.place.behind else { return }
        let k = (time - blow.time) / ColosseumBlow.lasts
        guard k >= 0, k < 1 else { return }
        let side = body.size * 1.72
        let turn = atan2(blow.from.y - body.middle.y, blow.from.x - body.middle.x)
        let glow = fighter.guise.glow * 0.62 + SIMD3<Float>(0.30, 0.40, 0.52)
        canvas.light(
            .light, .shield, body.middle.x, body.middle.y - body.size * 0.05, side, side, t: k, tint: glow, alpha: min(1.1, 0.5 + 0.6 * blow.strength),
            a: Four(Float(turn), 0, 0, 0))
    }

    /// Words thrown up by a blow, in the colour of what they mean.
    mutating func draw(_ callout: ColosseumCallout) {
        guard let region = page?.callouts[callout.saying.text], let page else { return }
        let age = time - callout.start, k = age / callout.duration
        guard k >= 0, k < 1 else { return }
        let box = war.box(of: callout, at: time)
        let pop = 0.55 + 0.45 * ColosseumMath.spring(age / 0.20, over: 2.2)
        let alpha = (1 - ColosseumMath.smooth((k - 0.66) / 0.34)) * war.stand(of: callout, at: time).share
        guard alpha > 0.004 else { return }
        let wide = Double(region.width) / screen.scale * callout.scale * pop, tall = Double(region.height) / screen.scale * callout.scale * pop
        let tint: Light
        switch callout.saying.tone {
        case .plus: tint = Light(0.52, 1.0, 0.56)
        case .minus: tint = Light(1.0, 0.52, 0.46)
        case .fail: tint = Light(1.0, 0.40, 0.32)
        case .win: tint = Light(1.0, 0.86, 0.44)
        case .own: tint = callout.tint * 0.55 + 0.45
        case .plain: tint = Light(1, 1, 1)
        }
        canvas.put(
            .callout, box.midX, box.midY, wide, tall, color: Four(tint, Float(alpha)), a: region.share(of: page.sheet))
    }

    /// One thing the fight threw about, at this moment of its life.
    mutating func draw(_ spark: ColosseumSpark) {
        let age = time - spark.start, k = ColosseumMath.unit(age / spark.duration)
        let size = spark.size, tint = spark.tint
        let shelf: ColosseumShelf = spark.isBehind ? .farLight : .light
        switch spark.kind {
        case .slash: slash(spark, k)
        case .impact: impact(spark, age, k)
        case .bolt:
            let at = ColosseumPoint.mix(spark.a, spark.b, k)
            let turn = atan2(spark.b.y - spark.a.y, spark.b.x - spark.a.x)
            let fade = min(1, k * 8) * (1 - ColosseumMath.smooth((k - 0.92) / 0.08))
            canvas.light(
                shelf, .comet, at.x - cos(turn) * size * 0.45, at.y - sin(turn) * size * 0.45, size * 1.1, size * 0.34, turn: turn, seed: Double(spark.seed % 60),
                tint: tint, alpha: 1.05 * fade)
            canvas.lamp(at.x, at.y, size * 2.4, size * 2.0, tint: tint, gain: 0.5 * fade)
        case .beam: beam(spark, age, k, shelf: shelf)
        case .comet:
            let q = k * k * 0.35 + k * 0.65
            let at = ColosseumPoint.mix(spark.a, spark.b, q)
            let turn = atan2(spark.b.y - spark.a.y, spark.b.x - spark.a.x)
            canvas.light(
                shelf, .comet, at.x - cos(turn) * size * 0.95, at.y - sin(turn) * size * 0.95, size * 2.4, size * 0.95, turn: turn, seed: Double(spark.seed % 60),
                tint: tint, alpha: 1.3)
            canvas.lamp(at.x, at.y, size * 5, size * 4, tint: tint, gain: 0.9)
        case .rocket: rocket(spark, age, k)
        case .ring:
            let reach = size * (0.55 + 2.3 * ColosseumMath.easeOut(k))
            canvas.light(
                .backLight, .ring, spark.a.x, spark.a.y, reach, reach * 0.27, tint: tint, alpha: 1.1 * pow(1 - k, 1.4), a: Four(0.045, 0, 0, 0))
        case .dust: dust(spark, k)
        case .shatter: shatter(spark, age, k)
        case .petals: petals(spark, age, k)
        case .runes:
            for n in 0..<14 {
                let start = 0.4 * ColosseumMath.chance(spark.seed, UInt64(n))
                let u = ColosseumMath.unit((k - start) / 0.6)
                guard u > 0, u < 1 else { continue }
                let from = spark.a.offset((ColosseumMath.chance(spark.seed, UInt64(n + 40)) - 0.5) * size * 1.0, (ColosseumMath.chance(spark.seed, UInt64(n + 60)) - 0.5) * size * 0.6)
                let ease = u * u * (3 - 2 * u)
                let at = ColosseumPoint.mix(from, spark.b, ease)
                let bend = sin(ease * .pi) * size * 0.35 * (n % 2 == 0 ? 1 : -1)
                canvas.light(
                    .light, .dot, at.x, at.y - abs(bend), size * 0.075, size * 0.030, turn: Double(n) + u * 4, tint: tint * 0.7 + 0.3, alpha: sin(u * .pi) * 1.2)
            }
        case .embers:
            for n in 0..<16 {
                let life = ColosseumMath.unit(k / (0.55 + 0.45 * ColosseumMath.chance(spark.seed, UInt64(n + 9))))
                guard life < 1 else { continue }
                let turn = ColosseumMath.chance(spark.seed, UInt64(n)) * 2 * .pi
                let reach = size * (0.25 + 0.85 * ColosseumMath.chance(spark.seed, UInt64(n + 30))) * ColosseumMath.easeOut(life)
                let dot = size * 0.085 * (1 - life * 0.6)
                canvas.light(
                    .light, .glow, spark.a.x + cos(turn) * reach, spark.a.y + sin(turn) * reach * 0.6 - size * 0.55 * life * life, dot, dot, tint: tint, alpha: 1.4 * (1 - life))
            }
        case .burst: burst(spark, age, k)
        case .flames:
            let gain = min(1, age / 0.18) * (1 - ColosseumMath.smooth((k - 0.55) / 0.45))
            for n in 0..<9 {
                let turn = Double(n) / 9 * 2 * .pi
                let x = spark.a.x + cos(turn) * size * 0.62, y = spark.a.y + sin(turn) * size * 0.13
                let tall = size * (0.62 + 0.30 * ColosseumMath.chance(spark.seed, UInt64(n))) * gain
                guard tall > 1 else { continue }
                canvas.put(
                    .flame, x, y - tall * 0.46, size * 0.38, tall, seed: Double(n) * 1.7, color: Four(1.0, 0.34, 0.05, Float(gain)), a: Four(1.0, 1.25, 0, 0),
                    b: Four(1.0, 0.72, 0.20, 0))
            }
            canvas.lamp(spark.a.x, spark.a.y - size * 0.4, size * 5, size * 4, tint: Light(1, 0.45, 0.12), gain: 1.0 * gain)
        case .mend:
            let fade = sin(k * .pi)
            canvas.light(
                .backLight, .shaft, spark.a.x, spark.a.y - size * 0.95, size * 1.5, size * 2.1, seed: Double(spark.seed % 30), tint: tint, alpha: 0.55 * fade)
            for n in 0..<14 {
                let life = (age * 0.9 + ColosseumMath.chance(spark.seed, UInt64(n))).truncatingRemainder(dividingBy: 1)
                let x = spark.a.x + (ColosseumMath.chance(spark.seed, UInt64(n + 20)) - 0.5) * size * 1.1
                canvas.light(.light, .glow, x, spark.a.y - life * size * 1.5, size * 0.09, size * 0.09, tint: tint, alpha: 1.2 * sin(life * .pi) * fade)
            }
            canvas.lamp(spark.a.x, spark.a.y - size * 0.5, size * 4, size * 3.4, tint: tint, gain: 0.7 * fade)
        }
    }

    private mutating func slash(_ spark: ColosseumSpark, _ k: Double) {
        let size = spark.size
        let turn = [-0.35, 0.40, -0.05][Int(spark.seed % 3)] * spark.dir
        let over: Double = spark.seed % 2 == 0 ? 1 : -1
        canvas.light(
            .light, .slash, spark.a.x - spark.dir * size * 0.20, spark.a.y, size * 1.35 * spark.dir, size * 1.35 * over, turn: turn, seed: Double(spark.seed % 9), t: k,
            tint: spark.tint, alpha: 1.5)
        canvas.lamp(spark.a.x, spark.a.y, size * 3.2, size * 2.8, tint: spark.tint, gain: 0.8 * sin(k * .pi))
    }

    private mutating func impact(_ spark: ColosseumSpark, _ age: Double, _ k: Double) {
        let size = spark.size, tint = spark.tint, at = spark.a
        let flash = pow(1 - k, 3)
        canvas.light(.light, .glow, at.x, at.y, size * (0.9 + 0.7 * k), size * (0.9 + 0.7 * k), tint: tint, alpha: 0.95 * flash * flares)
        canvas.light(.light, .glint, at.x, at.y, size * (1.5 - 0.7 * k), size * (1.5 - 0.7 * k), turn: Double(spark.seed % 7) * 0.4, tint: tint, alpha: 1.3 * flash * flares)
        let reach = size * (0.35 + 1.0 * ColosseumMath.easeOut(k))
        canvas.light(.light, .ring, at.x, at.y, reach, reach, tint: tint, alpha: 0.75 * (1 - k) * (1 - k), a: Four(0.03, 0, 0, 0))
        for n in 0..<11 {
            let turn = ColosseumMath.chance(spark.seed, UInt64(n)) * 2 * .pi
            let fast = 0.45 + 0.75 * ColosseumMath.chance(spark.seed, UInt64(n + 20))
            let out = size * fast * ColosseumMath.easeOut(k * 1.15)
            let long = size * 0.34 * (1 - k)
            canvas.light(
                .light, .streak, at.x + cos(turn) * out, at.y + sin(turn) * out + size * 0.35 * k * k, long, size * 0.055, turn: turn, tint: tint * 0.7 + 0.3,
                alpha: 1.3 * (1 - k))
        }
        canvas.lamp(at.x, at.y, size * 4.4, size * 3.8, tint: tint, gain: 1.4 * flash * flares)
    }

    /// Power let go: straight at whom it is meant for, in front of everything or behind the islands.
    private mutating func beam(_ spark: ColosseumSpark, _ age: Double, _ k: Double, shelf: ColosseumShelf) {
        let from = spark.a, to = spark.b, thick = spark.size * 0.46
        let long = from.distance(to: to), turn = atan2(to.y - from.y, to.x - from.x)
        guard long > 4 else { return }
        let front = ColosseumMath.unit(age / 0.10)
        let swell = min(1, age / 0.08) * (1 - ColosseumMath.smooth((k - 0.62) / 0.38))
        let wide = thick * (0.35 + 0.65 * swell) * (1 + 0.05 * sin(age * 50))
        canvas.light(
            shelf, .beam, (from.x + to.x) / 2, (from.y + to.y) / 2, long, wide, turn: turn, seed: Double(spark.seed % 40), tint: spark.tint, alpha: 1.35 * swell,
            a: Four(Float(front) * 1.02, 0, 0, 0))
        for (n, at) in [from, to].enumerated() {
            let ball = wide * (n == 0 ? 1.5 : 1.9) * (n == 0 ? 1 : front)
            canvas.light(shelf, .glow, at.x, at.y, ball, ball, tint: spark.tint, alpha: 1.0 * swell)
            canvas.light(shelf, .glint, at.x, at.y, ball * 1.5, ball * 1.5, turn: age * 5 + Double(n), tint: spark.tint, alpha: 0.7 * swell)
        }
        let lamps = max(2, min(5, Int(long / (spark.size * 1.6))))
        for n in 0...lamps {
            let at = ColosseumPoint.mix(from, to, Double(n) / Double(lamps))
            canvas.lamp(at.x, at.y, spark.size * 4.4, spark.size * 3.4, tint: spark.tint, gain: 0.75 * swell * (Double(n) / Double(lamps) <= front ? 1 : 0))
        }
    }

    /// Work sent off: up into the sky on a tail of fire, and a crown of light where it goes.
    private mutating func rocket(_ spark: ColosseumSpark, _ age: Double, _ k: Double) {
        let size = spark.size, burst = 0.40
        if k < burst {
            let u = k / burst
            let at = ColosseumPoint.mix(spark.a, spark.b, u * (0.4 + 0.6 * u))
            let turn = atan2(spark.b.y - spark.a.y, spark.b.x - spark.a.x)
            canvas.light(
                .farLight, .comet, at.x - cos(turn) * size * 0.55, at.y - sin(turn) * size * 0.55, size * 1.7, size * 0.48, turn: turn, seed: Double(spark.seed % 60),
                tint: spark.tint, alpha: 1.3)
            canvas.lamp(at.x, at.y, size * 3.6, size * 3.2, tint: spark.tint, gain: 0.8)
            return
        }
        let u = (k - burst) / (1 - burst)
        let flash = pow(1 - u, 5)
        canvas.light(.farLight, .glow, spark.b.x, spark.b.y, size * 2.6, size * 2.6, tint: spark.tint, alpha: flash * flares)
        for n in 0..<30 {
            let ring = n % 3
            let turn = Double(n) / 30 * 2 * .pi + Double(ring) * 0.2
            let out = size * [1.50, 1.05, 0.62][ring] * ColosseumMath.easeOut(u * 1.2)
            let x = spark.b.x + cos(turn) * out, y = spark.b.y + sin(turn) * out + size * 0.75 * u * u
            let tint = n % 2 == 0 ? spark.tint : Light(1, 0.88, 0.60)
            let twinkle = u > 0.5 ? 0.6 + 0.4 * sin(age * 30 + Double(n)) : 1
            canvas.light(
                .farLight, .streak, x, y, size * 0.26 * (1 - u * 0.6), size * 0.07, turn: turn + 0.5 * u, tint: tint, alpha: 1.5 * (1 - u) * twinkle)
        }
        canvas.lamp(spark.b.x, spark.b.y, size * 9, size * 8, tint: spark.tint, gain: 0.7 * flash * flares)
    }

    private mutating func dust(_ spark: ColosseumSpark, _ k: Double) {
        let size = spark.size
        for n in 0..<7 {
            let side = (Double(n) - 3) / 3
            let out = side * size * (0.25 + 0.55 * ColosseumMath.easeOut(k))
            let wide = size * (0.16 + 0.30 * ColosseumMath.easeOut(k)) * (1 - 0.3 * abs(side))
            canvas.put(
                .smoke, spark.a.x + out, spark.a.y - wide * 0.30 - size * 0.10 * k * (1 - abs(side)), wide, wide * 0.8, seed: Double(n) * 1.3 + Double(spark.seed % 7),
                color: Four(spark.tint, Float(0.42 * pow(1 - k, 1.5))))
        }
    }

    /// The crystal broken: its pieces thrown out and falling.
    private mutating func shatter(_ spark: ColosseumSpark, _ age: Double, _ k: Double) {
        let size = spark.size, at = spark.a
        canvas.light(.light, .glow, at.x, at.y, size * 2.2, size * 2.2, tint: spark.tint, alpha: 0.9 * pow(1 - k, 5) * flares)
        for n in 0..<18 {
            let turn = ColosseumMath.chance(spark.seed, UInt64(n)) * 2 * .pi
            let fast = 0.5 + 0.9 * ColosseumMath.chance(spark.seed, UInt64(n + 30))
            let x = at.x + cos(turn) * size * fast * ColosseumMath.easeOut(k)
            let y = at.y + sin(turn) * size * 0.7 * fast * ColosseumMath.easeOut(k) + size * 1.1 * k * k
            let tall = size * (0.16 + 0.20 * ColosseumMath.chance(spark.seed, UInt64(n + 50)))
            canvas.put(
                .crystal, x, y, tall * 0.5, tall, turn: turn + age * (4 + 6 * fast), seed: Double(n), color: Four(spark.tint, Float(1 - ColosseumMath.smooth((k - 0.5) / 0.5))),
                a: Four(Float(screen.scale * 0.6), 0, 0, 0))
        }
        canvas.lamp(at.x, at.y, size * 5, size * 4, tint: spark.tint, gain: 1.0 * pow(1 - k, 2) * flares)
    }

    /// Petals thrown for a win, drifting down on the agent and its ground.
    private mutating func petals(_ spark: ColosseumSpark, _ age: Double, _ k: Double) {
        let size = spark.size
        let colors = [ColosseumLook.linear(WallInk(red: 1, green: 0.78, blue: 0.30)), Light(0.80, 0.10, 0.10), Light(0.92, 0.84, 0.74), spark.tint * spark.tint]
        guard let slot = page?.layout.isles.first(where: { abs($0.home.x - spark.a.x) < 1 && abs($0.home.y - spark.a.y) < 1 })?.slot else { return }
        for n in 0..<34 {
            let start = 0.35 * ColosseumMath.chance(spark.seed, UInt64(n)), u = (k - start) / 0.65
            guard u > 0, u < 1 else { continue }
            let wide = size * 2.3
            let x = spark.a.x + (ColosseumMath.chance(spark.seed, UInt64(n + 40)) - 0.5) * wide + sin(age * 2.1 + Double(n)) * size * 0.10
            let y = spark.a.y - size * 1.75 * (1 - u) - size * 0.02
            let long = size * (0.075 + 0.045 * ColosseumMath.chance(spark.seed, UInt64(n + 80)))
            let fade = min(1, u * 6) * (1 - ColosseumMath.smooth((u - 0.86) / 0.14))
            canvas.put(
                .leaf, x, y, long, long * (0.35 + 0.30 * abs(sin(age * 3.7 + Double(n) * 1.9))), turn: age * (1.1 + ColosseumMath.chance(spark.seed, UInt64(n + 100))) + Double(n),
                kind: 0, seed: Double(n), color: Four(colors[n % 4], Float(fade)), a: Four(0, 0, 0, Float(slot)), b: Four(colors[n % 4] * 0.6, 1))
        }
    }

    /// A call that went off in the hands that made it.
    private mutating func burst(_ spark: ColosseumSpark, _ age: Double, _ k: Double) {
        let size = spark.size, at = spark.a
        let flash = pow(1 - k, 4)
        canvas.light(.light, .glow, at.x, at.y, size * (1.4 + 1.2 * k), size * (1.4 + 1.2 * k), tint: spark.tint, alpha: 1.5 * flash * flares)
        let reach = size * (0.4 + 1.9 * ColosseumMath.easeOut(k))
        canvas.light(.light, .ring, at.x, at.y, reach, reach, tint: spark.tint, alpha: 1.1 * (1 - k) * (1 - k), a: Four(0.05, 0, 0, 0))
        for n in 0..<16 {
            let turn = (Double(n) + 0.7 * ColosseumMath.chance(spark.seed, UInt64(n))) / 16 * 2 * .pi
            let fast = 0.6 + 0.8 * ColosseumMath.chance(spark.seed, UInt64(n + 20))
            let out = size * fast * ColosseumMath.easeOut(k * 1.2)
            canvas.light(
                .light, .streak, at.x + cos(turn) * out, at.y + sin(turn) * out + size * 0.4 * k * k, size * 0.46 * (1 - k), size * 0.07, turn: turn,
                tint: n % 3 == 0 ? Light(1, 0.85, 0.5) : spark.tint, alpha: 1.5 * (1 - k))
        }
        for n in 0..<6 {
            let turn = Double(n) / 6 * 2 * .pi + 0.4
            let wide = size * (0.35 + 0.65 * k)
            canvas.put(
                .smoke, at.x + cos(turn) * size * 0.42 * k, at.y + sin(turn) * size * 0.32 * k - size * 0.35 * k, wide, wide, seed: Double(n) * 1.9 + 3,
                color: Four(0.26, 0.22, 0.21, Float(0.66 * pow(1 - k, 1.2) * min(1, k * 6))))
        }
        canvas.lamp(at.x, at.y, size * 6, size * 5, tint: spark.tint, gain: 1.6 * flash * flares)
    }
}

extension ColosseumRegion {
    /// Where it lies on a sheet, as a shader takes it.
    func share(of sheet: (width: Int, height: Int)) -> SIMD4<Float> {
        SIMD4(
            Float(x) / Float(sheet.width), Float(y) / Float(sheet.height), Float(width) / Float(sheet.width), Float(height) / Float(sheet.height))
    }
}
