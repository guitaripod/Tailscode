import Foundation

/// How the whole wall feels, which drives the ambience and never anything that flashes.
public enum WallMood: Sendable, Equatable {
    /// Nothing is running.
    case calm
    /// Something is working, thinking, retrying, quiet or in the background.
    case busy
    /// Something needs a person.
    case attention
    /// Something has needed a person for more than five minutes, or a turn failed not long ago.
    case alarm
}

/// How long an ask has waited, measured from when this device first saw it.
public enum WallUrgency: Sendable, Equatable {
    case fresh
    case waiting
    case overdue

    public static let waitingAfter: TimeInterval = 60
    public static let overdueAfter: TimeInterval = 300

    public static func level(waited: TimeInterval) -> WallUrgency {
        if waited >= overdueAfter { return .overdue }
        if waited >= waitingAfter { return .waiting }
        return .fresh
    }
}

public enum WallOutcome: Sendable, Hashable {
    case done
    case failed
    case stopped
    /// Ended while nobody here was watching, so how is not known.
    case unknown

    init(_ outcome: TurnOutcome) {
        switch outcome {
        case .done: self = .done
        case .failed: self = .failed
        case .stopped: self = .stopped
        case .unknown: self = .unknown
        }
    }
}

/// The one state a tile wears. The associated values are facts about that state, never part of
/// its identity: `rank` ignores them, so a tile whose wait deepens does not move.
public enum WallState: Sendable, Equatable {
    case working
    case thinking
    case needsYou(WallUrgency)
    case retrying(attempt: Int)
    /// Running, and nothing has arrived for 45 s; `since` is when that was first seen.
    case quiet(since: Date)
    case background(stuck: Bool)
    case finished(WallOutcome)
    case away(lastSeen: Date)

    /// Where the state sits when two tiles first appear together: needs-you, failed, retrying,
    /// quiet, away, working, thinking, background, finished. It never moves a tile that is placed.
    public var rank: Int {
        switch self {
        case .needsYou: return 0
        case .finished(.failed): return 1
        case .retrying: return 2
        case .quiet: return 3
        case .away: return 4
        case .working: return 5
        case .thinking: return 6
        case .background: return 7
        case .finished: return 8
        }
    }

    public var isNeedsYou: Bool {
        if case .needsYou = self { return true }
        return false
    }

    var isRunning: Bool {
        switch self {
        case .working, .thinking, .retrying, .quiet, .background: return true
        case .needsYou, .finished, .away: return false
        }
    }

    /// Whether a tile's ultracode ring turns: only while the work visibly goes on. A tile waiting on
    /// a person, gone quiet, stuck or done keeps its ring lit and still, the way every settled thing
    /// on the wall holds still.
    public var auraTurns: Bool {
        switch self {
        case .working, .thinking, .retrying: return true
        case .background(let stuck): return !stuck
        case .needsYou, .quiet, .finished, .away: return false
        }
    }
}
