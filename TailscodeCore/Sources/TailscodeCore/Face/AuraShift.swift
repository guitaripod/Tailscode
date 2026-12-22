import Foundation

/// What the prompt box does the moment a level is picked. The agent's face powers up only when a
/// message goes out at the level (`SentEffort`), so the box is where a pick is felt, at once and in
/// the form's own manner. Climbing, streaks of the new form's metal leave the middle of the box's
/// bottom edge both ways and slam together at the top, where the box takes a breath in and the
/// form's bolts crack all the way round it; Super 3 shudders the box on the way up, the god forms
/// race faster, and Super God Blue laps the whole box, crossing at the top and coming home
/// glittering. Falling, the old form's light leaves the top and drains down both sides into the
/// bottom while the box lets its breath out. A step that keeps the form nudges the box. Each is
/// over in about half a second, so a hand sliding along the ladder sees every rung land and the
/// next one replace it.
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
    /// When the breath starts, seconds in: the moment a climb's streaks meet, at once for a fall.
    public let swellAt: Double
    /// The shudder on the way up to the third form.
    public let quake: AuraTransformation.Quake?
    /// Whether the landing form's bolts crack round the ring as the streaks meet.
    public let bursts: Bool

    /// How long the whole shift lasts.
    public var duration: Double {
        max(swellAt + swell.duration, run.map { $0.run + $0.ring } ?? 0, quake?.duration ?? 0)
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
        let landing = AuraTransformation.of(form)?.edge
        let seconds: Double
        switch form {
        case .crimson: seconds = 0.22
        case .towering: seconds = 0.34
        case .azure: seconds = 0.3
        default: seconds = 0.32
        }
        let run = AuraTransformation.EdgeRun(
            run: seconds, reach: form == .azure ? 1 : 0.5, tail: 0.3, metal: look.metal,
            hot: landing?.hot ?? look.bolt, glow: landing?.glow ?? look.boltGlow, ring: 0.3,
            glitters: form == .azure, line: 2.5, glowLine: 9)
        return AuraShift(
            way: .up, form: form, run: run, origin: 0,
            swell: Swell(peak: 1.01 + 0.003 * Double(form.rawValue), duration: 0.38), swellAt: seconds,
            quake: form == .towering ? AuraTransformation.Quake(amplitude: 1.6, duration: seconds, shakes: 7) : nil,
            bursts: true)
    }

    private static func fall(from old: AuraForm, to new: AuraForm) -> AuraShift {
        let run = ComposerAuraLook.of(old).map { look in
            AuraTransformation.EdgeRun(
                run: 0.4, reach: 0.5, tail: 0.42, metal: look.metal, hot: look.bolt, glow: look.boltGlow,
                ring: 0, glitters: false, line: 2, glowLine: 7)
        }
        return AuraShift(
            way: .down, form: new, run: run, origin: 0.5, swell: Swell(peak: 0.988, duration: 0.36),
            swellAt: 0, quake: nil, bursts: false)
    }
}
