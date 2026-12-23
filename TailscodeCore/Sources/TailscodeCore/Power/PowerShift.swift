import Foundation

/// What happens the moment a level is picked. The agent's face powers up only when a message goes
/// out at the level (`SentEffort`), so everything else of the power is here, at once and in the
/// tier's own manner, and the hand takes it at full strength: light racing round the box, the box's
/// breath, its bolts, the window's edge and the window taking the blow. How a climb, a fall and a
/// step within a tier go is the style's (`PowerPickDesign`). Each is over in under a second and the
/// next pick replaces it, so a hand sliding along the ladder always feels the rung it stopped on
/// land.
public struct PowerShift: Sendable, Equatable {
    public enum Way: Sendable, Equatable {
        case up, down, across
    }

    public let way: Way
    /// The tier the box lands in.
    public let tier: PowerTier
    /// The light round the box, walked from ``origin``.
    public internal(set) var run: PowerMoment.EdgeRun?
    /// Where the streaks set out, as a share of the box's edge from the middle of its bottom: there
    /// for a climb, the middle of the top for a fall, until it is told where the level was picked
    /// (`picked(at:)`).
    public private(set) var origin: Double
    /// The box's breath: in on a climb, out on a fall.
    public internal(set) var swell: Swell
    /// When the blow lands, seconds in: the box takes its breath, the bolts crack, the window jolts
    /// and the hand feels it.
    public let swellAt: Double
    /// The box's shudder on the way up.
    public internal(set) var quake: PowerMoment.Quake?
    /// Whether the landing tier's bolts crack round the ring as the blow lands.
    public internal(set) var bursts: Bool
    /// The metal that races round the window's edge with the box's.
    public internal(set) var edge: PowerMoment.EdgeRun?
    /// The window taking the blow.
    public internal(set) var jolt: PowerMoment.Jolt?
    /// Whether the window, the hand and the ear are told of it, which a rung of a charge leaves for
    /// the release.
    public internal(set) var strikes: Bool
    /// What is heard, joined far enough into the tier's own sound for its blow to be heard as this
    /// one lands; nil when the shift makes no sound.
    public internal(set) var sound: PowerSoundCue?
    /// What the hand feels as it was designed, before the person's own strength.
    var touch: [HapticBeat] = []
    /// When the streaks have run their course and the ring takes the new tier's metal. Held on its
    /// own, so a box asked to stay still still times what the hand and the window do.
    public let meets: Double

    init(
        way: Way, tier: PowerTier, run: PowerMoment.EdgeRun?, origin: Double, swell: Swell, swellAt: Double,
        quake: PowerMoment.Quake? = nil, bursts: Bool, edge: PowerMoment.EdgeRun? = nil, jolt: PowerMoment.Jolt? = nil,
        strikes: Bool = false
    ) {
        self.way = way
        self.tier = tier
        self.run = run
        self.origin = origin
        self.swell = swell
        self.swellAt = swellAt
        self.quake = quake
        self.bursts = bursts
        self.edge = edge
        self.jolt = jolt
        self.strikes = strikes
        meets = run?.run ?? 0
    }

    /// Whether there is nothing in it to see, hear or feel.
    var isNothing: Bool {
        run == nil && swell.peak == 1 && quake == nil && !bursts && edge == nil && jolt == nil && sound == nil
            && touch.isEmpty
    }

    /// How long the whole shift lasts.
    public var duration: Double {
        max(swellAt + max(swell.duration, jolt?.duration ?? 0), run?.over ?? 0, edge?.over ?? 0, quake?.duration ?? 0)
    }

    /// The same shift as one rung of a charge being held: the box alone answers it, and the blow
    /// waits for the finger to lift.
    public var gathering: PowerShift {
        var rung = self
        rung.edge = nil
        rung.jolt = nil
        rung.strikes = false
        rung.sound = nil
        rung.touch = []
        return rung
    }

    /// The same shift of a level picked on something standing against the box's edge, `share` of the way
    /// round it: a climb's light sets out from there and a fall's drains into it.
    public func picked(at share: Double) -> PowerShift {
        guard share.isFinite else { return self }
        var moved = self
        let from = way == .down ? share + 0.5 : share
        moved.origin = from - from.rounded(.down)
        return moved
    }

    /// What the hand feels, at the strength the person set for every cue.
    public func beats(strength: Double) -> [HapticBeat] { HapticRecipe.scaled(touch, strength: strength) }

    /// Where the box stands and how big it is `time` seconds into the shift, for a client that
    /// plays the whole shift as one timeline: the shudder's offset in points and the breath's size.
    public func stance(at time: Double) -> (offset: Double, scale: Double) {
        (quake?.offset(at: time) ?? 0, swell.scale(at: time - swellAt))
    }

    public struct Swell: Sendable, Equatable {
        /// The box's size at the height of the breath, 1 being its own.
        public internal(set) var peak: Double
        public let duration: Double

        /// The box's size `time` seconds into the breath: quickly out to the peak, then back a
        /// little past its own size and home, the settle of something with weight.
        public func scale(at time: Double) -> Double {
            guard time > 0, time < duration else { return 1 }
            let share = time / duration
            let lift = peak - 1
            guard share > Self.rise else { return 1 + lift * sin(share / Self.rise * .pi / 2) }
            let settle = (share - Self.rise) / (1 - Self.rise)
            return 1 + lift * cos(settle * 1.5 * .pi) * pow(1 - settle, 1.4)
        }

        static let rise = 0.22
    }
}
