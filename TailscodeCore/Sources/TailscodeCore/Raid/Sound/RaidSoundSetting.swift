import Foundation

/// What a person set for the raid's sound, as each client stores it under the same keys. On from
/// the start, because opening a game is asking for it.
public struct RaidSoundSetting: Sendable, Equatable {
    public var enabled: Bool
    /// The two sliders' shares, from 0 to 1.
    public var score: Double
    public var effects: Double

    public init(enabled: Bool, score: Double, effects: Double) {
        self.enabled = enabled
        self.score = min(1, max(0, score))
        self.effects = min(1, max(0, effects))
    }

    public static let standard = RaidSoundSetting(enabled: true, score: 0.7, effects: 0.9)
    public static let enabledKey = "raidSoundsEnabled"
    public static let scoreKey = "raidScoreVolume"
    public static let effectsKey = "raidEffectsVolume"

    /// Reads the three as `value` answers for a key, and what is not stored as it stands at first.
    public init(reading value: (String) -> Any?) {
        self.init(
            enabled: value(Self.enabledKey) as? Bool ?? Self.standard.enabled,
            score: value(Self.scoreKey) as? Double ?? Self.standard.score,
            effects: value(Self.effectsKey) as? Double ?? Self.standard.effects)
    }

    /// Told to whoever has the raid open when any of the three is stored, wherever that was done.
    public static let changed = Notification.Name("tailscode.raid.sound.changed")

    public func announce() {
        NotificationCenter.default.post(name: Self.changed, object: nil, userInfo: ["setting": self])
    }

    public init?(announced note: Notification) {
        guard let setting = note.userInfo?["setting"] as? RaidSoundSetting else { return nil }
        self = setting
    }

    /// How loud each plays: a slider's middle is half as loud to an ear, not half the voltage.
    public var scoreGain: Double { enabled ? PowerSound.gain(volume: score) : 0 }
    public var effectsGain: Double { enabled ? PowerSound.gain(volume: effects) : 0 }
}

/// What every client says about the raid's sound, in the same words.
public enum RaidSoundWords {
    public static var title: String { Localized.text("Raid sound") }
    /// The switch's own name, under that heading.
    public static var sound: String { Localized.text("Sound") }
    public static var detail: String { Localized.text("The score and the blows while you watch a raid") }
    public static var score: String { Localized.text("Music") }
    public static var effects: String { Localized.text("Effects") }
    public static var turnOn: String { Localized.text("Turn sound on") }
    public static var turnOff: String { Localized.text("Turn sound off") }
    /// Why there is no music although it is on.
    public static var givesWay: String { Localized.text("The score is quiet while another app plays.") }

    /// What the speaker button in the raid does when it is pressed.
    public static func button(_ setting: RaidSoundSetting) -> String { setting.enabled ? turnOff : turnOn }
}
