import Foundation

/// How a boss stands and moves at a moment, worked out from the fight and the time alone.
struct RaidMotion: Sendable {
    typealias Four = SIMD4<Float>

    /// Everything a renderer and a scene need to know of the boss then.
    struct Standing: Sendable {
        var frames: [RaidFrame] = []
        /// How much larger than its model it is.
        var scale: Float = 1
        /// How much of it is not there: burnt away, or not come yet.
        var gone: Float = 0
        /// How far into the dark it has gone, `0...1`, and how much its outline slips.
        var hidden: Float = 0
        var slip: Float = 0
        /// How bright what glows of it is, against as usual.
        var shine: Float = 1
        /// The light a blow just threw over it.
        var flash = SIMD4<Float>()
    }

    private static let spine: [RaidBone] = [.hips, .spine, .chest, .neck, .head]

    /// How long before a blow lands it is let go.
    private static let swing = 0.11
    private static let stays = 0.20

    static func ease(_ x: Double) -> Float { Float(ColosseumMath.smooth(x)) }

    /// How far a cast has it drawn back and how far let go, for something that follows `late` behind.
    private static func shares(_ cast: RaidCast, at time: Double) -> (drawn: Float, struck: Float, turn: Int) {
        var turn = 0
        for (n, lands) in cast.lands.enumerated() where time >= lands - swing { turn = n }
        let lands = cast.lands[turn]
        if time < lands - swing {
            let from = turn == 0 ? cast.begins : cast.lands[turn - 1] + stays * 0.6
            let k = ease((time - from) / max(0.08, (lands - swing - from) * 0.86))
            return (k, turn == 0 ? 0 : 1 - k, turn)
        }
        if time < lands {
            let k = Float((time - lands + swing) / swing)
            return (1 - k * k, k * k, turn)
        }
        if turn + 1 < cast.lands.count {
            let next = cast.lands[turn + 1]
            let k = ease((time - lands - stays * 0.6) / max(0.08, (next - swing - lands - stays * 0.6) * 0.86))
            return (k, 1 - k, turn + (k > 0.5 ? 1 : 0))
        }
        let left = 1 - ease((time - lands - stays) / max(0.2, cast.ends - lands - stays))
        return (0, left, turn)
    }

    private static func four(_ cast: RaidCast, at time: Double) -> (drawn: Four, struck: Four, turn: Int) {
        var drawn = Four(), struck = Four()
        for lag in 0..<4 {
            let one = shares(cast, at: time - [-0.02, 0, 0.03, 0.055][lag])
            drawn[lag] = one.drawn
            struck[lag] = one.struck
        }
        return (drawn, struck, shares(cast, at: time).turn)
    }

    /// The boss of `battle` at `time`, on the bones of `rig`, turned `side` of the way to where it is seen
    /// from the side.
    static func stand(_ battle: RaidBattle, rig: RaidRig, at time: Double, count: Double, turned yaw: Float) -> Standing {
        let traits = battle.traits, t = Float(time.truncatingRemainder(dividingBy: 4000))
        var out = Standing(), bend = RaidBend(), root = RaidPlace(), turn = yaw, lean: Float = 0
        let live: Float = battle.isStill ? 0 : 1
        let model = traits.tall / rig.figure.height
        var size = model
        if battle.boss == .leak { size *= 1 + 0.32 * Float(1 - battle.life) }
        if battle.boss == .panic { size *= 1 + 0.10 * Float(1 - battle.life) }
        root.z += Float(battle.nearness) * 0.22
        root.y += traits.hover

        let wakes = battle.stage == .entering && battle.isWoken
        let isDown = battle.isBroken || battle.stage == .camp || battle.stage == .finishing
        var down: Float = 0
        if battle.stage == .camp {
            down = ease((time - battle.since) / 0.8)
        } else if wakes {
            down = 1 - ease((time - battle.since - battle.breaksIn + 0.12) / 0.7)
        } else if time < battle.broken.to + 0.5, time >= battle.broken.from {
            down = ease((time - battle.broken.from) / 0.28) * (1 - ease((time - battle.broken.to + 0.35) / 0.8))
        }
        let guarded = Four(repeating: 1 - down)
        bend.add(.guarded, guarded)
        idle(&bend, t * live, traits: traits, count: count, calm: 1 - 0.6 * down)
        if down > 0 {
            bend.add(.broken, Four(repeating: down))
            bend.add(.chest, 3.4 * sin(t * 2.6) * down * live)
            bend.add(.spine, 0, 0, 2.6 * sin(t * 1.3) * down * live)
            bend.add(.head, 0, 0, 5 * sin(t * 1.3 + 0.7) * down * live)
        }
        if !isDown || battle.stage == .finishing, let cast = battle.casts.last(where: { time >= $0.begins && time < $0.ends }), down < 0.5 {
            play(cast, &bend, &out, &root, at: time, t: t, build: traits.build, live: live)
        } else if let lash = battle.lashes.last(where: { time >= $0.begins && time < $0.lands + 0.5 }), down < 0.5 {
            let pull = ease((time - lash.begins) / max(0.1, lash.lands - lash.begins - 0.08)), let_ = ease((time - lash.lands + 0.08) / 0.08)
            let home = ease((time - lash.lands - 0.14) / 0.36)
            bend.ease(to: 1 - max(pull, let_) * (1 - home) * 0.7)
            bend.add(.drawn(.point), Four(repeating: pull * (1 - let_)), mirrored: lash.seed % 2 == 0)
            bend.add(.struck(.point), Four(repeating: let_ * (1 - home)), mirrored: lash.seed % 2 == 0)
        }
        flinch(battle, &bend, &out, at: time, down: down)
        come(battle, &bend, &out, &root, &size, &lean, at: time, model: model)
        fall(battle, &bend, &out, &root, at: time)
        if battle.phaseAt > 0, battle.stage == .fighting {
            let age = time - battle.phaseAt
            let k = ease(age / 0.5) * (1 - ease((age - 1.3) / 0.6))
            if k > 0, battle.casts.last.map({ time < $0.begins || time > $0.ends }) ?? true {
                bend.ease(to: 1 - k * 0.8)
                bend.add(.struck(.roar), Four(repeating: k))
                bend.add(.head, 0, 0, 3 * sin(t * 47) * k * live)
            }
            out.shine *= 1 + 1.2 * k
        }
        out.shine *= 1 + 0.35 * Float(battle.phase) + 0.12 * sin(t * 3.1)
        if battle.stage == .camp { out.shine *= 0.25 }
        if wakes { out.shine *= 0.25 + 0.75 * ease((time - battle.since) / max(0.1, battle.breaksIn)) }
        out.slip = max(out.slip, slip(battle, at: time))
        turn += 0.10 * sin(t * 0.43) * live * (1 - down)
        out.scale = size
        out.frames = pose(bend, rig, root: root, turn: turn, lean: lean, size: size)
        return out
    }

    /// A body turned into the places of its bones: bent, moved, its feet put on the ground.
    private static func pose(_ bend: RaidBend, _ rig: RaidRig, root: RaidPlace, turn: Float, lean: Float, size: Float) -> [RaidFrame] {
        let tall = rig.figure.height
        var pose = RaidPose(joints: rig.figure.joints.count)
        for bone in RaidBone.allCases {
            guard let index = rig[RaidBone.names[bone.rawValue]] else { continue }
            let b = bend.bends[bone.rawValue] * (.pi / 180)
            pose.turns[index] = RaidTurn(x: b.x, y: b.y, z: b.z)
            pose.sizes[index] = bend.sizes[bone.rawValue]
        }
        if let hips = rig["hips"] { pose.moves[hips] = RaidPlace(0, bend.up * tall, 0) }
        var frames = rig.frames(pose, in: .none)
        rig.plant("L", lift: bend.feet.x * tall, frames: &frames)
        rig.plant("R", lift: bend.feet.y * tall, frames: &frames)
        let stand = RaidFrame(
            RaidTurn(RaidPlace(0, 1, 0), turn) * RaidTurn(RaidPlace(1, 0, 0), lean), scale: RaidPlace(repeating: size), at: root + RaidPlace(sin(turn), 0, cos(turn)) * (bend.ahead * tall * size))
        for index in frames.indices { frames[index] = stand * frames[index] }
        return frames
    }

    /// Breathing, weight going from one foot to the other, and what hangs of it swinging.
    private static func idle(_ bend: inout RaidBend, _ t: Float, traits: RaidTraits, count: Double, calm: Float) {
        let slow = sin(t * 1.55), sway = sin(t * 0.83)
        let beat = Float(count.truncatingRemainder(dividingBy: 2)), nod = pow(max(0, cos(beat * .pi)), 3)
        bend.add(.chest, -2.4 * slow * calm, 0, 0)
        bend.add(.spine, 1.0 * slow * calm, 3.2 * sway * calm, 1.6 * sway * calm)
        bend.add(.neck, 1.0 * slow, -2.4 * sway * calm, 0)
        bend.add(.head, 1.4 * sin(t * 1.55 + 0.6), 5 * sin(t * 0.61) * calm, 2.2 * sin(t * 0.83 + 0.4) * calm)
        bend.both(.armL, 2.6 * sin(t * 1.55 + 0.4), 0, 2.2 * slow)
        bend.both(.foreL, 3.4 * sin(t * 1.55 + 0.9))
        bend.both(.handL, 5 * sin(t * 1.55 + 1.5))
        bend.add(.neckB, 1.0 * slow, 3 * sin(t * 0.9 + 1) * calm, 0)
        bend.add(.headB, 2 * sin(t * 1.4 + 2), -6 * sin(t * 0.71 + 1) * calm, 2 * sway)
        bend.up += (-0.006 + 0.005 * slow - 0.008 * nod) * calm
        bend.both(.wingL, 0, 5 * sin(t * 1.7), 5 * sin(t * 1.7 + 0.5))
        bend.both(.tipL, 0, 6 * sin(t * 1.7 - 0.6), 6 * sin(t * 1.7 - 0.3))
        for (n, bone) in [RaidBone.skirtL, .skirtR, .skirtF, .skirtB].enumerated() {
            bend.add(bone, 3.5 * sin(t * 1.3 + Float(n) * 1.6), 0, 3.5 * sin(t * 1.1 + Float(n) * 1.9))
        }
        for (n, bone) in [RaidBone.coil1, .coil2, .coil3, .coil4, .coil5, .coil6].enumerated() {
            bend.add(bone, 3.6 * sin(t * 1.2 - Float(n) * 0.7), 5 * sin(t * 0.7 - Float(n) * 0.6), 4.5 * sin(t * 0.9 - Float(n) * 0.8))
        }
        for (n, bone) in [RaidBone.tail1, .tail2, .tail3, .tail4].enumerated() { bend.add(bone, 0, 9 * sin(t * 1.1 - Float(n) * 0.8), 0) }
        if traits.build == .mound {
            let squash = 1 + 0.030 * slow
            bend.sizes[RaidBone.hips.rawValue] = SIMD3(1 / squash.squareRoot(), squash, 1 / squash.squareRoot())
        }
    }

    /// A cast: gathered, let go, and home.
    private static func play(
        _ cast: RaidCast, _ bend: inout RaidBend, _ out: inout Standing, _ root: inout RaidPlace, at time: Double, t: Float, build: RaidBuild, live: Float
    ) {
        let (drawn, struck, turn) = four(cast, at: time)
        let form = cast.attack.form, isMirrored = (cast.seed &+ UInt64(turn)) % 2 == 0 && form != .slam && form != .roar
        let most = max(drawn.max(), struck.max())
        bend.ease(to: 1 - most * 0.85)
        bend.add(.drawn(form), drawn, mirrored: isMirrored)
        bend.add(.struck(form), struck, mirrored: isMirrored)
        let holds = drawn[1] * drawn[1]
        bend.add(.chest, 0, 0, 1.1 * sin(t * 53) * holds * live)
        bend.both(.armL, 1.3 * sin(t * 61) * holds * live)
        if form == .roar || form == .breath {
            let shakes = struck[0] * live
            bend.add(.head, 1.8 * sin(t * 71) * shakes, 0, 2.6 * sin(t * 49) * shakes)
            bend.add(.chest, 1.2 * sin(t * 67) * shakes)
        }
        out.shine *= 1 + 1.6 * drawn[0] + 0.8 * struck[0]
        if build == .toy {
            root.y += 0.9 * sin(min(1, drawn[0]) * .pi) * drawn[0]
            bend.add(.root, -14 * drawn[0] + 26 * struck[0])
        }
        if build == .serpent || build == .dragon {
            for (n, bone) in [RaidBone.coil1, .coil2, .coil3, .coil4, .coil5, .coil6].enumerated() {
                bend.add(bone, (-7 - Float(n) * 1.5) * drawn[1] + (n < 3 ? 13 : 5) * struck[1])
            }
        }
        guard cast.attack.trick == .hide, let lands = cast.lands.first else { return }
        let away = ease((time - cast.begins) / 0.7) * (1 - ease((time - lands + 0.42) / 0.34))
        out.hidden = away
        out.slip = max(out.slip, 0.8 * away * (1 - away) * 4)
        root.z -= 1.6 * away
    }

    /// What just hit it, still going through it.
    private static func flinch(_ battle: RaidBattle, _ bend: inout RaidBend, _ out: inout Standing, at time: Double, down: Float) {
        guard !battle.isStill else { return }
        var back: Float = 0, side: Float = 0, light = SIMD4<Float>()
        for strike in battle.strikes where strike.took ?? 0 > 0 && time >= strike.lands && time - strike.lands < 0.5 {
            let age = Float(time - strike.lands), heavy = Float(strike.weight) * (strike.isGreat ? 1.3 : 1)
            let k = sin(min(1, age / 0.05) * .pi / 2) * exp(-age * 10) * heavy
            back += k
            side += k * (strike.from.x > strike.to.x ? 1 : -1)
            let shines = exp(-age * 18) * max(0, heavy - 0.3) * 0.34
            light += SIMD4(strike.tint * shines, shines)
        }
        back = min(1.4, back)
        side = ColosseumFloat.clamp(side, -1.2, 1.2)
        bend.add(.spine, -4 * back, 5 * side, 2.4 * side)
        bend.add(.chest, -6 * back, 6 * side, 2 * side)
        bend.add(.head, 7 * back, -5 * side, 4 * side)
        bend.both(.armL, 4 * back, 0, 5 * back)
        bend.ahead -= 0.012 * back
        guard light.w > 0 else { return }
        out.flash = SIMD4(light.x / light.w, light.y / light.w, light.z / light.w, min(0.13, light.w) * (1 - 0.3 * down))
    }

    /// The way it comes in.
    private static func come(
        _ battle: RaidBattle, _ bend: inout RaidBend, _ out: inout Standing, _ root: inout RaidPlace, _ size: inout Float, _ lean: inout Float, at time: Double, model: Float
    ) {
        if battle.stage == .rising {
            let k = ease((time - battle.since) / max(0.1, battle.until - battle.since))
            bend.ease(to: k)
            bend.add(.broken, Four(repeating: 1 - k))
            out.gone = 0.55 * (1 - ease((time - battle.since) / 1.1))
            let shout = ease((time - battle.until + 1.5) / 0.3) * (1 - ease((time - battle.until + 0.3) / 0.3))
            bend.add(.struck(.roar), Four(repeating: shout))
            return
        }
        guard battle.stage == .entering else { return }
        guard !battle.isWoken else {
            let from = battle.since + battle.breaksIn, beat = battle.breaksIn / RaidBattle.breaks
            let shout = ease((time - from - 1.6 * beat) / 0.3) * (1 - ease((time - from - 4 * beat) / 0.5))
            guard shout > 0 else { return }
            bend.ease(to: 1 - 0.8 * shout)
            bend.add(.struck(.roar), Four(repeating: shout))
            return out.shine *= 1 + 1.4 * shout
        }
        let beat = max(0.2, (battle.until - battle.since) / 11), age = time - battle.since, traits = battle.traits
        guard age > 0 else {
            out.gone = 1.2
            return
        }
        let shout = ease((age - 6.6 * beat) / 0.35) * (1 - ease((age - 9.6 * beat) / 0.5))
        switch traits.entrance {
        case .walks:
            let steps = 6.0, k = ColosseumMath.unit(age / (steps * beat))
            root.z -= 7.5 * Float(1 - k)
            out.hidden = 1 - ease(age / (4 * beat))
            guard k < 1 else { break }
            let phase = Float(age / beat), swing = sin(phase * .pi)
            let lift = max(0, sin(phase.truncatingRemainder(dividingBy: 1) * .pi)) * 0.075
            if Int(phase) % 2 == 0 { bend.feet.x += lift } else { bend.feet.y += lift }
            bend.add(.hips, 0, 7 * swing, 3.4 * swing)
            bend.add(.spine, 4, -8 * swing, -3 * swing)
            bend.add(.armL, 20 * swing)
            bend.add(.armR, -20 * swing)
            bend.up -= 0.020 * abs(cos(phase * .pi))
        case .drops:
            let lands = 4 * beat, k = ColosseumMath.unit((age - lands + 0.42) / 0.42)
            root.y += 11 * Float(1 - k * k)
            out.gone = age < lands - 0.42 ? 1.2 : 0
            let since = age - lands
            if since > 0 {
                let squat = Float(exp(-since * 3.4) * cos(since * 7))
                bend.up -= 0.17 * squat
                bend.add(.spine, 26 * squat)
                bend.add(.chest, 16 * squat)
                bend.both(.armL, -30 * squat, 0, 26 * squat)
            } else {
                bend.both(.armL, -30, 0, 60)
                bend.add(.spine, -10)
            }
        case .rises:
            let k = ease(age / (5.4 * beat))
            root.y -= (1 - k) * traits.tall * 0.22
            out.gone = 1.1 * (1 - k)
            out.slip = 0.4 * (1 - k)
            bend.add(.broken, Four(repeating: (1 - k) * 0.7))
        case .descends:
            let k = ease(age / (6 * beat))
            root.y += (1 - k) * 4.4
            out.gone = 1.1 * (1 - ease(age / (3.4 * beat)))
            bend.add(.struck(.call), Four(repeating: (1 - k) * 0.9))
        }
        guard shout > 0 else { return }
        bend.ease(to: 1 - 0.8 * shout)
        bend.add(.struck(.roar), Four(repeating: shout))
        out.shine *= 1 + 1.4 * shout
    }

    /// The way it goes: thrown back, down on its knees, and burnt away from the top.
    private static func fall(_ battle: RaidBattle, _ bend: inout RaidBend, _ out: inout Standing, _ root: inout RaidPlace, at time: Double) {
        switch battle.stage {
        case .falling:
            let age = time - battle.since, back = ease(age / 0.12) * (1 - ease((age - 0.5) / 0.6))
            let kneels = ease((age - 0.45) / 0.8), isOver = battle.boss != .regression || battle.hasRisen
            bend.ease(to: 1 - max(back, kneels))
            bend.add(.thrown, Four(repeating: back))
            bend.add(.broken, Four(repeating: kneels * 1.15))
            bend.up -= 0.05 * kneels
            root.z -= 0.25 * ease(age / 0.3)
            out.gone = (isOver ? 1.15 : 0.55) * ease((age - 1.0) / 2.1)
            out.shine *= 1 + 2 * back
        case .spoils: out.gone = 1.2
        default: break
        }
    }

    /// How much of it slips sideways, for the ones that are not quite there.
    private static func slip(_ battle: RaidBattle, at time: Double) -> Float {
        let isTorn = battle.boss == .null || battle.boss == .panic || battle.boss == .zeroday
        guard isTorn, !battle.isStill else { return 0 }
        let beat = floor(time * 2.3), on = ColosseumMath.chance(UInt64(max(0, beat)), 77) < 0.10 + 0.10 * Double(battle.phase)
        return on ? Float(0.5 * ColosseumMath.bump(time * 2.3 - beat, 0, 0.6)) : 0
    }
}

extension RaidTurn {
    /// The shortest turn that takes one way to another; both one unit long.
    init(from a: RaidPlace, to b: RaidPlace) {
        let w = 1 + a.dot(b)
        let v = w > 0.0001 ? SIMD4(a.cross(b), w) : SIMD4(1, 0, 0, 0)
        self.init(four: v / (v * v).sum().squareRoot())
    }
}

extension RaidRig {
    /// Puts a foot back where it was carved, `lift` off the ground, and bends the leg between it and the hip
    /// to fit: however low the hips go, nobody's feet go through the floor or leave it.
    func plant(_ side: String, lift: Float, frames: inout [RaidFrame]) {
        guard let thigh = self["thigh" + side], let shin = self["shin" + side], let foot = self["foot" + side] else { return }
        let joints = figure.joints
        let upper = joints[shin].place - joints[thigh].place, lower = joints[foot].place - joints[shin].place
        let hip = frames[thigh].place, a = upper.long, b = lower.long
        var ankle = joints[foot].place + RaidPlace(0, lift, lift * 0.35)
        var way = ankle - hip
        let far = way.long, most = (a + b) * 0.998, least = abs(a - b) * 1.02 + 0.001
        guard far > 0.001, a > 0.001, b > 0.001 else { return }
        let reach = min(max(far, least), most)
        way = way / far
        ankle = hip + way * reach
        let out: Float = joints[thigh].place.x >= 0 ? 0.30 : -0.30
        var knee = RaidPlace(out, 0, 1)
        knee = (knee - way * knee.dot(way)).way
        let along = (a * a + reach * reach - b * b) / (2 * reach), off = max(0, a * a - along * along).squareRoot()
        let bent = hip + way * along + knee * off
        frames[thigh] = RaidFrame(RaidTurn(from: upper / a, to: (bent - hip).way), at: hip)
        frames[shin] = RaidFrame(RaidTurn(from: lower / b, to: (ankle - bent).way), at: bent)
        frames[foot] = RaidFrame(RaidTurn(RaidPlace(1, 0, 0), min(0.6, lift * 2)), at: ankle)
    }
}
