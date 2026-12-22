import Foundation

/// What happens the moment a message goes out at a higher power than the chat's last: when the power
/// lands, how long the whole of it takes, and what the box, the window's edge and the window itself
/// go through on the way. This is only the timeline. The face's show, the sound and the hand's beats
/// are other modules' (`PowerStyle`) and all are timed to it, so whoever designed them the blow is
/// seen, heard and felt on one frame. Only a climb transforms: a power let down fades as the face's
/// light does, and a chat opened at a power it already had is no transformation either.
public struct PowerMoment: Sendable, Equatable {
    /// The tier it climbs to.
    public let tier: PowerTier
    /// When the power lands, in seconds from the start: the face bursts into its new form, the
    /// prompt box flares, the hand feels the blow, and the metal running round the edge meets.
    public let impact: Double
    /// When the last of it is gone, the new form settled and the face back in its place.
    public let duration: Double
    /// The prompt box shuddering, for a climb that shakes the ground.
    public internal(set) var quake: Quake?
    /// The metal that runs round the window's edge, for the tiers that change the whole world they
    /// stand in rather than only the agent.
    public internal(set) var edge: EdgeRun?
    /// The window taking the blow on the impact, for the tiers strong enough to be felt by the
    /// whole world around the box.
    public internal(set) var jolt: Jolt?
    /// Whether the agent's face is lifted out of the chat's bar to go through its show, and the
    /// prompt box throws its ring's marks with it.
    public internal(set) var lifts = true
    /// What is heard, or nil when nothing is.
    public internal(set) var sound: PowerSoundCue?
    /// What the hand feels as it was designed, before the person's own strength.
    var touch: [HapticBeat] = []

    init(tier: PowerTier, impact: Double, duration: Double, quake: Quake? = nil, edge: EdgeRun? = nil, jolt: Jolt? = nil) {
        self.tier = tier
        self.impact = impact
        self.duration = duration
        self.quake = quake
        self.edge = edge
        self.jolt = jolt
    }

    /// Whether there is nothing in it to see, hear or feel.
    var isNothing: Bool { !lifts && quake == nil && edge == nil && jolt == nil && sound == nil && touch.isEmpty }

    /// When the metal leaves the bottom of the edge, so it races round in its own short run and
    /// meets on the impact rather than crawling through the whole gather.
    public var edgeStart: Double { impact - (edge?.run ?? 0) }

    /// What the hand feels, at the strength the person set for every cue.
    public func beats(strength: Double) -> [HapticBeat] { HapticRecipe.scaled(touch, strength: strength) }

    /// One sharp knock, measured from the impact: the window is thrown down, rebounds once and is
    /// still again before the eye has finished taking it in.
    public struct Jolt: Sendable, Equatable {
        /// How far the window is thrown at the hardest, in points.
        public internal(set) var amplitude: Double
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
        public internal(set) var amplitude: Double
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
    /// directions, hug the window's rounded corners and meet: at the top, or back where they began,
    /// having crossed there. Where they meet the whole edge rings and fades.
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
        public internal(set) var line: Double
        public internal(set) var glowLine: Double
        /// How strongly the whole of it shows.
        public internal(set) var light = 1.0
        /// What the streaks leave written along the edge as they pass, each a share of the way round
        /// from where they set out and counted from when they leave, lit in the run's own light.
        public internal(set) var marks: [RingMark] = []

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

        /// When the last of it has gone out, counted from when the streaks leave.
        public var over: Double { max(run + ring, marks.map { $0.born + $0.life }.max() ?? 0) }

        /// A mark's line and the light round it, on a canvas that is `dark` or not.
        public func markInk(dark: Bool) -> (line: FaceRGB, light: FaceRGB) {
            RingMark.ink(line: hot, light: glow, dark: dark)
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
                guard age >= 0, age < PowerMoment.glintLife else { return nil }
                return (spark.at, 1 - age / PowerMoment.glintLife)
            }
        }

        private static func noise(_ index: Int) -> Double {
            let x = sin(Double(index) * 12.9898 + 4.1414) * 43758.5453
            return (x - floor(x)) * 2 - 1
        }
    }

    /// The sparks a glittering run leaves behind its head (`EdgeRun.sparks`).
    public var sparks: [(born: Double, at: Double)] { edge?.sparks ?? [] }

    public static let glintLife = 0.16

    /// Where the sparks flash `time` seconds in, each with how bright it is, for a client that paints
    /// its own frames.
    public func glints(at time: Double) -> [(at: Double, light: Double)] { edge?.glints(at: time) ?? [] }
}
