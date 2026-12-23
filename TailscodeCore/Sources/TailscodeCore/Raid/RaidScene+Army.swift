import Foundation

/// The sheet the soldiers are on: a row for each kind of them, and across it how one stands seen from
/// behind the army and then from beside it.
enum RaidTroops {
    enum Pose: Int, CaseIterable { case ready = 0, windup, strike, down, cheer }

    static let views = 2
    static let poses = Pose.allCases.count
    static let columns = views * poses
    static let rows = RaidSoldier.Arm.allCases.count
    /// How much of its cell a soldier that stands takes, and how far up its feet are.
    static let stands: Float = 0.60
    static let foot: Float = 0.07
    /// How wide a cell is for its height.
    static let wide: Float = 1.0

    static func region(_ arm: RaidSoldier.Arm, _ pose: Pose, view: Int) -> SIMD4<Float> {
        let w = 1 / Float(columns), h = 1 / Float(rows)
        return SIMD4(Float(view * poses + pose.rawValue) * w + w * 0.004, Float(arm.rawValue) * h + h * 0.004, w * 0.992, h * 0.992)
    }
}

extension RaidScene {
    /// One soldier at one moment.
    private struct Stature {
        /// Which soldier it is.
        var index: Int
        var place: RaidPlace
        /// How far from the camera it stands.
        var depth: Float = 0
        /// How far off the ground its feet are.
        var up: Float = 0
        var turn: Float = 0
        var pose = RaidTroops.Pose.ready
        var alpha: Float = 1
        var flash: Float = 0
        var isFlipped = false
        var stretch = SIMD2<Float>(1, 1)
    }

    /// Everybody who stands on the floor, the farthest first.
    mutating func army() {
        let size = RaidField.size(of: battle.soldiers.count), soldiers = hasTroops ? statures() : []
        var ranks: [(depth: Float, place: Int32)] = []
        ranks.reserveCapacity(soldiers.count + battle.heroes.count)
        for (place, one) in soldiers.enumerated() { ranks.append((one.depth, Int32(place))) }
        for index in battle.heroes.indices { ranks.append((camera.depth(heroPlace(index)), Int32(-1 - index))) }
        ranks.sort { $0.depth > $1.depth }
        for one in ranks {
            guard one.place >= 0 else {
                hero(-1 - Int(one.place))
                continue
            }
            let soldier = soldiers[Int(one.place)]
            draw(soldier, battle.soldiers[soldier.index].arm, tint: battle.soldiers[soldier.index].tint, size: size)
        }
    }

    /// Every soldier that is there now. Those of one hero stand in a row of the list, so their last volley is looked
    /// for once.
    private func statures() -> [Stature] {
        var out: [Stature] = []
        out.reserveCapacity(battle.soldiers.count)
        let volleys = battle.volleys.filter { time < $0.lands + 0.6 }
        var hero: String?, volley: RaidVolley?
        for index in battle.soldiers.indices {
            if hero != battle.soldiers[index].hero {
                hero = battle.soldiers[index].hero
                volley = volleys.last { $0.hero == hero }
            }
            guard var one = stature(of: battle.soldiers[index], index, in: volley) else { continue }
            one.depth = camera.depth(one.place)
            out.append(one)
        }
        return out
    }

    private mutating func draw(_ one: Stature, _ arm: RaidSoldier.Arm, tint: Light, size: Float) {
        let feet = camera.sees(one.place + RaidPlace(0, one.up, 0)), tall = size * feet.unit / RaidTroops.stands
        let near = max(0, 1 - one.up / (size * 1.8))
        canvas.lie(.ground, .shade, at: one.place, size * 0.80, size * 0.62, tint: Light(), alpha: 0, dark: 0.62 * near * one.alpha)
        let turned = one.turn, s = sin(turned), c = cos(turned)
        let up = tall * (0.5 - RaidTroops.foot) * one.stretch.y, lift = one.turn == 0 ? up : ColosseumFloat.mix(up, tall * 0.34, min(1, abs(turned)))
        let fog = ColosseumFloat.clamp((one.depth - 9) * 0.045, 0, 0.35)
        canvas.stand(
            .army, .troop, .over, textures: (.troops, .light, .frame), feet.x + s * lift, feet.y - c * lift - (one.turn == 0 ? 0 : tall * 0.10 * abs(s)), tall * one.stretch.x,
            tall * one.stretch.y, turn: turned, color: Four(ColosseumFloat.linear(tint), 1), a: RaidTroops.region(arm, one.pose, view: sight.isWide ? 1 : 0),
            b: Four(one.alpha, one.flash, fog, one.isFlipped ? -1 : 1))
    }

    /// Where a soldier is and what it looks like now; nil for one that is not there yet.
    private func stature(of soldier: RaidSoldier, _ index: Int, in volley: RaidVolley?) -> Stature? {
        let (home, share) = soldier.spot(at: time)
        guard time >= soldier.moved || soldier.from == soldier.place || share > 0 else { return nil }
        var one = Stature(index: index, place: home)
        let seed = soldier.seed, phase = Float(seed % 628) / 100, t = Float(time.truncatingRemainder(dividingBy: 4000))
        one.isFlipped = sight.isWide ? false : soldier.place.x > 0.1
        if share < 1 {
            one.up = 0.09 * abs(sin(Float(share) * 14 + phase)) * live
            one.alpha = Float(ColosseumMath.unit((time - soldier.since) / 0.25))
        } else if !isStill {
            let breath = sin(t * 2.4 + phase)
            one.stretch = SIMD2(1 - breath * 0.012, 1 + breath * 0.016)
        }
        if let leaving = soldier.leaving {
            let k = Float(ColosseumMath.unit((time - leaving) / 0.8))
            one.up += k * k * 0.6 * live
            one.alpha *= 1 - k
            one.flash = 0.7 * k
        }
        if battle.stage == .spoils || battle.stage == .falling, time - battle.since > 0.3 + Double(phase) * 0.05 {
            one.pose = .cheer
            one.up += 0.16 * abs(sin(t * 6.2 + phase)) * live
        } else if !soldier.isAwake {
            one.stretch = SIMD2(1.02, 0.94)
        }
        if let volley { strike(soldier, &one, volley) }
        fall(soldier, &one, seed: seed)
        return one
    }

    /// Its part in the last volley: in and back for one that fights by hand, out with it for the others.
    private func strike(_ soldier: RaidSoldier, _ one: inout Stature, _ volley: RaidVolley) {
        guard soldier.isAwake, time - soldier.since > 1 else { return }
        let late = Double(soldier.seed % 5) * 0.012, age = Float(time - volley.begins - late), lands = Float(volley.lands - volley.begins)
        guard age > 0 else { return }
        if soldier.isNear {
            let run = ColosseumFloat.smooth(age / max(0.1, lands)) * (1 - ColosseumFloat.smooth((age - lands - 0.10) / 0.40))
            let out = RaidPlace(-soldier.place.x * 0.12, 0, -min(1.1, max(0.3, soldier.place.z - 1.5)))
            one.place += out * run
            one.up += 0.16 * ColosseumFloat.bump(age, 0, lands) * live
            one.pose = age < lands - 0.05 ? .windup : (age < lands + 0.22 ? .strike : .ready)
        } else {
            one.pose = age < 0.10 ? .windup : (age < 0.42 ? .strike : .ready)
            one.place.z += 0.05 * ColosseumFloat.bump(age, 0.08, 0.36)
        }
    }

    /// Thrown about by the last thing that came down near it: up and out, over, flat on the floor and back
    /// on its feet.
    private func fall(_ soldier: RaidSoldier, _ one: inout Stature, seed: UInt64) {
        guard !isStill else { return }
        for knock in battle.knocks.reversed() where time >= knock.time {
            let off = soldier.place - knock.at, far = (off.x * off.x + off.z * off.z).squareRoot()
            guard knock.isPush || far < knock.radius else { continue }
            let near = knock.isPush ? Float(0.75) : 1 - 0.55 * far / knock.radius
            let wait = knock.isPush ? soldier.place.z * 0.03 : far * 0.035, age = Float(time - knock.time) - wait
            let force = knock.force * near, air = 0.34 + 0.24 * force, lies = air + 0.26 + 0.22 * Float(ColosseumMath.chance(seed, 41))
            guard age > 0, age < lies + 0.55 else { continue }
            let way = knock.isPush ? RaidPlace(off.x * 0.1, 0, 1).way : (far > 0.05 ? RaidPlace(off.x / far, 0, off.z / far) : RaidPlace(0, 0, 1))
            let out = way * ((knock.isPush ? 1.1 : 0.55) * force * (0.8 + 0.4 * Float(ColosseumMath.chance(seed, 42))))
            let k = ColosseumFloat.unit(age / air), back = ColosseumFloat.smooth((age - lies) / 0.5), side: Float = way.x * (sight.isWide ? 1 : 1) >= 0 ? 1 : -1
            one.place = soldier.place + out * (ColosseumFloat.out(k) * (1 - back))
            one.up = max(0, 4 * k * (1 - k)) * (0.42 + 0.50 * force)
            if age < air {
                one.turn = side * k * 1.5
                one.pose = .windup
            } else if age < lies {
                one.pose = .down
                one.turn = 0
                one.stretch = SIMD2(1, 1)
            } else {
                one.pose = back < 0.3 ? .down : .ready
            }
            one.flash = max(one.flash, 0.55 * max(0, 1 - age / 0.12) * flares)
            return
        }
    }
}

extension ColosseumFloat {
    /// A screen colour as the light that makes it.
    static func linear(_ c: SIMD3<Float>) -> SIMD3<Float> { c * c }
}
