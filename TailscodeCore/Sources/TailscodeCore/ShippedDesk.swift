import CodingAgentKit
import Foundation

/// The app's one holder of what the fleet shipped, and of who may read it.
///
/// It keeps every server's ledger in memory for half a minute, so a second search, a chat's row
/// and a commit in the git panel all read the same answer without another round trip, and it is
/// the only place the person's own model is asked to pick among commits. That ask keeps the rules
/// a turn told in short keeps: only the model the person filed, only at an address on this device
/// or their own network, only while its server already holds it in memory, and never while a
/// check or a bench has muted the desk. Nothing here is on a main thread and nothing waits on one.
public final class ShippedDesk: @unchecked Sendable {
    public static let shared = ShippedDesk()
    /// How long a ledger is believed before the servers are asked again.
    public static let indexHolds: TimeInterval = 30
    /// Posted when a fresh reading of every server's ledger is held, so what the system's own
    /// search knows can follow it.
    public static let didLoad = Notification.Name("tailscode.shipped.didLoad")

    public enum Ranking: Sendable, Equatable {
        /// Matching's own order.
        case plain
        /// The person's model put the first rows where they are.
        case ranked(writer: String, place: String)
    }

    /// What a search shows for the words it was given.
    public struct Board: Sendable, Equatable {
        public let query: String
        public var rows: [ShippedSearch.Row]
        public let total: Int
        /// No commit says every word: the rows are the closest there are.
        public let closest: Bool
        public let caveat: String?
        public var ranking: Ranking
        /// Whether any server could say what shipped. False hides the section altogether.
        public let answers: Bool

        public init(
            query: String, rows: [ShippedSearch.Row], total: Int, closest: Bool = false,
            caveat: String? = nil, ranking: Ranking = .plain, answers: Bool = true
        ) {
            self.query = query
            self.rows = rows
            self.total = total
            self.closest = closest
            self.caveat = caveat
            self.ranking = ranking
            self.answers = answers
        }

        public var isEmpty: Bool { rows.isEmpty }
    }

    private let lock = NSLock()
    private let transport: any NeuralGistTransport
    private let clock: @Sendable () -> Date
    private let helper: @Sendable () -> ImageGenHelper?
    private let isReady: @Sendable (ImageGenHelper) async -> Bool
    private let isOn: @Sendable () -> Bool
    private var index: ShippedSearch.Index?
    private var loadedAt: Date?
    private var loading: Task<ShippedSearch.Index, Never>?
    private var muted = false
    private var sent = 0

    public init(
        transport: any NeuralGistTransport = NeuralGistURLTransport(),
        clock: @escaping @Sendable () -> Date = { Date() },
        helper: @escaping @Sendable () -> ImageGenHelper? = { YourModelStore.current() },
        isOn: @escaping @Sendable () -> Bool = { ShippedSetting.isOn },
        isReady: @escaping @Sendable (ImageGenHelper) async -> Bool = NeuralGistDesk.inMemory
    ) {
        self.transport = transport
        self.clock = clock
        self.helper = helper
        self.isOn = isOn
        self.isReady = isReady
    }

    /// No model is asked and no offer is made: a check or a bench is running, which must read the
    /// same on every machine. Muting the telling desk mutes this one too.
    public var isMuted: Bool {
        get { lock.withLock { muted } || NeuralGistDesk.shared.isMuted }
        set { lock.withLock { muted = newValue } }
    }

    /// How many times a model was asked, for a check.
    public var requests: Int { lock.withLock { sent } }

    /// The ledgers as last read, without asking anyone.
    public var held: ShippedSearch.Index? { lock.withLock { index } }

    /// Puts a ledger here by hand, for a fixture or a check.
    public func place(_ index: ShippedSearch.Index) {
        let now = clock()
        lock.withLock {
            self.index = index
            loadedAt = now
        }
    }

    public func forget() {
        lock.withLock {
            index = nil
            loadedAt = nil
        }
    }

    /// Every server's ledger, from memory while it is fresh. One read is out at a time, and a
    /// second asker waits for the first's answer.
    public func index(sources: [ShippedSearch.Source]) async -> ShippedSearch.Index {
        let now = clock()
        let task: Task<ShippedSearch.Index, Never> = lock.withLock {
            if let index, let loadedAt, now.timeIntervalSince(loadedAt) < Self.indexHolds {
                return Task { index }
            }
            if let loading { return loading }
            let started = Task { await ShippedSearch.load(sources: sources) }
            loading = started
            return started
        }
        let found = await task.value
        let fresh = lock.withLock { () -> Bool in
            guard loading == task else { return false }
            loading = nil
            index = found
            loadedAt = clock()
            return true
        }
        if fresh, found.answers { StoreNotice.post(Self.didLoad, object: self) }
        return found
    }

    /// The commits that say the words, across every server, in matching's own order.
    public func board(query: String, sources: [ShippedSearch.Source]) async -> Board {
        let index = await index(sources: sources)
        return Self.board(query: query, index: index)
    }

    public static func board(query: String, index: ShippedSearch.Index) -> Board {
        let found = ShippedSearch.match(query, in: index, limit: ShippedAsk.mostCandidates)
        return Board(
            query: query, rows: found.rows, total: found.total, closest: found.closest,
            caveat: ShippedWords.caveat(index), answers: index.answers)
    }

    /// The model that would read, when one may: filed, on the person's own network, the switch
    /// on, and the desk not muted.
    public var writer: ImageGenHelper? {
        guard !isMuted, isOn(), let helper = helper(), YourModelStore.isPrivate(helper) else {
            return nil
        }
        return helper
    }

    /// The board with the person's model's pick first and its sentence on it. Nil when no model
    /// may be asked, when its server would have to load it, when there is nothing to choose
    /// between, or when what it wrote cannot be read: the board stays as matching left it.
    public func ranked(_ board: Board) async -> Board? {
        guard let helper = writer, let ask = ShippedAsk.make(query: board.query, rows: board.rows),
            await isReady(helper),
            let url = URL(string: helper.address + "/v1/chat/completions")
        else { return nil }
        lock.withLock { sent += 1 }
        guard let data = try? await transport.post(url, body: ask.body(model: helper.model)),
            let verdict = ask.read(completion: data), !verdict.order.isEmpty
        else { return nil }
        var ranked = board
        ranked.rows = ShippedAsk.apply(verdict, to: board.rows)
        ranked.ranking = .ranked(
            writer: helper.label ?? helper.model,
            place: YourModelWords.place(helper))
        return ranked
    }

    /// A model worth offering for this, when the person has filed none: one already in memory on
    /// one of their own machines, which answering would load nothing to use. Nil once they said
    /// not now, while a model is filed (the Your model page is where that is changed), and while
    /// the desk is muted.
    public func offer(
        places: [YourModelSurvey.Place],
        survey: @Sendable ([YourModelSurvey.Place]) async -> [YourModelServer] = {
            await YourModelSurvey.survey($0)
        }
    ) async -> YourModelCandidate? {
        guard !isMuted, isOn(), !ShippedSetting.offerDeclined, helper() == nil, !places.isEmpty
        else { return nil }
        let servers = await survey(places)
        guard let best = YourModelPick.best(servers), YourModelPick.asksOnItsOwn(best),
            PlainModel.endpoint(best.address) != nil
        else { return nil }
        return best
    }

    /// Files the offered model as the person's, as the Your model page would have by default.
    public func accept(_ candidate: YourModelCandidate) {
        YourModelStore.choose(candidate, byHand: false)
    }
}
