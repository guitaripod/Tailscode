import Foundation

/// What happens the moment a person raises a chat's power into a form, each told the way its
/// transformation goes on screen: a charge of about a second the agent's face swells and shakes
/// through, the blow it bursts apart and back out of, and a long blaze after it while the new form
/// settles in. The first lands as a burst of gold sparks,
/// the second the same blow with lightning crackling off it, the third after a long gathering
/// while the ground shakes, the god form as crimson light slamming round to the top of the world in
/// a quarter of a second, and the blue one the sharpest of all, light racing all the way round and
/// glittering as it goes. Every form from the third up lands as a blow the whole window takes.
/// Only a climb transforms: a power let down fades as the face's aura does, and a chat opened at a
/// power it already had is not a transformation either.
public struct AuraTransformation: Sendable, Equatable {
    public let form: AuraForm
    /// When the power lands, in seconds from the start: the face bursts into its new form, the
    /// prompt box flares, the hand feels the blow, and the metal running round the edge meets.
    public let impact: Double
    /// When the last of it is gone, the new form settled and the face back in its place.
    public let duration: Double
    /// The prompt box shuddering, for the form whose climb shakes the ground.
    public let quake: Quake?
    /// The metal that runs round the window's edge, for the god forms, which change the whole
    /// world they stand in rather than only the fighter.
    public let edge: EdgeRun?
    /// The window taking the blow on the impact, for the forms strong enough to be felt by the
    /// whole world around the box.
    public let jolt: Jolt?

    /// When the metal leaves the bottom of the edge, so it races round in its own short run and
    /// meets on the impact rather than crawling through the whole gather.
    public var edgeStart: Double { impact - (edge?.run ?? 0) }

    /// One sharp knock, measured from the impact: the window is thrown down, rebounds once and is
    /// still again before the eye has finished taking it in.
    public struct Jolt: Sendable, Equatable {
        /// How far the window is thrown at the hardest, in points.
        public let amplitude: Double
        public let duration: Double
        /// How many times it swings before it settles.
        public let shakes: Double

        /// Where the window stands `time` seconds after the impact: thrown at once, dying away.
        public func offset(since time: Double) -> Double {
            guard time > 0, time < duration else { return 0 }
            let share = time / duration
            return amplitude * pow(1 - share, 2) * sin(share * shakes * 2 * .pi)
        }
    }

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
        /// already moving when it leaves and still gathering speed when the two meet, so they hit
        /// rather than arrive.
        public func head(at time: Double) -> Double {
            guard time > 0 else { return 0 }
            guard time < run else { return reach }
            let share = time / run
            return reach * (0.45 * share + 0.55 * share * share)
        }

        /// The stretch of edge a streak covers `time` seconds in, as shares of the edge from where
        /// it set out: its whole tail behind it right up to the meeting, gone the instant it lands
        /// and the edge rings instead.
        public func span(at time: Double) -> (from: Double, to: Double)? {
            guard time > 0, time < run else { return nil }
            let head = head(at: time)
            return (max(0, head - tail), head)
        }

        /// How brightly the whole edge rings `time` seconds in: a crack of light the moment the
        /// streaks meet that fades over `ring`.
        public func ringing(at time: Double) -> Double {
            let since = time - run
            guard since >= 0, since < ring else { return 0 }
            return pow(1 - since / ring, 1.8)
        }

        /// The sparks a glittering run leaves behind its head: when each is struck and where, as a
        /// share of the edge from where the streak set out, each lit for `glintLife` seconds.
        public var sparks: [(born: Double, at: Double)] {
            guard glitters else { return [] }
            return (0..<18).map { index in
                let born = run * Double(index) / 18
                return (born, max(0, head(at: born) - 0.01 + Self.noise(index) * 0.03))
            }
        }

        /// Where the sparks flash `time` seconds in, each with how bright it is.
        public func glints(at time: Double) -> [(at: Double, light: Double)] {
            sparks.compactMap { spark in
                let age = time - spark.born
                guard age >= 0, age < AuraTransformation.glintLife else { return nil }
                return (spark.at, 1 - age / AuraTransformation.glintLife)
            }
        }

        private static func noise(_ index: Int) -> Double {
            let x = sin(Double(index) * 12.9898 + 4.1414) * 43758.5453
            return (x - floor(x)) * 2 - 1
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
            return AuraTransformation(form: form, impact: 0.85, duration: 2.2, quake: nil, edge: nil, jolt: nil)
        case .charged:
            return AuraTransformation(form: form, impact: 0.9, duration: 2.3, quake: nil, edge: nil, jolt: nil)
        case .towering:
            return AuraTransformation(
                form: form, impact: 1.1, duration: 2.5,
                quake: Quake(amplitude: 2.5, duration: 1.1, shakes: 18), edge: nil,
                jolt: Jolt(amplitude: 2, duration: 0.18, shakes: 2.5))
        case .crimson:
            return AuraTransformation(
                form: form, impact: 0.95, duration: 2.4, quake: nil,
                edge: EdgeRun(
                    run: 0.24, reach: 0.5, tail: 0.26,
                    metal: [
                        FaceRGB(0.55, 0.02, 0.16), FaceRGB(1, 0.55, 0.62), FaceRGB(0.78, 0.05, 0.26),
                        FaceRGB(1, 0.86, 0.6), FaceRGB(0.6, 0.03, 0.2), FaceRGB(1, 0.4, 0.5),
                        FaceRGB(0.55, 0.02, 0.16),
                    ],
                    hot: FaceRGB(1, 0.94, 0.9), glow: FaceRGB(0.95, 0.1, 0.35), ring: 0.4,
                    glitters: false, line: 3, glowLine: 12),
                jolt: Jolt(amplitude: 3, duration: 0.2, shakes: 2.5))
        case .azure:
            return AuraTransformation(
                form: form, impact: 1.0, duration: 2.5, quake: nil,
                edge: EdgeRun(
                    run: 0.3, reach: 1, tail: 0.22,
                    metal: [
                        FaceRGB(0.02, 0.22, 0.62), FaceRGB(0.7, 0.92, 1), FaceRGB(0.05, 0.42, 0.95),
                        FaceRGB(1, 1, 1), FaceRGB(0.03, 0.3, 0.78), FaceRGB(0.45, 0.82, 1),
                        FaceRGB(0.02, 0.22, 0.62),
                    ],
                    hot: FaceRGB(1, 1, 1), glow: FaceRGB(0.2, 0.6, 1), ring: 0.35,
                    glitters: true, line: 3, glowLine: 12),
                jolt: Jolt(amplitude: 3.5, duration: 0.18, shakes: 3))
        }
    }

    /// What the hand feels, at the person's strength: `HapticCue.transform`'s weight with this
    /// form's own timing.
    public func beats(strength: Double) -> [HapticBeat] {
        HapticRecipe.scaled(HapticRecipe.transformation(form), strength: strength)
    }

    /// The sparks a glittering run leaves behind its head (`EdgeRun.sparks`).
    public var sparks: [(born: Double, at: Double)] { edge?.sparks ?? [] }

    public static let glintLife = 0.16

    /// Where the sparks flash `time` seconds in, each with how bright it is, for a client that paints
    /// its own frames.
    public func glints(at time: Double) -> [(at: Double, light: Double)] { edge?.glints(at: time) ?? [] }

}

extension AuraForm {
    /// The colours the form's name is called out in when a transformation lands in it: the name in
    /// the form's own light, deep enough to read on a light canvas, and the glow it throws.
    public func callout(dark: Bool) -> (ink: FaceRGB, glow: FaceRGB) {
        let look = AuraLook.of(self)
        return (dark ? look.glow.mixed(with: .white, 0.35) : look.edge.light, look.glow)
    }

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

    /// The way out of the edge `share` of the way round, one point long: down at the middle of the
    /// bottom, left up the left side, whichever way the walk goes.
    public func outward(at share: Double) -> (x: Double, y: Double) {
        let total = perimeter
        guard total > 0 else { return (0, 1) }
        let step = 0.5 / total
        let before = point(at: share - step), after = point(at: share + step)
        let dx = after.x - before.x, dy = after.y - before.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 1e-9 else { return (0, 1) }
        return (dy / length, -dx / length)
    }

    private func corner(cx: Double, cy: Double, from angle: Double, by turn: Double) -> (Double, Double) {
        let a = angle + turn
        return (cx + radius * cos(a), cy + radius * sin(a))
    }
}
