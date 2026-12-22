import Foundation

/// What a sub-agent or a piece of background work under a watched session is doing, as far as the
/// listing can say. A worker has no heartbeat of its own: `quiet` is read from when the listing last
/// saw it move.
public enum WorkerState: Sendable, Equatable {
    case working
    /// Running, and the listing has seen no movement since `since`.
    case quiet(since: Date)
    case background(stuck: Bool)
    /// Left the roster while its session still runs; it cools and goes.
    case finished

    /// Which state this is and nothing about it: working, quiet, background, stuck, finished.
    public var ordinal: Int {
        switch self {
        case .working: return 0
        case .quiet: return 1
        case .background(false): return 2
        case .background(true): return 3
        case .finished: return 4
        }
    }

    public var isFinished: Bool {
        if case .finished = self { return true }
        return false
    }
}

/// One helper with everything it is drawn from.
public struct WallWorker: Sendable, Equatable, Identifiable {
    /// The session's key and the worker's own id.
    public let id: String
    public let kind: AgentChild.Kind
    public let title: String
    /// What it is doing; empty when the state word says all there is, as for background work.
    public let words: String
    public let state: WorkerState
    public let startedAt: Date?
    /// When the worker entered its state, for the counter beside the word.
    public let stateSince: Date?
    public let todosDone: Int
    public let todosTotal: Int
    public let toolCount: Int?
    /// How far a finished worker has cooled, `0` lit to `1` gone; always 0 for anything else.
    public let fade: Double

    public func statusWord(at now: Date) -> String {
        switch state {
        case .working:
            return Localized.text("Working")
        case .quiet(let since):
            return Localized.text("quiet for %@", AgentFinish.clock(max(0, now.timeIntervalSince(since))))
        case .background(let stuck):
            return stuck ? Localized.text("stuck") : Localized.text("in the background")
        case .finished:
            return Localized.text("Finished")
        }
    }

    /// "one sub-agent" or "3 sub-agents"; nil for none.
    public static func count(_ agents: Int) -> String? {
        switch agents {
        case ...0: return nil
        case 1: return Localized.text("one sub-agent")
        default: return Localized.text("%d sub-agents", agents)
        }
    }

    func finished(since: Date, now: Date) -> WallWorker {
        WallWorker(
            id: id, kind: kind, title: title, words: words, state: .finished, startedAt: startedAt,
            stateSince: since, todosDone: todosDone, todosTotal: todosTotal, toolCount: toolCount,
            fade: min(1, max(0, now.timeIntervalSince(since) / WallReading.workerDoneLasts)))
    }
}

extension WallReading {
    static let workerQuietAfter: TimeInterval = 90
    static let workerDoneLasts: TimeInterval = 30

    /// The workers under one session: what the roster names now, then what left it since the last
    /// read, cooling for half a minute. A session that is only carrying background work has no worker
    /// for it, because that work is the tile itself. Quiet is only read while the session itself is running, for
    /// an agent behind an ask or on a machine that stopped answering is silent for a known reason.
    static func workers(
        under parent: String, children: [AgentChild], state: WallState, now: Date,
        previous: AgentWall?
    ) -> [WallWorker] {
        let readsQuiet: Bool
        switch state {
        case .working, .thinking, .quiet, .background: readsQuiet = true
        case .needsYou, .retrying, .finished, .away: readsQuiet = false
        }
        var own = false
        if case .background = state { own = true }
        let kids = own ? children.filter { $0.kind != .background } : children
        var made = kids.map { worker($0, under: parent, readsQuiet: readsQuiet, now: now) }
        let named = Set(made.map(\.id))
        let before = previous?.tiles.first { $0.id == parent }?.workers ?? []
        for gone in before where !named.contains(gone.id) {
            let since = gone.state.isFinished ? (gone.stateSince ?? now) : now
            if now.timeIntervalSince(since) < workerDoneLasts {
                made.append(gone.finished(since: since, now: now))
            }
        }
        return stable(made, before: before)
    }

    /// Workers stay where they first were, whatever they do: a newcomer joins the end, the
    /// longest-running first among several that arrive together.
    private static func stable(_ workers: [WallWorker], before: [WallWorker]) -> [WallWorker] {
        var slot: [String: Int] = [:]
        for (index, worker) in before.enumerated() { slot[worker.id] = index }
        let kept = workers.filter { slot[$0.id] != nil }.sorted { (slot[$0.id] ?? 0) < (slot[$1.id] ?? 0) }
        return kept + workers.filter { slot[$0.id] == nil }.sorted(by: arrives)
    }

    private static func worker(
        _ child: AgentChild, under parent: String, readsQuiet: Bool, now: Date
    ) -> WallWorker {
        let state: WorkerState
        let words: String
        switch child.kind {
        case .background:
            state = .background(stuck: !child.isActive)
            words = ""
        case .agent:
            if readsQuiet, let moved = child.updatedAt,
                now.timeIntervalSince(moved) >= workerQuietAfter
            {
                state = .quiet(since: moved)
            } else {
                state = .working
            }
            words = child.doing ?? Localized.text("Working")
        }
        let since: Date?
        if case .quiet(let moved) = state { since = moved } else { since = child.startedAt }
        return WallWorker(
            id: parent + "#" + child.id, kind: child.kind,
            title: child.kind == .background ? (child.doing ?? child.title) : child.title, words: words,
            state: state, startedAt: child.startedAt, stateSince: since,
            todosDone: child.todos?.done ?? 0, todosTotal: child.todos?.total ?? 0,
            toolCount: child.toolCount, fade: 0)
    }

    private static func arrives(_ lhs: WallWorker, _ rhs: WallWorker) -> Bool {
        let (left, right) = (lhs.startedAt ?? .distantFuture, rhs.startedAt ?? .distantFuture)
        if left != right { return left < right }
        return lhs.id < rhs.id
    }
}
