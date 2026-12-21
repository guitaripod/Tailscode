import Foundation

/// What happens the moment a person raises a chat's power into a form, each told the way its
/// transformation goes on screen: the first is a gold flash and a burst, the second the same blow
/// with lightning crackling off it, the third a long gathering while the ground shakes before it
/// lands, the god form a calm ritual whose crimson light runs round the whole world before it
/// settles, and the blue one the fastest and sharpest of all, light racing all the way round and
/// glittering as it goes. Only a climb transforms: a power let down fades as the face's aura does,
/// and a chat opened at a power it already had is not a transformation either.
public struct AuraTransformation: Sendable, Equatable {
    public let form: AuraForm
    /// When the power lands, in seconds from the start: the prompt box flares, the hand feels the
    /// blow, and the metal running round the edge meets.
    public let impact: Double
    /// When the last of it is gone.
    public let duration: Double
    /// The prompt box shuddering, for the form whose climb shakes the ground.
    public let quake: Quake?
    /// The metal that runs round the window's edge, for the god forms, which change the whole
    /// world they stand in rather than only the fighter.
    public let edge: EdgeRun?

    public struct Quake: Sendable, Equatable {
        /// How far the box moves each way, in points, at the height of the shaking.
        public let amplitude: Double
        public let duration: Double
        /// How many times it goes and comes back.
        public let shakes: Int

        /// Where the box stands `time` seconds in: a shake that builds as the power gathers and
        /// stops dead when it lands.
        public func offset(at time: Double) -> Double {
            guard time > 0, time < duration else { return 0 }
            let share = time / duration
            let envelope = pow(share, 0.7) * (1 - pow(share, 6))
            return amplitude * envelope * sin(share * Double(shakes) * 2 * .pi)
        }
    }

    /// Two streaks of polished metal that leave the middle of the bottom edge in opposite
    /// directions, hug the window's rounded corners and meet: at the top for the god form, back
    /// where they began, having crossed at the top, for the blue one. Where they meet the whole edge
    /// rings and fades.
    public struct EdgeRun: Sendable, Equatable {
        /// Seconds from the bottom to where the streaks meet.
        public let run: Double
        /// How far round each streak goes, as a share of the whole edge: a half meets at the top,
        /// a whole comes home.
        public let reach: Double
        /// How long each streak is, as a share of the whole edge.
        public let tail: Double
        /// The bands of the metal round the edge, dark and light in turn, ending where they began.
        public let metal: [FaceRGB]
        /// The streak's white-hot head.
        public let hot: FaceRGB
        /// The light the streak throws, a wide soft line under it.
        public let glow: FaceRGB
        /// How long the edge rings after the streaks meet.
        public let ring: Double
        /// Whether sparks of light flicker along the streak's path as it passes.
        public let glitters: Bool
        /// How thick the streak's line is, in points, and its glow.
        public let line: Double
        public let glowLine: Double

        /// How far round each streak's head has come `time` seconds in, as a share of the edge:
        /// out of the blocks fast and braking into the meeting, so it lands rather than drifts.
        public func head(at time: Double) -> Double {
            guard time > 0 else { return 0 }
            guard time < run else { return reach }
            let share = time / run
            return reach * (1 - pow(1 - share, 2.6))
        }

        /// The stretch of edge a streak covers `time` seconds in, as shares of the edge from where
        /// it set out: a long tail while it races, drawn in behind the head as it brakes, gone once
        /// it arrives and the edge rings instead.
        public func span(at time: Double) -> (from: Double, to: Double)? {
            guard time > 0, time < run else { return nil }
            let head = head(at: time)
            let closing = min(1, (run - time) / (run * 0.3))
            return (max(0, head - tail * max(0.15, closing)), head)
        }

        /// How brightly the whole edge rings `time` seconds in: a crack of light the moment the
        /// streaks meet that fades over `ring`.
        public func ringing(at time: Double) -> Double {
            let since = time - run
            guard since >= 0, since < ring else { return 0 }
            return pow(1 - since / ring, 1.8)
        }
    }

    /// What a person raising the power from `old` to `new` sets off, or nil when nothing should:
    /// a power let down, held, or raised only to the plain white that stays unlit at rest.
    public static func climb(from old: AuraForm, to new: AuraForm) -> AuraTransformation? {
        guard new > old else { return nil }
        return of(new)
    }

    /// The transformation into `form`, or nil for the plain form, which is no transformation.
    public static func of(_ form: AuraForm) -> AuraTransformation? {
        switch form {
        case .plain:
            return nil
        case .gold:
            return AuraTransformation(form: form, impact: 0.04, duration: 0.6, quake: nil, edge: nil)
        case .charged:
            return AuraTransformation(form: form, impact: 0.04, duration: 0.7, quake: nil, edge: nil)
        case .towering:
            return AuraTransformation(
                form: form, impact: 0.55, duration: 1.1,
                quake: Quake(amplitude: 2.5, duration: 0.55, shakes: 9), edge: nil)
        case .crimson:
            return AuraTransformation(
                form: form, impact: 0.42, duration: 1.1, quake: nil,
                edge: EdgeRun(
                    run: 0.42, reach: 0.5, tail: 0.22,
                    metal: [
                        FaceRGB(0.55, 0.02, 0.16), FaceRGB(1, 0.55, 0.62), FaceRGB(0.78, 0.05, 0.26),
                        FaceRGB(1, 0.86, 0.6), FaceRGB(0.6, 0.03, 0.2), FaceRGB(1, 0.4, 0.5),
                        FaceRGB(0.55, 0.02, 0.16),
                    ],
                    hot: FaceRGB(1, 0.94, 0.9), glow: FaceRGB(0.95, 0.1, 0.35), ring: 0.65,
                    glitters: false, line: 3, glowLine: 12))
        case .azure:
            return AuraTransformation(
                form: form, impact: 0.5, duration: 1.0, quake: nil,
                edge: EdgeRun(
                    run: 0.5, reach: 1, tail: 0.18,
                    metal: [
                        FaceRGB(0.02, 0.22, 0.62), FaceRGB(0.7, 0.92, 1), FaceRGB(0.05, 0.42, 0.95),
                        FaceRGB(1, 1, 1), FaceRGB(0.03, 0.3, 0.78), FaceRGB(0.45, 0.82, 1),
                        FaceRGB(0.02, 0.22, 0.62),
                    ],
                    hot: FaceRGB(1, 1, 1), glow: FaceRGB(0.2, 0.6, 1), ring: 0.45,
                    glitters: true, line: 3, glowLine: 12))
        }
    }

    /// What the hand feels, at the person's strength: `HapticCue.transform`'s weight with this
    /// form's own timing.
    public func beats(strength: Double) -> [HapticBeat] {
        HapticRecipe.scaled(HapticRecipe.transformation(form), strength: strength)
    }

    /// The sparks a glittering run leaves behind its head: when each is struck and where, as a share
    /// of the edge from where the streak set out, each lit for `glintLife` seconds.
    public var sparks: [(born: Double, at: Double)] {
        guard let edge, edge.glitters else { return [] }
        return (0..<18).map { index in
            let born = edge.run * Double(index) / 18
            return (born, max(0, edge.head(at: born) - 0.01 + Self.noise(index) * 0.03))
        }
    }

    public static let glintLife = 0.16

    /// Where the sparks flash `time` seconds in, each with how bright it is, for a client that paints
    /// its own frames.
    public func glints(at time: Double) -> [(at: Double, light: Double)] {
        sparks.compactMap { spark in
            let age = time - spark.born
            guard age >= 0, age < Self.glintLife else { return nil }
            return (spark.at, 1 - age / Self.glintLife)
        }
    }

    private static func noise(_ index: Int) -> Double {
        let x = sin(Double(index) * 12.9898 + 4.1414) * 43758.5453
        return (x - floor(x)) * 2 - 1
    }
}

extension AuraForm {
    /// The name the form goes by where a power is chosen, or nil for the plain one, which is no
    /// form at all.
    public var title: String? {
        switch self {
        case .plain: return nil
        case .gold: return Localized.text("Super 1")
        case .charged: return Localized.text("Super 2")
        case .towering: return Localized.text("Super 3")
        case .crimson: return Localized.text("Super God")
        case .azure: return Localized.text("Super God Blue")
        }
    }
}

/// The aura a prompt box wears at its chat's power: the face's own, worn quietly, as a band of
/// polished metal turning round the box's edge with a glow breathing under it, crackling with
/// lightning at the second and third forms. The plain form wears none.
public struct ComposerAuraLook: Sendable, Equatable {
    /// The bands of the metal round the edge, ending where they began so a turning gradient meets
    /// itself.
    public let metal: [FaceRGB]
    /// How strongly the ring is lit at the height of its breath: a quiet echo of the face's aura,
    /// never a frame louder than the words inside it.
    public let strength: Double
    /// Seconds for one turn of the metal and for one breath of the glow, never a multiple of each
    /// other, so the two never lock into a beat.
    public let turn: Double
    public let breath: Double
    /// The dimmest the breath goes, as a share of `strength`.
    public let floor: Double
    /// Lightning strikes a second along the edge, none for a form without lightning.
    public let strikes: Double

    public static func of(_ form: AuraForm) -> ComposerAuraLook? {
        let gold: [FaceRGB] = [
            FaceRGB(0.72, 0.45, 0.02), FaceRGB(1, 0.86, 0.3), FaceRGB(1, 0.98, 0.78), FaceRGB(0.95, 0.68, 0.06),
            FaceRGB(0.62, 0.38, 0.02), FaceRGB(1, 0.9, 0.45), FaceRGB(0.72, 0.45, 0.02),
        ]
        switch form {
        case .plain:
            return nil
        case .gold:
            return ComposerAuraLook(metal: gold, strength: 0.55, turn: 9, breath: 2.3, floor: 0.6, strikes: 0)
        case .charged:
            return ComposerAuraLook(metal: gold, strength: 0.65, turn: 7, breath: 1.9, floor: 0.6, strikes: 0.9)
        case .towering:
            return ComposerAuraLook(metal: gold, strength: 0.75, turn: 5.5, breath: 1.5, floor: 0.55, strikes: 1.8)
        case .crimson:
            return ComposerAuraLook(
                metal: AuraTransformation.of(.crimson)?.edge?.metal ?? gold, strength: 0.6, turn: 11, breath: 3.1,
                floor: 0.62, strikes: 0)
        case .azure:
            return ComposerAuraLook(
                metal: AuraTransformation.of(.azure)?.edge?.metal ?? gold, strength: 0.85, turn: Ultracode.auraTurnSeconds,
                breath: Ultracode.auraBreathSeconds, floor: Ultracode.auraBreathFloor, strikes: 0)
        }
    }

    /// Where the metal's bands stand and how brightly the ring burns `time` seconds in, read off the
    /// clock for a client that paints its own frames: a lightning strike flashes the ring to full and
    /// back in a few hundredths of a second, twice, the way a bolt flickers.
    public func sample(at time: Double) -> (phase: Double, glow: Double) {
        let phase = (time / turn).truncatingRemainder(dividingBy: 1)
        let breathing = (time / (breath * 2)).truncatingRemainder(dividingBy: 1)
        let eased = 0.5 - 0.5 * cos(breathing * 2 * .pi)
        let glow = strength * (floor + (1 - floor) * eased)
        return (phase < 0 ? phase + 1 : phase, min(1, glow + (1 - glow) * strike(at: time)))
    }

    /// How much of a lightning flash is on the ring `time` seconds in, 0 to 1.
    public func strike(at time: Double) -> Double {
        guard strikes > 0 else { return 0 }
        let slot = 1 / strikes
        let index = Int(Foundation.floor(time / slot))
        let within = time - Double(index) * slot
        let x = sin(Double(index) * 78.233 + 1.7) * 43758.5453
        let at = (x - Foundation.floor(x)) * slot * 0.7
        let since = within - at
        guard since >= 0, since < 0.16 else { return 0 }
        let first = max(0, 1 - abs(since - 0.02) / 0.03)
        let second = max(0, 1 - abs(since - 0.1) / 0.04) * 0.7
        return max(first, second)
    }

    /// The ring's lightning as keyframes over one period of `period` seconds, for a client that
    /// hands the flicker to its compositor: times as shares of the period and the flash at each.
    public func strikeKeys(period: Double) -> [(time: Double, flash: Double)] {
        guard strikes > 0, period > 0 else { return [] }
        let steps = Int(period * 60)
        return (0...steps).map { step in
            let time = period * Double(step) / Double(steps)
            return (Double(step) / Double(steps), strike(at: time))
        }
    }
}

/// The edge of a window or a screen, a rectangle with rounded corners, walked from the middle of
/// its bottom side: the path every streak of an edge run follows on a client that strokes its own
/// lines.
public struct EdgeLoop: Sendable, Equatable {
    public let width: Double
    public let height: Double
    public let radius: Double

    public init(width: Double, height: Double, radius: Double) {
        self.width = width
        self.height = height
        self.radius = max(0, min(radius, min(width, height) / 2))
    }

    /// The whole way round.
    public var perimeter: Double {
        2 * (width - 2 * radius) + 2 * (height - 2 * radius) + 2 * .pi * radius
    }

    /// The point `share` of the way round, clockwise on a screen whose y grows downward, or the
    /// other way when `clockwise` is false.
    public func point(at share: Double, clockwise: Bool = true) -> (x: Double, y: Double) {
        let total = perimeter
        guard total > 0 else { return (width / 2, height) }
        var s = (share - floor(share)) * total
        if !clockwise { s = total - s }
        let r = radius
        let straightW = width - 2 * r, straightH = height - 2 * r
        let arc = .pi * r / 2
        let pieces: [(Double, (Double) -> (Double, Double))] = [
            (straightW / 2, { d in (width / 2 - d, height) }),
            (arc, { d in self.corner(cx: r, cy: height - r, from: .pi / 2, by: d / max(r, 1e-9)) }),
            (straightH, { d in (0, height - r - d) }),
            (arc, { d in self.corner(cx: r, cy: r, from: .pi, by: d / max(r, 1e-9)) }),
            (straightW, { d in (r + d, 0) }),
            (arc, { d in self.corner(cx: width - r, cy: r, from: 1.5 * .pi, by: d / max(r, 1e-9)) }),
            (straightH, { d in (width, r + d) }),
            (arc, { d in self.corner(cx: width - r, cy: height - r, from: 0, by: d / max(r, 1e-9)) }),
            (straightW / 2, { d in (width - r - d, height) }),
        ]
        for (length, place) in pieces {
            if s <= length { return place(s) }
            s -= length
        }
        return (width / 2, height)
    }

    /// The points along the stretch from `from` to `to` (shares of the way round), one every
    /// `step` points of edge, for stroking it as a line.
    public func points(from: Double, to: Double, clockwise: Bool, step: Double = 6) -> [(x: Double, y: Double)] {
        guard to > from else { return [] }
        let count = max(2, Int(((to - from) * perimeter / step).rounded(.up)) + 1)
        return (0..<count).map { index in
            point(at: from + (to - from) * Double(index) / Double(count - 1), clockwise: clockwise)
        }
    }

    private func corner(cx: Double, cy: Double, from angle: Double, by turn: Double) -> (Double, Double) {
        let a = angle + turn
        return (cx + radius * cos(a), cy + radius * sin(a))
    }
}
