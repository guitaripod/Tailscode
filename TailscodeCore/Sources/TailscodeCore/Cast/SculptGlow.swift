import Foundation

/// What the light in a character with no face is: its colour, and which way it fills the character as its level rises.
struct MarkLight: Sendable, Equatable {
    let tint: FaceRGB
    /// Where in the box the lamp hangs that the light spreads from, for one that is lit from within. One with none has
    /// its light in channels, which fill from the foot up.
    var heart: SIMD2<Float>?

    /// What it burns like where it is hottest: which colour, from what heat on and over how much of it, and how much
    /// of that colour it takes. A channel goes white, a lamp behind paper the colour of a candle.
    var core: (colour: SIMD3<Float>, from: Float, over: Float, share: Float) {
        heart == nil ? (SIMD3(1, 1, 1), 0.80, 0.30, 0.7) : (SIMD3(1, 0.94, 0.80), 0.56, 0.46, 0.85)
    }

    /// How much more the same light covers in a character drawn `pixels` across, as the power its cover is raised to:
    /// channels cover more the smaller they are, because one a third of a pixel wide is otherwise lost in the dark metal
    /// round it.
    func spread(pixels: Double) -> Float { heart == nil ? 1 - 0.55 * Float(min(1, max(0, (160 - pixels) / 112))) : 1 }
}

/// The light in a character that has it where another has a face: how high up it the light has climbed, how strongly
/// it burns, the pulse that runs up through it and whether it warns. Its level is the power the character stands at,
/// so the light says the effort in the sculpture itself, and everything a face would say with its eyes is said with it.
public struct SculptGlow: Sendable, Equatable {
    /// The level the light stands at, none at rest, and between two while it climbs.
    var level: Float = 0
    /// How strongly all of it burns beside its own level's light.
    var power: Float = 1
    /// How much brighter the pulse is than the light it runs through, and how high up it is, in heights of the character.
    var pulse: Float = 0
    var phase: Float = 0
    /// How far its colour has turned to a warning's.
    var alarm: Float = 0

    /// The light of a character nobody has given a level, holding still.
    static let rest = SculptGlow()
    /// The light of one that only stands for a name, on a button or in a list: it says no level, so all of it is lit alike
    /// and well enough to be known by.
    static let shown = SculptGlow(power: 2.1)

    /// How high the light stands at each level, in heights of the character. The highest is past its top, so that all of
    /// it burns.
    private static let tops: [Float] = [0, 0.24, 0.44, 0.64, 0.84, 1.3]
    /// Where every character of a set stands and how tall the tallest is, in the box: a pawn is lit as far up as the
    /// king beside it.
    private static let ground: Float = 23.3, tall: Float = 23
    /// The brightest any of it gets, which a painter's colours have to reach.
    static let most: Float = 1.25

    /// How far from its heart a lantern is lit all through, in units of the box, and how softly the light ends there.
    private static let reach: Float = 17, soft: Float = 0.40

    /// How strongly the light of a character lit from its foot up burns at `y` of the box.
    func strength(at y: Float) -> Float { strength(along: (Self.ground - y) / Self.tall, soft: 0.14, dims: 0.11) }

    /// How strongly it burns at a corner of the box, for one that is lit from its heart outward where it has one.
    func strength(at x: Float, _ y: Float, from heart: SIMD2<Float>?) -> Float {
        guard let heart else { return strength(at: y) }
        let away = SIMD2(x, y) - heart
        return strength(along: (away * away).sum().squareRoot() / Self.reach, soft: Self.soft, dims: 0.06)
    }

    /// How strongly it burns `height` of the way along: up the character, or out from its heart. What its first level
    /// has not reached `dims` by so much, for the lit part to stand out from.
    private func strength(along height: Float, soft: Float, dims: Float) -> Float {
        let held = min(5, max(0, level)), step = min(4, Int(held))
        let top = Self.tops[step] + (Self.tops[step + 1] - Self.tops[step]) * (held - Float(step))
        let low = 0.30 - dims * min(1, held)
        var strength = low
        if held > 0 {
            let climbed = min(1, max(0, (top - height) / soft + 0.5))
            strength += (0.86 + 0.05 * held - low) * climbed * climbed * (3 - 2 * climbed) * min(1, held)
        }
        let away = (height - phase) / 0.24, near = max(0, 1 - away * away)
        return min(Self.most, max(0, (strength + pulse * near * near) * power))
    }

    /// Whether nobody can tell it from `other`.
    func looksLike(_ other: SculptGlow) -> Bool {
        abs(alarm - other.alarm) < 0.03 && stride(from: Float(0), through: 24, by: 4).allSatisfy { abs(strength(at: $0) - other.strength(at: $0)) < 0.02 }
    }

    /// `tint` as this light has it: a warning is red whatever burned there before.
    func colour(of tint: FaceRGB) -> SIMD3<Float> {
        let own = SIMD3(Float(tint.red), Float(tint.green), Float(tint.blue))
        return own + (Self.warning - own) * alarm
    }

    private static let warning = SIMD3<Float>(1, 0.16, 0.10)

    /// The colours it burns in from none of it to the brightest there is, each four bytes with blue first, weighed by
    /// how much they cover: the tint itself, and what its core is in its hottest part. The Colosseum's `fs_cast` and
    /// the sheet's `face_page_fs` say the same.
    func ramp(of light: MarkLight, pixels: Double = .infinity) -> [UInt32] {
        let tint = colour(of: light.tint), core = light.core
        let curve = light.spread(pixels: pixels)
        return (0..<256).map { place in
            let heat = Float(place) / 255 * Self.most, hot = min(1, max(0, (heat - core.from) / core.over)) * core.share, cover = pow(min(1, heat * 1.15), curve)
            let shown = (tint + (core.colour - tint) * hot) * cover * 255
            return UInt32(shown.z.rounded()) | UInt32(shown.y.rounded()) << 8 | UInt32(shown.x.rounded()) << 16 | UInt32((cover * 255).rounded()) << 24
        }
    }
}

extension SculptGlow {
    private struct Dials: FaceDials {
        var power = 1.0, pulse = 0.0, alarm = 0.0
    }

    /// The light as a face in `scene` burns it. At work a pulse runs up it, one after another; a wait has all of it
    /// swell and fade so that it is seen across a room; a finished turn flares, a failed one flickers red, and a sleeper's
    /// is an ember that breathes. One that holds `still` says the same without moving.
    static func of(_ scene: FaceScene, still: Bool = false) -> SculptGlow {
        let t = still ? 0 : scene.t
        let said = scene.mix { pose in Dials.settled(pose, scene: scene, happy: nil) { one($0, scene, t: t, still: still) } }
        let along = (scene.beat * 0.55).truncatingRemainder(dividingBy: 1)
        return SculptGlow(
            level: Float(scene.level), power: Float(said.power), pulse: still ? 0 : Float(said.pulse), phase: Float(along * 1.6 - 0.3), alarm: Float(said.alarm))
    }

    private static func one(_ pose: FacePose, _ scene: FaceScene, t: Double, still: Bool) -> Dials {
        switch pose {
        case .idle: return Dials(power: 1 + 0.06 * sin(2 * .pi * t / 3.5), pulse: 0.05)
        case .thinking: return Dials(power: 1 + 0.04 * sin(2 * .pi * t / 2.4), pulse: 0.22)
        case .working: return Dials(power: 1.04, pulse: 0.36)
        case .waiting: return Dials(power: 1.02 + 0.34 * sin(2 * .pi * t / 1.35), pulse: 0)
        case .done: return Dials(power: 1.16, pulse: 0.40)
        case .error:
            let e = scene.event(5, every: 1.9), shakes = still || e.age > 0.6 ? 0 : 1 - e.age / 0.6
            let isOut = FaceScene.unit(scene.seed, 17, UInt64(bitPattern: Int64(t * 18))) < 0.5
            return Dials(power: 0.92 - (isOut ? 0.72 * shakes : 0), alarm: 1)
        case .asleep: return Dials(power: 0.34 + 0.07 * sin(2 * .pi * t / 4.6))
        }
    }
}
