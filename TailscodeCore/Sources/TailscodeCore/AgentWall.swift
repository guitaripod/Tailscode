import CodingAgentKit
import Foundation

/// One agent in the Colosseum, with everything it is drawn from.
public struct WallTile: Sendable, Equatable, Identifiable {
    /// The session's key: the profile and the session id.
    public let id: String
    public let profileID: String
    public let sessionID: String
    public internal(set) var title: String
    public let machine: String
    public let chip: ModelChip?
    public let state: WallState
    /// The primary line: what it is doing, what it waits to do, or why it failed.
    public internal(set) var words: String
    /// The whole command, the question or the failure reason; for work the rules read it is nil,
    /// since the words already say it, and for work they could not read it is the raw command.
    public let detail: String?
    /// The raw words under `words` when no rule could read them, for a model that may say them better.
    public internal(set) var rewritable: String?
    public let startedAt: Date?
    /// When the tile entered its state, for the counter that ticks beside the word.
    public let stateSince: Date?
    public let ask: AgentAsk?
    /// How full the model's window is, `0...1`; nil when it is not known.
    public let contextShare: Double?
    /// The session's sub-agents and background work, one helper each, most in need of a look first.
    public internal(set) var workers: [WallWorker] = []
    /// The last three steps, newest first.
    public let steps: [AgentStep]
    /// How far a finished tile has cooled, `0` lit to `1` gone; always 0 for anything else.
    public let fade: Double
    public let unread: Bool
    /// What there is to say of it beyond its line, where there is room.
    public internal(set) var brief: WallBrief = .empty
    /// Who the agent is, as the board's rows wear it.
    public internal(set) var crest: AgentCrest?

    /// The one plain word that says the state beside its glyph, counting from `now`.
    public func statusWord(at now: Date) -> String {
        switch state {
        case .working:
            guard let startedAt else { return Localized.text("Working") }
            return Localized.text("Working · %@", Elapsed.age(max(0, now.timeIntervalSince(startedAt))))
        case .thinking:
            guard let startedAt else { return Localized.text("Thinking") }
            return Localized.text("Thinking · %@", Elapsed.age(max(0, now.timeIntervalSince(startedAt))))
        case .needsYou:
            return Localized.text("waiting %@", Elapsed.age(max(0, now.timeIntervalSince(stateSince ?? now))))
        case .retrying(let attempt):
            return Localized.text("Waiting on the provider · try %d", attempt)
        case .quiet(let since):
            return Localized.text("quiet for %@", Elapsed.age(max(0, now.timeIntervalSince(since))))
        case .background(let stuck):
            if stuck { return Localized.text("stuck") }
            guard let startedAt else { return Localized.text("in the background") }
            return Localized.text(
                "in the background · %@", Elapsed.age(max(0, now.timeIntervalSince(startedAt))))
        case .finished(let outcome):
            switch outcome {
            case .done: return Localized.text("Done")
            case .failed: return Localized.text("Failed")
            case .stopped: return Localized.text("Stopped")
            case .unknown: return Localized.text("Finished")
            }
        case .away(let lastSeen):
            return Localized.text(
                "last seen %@ ago", Elapsed.age(max(0, now.timeIntervalSince(lastSeen))))
        }
    }
}

/// A session or an ending too small for a tile: running past the cap, or one of the last endings.
public struct WallChip: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let machine: String
    /// How it ended; nil for a session that is still running.
    public let outcome: WallOutcome?
    /// When it ended, or when it started if that is known.
    public let at: Date?
    public let words: String
    public let unread: Bool
    /// Sub-agents the listing counts for a session nobody watches first-hand, which it cannot name.
    public let agents: Int
    /// Whose it is, for one that has ended.
    public internal(set) var crest: AgentCrest?
}

/// What the last hour held, for the screen where nothing runs.
public struct WallCalm: Sendable, Equatable {
    public let done: Int
    public let failed: Int
    public let stopped: Int
    /// "6 done · 1 failed · 2 stopped in the last hour"; the client adds who saw it.
    public let line: String
}

/// The board read for a screen that is left on: at most six agents, each in the place it first took,
/// those past them, the last endings and the mood. A pure reading of what the tower saw, from `now`
/// alone, so the same input gives the same reading; where each one stands is `ColosseumLayout`'s.
public struct AgentWall: Sendable, Equatable {
    public let mood: WallMood
    public let headline: String
    public let watchLine: String
    public internal(set) var tiles: [WallTile]
    /// Running sessions without a tile, at most six.
    public let listed: [WallChip]
    /// How many listed sessions did not fit in `listed`.
    public let listedOverflow: Int
    /// The last five endings that no tile is showing.
    public let recent: [WallChip]
    /// The last hour's summary, only while nothing runs.
    public let calm: WallCalm?
    public let watched: Int
    public let running: Int
    /// Sub-agents running under the tiles, named; background work is not counted.
    public let subagents: Int
    /// When this wall was read; the next read measures what it kept from here.
    public let at: Date

    public static let maxTiles = AgentWatch.cap
    public static let maxListed = 6
    public static let maxRecent = 5

    public static let empty = AgentWall.read(
        board: .empty, hour: nil, now: Date(timeIntervalSince1970: 0), previous: nil)

    public var isCalm: Bool { mood == .calm }

    public static func read(board: AgentBoard, hour: AgentHour?, now: Date, previous: AgentWall?) -> AgentWall {
        let drafts = WallReading.drafts(board: board, now: now, previous: previous)
        let ordered = WallReading.order(drafts, previous: previous)
        let shown = WallReading.fit(ordered)
        let shownIDs = Set(shown.map(\.id))
        let overflow = ordered.filter { !shownIDs.contains($0.id) && $0.state.isRunning }
        let chips = WallReading.listed(board: board, overflow: overflow)
        let mood = WallReading.mood(drafts: drafts, listed: chips)
        return AgentWall(
            mood: mood,
            headline: WallReading.headline(board: board, drafts: drafts, mood: mood),
            watchLine: board.watchLine, tiles: shown, listed: Array(chips.prefix(maxListed)),
            listedOverflow: max(0, chips.count - maxListed),
            recent: WallReading.recent(board: board, shown: shown),
            calm: board.isEmpty ? WallReading.calm(board: board, hour: hour, now: now) : nil,
            watched: board.watched, running: board.running,
            subagents: shown.reduce(0) { $0 + $1.liveSubagents }, at: now)
    }

    /// "3 sub-agents" under the watch line; nil when none runs.
    public var subagentsLine: String? { WallWorker.count(subagents) }
}

extension WallTile {
    /// The line under a title, in the order every client says it: who the agent is and the model it
    /// thinks with at its level, then the machine, so a narrow plate that cuts the line cuts the
    /// machine first; each is left out when unknown.
    public var metaParts: [String] {
        let model = chip.map { chip in chip.effort.map { chip.name + " " + $0 } ?? chip.name }
        return [crest?.name, model, machine].compactMap { $0 }.filter { !$0.isEmpty }
    }

    var liveSubagents: Int {
        workers.filter { $0.kind == .agent && !$0.state.isFinished }.count
    }
}
