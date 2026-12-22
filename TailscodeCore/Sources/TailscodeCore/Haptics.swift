import Foundation

/// Every physical cue the app can give a hand, named by what it means rather than by what it
/// feels like. A cue is the unit a client asks for; how hard it lands is the user's setting, not
/// the call site's business — which is why no call site names an intensity.
public enum HapticCue: String, Sendable, CaseIterable, Codable {
    case tap
    case selection
    case notch
    case listen
    case hold
    case listenEnd
    case stepAside
    case stepBack
    case land
    case transform
    case step
    case send
    case received
    case needsYou
    case success
    case warning
    case error

    /// What a cue is for. Sending a prompt to a machine somewhere else means waiting, and the
    /// wait is where a phone in a pocket earns its haptics: the cues that report on a turn are
    /// the ones worth designing first, and they lead everywhere the cues are listed.
    public enum Group: String, Sendable, CaseIterable {
        case waiting
        case everyday
        case outcome

        public var title: String {
            switch self {
            case .waiting: return Localized.text("While you wait")
            case .everyday: return Localized.text("Touch")
            case .outcome: return Localized.text("Outcomes")
            }
        }

        public var cues: [HapticCue] {
            switch self {
            case .waiting: return [.send, .step, .needsYou, .received]
            case .everyday:
                return [.tap, .selection, .notch, .listen, .hold, .listenEnd, .stepAside, .stepBack, .land, .transform]
            case .outcome: return [.success, .warning, .error]
            }
        }
    }

    public var title: String {
        switch self {
        case .tap: return Localized.text("Tap")
        case .selection: return Localized.text("Selection")
        case .notch: return Localized.text("Level")
        case .listen: return Localized.text("Listening")
        case .hold: return Localized.text("Holding to talk")
        case .listenEnd: return Localized.text("Listening ends")
        case .stepAside: return Localized.text("Making room")
        case .stepBack: return Localized.text("Controls back")
        case .land: return Localized.text("Landing")
        case .transform: return Localized.text("Powering up")
        case .step: return Localized.text("Progress")
        case .send: return Localized.text("Sent")
        case .received: return Localized.text("Turn finished")
        case .needsYou: return Localized.text("Needs you")
        case .success: return Localized.text("Success")
        case .warning: return Localized.text("Warning")
        case .error: return Localized.text("Error")
        }
    }

    public var detail: String {
        switch self {
        case .tap: return Localized.text("Buttons and rows")
        case .selection: return Localized.text("Pickers, expanding, unfolding")
        case .notch: return Localized.text("Sliding the effort rail from level to level")
        case .listen: return Localized.text("The microphone opens for dictation")
        case .hold: return Localized.text("A long press holds the microphone open until you let go")
        case .listenEnd: return Localized.text("Dictation stops and your words settle")
        case .stepAside: return Localized.text("The header and the message box step aside while you read")
        case .stepBack: return Localized.text("They settle back at either end of the conversation")
        case .land: return Localized.text("A screen you swiped in from the edge comes to rest")
        case .transform: return Localized.text("Raising the effort transforms the agent, harder the higher it goes")
        case .step: return Localized.text("A step of the work lands while you wait")
        case .send: return Localized.text("Your message leaves and the wait begins")
        case .received: return Localized.text("The agent is done and it is your turn")
        case .needsYou: return Localized.text("The agent stopped to ask permission")
        case .success: return Localized.text("A thing worked")
        case .warning: return Localized.text("A thing wants a second look")
        case .error: return Localized.text("A thing failed")
        }
    }
}

/// One event inside a cue. `duration` of zero is a transient — the Taptic Engine's sharp crack;
/// anything longer is a continuous body that sustains under it. Layering the two is the only way
/// to exceed what a single canned impact can deliver: the crack gives the attack, the body gives
/// the mass, and two cracks a few milliseconds apart read as one heavier blow rather than two.
public struct HapticBeat: Sendable, Equatable {
    public let start: Double
    public let duration: Double
    public let intensity: Double
    public let sharpness: Double

    /// Below this setting the beat is dropped rather than merely quietened. A gentle setting
    /// should be a single light tick, not a scaled-down triple thump — reinforcement is what
    /// makes a cue heavy, so it is the first thing to go when the user asks for less.
    public let floor: Double

    public init(
        start: Double = 0, duration: Double = 0, intensity: Double, sharpness: Double,
        floor: Double = 0
    ) {
        self.start = start
        self.duration = duration
        self.intensity = intensity
        self.sharpness = sharpness
        self.floor = floor
    }

    public var isContinuous: Bool { duration > 0 }
}

/// What a cue is made of. Every one is written to be pleasant at the top of the slider rather
/// than as hard as the hardware can hit: a rounded body with a soft attack, at most one beat of
/// reinforcement, and sharpness kept low — a sharp, stacked pattern reads as an alarm, and none
/// of these are alarms. Volume is the user's dial; character is not.
public enum HapticRecipe {
    public static func beats(for cue: HapticCue) -> [HapticBeat] {
        switch cue {
        case .tap:
            return [HapticBeat(intensity: 0.6, sharpness: 0.35)]
        case .selection:
            return [HapticBeat(intensity: 0.45, sharpness: 0.5)]
        case .notch:
            return [HapticBeat(intensity: 0.4, sharpness: 0.3)]
        case .listen:
            return [
                HapticBeat(intensity: 0.55, sharpness: 0.45),
                HapticBeat(start: 0.02, duration: 0.07, intensity: 0.32, sharpness: 0.15, floor: 0.2),
            ]
        case .hold:
            return [
                HapticBeat(intensity: 0.62, sharpness: 0.55),
                HapticBeat(start: 0.012, duration: 0.04, intensity: 0.26, sharpness: 0.2, floor: 0.2),
            ]
        case .listenEnd:
            return [
                HapticBeat(duration: 0.06, intensity: 0.3, sharpness: 0.1),
                HapticBeat(start: 0.05, intensity: 0.42, sharpness: 0.25, floor: 0.2),
            ]
        case .stepAside:
            return [
                HapticBeat(duration: 0.05, intensity: 0.26, sharpness: 0.05),
                HapticBeat(start: 0.025, intensity: 0.3, sharpness: 0.12, floor: 0.2),
            ]
        case .stepBack:
            return [
                HapticBeat(intensity: 0.48, sharpness: 0.44),
                HapticBeat(start: 0.01, duration: 0.03, intensity: 0.2, sharpness: 0.2, floor: 0.2),
            ]
        case .land:
            return [HapticBeat(intensity: 0.7, sharpness: 0.12)]
        case .transform:
            return transformation(.gold)
        case .step:
            return [HapticBeat(intensity: 0.34, sharpness: 0.25)]
        case .send:
            return [
                HapticBeat(duration: 0.05, intensity: 0.45, sharpness: 0.12),
                HapticBeat(intensity: 0.62, sharpness: 0.4),
            ]
        case .received:
            return [
                HapticBeat(duration: 0.12, intensity: 0.5, sharpness: 0.05),
                HapticBeat(start: 0.07, intensity: 0.6, sharpness: 0.3, floor: 0.2),
            ]
        case .needsYou:
            return [
                HapticBeat(intensity: 0.5, sharpness: 0.28),
                HapticBeat(start: 0.12, intensity: 0.62, sharpness: 0.32, floor: 0.2),
            ]
        case .success:
            return [
                HapticBeat(intensity: 0.48, sharpness: 0.25),
                HapticBeat(start: 0.085, intensity: 0.62, sharpness: 0.4, floor: 0.2),
            ]
        case .warning:
            return [
                HapticBeat(intensity: 0.55, sharpness: 0.22),
                HapticBeat(start: 0.13, intensity: 0.5, sharpness: 0.22, floor: 0.25),
            ]
        case .error:
            return [
                HapticBeat(duration: 0.13, intensity: 0.55, sharpness: 0.08),
                HapticBeat(intensity: 0.6, sharpness: 0.35),
                HapticBeat(start: 0.1, intensity: 0.55, sharpness: 0.3, floor: 0.3),
            ]
        }
    }

    /// A transformation as the hand feels it, each one told the way it goes on screen and timed to
    /// land with the moment `AuraTransformation` draws: the first a crack and a swelling burst, the
    /// second the same blow with lightning crackling off it, the third a rumble that builds while
    /// the ground shakes and then the blow, the god form a deep charge that lands as one heavy thud
    /// and its echo when its light slams together at the top, and the blue one crisp from the first
    /// instant, glittering all the way round and cracking twice when it comes home. These are the one set of cues
    /// written to be felt as a game is, because a power going up is the one moment that is meant
    /// to be a show.
    public static func transformation(_ form: AuraForm) -> [HapticBeat] {
        transformation(form, landing: AuraTransformation.of(form)?.impact ?? 0)
    }

    /// The same moment with its blow `impact` seconds in, for a pick that lands far sooner than the
    /// agent's own transformation does.
    private static func transformation(_ form: AuraForm, landing impact: Double) -> [HapticBeat] {
        switch form {
        case .plain:
            return []
        case .gold:
            return golden(landing: impact)
        case .charged:
            return golden(landing: impact) + [0.05, 0.11, 0.18, 0.29].enumerated().map { index, start in
                HapticBeat(
                    start: impact + start, intensity: index.isMultiple(of: 2) ? 0.6 : 0.42, sharpness: 0.95, floor: 0.2)
            }
        case .towering:
            let rumble = [0.25, 0.42, 0.62].enumerated().map { index, intensity in
                HapticBeat(start: impact * Double(index) / 3, duration: impact / 3, intensity: intensity, sharpness: 0.06)
            }
            let crackle = [0.08, 0.16, 0.27].map { HapticBeat(start: impact + $0, intensity: 0.55, sharpness: 0.95, floor: 0.2) }
            return rumble + [
                HapticBeat(start: impact, intensity: 1, sharpness: 0.6),
                HapticBeat(start: impact + 0.01, duration: 0.34, intensity: 0.6, sharpness: 0.22),
            ] + crackle
        case .crimson:
            let charge = HapticBeat(duration: impact, intensity: 0.5, sharpness: 0.06, floor: 0.15)
            return [
                charge,
                HapticBeat(start: impact, intensity: 1, sharpness: 0.16),
                HapticBeat(start: impact + 0.01, duration: 0.3, intensity: 0.55, sharpness: 0.04, floor: 0.2),
                HapticBeat(start: impact + 0.11, intensity: 0.55, sharpness: 0.12, floor: 0.25),
            ]
        case .azure:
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

    /// A picked level as the hand feels it (`AuraShift`): a climb the form's own transformation at
    /// full strength, landing when the box takes the blow, with a second knock as the streaks meet
    /// where they race out of it; a fall a soft press, a hum that drains away with the light and a
    /// settling thud; a step within a form nothing, since the control it was made with has already
    /// ticked.
    public static func shift(_ shift: AuraShift) -> [HapticBeat] {
        switch shift.way {
        case .across:
            return []
        case .up:
            let meeting = HapticBeat(start: shift.meets, intensity: 0.6, sharpness: 0.4, floor: 0.2)
            return transformation(shift.form, landing: shift.swellAt) + (shift.swellAt < shift.meets ? [meeting] : [])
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
    private static func golden(landing impact: Double) -> [HapticBeat] {
        gathered(until: impact) + [
            HapticBeat(start: impact, intensity: 0.95, sharpness: 0.55),
            HapticBeat(start: impact + 0.02, duration: 0.3, intensity: 0.55, sharpness: 0.18),
            HapticBeat(start: impact + 0.12, intensity: 0.5, sharpness: 0.3, floor: 0.2),
        ]
    }

    /// The press that sets a gold form off and the hum that swells under the face powering up,
    /// rising in three steps so the blow lands on a hand already braced for it.
    private static func gathered(until impact: Double) -> [HapticBeat] {
        guard impact > 0.1 else { return [] }
        let step = (impact - 0.03) / 3
        return [HapticBeat(intensity: 0.55, sharpness: 0.5)]
            + [0.22, 0.32, 0.45].enumerated().map { index, intensity in
                HapticBeat(
                    start: 0.03 + Double(index) * step, duration: step, intensity: intensity, sharpness: 0.08,
                    floor: 0.2)
            }
    }

    /// The shortest gap between two of the same cue. A turn can complete a dozen tool calls in a
    /// second, and a tick per completion is a rattle rather than a report — the wait should be
    /// felt as progress, not as noise.
    public static func minimumGap(for cue: HapticCue) -> Double {
        switch cue {
        case .step: return 0.5
        case .selection, .tap, .notch: return 0.03
        case .listen, .hold, .listenEnd: return 0.12
        case .stepAside, .stepBack, .land: return 0.25
        case .transform: return 0.3
        default: return 0.08
        }
    }

    /// The cue as it should be played at this setting: reinforcement below its floor is dropped,
    /// what survives is driven by `HapticStrength.drive`, and an empty result means silence.
    public static func scaled(_ cue: HapticCue, strength: Double) -> [HapticBeat] {
        scaled(beats(for: cue), strength: strength)
    }

    /// Beats as they should be played at this setting, by the same rule as a cue's.
    public static func scaled(_ beats: [HapticBeat], strength: Double) -> [HapticBeat] {
        guard strength > HapticStrength.silence else { return [] }
        let drive = HapticStrength.drive(strength)
        return beats.compactMap { beat in
            guard strength >= beat.floor else { return nil }
            return HapticBeat(
                start: beat.start, duration: beat.duration,
                intensity: min(1, beat.intensity * drive), sharpness: beat.sharpness,
                floor: beat.floor)
        }
    }
}

/// How hard the phone is allowed to hit, as one number the user owns.
public enum HapticStrength {
    public static let range: ClosedRange<Double> = 0...1
    /// Full power out of the box: the point of the setting is to be dialled down from the
    /// hardware's ceiling, not up towards it from a timid default.
    public static let standard: Double = 1
    /// Anything at or under this is off — a slider dragged to the end must be silent, not a
    /// whisper too faint to notice but still costing a Taptic Engine start.
    public static let silence: Double = 0.02

    public static func clamped(_ value: Double) -> Double {
        min(range.upperBound, max(range.lowerBound, value.isFinite ? value : standard))
    }

    /// Amplitude is perceived compressively and the Taptic Engine's bottom quarter is barely
    /// felt at all, so a linear slider would spend most of its travel on nothing. The curve
    /// starts where sensation starts and bends so the middle of the slider feels like a middle.
    public static func drive(_ strength: Double) -> Double {
        let value = clamped(strength)
        guard value > silence else { return 0 }
        return 0.28 + 0.72 * pow(value, 1.25)
    }

    public static func label(_ strength: Double) -> String {
        let value = clamped(strength)
        switch value {
        case ...silence: return Localized.text("Off")
        case ...0.2: return Localized.text("Whisper")
        case ...0.4: return Localized.text("Light")
        case ...0.62: return Localized.text("Firm")
        case ...0.85: return Localized.text("Strong")
        default: return Localized.text("Max")
        }
    }

    public static func percent(_ strength: Double) -> Int {
        Int((clamped(strength) * 100).rounded())
    }

    /// The named stops. `Max` is not a euphemism — it is every beat the recipe has at the
    /// hardware's ceiling, which is what someone who wants to feel it through a pocket asks for.
    public static let presets: [(title: String, value: Double)] = [
        (Localized.text("Subtle"), 0.3),
        (Localized.text("Firm"), 0.6),
        (Localized.text("Strong"), 0.85),
        (Localized.text("Max"), 1.0),
    ]

    /// The step a keyboard or an accessibility gesture moves by.
    public static let step: Double = 0.05
}

/// What a client without Core Haptics can do instead, named toolkit-free. A device that cannot
/// compose events still has canned impacts, and a cue that falls back has to keep its meaning —
/// a send stays heavier than a tap — even though its strength can then only be approximated.
public enum HapticFallback: Sendable, Equatable {
    case impact(style: Style, intensity: Double)
    case selection
    case notification(Notification)

    public enum Style: Sendable, Equatable {
        case light, medium, heavy, soft, rigid
    }

    public enum Notification: Sendable, Equatable {
        case success, warning, error
    }

    public static func of(_ cue: HapticCue, strength: Double) -> HapticFallback? {
        guard strength > HapticStrength.silence else { return nil }
        let drive = HapticStrength.drive(strength)
        switch cue {
        case .tap: return .impact(style: .light, intensity: drive * 0.85)
        case .selection: return .selection
        case .notch: return .impact(style: .light, intensity: drive * 0.7)
        case .listen: return .impact(style: .rigid, intensity: drive * 0.75)
        case .hold: return .impact(style: .medium, intensity: drive * 0.8)
        case .listenEnd: return .impact(style: .soft, intensity: drive * 0.8)
        case .stepAside: return .impact(style: .soft, intensity: drive * 0.45)
        case .stepBack: return .impact(style: .rigid, intensity: drive * 0.6)
        case .land: return .impact(style: .soft, intensity: drive * 0.75)
        case .transform: return .impact(style: .heavy, intensity: drive)
        case .step: return .impact(style: .soft, intensity: drive * 0.5)
        case .send: return .impact(style: .medium, intensity: drive * 0.85)
        case .received: return .impact(style: .soft, intensity: drive)
        case .needsYou: return .notification(.warning)
        case .success: return .notification(.success)
        case .warning: return .notification(.warning)
        case .error: return .notification(.error)
        }
    }
}
