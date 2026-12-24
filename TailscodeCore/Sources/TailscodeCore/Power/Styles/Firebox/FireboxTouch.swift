import Foundation

/// Each form as the hand feels it, told the way it goes on screen and timed to land with it: the first
/// a crack and a swelling burst, the second the same blow with lightning crackling off it, the third
/// a rumble that builds while the ground shakes and then the blow, the fourth form a deep charge that
/// lands as one heavy thud and its echo when its light slams together at the top, and the blue one
/// crisp from the first instant, glittering all the way round and cracking twice when it comes home.
/// This is the one set of cues written to be felt as a game is, because a power going up is the one
/// moment that is meant to be a show.
struct FireboxTouch: PowerTouchDesign {
    func landing(_ tier: PowerTier, at impact: Double) -> [HapticBeat] {
        switch tier {
        case .rest:
            return []
        case .one:
            return golden(landing: impact)
        case .two:
            return golden(landing: impact) + [0.05, 0.11, 0.18, 0.29].enumerated().map { index, start in
                HapticBeat(
                    start: impact + start, intensity: index.isMultiple(of: 2) ? 0.6 : 0.42, sharpness: 0.95, floor: 0.2)
            }
        case .three:
            let rumble = [0.25, 0.42, 0.62].enumerated().map { index, intensity in
                HapticBeat(start: impact * Double(index) / 3, duration: impact / 3, intensity: intensity, sharpness: 0.06)
            }
            let crackle = [0.08, 0.16, 0.27].map { HapticBeat(start: impact + $0, intensity: 0.55, sharpness: 0.95, floor: 0.2) }
            return rumble + [
                HapticBeat(start: impact, intensity: 1, sharpness: 0.6),
                HapticBeat(start: impact + 0.01, duration: 0.34, intensity: 0.6, sharpness: 0.22),
            ] + crackle
        case .four:
            return [
                HapticBeat(duration: impact, intensity: 0.5, sharpness: 0.06, floor: 0.15),
                HapticBeat(start: impact, intensity: 1, sharpness: 0.16),
                HapticBeat(start: impact + 0.01, duration: 0.3, intensity: 0.55, sharpness: 0.04, floor: 0.2),
                HapticBeat(start: impact + 0.11, intensity: 0.55, sharpness: 0.12, floor: 0.25),
            ]
        case .five:
            let glitter = stride(from: 0.03, to: impact - 0.02, by: min(0.07, max(0.04, impact * 0.07))).map {
                HapticBeat(start: $0, intensity: 0.34, sharpness: 1, floor: 0.3)
            }
            return [
                HapticBeat(intensity: 0.8, sharpness: 0.85),
                HapticBeat(start: 0.01, duration: impact, intensity: 0.26, sharpness: 0.6, floor: 0.2),
            ] + glitter + [
                HapticBeat(start: impact, intensity: 1, sharpness: 0.9),
                HapticBeat(start: impact + 0.01, duration: 0.25, intensity: 0.6, sharpness: 0.3),
                HapticBeat(start: impact + 0.1, intensity: 0.6, sharpness: 0.7, floor: 0.25),
            ]
        }
    }

    /// A picked level: a climb the form's own transformation at full strength, landing when the box
    /// takes the blow, with a second knock as the streaks meet where they race out of it; a fall a
    /// soft press, a hum that drains away with the light and a settling thud; a step within a form
    /// nothing, since the control it was made with has already ticked.
    func picked(_ shift: PowerShift) -> [HapticBeat] {
        switch shift.way {
        case .across:
            return []
        case .up:
            let meeting = HapticBeat(start: shift.meets, intensity: 0.6, sharpness: 0.4, floor: 0.2)
            return landing(shift.tier, at: shift.swellAt) + (shift.swellAt < shift.meets ? [meeting] : [])
        case .down:
            let drained = shift.meets
            return [
                HapticBeat(intensity: 0.5, sharpness: 0.25),
                HapticBeat(start: 0.02, duration: drained / 2, intensity: 0.34, sharpness: 0.06, floor: 0.2),
                HapticBeat(start: 0.02 + drained / 2, duration: drained / 2 - 0.04, intensity: 0.18, sharpness: 0.04, floor: 0.4),
                HapticBeat(start: drained, intensity: 0.45, sharpness: 0.08, floor: 0.2),
            ]
        }
    }

    /// The gold forms' charge and blow, landing at `impact`: a hum swelling under the face, then a
    /// crack and a swelling burst. A blow with no time to gather is the crack alone.
    private func golden(landing impact: Double) -> [HapticBeat] {
        gathered(until: impact) + [
            HapticBeat(start: impact, intensity: 0.95, sharpness: 0.55),
            HapticBeat(start: impact + 0.02, duration: 0.3, intensity: 0.55, sharpness: 0.18),
            HapticBeat(start: impact + 0.12, intensity: 0.5, sharpness: 0.3, floor: 0.2),
        ]
    }

    /// The press that sets a gold form off and the hum that swells under the face powering up,
    /// rising in three steps so the blow lands on a hand already braced for it.
    private func gathered(until impact: Double) -> [HapticBeat] {
        guard impact > 0.1 else { return [] }
        let step = (impact - 0.03) / 3
        return [HapticBeat(intensity: 0.55, sharpness: 0.5)]
            + [0.22, 0.32, 0.45].enumerated().map { index, intensity in
                HapticBeat(
                    start: 0.03 + Double(index) * step, duration: step, intensity: intensity, sharpness: 0.08,
                    floor: 0.2)
            }
    }
}
