import Foundation

/// One thing the game said to its mixer, and when: a line of the script a fight's sound can be made
/// from again, without the fight.
public enum RaidSoundCall: Sendable, Equatable {
    case play(RaidCue, at: Double, gain: Float, pan: Float, pitch: Float)
    case score(RaidTrack?, at: Double, entry: RaidEntry, fade: Double, skipIntro: Bool)
    case duck(Double, at: Double, attack: Double, hold: Double, release: Double)
    case muffle(Double, at: Double, over: Double)

    public var time: Double {
        switch self {
        case .play(_, let at, _, _, _), .score(_, let at, _, _, _), .duck(_, let at, _, _, _), .muffle(_, let at, _): at
        }
    }

    /// The same call at another moment.
    public func moved(by seconds: Double) -> RaidSoundCall {
        switch self {
        case .play(let cue, let at, let gain, let pan, let pitch):
            .play(cue, at: at + seconds, gain: gain, pan: pan, pitch: pitch)
        case .score(let track, let at, let entry, let fade, let skipIntro):
            .score(track, at: at + seconds, entry: entry, fade: fade, skipIntro: skipIntro)
        case .duck(let decibels, let at, let attack, let hold, let release):
            .duck(decibels, at: at + seconds, attack: attack, hold: hold, release: release)
        case .muffle(let amount, let at, let over):
            .muffle(amount, at: at + seconds, over: over)
        }
    }

    /// Says it to `mixer`. A blow keeps its own moment; everything else happens when it is said.
    public func say(to mixer: RaidMixer) {
        switch self {
        case .play(let cue, let at, let gain, let pan, let pitch):
            mixer.play(cue, at: at, gain: gain, pan: pan, pitch: pitch)
        case .score(let track, _, let entry, let fade, let skipIntro):
            mixer.score(track, entry: entry, fade: fade, skipIntro: skipIntro)
        case .duck(let decibels, _, let attack, let hold, let release):
            mixer.duck(decibels, attack: attack, hold: hold, release: release)
        case .muffle(let amount, _, let over):
            mixer.muffle(amount, over: over)
        }
    }
}

/// How a call is written down: one JSON object a line, `at` in seconds, and what is left out as it
/// is by default. `{"at": 2.5, "cue": "hit-heavy", "pan": 0.3}`,
/// `{"at": 0, "score": "battle", "entry": "now"}`, `{"at": 9, "duck": 6}`,
/// `{"at": 12, "muffle": 1, "over": 0.4}`.
extension RaidSoundCall: Codable {
    private enum Key: String, CodingKey {
        case at, cue, gain, pan, pitch, score, entry, fade, skipIntro, duck, attack, hold, release, muffle, over
    }

    public init(from decoder: Decoder) throws {
        let held = try decoder.container(keyedBy: Key.self)
        let at = try held.decode(Double.self, forKey: .at)
        if let name = try held.decodeIfPresent(String.self, forKey: .cue) {
            guard let cue = RaidCue(name: name) else {
                throw DecodingError.dataCorruptedError(forKey: .cue, in: held, debugDescription: "no effect called \(name)")
            }
            self = .play(
                cue, at: at, gain: try held.decodeIfPresent(Float.self, forKey: .gain) ?? 1,
                pan: try held.decodeIfPresent(Float.self, forKey: .pan) ?? 0,
                pitch: try held.decodeIfPresent(Float.self, forKey: .pitch) ?? 1)
        } else if let name = try held.decodeIfPresent(String.self, forKey: .score) {
            let track = RaidTrack(rawValue: name)
            guard track != nil || name == "silence" else {
                throw DecodingError.dataCorruptedError(forKey: .score, in: held, debugDescription: "no track called \(name)")
            }
            self = .score(
                track, at: at, entry: try held.decodeIfPresent(RaidEntry.self, forKey: .entry) ?? .nextBar,
                fade: try held.decodeIfPresent(Double.self, forKey: .fade) ?? 0.6,
                skipIntro: try held.decodeIfPresent(Bool.self, forKey: .skipIntro) ?? false)
        } else if let decibels = try held.decodeIfPresent(Double.self, forKey: .duck) {
            self = .duck(
                decibels, at: at, attack: try held.decodeIfPresent(Double.self, forKey: .attack) ?? 0.02,
                hold: try held.decodeIfPresent(Double.self, forKey: .hold) ?? 0.2,
                release: try held.decodeIfPresent(Double.self, forKey: .release) ?? 0.45)
        } else {
            self = .muffle(
                try held.decode(Double.self, forKey: .muffle), at: at,
                over: try held.decodeIfPresent(Double.self, forKey: .over) ?? 0.4)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var held = encoder.container(keyedBy: Key.self)
        try held.encode(time, forKey: .at)
        switch self {
        case .play(let cue, _, let gain, let pan, let pitch):
            try held.encode(cue.name, forKey: .cue)
            if gain != 1 { try held.encode(gain, forKey: .gain) }
            if pan != 0 { try held.encode(pan, forKey: .pan) }
            if pitch != 1 { try held.encode(pitch, forKey: .pitch) }
        case .score(let track, _, let entry, let fade, let skipIntro):
            try held.encode(track?.rawValue ?? "silence", forKey: .score)
            try held.encode(entry, forKey: .entry)
            try held.encode(fade, forKey: .fade)
            if skipIntro { try held.encode(skipIntro, forKey: .skipIntro) }
        case .duck(let decibels, _, let attack, let hold, let release):
            try held.encode(decibels, forKey: .duck)
            try held.encode(attack, forKey: .attack)
            try held.encode(hold, forKey: .hold)
            try held.encode(release, forKey: .release)
        case .muffle(let amount, _, let over):
            try held.encode(amount, forKey: .muffle)
            try held.encode(over, forKey: .over)
        }
    }
}

/// A whole fight's calls, a line each. Blank lines and lines that open with `#` are passed over.
public enum RaidSoundScript {
    public static func read(_ text: String) throws -> [RaidSoundCall] {
        try text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { try JSONDecoder().decode(RaidSoundCall.self, from: Data($0.utf8)) }
            .sorted { $0.time < $1.time }
    }

    public static func write(_ calls: [RaidSoundCall]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try calls.map { String(decoding: try encoder.encode($0), as: UTF8.self) + "\n" }.joined()
    }
}

extension [RaidSoundCall] {
    /// Takes down what is to be done later. The score has one mind: where it was to go before it was told to go
    /// somewhere else is forgotten.
    mutating func plan(_ call: RaidSoundCall) {
        if case .score = call { removeAll { if case .score = $0 { true } else { false } } }
        append(call)
    }
}
