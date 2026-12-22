import Foundation

/// What happens the moment a level is picked. The agent's face powers up only when a message goes
/// out at the level (`SentEffort`), so everything else of the power is here, at once and in the
/// form's own manner, and the hand takes it at full strength. Climbing, streaks of the new form's
/// metal leave the middle of the box's bottom edge both ways and slam together at the top. Super 1
/// and 2 crack under the finger the instant they are picked and the streaks race out of the blow;
/// Super 3 gathers for half a second, the ground shaking, and then lands; the god forms race round
/// the window's edge as they race round the box, Super God Blue lapping both and coming home
/// glittering. From Super 3 up the whole window takes the blow. Falling, the old form's light
/// leaves the top and drains down both sides into the bottom while the box lets its breath out. A
/// step that keeps the form nudges the box. Each is over in under a second and the next pick
/// replaces it, so a hand sliding along the ladder always feels the rung it stopped on land.
public struct AuraShift: Sendable, Equatable {
    public enum Way: Sendable, Equatable {
        case up, down, across
    }

    public let way: Way
    /// The form the box lands in.
    public let form: AuraForm
    /// The light round the box, walked from ``origin``.
    public let run: AuraTransformation.EdgeRun?
    /// Where the streaks set out, as a share of the box's edge from the middle of its bottom: there
    /// for a climb, the middle of the top for a fall.
    public let origin: Double
    /// The box's breath: in on a climb, out on a fall.
    public let swell: Swell
    /// When the blow lands, seconds in: the box takes its breath, the bolts crack, the window jolts
    /// and the hand feels it. At once for Super 1, Super 2 and a fall, as the streaks meet for the
    /// rest.
    public let swellAt: Double
    /// The shudder on the way up to the third form.
    public let quake: AuraTransformation.Quake?
    /// Whether the landing form's bolts crack round the ring as the blow lands.
    public let bursts: Bool
    /// The metal that races round the window's edge with the box's, for the god forms.
    public private(set) var edge: AuraTransformation.EdgeRun?
    /// The window taking the blow, from the third form up.
    public private(set) var jolt: AuraTransformation.Jolt?
    /// Whether the hand feels it and the ear hears it, which a rung of a charge leaves for the
    /// release.
    public private(set) var strikes = false

    /// When the streaks have run their course and the ring takes the new form's metal.
    public var meets: Double { run?.run ?? 0 }

    /// How long the whole shift lasts.
    public var duration: Double {
        max(
            swellAt + max(swell.duration, jolt?.duration ?? 0), run.map { $0.run + $0.ring } ?? 0,
            edge.map { $0.run + $0.ring } ?? 0, quake?.duration ?? 0)
    }

    /// The same shift as one rung of a charge being held: the box alone answers it, and the blow
    /// waits for the finger to lift.
    public var gathering: AuraShift {
        var rung = self
        rung.edge = nil
        rung.jolt = nil
        rung.strikes = false
        return rung
    }

    /// What the hand feels, at the person's strength.
    public func beats(strength: Double) -> [HapticBeat] {
        strikes ? HapticRecipe.scaled(HapticRecipe.shift(self), strength: strength) : []
    }

    /// How far into the form's own sound to start so its blow is heard as this one lands, a moment
    /// early to give a player time to open; nil when the shift makes no sound.
    public var soundStart: Double? {
        guard strikes, way == .up, let move = AuraTransformation.of(form) else { return nil }
        return max(0, move.impact - swellAt - 0.04)
    }

    /// Where the box stands and how big it is `time` seconds into the shift, for a client that
    /// plays the whole shift as one timeline: the shudder's offset in points and the breath's size.
    public func stance(at time: Double) -> (offset: Double, scale: Double) {
        (quake?.offset(at: time) ?? 0, swell.scale(at: time - swellAt))
    }

    public struct Swell: Sendable, Equatable {
        /// The box's size at the height of the breath, 1 being its own.
        public let peak: Double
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

    /// What a pick from `old` to `new` sets off: a climb, a fall, a nudge when `moved` says the
    /// level changed within one form, or nil when nothing changed.
    public static func between(_ old: AuraForm, _ new: AuraForm, moved: Bool) -> AuraShift? {
        if new > old { return climb(to: new) }
        if new < old { return fall(from: old, to: new) }
        guard moved else { return nil }
        return AuraShift(
            way: .across, form: new, run: nil, origin: 0,
            swell: Swell(peak: new == .plain ? 1.008 : 1.012, duration: 0.24), swellAt: 0, quake: nil,
            bursts: false)
    }

    private static func climb(to form: AuraForm) -> AuraShift? {
        guard let look = ComposerAuraLook.of(form) else { return nil }
        let move = AuraTransformation.of(form)
        let landing = move?.edge
        let strikesAtOnce = form < .towering
        let seconds = landing?.run ?? (strikesAtOnce ? 0.3 : 0.55)
        let run = AuraTransformation.EdgeRun(
            run: seconds, reach: form == .azure ? 1 : 0.5, tail: 0.3, metal: look.metal,
            hot: landing?.hot ?? look.bolt, glow: landing?.glow ?? look.boltGlow, ring: 0.3,
            glitters: form == .azure, line: 2.5, glowLine: 9)
        return AuraShift(
            way: .up, form: form, run: run, origin: 0,
            swell: Swell(peak: 1.016 + 0.005 * Double(form.rawValue), duration: 0.38),
            swellAt: strikesAtOnce ? 0 : seconds,
            quake: move?.quake.map { AuraTransformation.Quake(amplitude: $0.amplitude, duration: seconds, shakes: 9) },
            bursts: true, edge: landing, jolt: move?.jolt, strikes: true)
    }

    private static func fall(from old: AuraForm, to new: AuraForm) -> AuraShift {
        let run = ComposerAuraLook.of(old).map { look in
            AuraTransformation.EdgeRun(
                run: 0.4, reach: 0.5, tail: 0.42, metal: look.metal, hot: look.bolt, glow: look.boltGlow,
                ring: 0, glitters: false, line: 2, glowLine: 7)
        }
        return AuraShift(
            way: .down, form: new, run: run, origin: 0.5, swell: Swell(peak: 0.988, duration: 0.36),
            swellAt: 0, quake: nil, bursts: false, strikes: true)
    }
}
