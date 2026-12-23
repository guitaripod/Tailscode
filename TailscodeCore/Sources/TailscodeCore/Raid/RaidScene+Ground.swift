import Foundation

extension RaidScene {
    /// How far the shadow's picture reaches from its middle, in units, and where that middle would be now.
    static let dusk: Float = 5.2
    var dusks: RaidPlace { RaidPlace(sight.isWide ? -0.9 : 0.4, 0, -0.6 + Float(battle.nearness) * 0.22) }

    /// What lies on the floor: the boss's shadow, where its next blow comes down, what the last ones left,
    /// and the circles everybody's power is drawn from.
    mutating func ground() {
        if rig != nil, standing.gone < 0.9 {
            let middle = shade.middle * 2 - 1, wide = shade.size * Self.dusk * 2
            canvas.lie(
                .ground, .shadow, at: duskAt + RaidPlace(middle.x, 0, middle.y) * Self.dusk, wide.x, wide.y, tint: Light(), alpha: 0,
                dark: 0.72 * (1 - standing.gone) * (1 - standing.hidden), part: Four(shade.low.x, shade.low.y, shade.size.x, shade.size.y))
        }
        seal()
        call()
        for cast in battle.casts { foretell(cast) }
        for cast in battle.casts { scar(cast) }
        for strike in battle.strikes where strike.weight > 0.7 && strike.kind != .cut && time >= strike.lands {
            let age = Float(time - strike.lands) / 0.7
            guard age < 1 else { continue }
            let wide = strike.kind == .finisher ? Float(12) : 7
            canvas.lie(
                .ground, .wave, at: RaidPlace(strike.to.x * 0.5, 0, 0.2), wide, wide, seed: Float(strike.seed % 97), t: ColosseumFloat.out(age), tint: strike.element.glow,
                alpha: 0.75 * flares)
        }
    }

    /// The wave that goes out from the army when somebody calls it on.
    private mutating func call() {
        guard let rally = battle.rally, time < rally.called + 0.9 else { return }
        let age = Float((time - rally.called) / 0.9), wide: Float = rally.isOnBeat ? 9 : 6
        canvas.lie(
            .ground, .wave, at: RaidPlace(0, 0, sight.field.line), wide, wide, seed: 2, t: ColosseumFloat.out(age), tint: Light(1, 0.88, 0.56),
            alpha: (rally.isOnBeat ? 0.9 : 0.5) * flares)
    }

    /// The circle the boss is bound by while nobody is at work, and the one it comes through.
    private mutating func seal() {
        let glow = mood.glow
        switch battle.stage {
        case .camp:
            let come = Float(ColosseumMath.smooth((time - battle.since) / 1.6))
            canvas.lie(.ground, .circle, at: RaidPlace(0, 0, 0.1), 6.4, 6.4, seed: 3, t: come, tint: glow, alpha: 0.42 * come)
        case .entering where battle.isWoken:
            let age = time - battle.since - battle.breaksIn, k = Float(ColosseumMath.smooth((age + battle.breaksIn) / battle.breaksIn)), go = Float(1 - ColosseumMath.smooth(age / 0.5))
            canvas.lie(.ground, .circle, at: RaidPlace(0, 0, 0.1), 6.4 + 0.5 * k, 6.4 + 0.5 * k, seed: 3, t: 1, tint: glow, alpha: (0.42 + 0.58 * k) * go)
            canvas.lie(.ground, .glow, at: RaidPlace(0, 0, 0.1), 9, 9, tint: glow, alpha: 0.6 * k * go)
            if age > 0, age < 0.8 { canvas.lie(.ground, .wave, at: RaidPlace(0, 0, 0.2), 12, 12, seed: 6, t: ColosseumFloat.out(Float(age / 0.8)), tint: glow, alpha: 0.9 * flares) }
        case .entering where battle.traits.entrance != .walks:
            let age = time - battle.since, long = battle.until - battle.since
            let come = Float(ColosseumMath.unit(age / 1.4)), go = Float(1 - ColosseumMath.smooth((age - long * 0.72) / (long * 0.28)))
            canvas.lie(.ground, .circle, at: RaidPlace(0, 0, 0.1), 7.2, 7.2, seed: 5, t: come, tint: glow, alpha: 0.95 * go)
            canvas.lie(.ground, .glow, at: RaidPlace(0, 0, 0.1), 9, 9, tint: glow, alpha: 0.5 * come * go)
        case .rising:
            let k = Float(ColosseumMath.unit((time - battle.since) / 1.2)), go = Float(1 - ColosseumMath.smooth((time - battle.until + 0.8) / 0.8))
            canvas.lie(.ground, .circle, at: RaidPlace(0, 0, 0.1), 7.6, 7.6, seed: 9, t: k, tint: glow, alpha: go)
        default: break
        }
        if time < battle.broken.to, time >= battle.broken.from, battle.stage == .fighting {
            let age = Float(time - battle.broken.from)
            canvas.lie(.ground, .ring, at: RaidPlace(0, 0, 0.3), 5.4, 5.4, tint: Light(1, 0.86, 0.46), alpha: 0.6 * min(1, age * 4))
            if age < 0.8 { canvas.lie(.ground, .wave, at: RaidPlace(0, 0, 0.4), 11, 11, seed: 4, t: ColosseumFloat.out(age / 0.8), tint: Light(1, 0.9, 0.62), alpha: 0.9 * flares) }
        }
        if time < battle.ward.to, time >= battle.ward.from {
            let k = Float(ColosseumMath.smooth((time - battle.ward.from) / 0.4) * (1 - ColosseumMath.smooth((time - battle.ward.to + 0.5) / 0.5)))
            canvas.lie(.ground, .circle, at: RaidPlace(0, 0, 0.1), 5.6, 5.6, seed: 12, t: 1, tint: battle.traits.glow, alpha: 0.8 * k)
        }
    }

    /// Where a blow will come down, filling until it does.
    private mutating func foretell(_ cast: RaidCast) {
        guard let last = cast.lands.last, time >= cast.begins, time < last else { return }
        let turn = cast.lands.lastIndex { time >= $0 } ?? -1
        let next = cast.lands[turn + 1], from = turn < 0 ? cast.begins : cast.lands[turn]
        let share = Float(ColosseumMath.unit((time - from) / max(0.05, next - from)))
        let come = Float(ColosseumMath.smooth((time - cast.begins) / 0.3))
        let tint = Light(1.0, 0.30, 0.16) * 0.6 + cast.attack.element.glow * 0.4, alpha = (0.40 + 0.32 * share * share) * come
        if case .lane(let width) = cast.attack.reach {
            let spot = cast.spots[0], turn = -atan2(spot.x, sight.field.line), long = sight.field.line + 1.4
            canvas.lie(
                .ground, .lane, at: RaidPlace(spot.x / sight.field.line * (long / 2 + 1), 0, long / 2 + 1), width, long, turn: turn, t: share, tint: tint, alpha: alpha)
        } else {
            for spot in cast.spots {
                canvas.lie(.ground, .mark, at: spot, cast.radius * 2, cast.radius * 2, seed: Float(cast.seed % 31), t: share, tint: tint, alpha: alpha)
            }
        }
    }

    /// What a blow leaves on the floor for a moment.
    private mutating func scar(_ cast: RaidCast) {
        let glow = cast.attack.element.glow, force = cast.attack.force
        for (n, moment) in cast.lands.enumerated() where time >= moment && time < moment + 1.9 {
            let age = Float(time - moment)
            if case .lane(let width) = cast.attack.reach {
                let spot = cast.spots[0], long = sight.field.line + 1.4
                canvas.lie(
                    .ground, .glow, at: RaidPlace(spot.x / sight.field.line * (long / 2 + 1), 0, long / 2 + 1), width * 1.9, long * 1.2, turn: -atan2(spot.x, sight.field.line),
                    tint: glow, alpha: 0.9 * exp(-age * 3.2) * flares)
                continue
            }
            for (k, spot) in cast.spots.enumerated() {
                let age = age - (cast.spots.count > 1 ? Float(k) * 0.045 : 0)
                guard age >= 0 else { continue }
                let wide = min(cast.radius * 2, 6.4), isRoar = cast.attack.form == .roar
                if age < 0.9 {
                    canvas.lie(
                        .ground, .wave, at: spot, wide * (1.4 + force * 0.4), wide * (1.4 + force * 0.4), seed: Float(n * 7 + k), t: ColosseumFloat.out(age / 0.9), tint: glow,
                        alpha: 0.85 * flares)
                }
                if !isRoar, cast.attack.form != .sweep {
                    let size = min(wide * 0.9, 3.8)
                    canvas.lie(.ground, .crater, at: spot, size, size, turn: Float(k), seed: Float((cast.seed &+ UInt64(k)) % 61), t: age / 1.9, tint: glow, alpha: 0.95, dark: 0.85)
                }
            }
        }
    }

    /// The bomb on the floor, and how close it is.
    mutating func bomb() {
        guard let bomb = battle.bomb else { return }
        let place = bomb.at, at = camera.sees(place + RaidPlace(0, 0.22, 0))
        if let ended = bomb.ended {
            let age = Float(time - ended)
            if bomb.isOut {
                burst(at: place + RaidPlace(0, 0.3, 0), tint: Light(0.5, 0.9, 1), size: 0.9, age: Double(age), seed: 5, great: false)
            } else {
                burst(at: place + RaidPlace(0, 0.6, 0), tint: RaidElement.fire.glow, size: 3.4, age: Double(age), seed: 6, great: true)
            }
            return
        }
        let left = max(0, bomb.blows - time), rate = left > 20 ? 1.4 : (left > 10 ? 2.8 : (left > 4 ? 5 : 9))
        let blink = isStill ? 0.7 : Float(pow(0.5 + 0.5 * sin(time * rate * .pi), 6)), tint = Light(1, 0.22, 0.10)
        canvas.lie(.ground, .shade, at: place, 0.9, 0.7, tint: Light(), alpha: 0, dark: 0.8)
        canvas.lie(
            .ground, .mark, at: place, 1.5 + 0.4 * Float(1 - bomb.left), 1.5 + 0.4 * Float(1 - bomb.left), t: Float(1 - left / RaidBattle.counts), tint: tint, alpha: 0.35 + 0.4 * blink)
        canvas.light(.over, .glow, at.x, at.y, at.unit * (0.7 + 0.7 * blink), at.unit * (0.7 + 0.7 * blink), tint: tint, alpha: 0.35 + 0.6 * blink)
        canvas.light(.over, .glint, at.x, at.y, at.unit * 0.5, at.unit * 0.5, tint: Light(1, 0.6, 0.5), alpha: 0.4 + 0.6 * blink)
        canvas.lamp(at.x, at.y, at.unit * 3, at.unit * 2.4, tint: tint, gain: 0.35 * blink)
    }
}

extension ColosseumFloat {
    static func unit(_ x: Float) -> Float { min(1, max(0, x)) }
    static func out(_ x: Float) -> Float {
        let left = 1 - unit(x)
        return 1 - left * left * left
    }
    static func smooth(_ x: Float) -> Float {
        let k = unit(x)
        return k * k * (3 - 2 * k)
    }
    static func mix(_ a: Float, _ b: Float, _ k: Float) -> Float { a + (b - a) * k }
    /// Up from nothing at `a` and back to it at `b`.
    static func bump(_ x: Float, _ a: Float, _ b: Float) -> Float {
        guard x > a, x < b else { return 0 }
        return sin((x - a) / (b - a) * .pi)
    }
}
