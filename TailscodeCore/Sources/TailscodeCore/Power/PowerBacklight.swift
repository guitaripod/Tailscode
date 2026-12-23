import Foundation

/// The light a level burns with on the keyboard it was chosen on: a pool of it spreading from the
/// level's key under every other key, the metal round that key, and the wave a blow sends out from it
/// under the whole keyboard. The pool holds still for as long as nothing happens, since a person types
/// over it. Only a level picked and a message sent move it, each for under a second, and the wave is a
/// band that passes: the keyboard is never lit up whole.
///
/// Every distance is a share of the keyboard's width, so one drawing fits a phone and a tablet.
public struct PowerBacklight: Sendable, Equatable {
    /// The light itself.
    public let glow: FaceRGB
    /// The metal round the lit key, ending where it began so it closes on itself.
    public let metal: [FaceRGB]
    /// How strongly the pool burns under its own key.
    public internal(set) var strength: Double
    /// How far from its key the pool spreads before it is gone.
    public internal(set) var reach: Double
    public internal(set) var wave: Wave

    init(glow: FaceRGB, metal: [FaceRGB], strength: Double, reach: Double, wave: Wave) {
        self.glow = glow
        self.metal = metal
        self.strength = strength
        self.reach = reach
        self.wave = wave
    }

    /// The light where it is hottest and still has its colour, at a wave's front, since a front of white
    /// reads as fog through a keyboard's glass; and a key the instant it is struck.
    public var hot: FaceRGB { glow.mixed(with: .white, 0.22) }
    public var struck: FaceRGB { glow.mixed(with: .white, 0.6) }

    /// How the pool dies away from its key outward: how far out each stop is, as a share of its reach,
    /// and how much of its strength is left there.
    public static let falloff: [(at: Double, light: Double)] = [(0, 1), (0.22, 0.62), (0.5, 0.26), (0.78, 0.07), (1, 0)]

    /// How long the pool takes to settle after the blow.
    public static let settle = 0.5

    /// The pool `time` seconds after a level was let go whose blow lands `lands` seconds in, as shares
    /// of how far it reaches and how strongly it burns at rest: drawn in under its key while the power
    /// gathers, thrown wide on the blow, and home again.
    public static func swell(at time: Double, lands: Double) -> (reach: Double, light: Double) {
        guard time > 0, time < lands + settle else { return (1, 1) }
        guard time >= lands else {
            let gathered = pow(time / lands, 1.6)
            return (1 - 0.55 * gathered, 1 + 0.25 * gathered)
        }
        let since = time - lands, attack = 0.05
        let from = lands > 0 ? (reach: 0.45, light: 1.25) : (reach: 1, light: 1)
        guard since >= attack else {
            let share = since / attack
            return (from.reach + (1.4 - from.reach) * share, from.light + (1.6 - from.light) * share)
        }
        let left = pow(1 - (since - attack) / (settle - attack), 2)
        return (1 + 0.4 * left, 1 + 0.6 * left)
    }

    /// The light a blow sends out from the key it lands on: rings of it, one after another, and what
    /// they strike under the keys as they pass.
    public struct Wave: Sendable, Equatable {
        /// Seconds a ring takes to the end of its way.
        public let run: Double
        /// How deep a ring is from its front to its tail, as a share of its whole way.
        public let depth: Double
        /// How strongly a ring is lit at its front.
        public internal(set) var light: Double
        /// When each ring sets out, in seconds from the blow.
        public let rings: [Double]
        /// The line of what is struck under the keys, and the light it throws.
        public let spark: FaceRGB
        public let sparkGlow: FaceRGB
        public internal(set) var sparks: [KeySpark]

        init(
            run: Double, depth: Double, light: Double, rings: [Double] = [0], spark: FaceRGB = .white, sparkGlow: FaceRGB = .white,
            sparks: [KeySpark] = []
        ) {
            self.run = run
            self.depth = depth
            self.light = light
            self.rings = rings
            self.spark = spark
            self.sparkGlow = sparkGlow
            self.sparks = sparks
        }

        /// How far a ring goes: past the far corner of a phone's keyboard from the key nearest the other.
        public static let way = 1.3

        /// How far out a ring's front is `time` seconds after it set out, and how strongly it is lit
        /// there: away at once, slowing as it spreads, and gone where it ends.
        public func front(at time: Double) -> (out: Double, light: Double) {
            guard time > 0, time < run else { return (time <= 0 ? 0 : Wave.way, 0) }
            let share = time / run
            let fading = max(0, (share - 0.35) / 0.65)
            return (Wave.way * (1 - pow(1 - share, 2)), light * (1 - fading * fading * (3 - 2 * fading)))
        }

        /// When a ring that set out on the blow passes a place `out` from the key.
        static func passes(_ out: Double, run: Double) -> Double {
            run * (1 - max(0, 1 - out / way).squareRoot())
        }

        /// When the last of it has gone, counted from the blow.
        public var over: Double { max((rings.max() ?? 0) + run, sparks.map { $0.born + $0.life }.max() ?? 0) }

        /// The line and the light of what is struck under the keys of a keyboard that is `dark` or not.
        public func ink(dark: Bool) -> (line: FaceRGB, light: FaceRGB) { RingMark.ink(line: spark, light: sparkGlow, dark: dark) }
    }
}

/// Light struck under the keys as a wave passes, for a moment and where it stands: lightning running
/// out from the key the blow landed on, a point that glitters, or whatever figure a design draws.
public struct KeySpark: Sendable, Equatable {
    /// When it is struck, in seconds from the blow.
    public let born: Double
    /// Its lines, each point so far right of the key and so far below it, as shares of the keyboard's
    /// width. A line of one point is a point of light.
    public let lines: [[SIMD2<Double>]]
    /// How lit it is from the moment it is struck, ending dark.
    let flicker: [RingMark.Light]

    /// How long it is alight.
    public var life: Double { flicker.last?.since ?? 0 }

    /// Its flicker as keyframes over `period` seconds from the blow, dark before it and after.
    public func keys(period: Double) -> [(time: Double, light: Double)] {
        RingMark.keys(flicker, born: born, period: period)
    }
}

/// A level chosen on the keyboard, as the keyboard answers it. The agent stays lifted off its key while
/// its power gathers and comes down on it with the blow everything else takes (`PowerShift.swellAt`),
/// and its light breaks over the other keys from there.
public struct PowerPress: Sendable, Equatable {
    public let way: PowerShift.Way
    /// The tier it lands in.
    public let tier: PowerTier
    /// When the agent lands, in seconds from the finger letting go.
    public let lands: Double
    /// The agent shuddering over its key while the power gathers.
    public let quake: PowerMoment.Quake?
    /// The deck thrown down with the window.
    public let jolt: PowerMoment.Jolt?
    /// Whether the blow sends its light out under the keys, which only a climb does.
    public let breaks: Bool

    /// The same level as one rung of a charge being held: the agent only takes its key, and the blow
    /// waits for the finger to lift.
    public var gathering: PowerPress { .step(to: tier) }

    /// The agent going to its key without a blow, for a level nobody picked on the keyboard or anywhere
    /// else: a chat that changed its model, or a finger let go where the agent already stood. One let go while
    /// the blow of a level taken under it has yet to land comes down on it, `lands` seconds from now.
    public static func step(to tier: PowerTier, lands: Double = 0) -> PowerPress {
        PowerPress(way: .across, tier: tier, lands: lands, quake: nil, jolt: nil, breaks: false)
    }

    /// When the last of it is still, under a light that is `light`'s.
    public func duration(_ light: PowerBacklight?) -> Double {
        lands + max(PowerBacklight.settle, breaks ? light?.wave.over ?? 0 : 0, jolt?.duration ?? 0)
    }
}
