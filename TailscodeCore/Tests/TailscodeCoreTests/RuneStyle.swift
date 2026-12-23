import Foundation

@testable import TailscodeCore

/// A second design of power, and the worked example of how one is written: light cut into stone rather
/// than fire. Slow runes circle the agent instead of flames, a line of them is written round the
/// prompt box and the window instead of lightning, a choir and a struck bell are heard instead of a
/// hum, and the agent rises and is named rather than bursting. It shares nothing with the shipped
/// style but the kit both are built from, and it is held to every rule in `PowerStyleTests`, which is
/// the proof that a theme can be exchanged whole, or a module at a time, with no client touched.
///
/// It lives with the tests because it is not offered to anybody. To ship a style like it, move its
/// modules under `Power/Styles` and list it in `PowerStyle.all`.
extension PowerStyle {
    static let runes = PowerStyle(
        id: ID(rawValue: "runes"), words: RuneWords(), aura: RuneAura(), ring: RuneRing(), pick: RunePick(),
        keys: RuneKeys(), moment: RuneMoment(), show: RuneShow(), voice: RuneVoice(), touch: RuneTouch())
}

/// What each tier of the runes is lit in, and the marks they are written with.
enum Rune {
    static func glow(_ tier: PowerTier) -> FaceRGB {
        switch tier {
        case .rest: return FaceRGB(0.72, 0.78, 0.86)
        case .one: return FaceRGB(0.78, 0.88, 1)
        case .two: return FaceRGB(1, 0.72, 0.34)
        case .three: return FaceRGB(1, 0.46, 0.2)
        case .four: return FaceRGB(0.36, 0.86, 0.58)
        case .five: return FaceRGB(0.76, 0.7, 1)
        }
    }

    /// The same colour deep enough to be read as ink on a light canvas.
    static func ink(_ tier: PowerTier) -> FaceRGB {
        glow(tier).mixed(with: FaceRGB(0.08, 0.06, 0.12), 0.55)
    }

    static func hot(_ tier: PowerTier) -> FaceRGB { glow(tier).mixed(with: .white, 0.8) }

    static func metal(_ tier: PowerTier) -> [FaceRGB] {
        let glow = glow(tier), deep = ink(tier)
        return [deep, glow, hot(tier), glow, deep, glow.mixed(with: .white, 0.4), deep]
    }

    /// Six signs of a made-up script, each a few straight cuts in a box one unit wide and two high
    /// about its middle, up being out.
    static let signs: [[[SIMD2<Double>]]] = [
        [[[-0.3, -1], [-0.3, 1], [0.4, 0.4]], [[-0.3, 0.2], [0.4, -0.4]]],
        [[[0, -1], [0, 1]], [[-0.5, 0.3], [0, 0.8], [0.5, 0.3]]],
        [[[-0.4, -1], [-0.4, 1]], [[0.4, -1], [0.4, 1]], [[-0.4, 0.3], [0.4, -0.3]]],
        [[[-0.5, 0], [0, 1], [0.5, 0], [0, -1], [-0.5, 0]]],
        [[[-0.4, 1], [0.4, 0.4], [-0.4, -0.2], [0.4, -1]]],
        [[[0, -1], [0, 1]], [[-0.5, 1], [0.5, 0.2]], [[-0.5, 0.2], [0.5, -0.6]]],
    ]

    static func sign(_ index: Int) -> [[SIMD2<Double>]] { signs[index % signs.count] }

    /// A sign written on a ring or an edge, lit slowly and slower to go out.
    static func mark(_ index: Int, at: Double, born: Double, height: Double, life: Double) -> RingMark {
        RingMark(
            born: born, at: at,
            figure: .lines(sign(index).map { $0.map { SIMD2($0.x * height / 2, $0.y * height / 2) } }),
            flicker: [
                RingMark.Light(since: 0, light: 0), RingMark.Light(since: life * 0.25, light: 1),
                RingMark.Light(since: life * 0.5, light: 0.85), RingMark.Light(since: life, light: 0),
            ])
    }

    /// `count` signs written both ways round an edge as a run of light passes where each one stands.
    static func written(_ count: Int, over run: Double, height: Double, life: Double) -> [RingMark] {
        (0..<count).map { index in
            let share = (Double(index / 2) + 0.5) / Double(count / 2) * 0.5
            return mark(
                index, at: index.isMultiple(of: 2) ? share : 1 - share, born: run * share * 2 * 0.9, height: height, life: life)
        }
    }
}

struct RuneWords: PowerWordsDesign {
    var name: String { "Runes" }
    var detail: String { "Light cut into stone, a choir and a bell" }
    var lettering: PowerLettering { .carved }

    func title(_ tier: PowerTier) -> String? {
        ["Kindled", "Bright", "Ablaze", "Unveiled", "Starlit"].enumerated().first { $0.offset + 1 == tier.rawValue }?.element
    }

    func sound(_ tier: PowerTier) -> String { tier == .rest ? "" : "Voices rising to a struck bell" }
}

/// Signs circling the agent on a slow tilted orbit, far ones behind it and near ones before it, over
/// a quiet pool of light. A higher tier carries more of them, further out.
struct RuneAura: PowerAuraDesign {
    func aura(_ now: PowerAuraInstant) -> FaceAura {
        let lit = (now.tier == .rest ? FaceScene.smooth((now.charge - 0.5) / 0.25) : FaceScene.smooth(now.charge / 0.15)) * now.alpha
        guard lit > 0.01 else { return .none }
        let glow = Rune.glow(now.tier), line = now.dark ? Rune.hot(now.tier) : Rune.ink(now.tier)
        let far = now.body.radius + (2 + light(now.tier).reach * 0.35) * now.reach
        var aura = FaceAura.none
        aura.glows.append(
            FaceGlow(
                x: now.body.cx, y: now.body.cy, radius: min(far + 4, FaceEvolution.reach - 4), color: glow,
                alpha: min(1, 0.4 * lit * min(1.2, now.charge))))
        let count = 4 + now.tier.rawValue
        for index in 0..<count {
            let turn = now.still ? 0.1 : now.rise * 0.09
            let angle = 2 * .pi * (Double(index) / Double(count) + turn)
            let near = sin(angle)
            let light = FaceLight(
                outline: Self.outline(
                    Rune.sign(index), x: now.body.cx + far * cos(angle), y: now.body.cy + far * 0.34 * near,
                    height: 2.6 + 0.6 * near),
                color: line, alpha: min(1, lit * (0.6 + 0.35 * near)))
            if near < 0 { aura.behind.append(light) } else { aura.front.append(light) }
        }
        return aura
    }

    func light(_ tier: PowerTier) -> PowerLight {
        PowerLight(
            glow: Rune.glow(tier), edge: FaceTint(Rune.hot(tier), Rune.ink(tier)), spark: FaceTint(Rune.hot(tier), Rune.ink(tier)),
            reach: 5 + Double(tier.rawValue))
    }

    func fire(_ tier: PowerTier) -> PowerFire? {
        guard tier != .rest else { return nil }
        return PowerFire(
            outer: Rune.glow(tier), core: Rune.hot(tier), alpha: 0.6, isSpiked: false, speed: 0.4, reach: light(tier).reach / 11,
            bolts: 0)
    }

    /// A sign standing upright at a point of the face's box, all its cuts one outline.
    static func outline(_ sign: [[SIMD2<Double>]], x: Double, y: Double, height: Double) -> BrandOutline {
        var pen = FacePen()
        for cut in sign { pen.stroke(cut.map { (x + $0.x * height / 2, y - $0.y * height / 2) }, width: 0.34) }
        return BrandOutline(steps: pen.shapes.flatMap(\.outline.steps))
    }
}

/// A band of stone round the box with signs coming alight along it one at a time.
struct RuneRing: PowerRingDesign {
    func ring(_ tier: PowerTier) -> PowerRing? {
        guard tier != .rest else { return nil }
        let step = Double(tier.rawValue), period = 7.1
        let count = 2 + 2 * tier.rawValue
        return PowerRing(
            metal: Rune.metal(tier), glow: Rune.glow(tier), strength: 0.45 + 0.07 * step, turn: 17 - step, breath: 4.1,
            floor: 0.7, bolt: Rune.hot(tier), boltGlow: Rune.glow(tier),
            crackling: (0..<count).map { index in
                Rune.mark(
                    index, at: (Double(index) * 0.382).truncatingRemainder(dividingBy: 1),
                    born: 0.1 + (period - 1.6) * Double(index) / Double(count), height: 9, life: 1.3)
            },
            period: period, burst: Rune.written(6 + 2 * tier.rawValue, over: 0.06, height: 11, life: 0.28))
    }
}

/// A level picked is written round the box: signs come alight as the light passes them, and the box
/// takes one slow breath where a fall lets the light sink.
struct RunePick: PowerPickDesign {
    func shift(_ pick: PowerPick) -> PowerShift? {
        guard pick.moved || pick.to != pick.from else { return nil }
        guard pick.to != pick.from else {
            return PowerShift(
                way: .across, tier: pick.to, run: nil, origin: 0, swell: PowerShift.Swell(peak: 1.008, duration: 0.3), swellAt: 0,
                bursts: false)
        }
        let isClimb = pick.to > pick.from, seconds = 0.45
        var run = pick.ring(isClimb ? pick.to : pick.from).map { ring in
            PowerMoment.EdgeRun(
                run: seconds, reach: 0.5, tail: 0.5, metal: ring.metal, hot: ring.bolt, glow: ring.boltGlow, ring: 0.3,
                glitters: false, line: 1.5, glowLine: 12)
        }
        if isClimb { run?.marks = Rune.written(12, over: seconds, height: 9, life: 0.45) }
        return PowerShift(
            way: isClimb ? .up : .down, tier: pick.to, run: run, origin: isClimb ? 0 : 0.5,
            swell: PowerShift.Swell(peak: isClimb ? 1.02 : 0.99, duration: 0.42), swellAt: isClimb ? seconds : 0,
            bursts: isClimb, edge: isClimb ? pick.moment?.edge : nil, jolt: isClimb ? pick.moment?.jolt : nil, strikes: true)
    }
}

/// One slow, deep ring of light under the keyboard, and signs coming alight under the keys as it passes.
struct RuneKeys: PowerKeysDesign {
    func backlight(_ tier: PowerTier) -> PowerBacklight? {
        guard tier != .rest else { return nil }
        let step = Double(tier.rawValue), run = 0.8, signs = min(5, 2 + tier.rawValue)
        return PowerBacklight(
            glow: Rune.glow(tier), metal: Rune.metal(tier), strength: 0.5 + 0.08 * step, reach: 0.5 + 0.1 * step,
            wave: PowerBacklight.Wave(
                run: run, depth: 0.6, light: 0.7, spark: Rune.hot(tier), sparkGlow: Rune.glow(tier),
                sparks: (0..<signs).map { sign($0, of: signs, run: run) }))
    }

    private func sign(_ index: Int, of count: Int, run: Double) -> KeySpark {
        let out = 0.2 + 0.4 * Double(index) / Double(count), height = 0.07
        let angle = Double.pi * (0.1 + 0.8 * Double(index) / Double(count - 1))
        let middle = SIMD2(out * cos(angle), out * sin(angle))
        let mark = Rune.mark(index, at: 0, born: 0, height: height, life: 0.4)
        return KeySpark(
            born: PowerBacklight.Wave.passes(out, run: run),
            lines: Rune.sign(index).map { $0.map { middle + SIMD2($0.x * height / 2, -$0.y * height / 2) } },
            flicker: mark.flicker)
    }
}

/// A second of rising, a bell, and a long quiet. From the third tier up the window is written on too.
struct RuneMoment: PowerMomentDesign {
    func moment(_ tier: PowerTier) -> PowerMoment? {
        guard tier != .rest else { return nil }
        return PowerMoment(
            tier: tier, impact: 0.96 + 0.03 * Double(tier.rawValue), duration: 2.4, edge: tier < .three ? nil : Self.edge(tier),
            jolt: tier < .five ? nil : PowerMoment.Jolt(amplitude: 1.5, duration: 0.2, shakes: 2))
    }

    private static func edge(_ tier: PowerTier) -> PowerMoment.EdgeRun {
        var edge = PowerMoment.EdgeRun(
            run: 0.3, reach: 0.5, tail: 0.5, metal: Rune.metal(tier), hot: Rune.hot(tier), glow: Rune.glow(tier), ring: 0.5,
            glitters: false, line: 1.5, glowLine: 14)
        edge.marks = Rune.written(4 * tier.rawValue, over: 0.3, height: 22, life: 0.6)
        return edge
    }
}

/// The agent rises in a shaft of light while a circle is drawn at its feet, stands lit on the stroke
/// of the bell, and comes down again.
struct RuneShow: PowerShowDesign {
    func hero(_ now: PowerShowInstant, x: Double) -> FaceAffine {
        let up = now.hasLanded ? 1 - FaceScene.smooth(now.since / 0.9) : FaceScene.smooth(now.gathered)
        let size = 1 + 0.08 * up + (now.hasLanded ? 0.12 * exp(-now.since / 0.2) : 0) * up
        return FaceAffine.scale(size, size, about: x, 14).then(.move(0, -2.4 * up))
    }

    func flash(_ now: PowerShowInstant, dark: Bool, dimmed: Bool) -> FaceFlash? {
        let alpha = now.hasLanded ? exp(-now.since / 0.35) : pow(now.gathered, 3)
        guard alpha > 0.01 else { return nil }
        return FaceFlash(color: dark ? Rune.hot(now.to) : now.light.glow, alpha: min(1, alpha * (dimmed ? 0.6 : 0.9)))
    }

    func power(_ charge: Double, _ now: PowerShowInstant) -> Double {
        now.hasLanded ? charge + 0.4 * exp(-now.since / 0.6) : charge * (0.6 + 0.4 * now.gathered)
    }

    func heat(_ now: PowerShowInstant) -> Double { now.hasLanded ? exp(-now.since / 0.5) : 2 * now.gathered }

    func hidesSparks(_ now: PowerShowInstant) -> Bool { !now.hasLanded }

    func burst(_ now: PowerShowInstant, body: AuraBody, seed: UInt64, dark: Bool) -> FaceAura {
        let lit = now.hasLanded ? exp(-now.since / 0.4) : now.gathered
        guard lit > 0.01 else { return .none }
        let line = dark ? Rune.hot(now.to) : now.light.edge.light, glow = now.light.glow
        let room = FaceEvolution.reach - ShowLight.off(body) - 1
        var aura = FaceAura.none
        aura.glows.append(
            FaceGlow(x: body.cx, y: body.cy, radius: min(room, body.radius * (1.2 + 0.6 * lit)), color: glow, alpha: 0.6 * lit))
        aura.behind.append(ShowLight.column(body, width: body.radius * (0.4 + lit), color: glow, alpha: 0.35 * lit))
        let feet = body.cy + body.radius * 0.7, below = feet - 12
        let widest = max(1, (max(1, pow(FaceEvolution.reach - 1, 2) - below * below)).squareRoot() - abs(body.cx - 12))
        let round = min(widest, body.radius * 1.5) * (now.hasLanded ? 1 : FaceScene.smooth(now.gathered * 1.6))
        guard round > 0.5 else { return aura }
        aura.behind.append(
            ShowLight.ellipse(body.cx, feet, round, round * 0.3, from: .pi, to: 2 * .pi, width: 0.4, color: line, alpha: 0.7 * lit))
        aura.front.append(
            ShowLight.ellipse(body.cx, feet, round, round * 0.3, from: 0, to: .pi, width: 0.5, color: line, alpha: 0.9 * lit))
        return aura
    }

    func shout(since: Double) -> (alpha: Double, scale: Double) {
        since < 0 ? (0, 0.94) : (min(1, since / 0.18), 0.94 + 0.06 * FaceScene.smooth(since / 0.5))
    }
}

/// Voices rising out of nothing and a bell struck on the blow, in a chord of its own for every tier.
struct RuneVoice: PowerVoiceDesign {
    func clip(_ move: PowerMoment, sampleRate: Int) -> PowerClip {
        let root = [55, 49, 55, 43.65, 58.27, 65.41][move.tier.rawValue]
        var mix = SoundMix(move, sampleRate: sampleRate, seed: 0x7EA1 &+ UInt64(move.tier.rawValue))
        mix.choir(root: root, from: 0.02, to: move.duration)
        if let edge = move.edge { mix.whoosh(edge) }
        mix.boom(decay: 0.6)
        mix.bell(root * 8, at: move.impact)
        mix.chord(root: root, [0, 7, 14, 15, 19], bright: 2600)
        return mix.finish(peak: 0.86)
    }
}

/// A slow swell under the thumb and one deep stroke, with the bell's own hum after it.
struct RuneTouch: PowerTouchDesign {
    func landing(_ tier: PowerTier, at impact: Double) -> [HapticBeat] {
        guard tier != .rest else { return [] }
        let swell = impact > 0.1 ? [HapticBeat(duration: impact - 0.03, intensity: 0.3, sharpness: 0.05, floor: 0.2)] : []
        return swell + [
            HapticBeat(start: impact, intensity: 1, sharpness: 0.3),
            HapticBeat(start: impact + 0.02, duration: 0.25, intensity: 0.4, sharpness: 0.05, floor: 0.2),
        ]
    }

    func picked(_ shift: PowerShift) -> [HapticBeat] {
        switch shift.way {
        case .across: return []
        case .up: return landing(shift.tier, at: shift.swellAt)
        case .down: return [HapticBeat(intensity: 0.4, sharpness: 0.1)]
        }
    }
}
