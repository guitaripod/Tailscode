import Foundation

/// A piece of the raid's score, by what it plays for.
public enum RaidTrack: String, CaseIterable, Sendable, Codable {
    /// Nobody is at work: the boss is sealed and the army rests.
    case camp
    /// The main theme.
    case battle
    /// The second, with a metal band in it.
    case clash
    /// The third, for what came out of the dark: the demon, the sorcerer, the ash king.
    case dread
    /// The fourth, for the machine and the slime.
    case chrome
    /// A boss's last phase, and the last boss of a round.
    case ascension
    /// A fanfare, and then the walk home for as long as the spoils are read.
    case victory

    public var file: String { "music/\(rawValue).ogg" }
}

/// When a track takes over from the one that is playing.
public enum RaidEntry: String, Sendable, Codable {
    case now
    case nextBeat
    case nextBar
}
