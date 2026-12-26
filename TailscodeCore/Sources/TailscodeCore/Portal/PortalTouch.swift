import Foundation

/// What a hand feels of a portal, timed to what is seen of it. Each is written at full strength and played at
/// the person's own, like every other cue.
public enum PortalTouch {
    /// The words are drawn in, quicker and quicker, and the opening springs open.
    public static func summons(_ temper: PortalTemper) -> [HapticBeat] {
        let blow = PortalSummons.burst
        let drawn = (0..<temper.arms).map { index -> HapticBeat in
            let share = Double(index) / Double(temper.arms)
            return HapticBeat(
                start: blow * (1 - pow(1 - share, 1.8)) * 0.94, intensity: 0.16 + 0.3 * share, sharpness: 0.3 + 0.35 * share,
                floor: 0.3)
        }
        return [HapticBeat(duration: blow, intensity: 0.34, sharpness: 0.08, floor: 0.2)] + drawn + [
            HapticBeat(start: blow, intensity: 0.86, sharpness: 0.42),
            HapticBeat(start: blow + 0.012, duration: 0.24, intensity: 0.4, sharpness: 0.06, floor: 0.2),
        ]
    }

    /// A step of the picture: a tick that grows firmer and clearer the nearer it is to done.
    public static func step(_ progress: Double) -> [HapticBeat] {
        let done = min(max(progress, 0), 1)
        return [HapticBeat(intensity: 0.2 + 0.34 * done, sharpness: 0.2 + 0.45 * done)]
    }

    /// The least time between two steps that are both felt, in seconds: a model that paints a picture in eight
    /// quick steps purrs, and does not rattle.
    public static let stepGap = 0.14

    /// The picture draws itself together, breaks through, and glitters down in its render's own rhythm.
    public static func landing(_ temper: PortalTemper) -> [HapticBeat] {
        let blow = PortalLanding.impact
        var dice = PortalDice(seed: UInt64(temper.place * 4096) &+ UInt64(temper.arms))
        let glitter = (0..<(temper.arms + 2)).map { index -> HapticBeat in
            let share = Double(index) / Double(temper.arms + 2)
            return HapticBeat(
                start: blow + 0.16 + share * 0.62 + dice.roll() * 0.05, intensity: 0.4 * pow(1 - share, 1.2) + 0.1,
                sharpness: 0.62 + 0.25 * dice.roll(), floor: 0.35)
        }
        return [
            HapticBeat(duration: blow * 0.55, intensity: 0.22, sharpness: 0.05, floor: 0.35),
            HapticBeat(start: blow * 0.55, duration: blow * 0.45, intensity: 0.5, sharpness: 0.14, floor: 0.35),
            HapticBeat(start: blow, intensity: 1, sharpness: 0.34),
            HapticBeat(start: blow + 0.028, intensity: 0.7, sharpness: 0.1, floor: 0.4),
            HapticBeat(start: blow + 0.014, duration: 0.34, intensity: 0.46, sharpness: 0.04, floor: 0.2),
        ] + glitter
    }

    /// The light goes out of it.
    public static let failure = [
        HapticBeat(duration: 0.16, intensity: 0.5, sharpness: 0.06),
        HapticBeat(intensity: 0.62, sharpness: 0.24),
        HapticBeat(start: 0.17, duration: 0.2, intensity: 0.3, sharpness: 0.02, floor: 0.25),
        HapticBeat(start: 0.17, intensity: 0.42, sharpness: 0.12, floor: 0.25),
    ]

    /// A finger going through it, felt every `stirReach` points.
    public static func stir(_ speed: Double) -> [HapticBeat] {
        let share = min(max(speed / 1800, 0), 1)
        return [HapticBeat(intensity: 0.14 + 0.24 * share, sharpness: 0.12 + 0.3 * share)]
    }

    public static let stirReach = 26.0
}
