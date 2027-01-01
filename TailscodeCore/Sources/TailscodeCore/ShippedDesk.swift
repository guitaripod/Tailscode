import CodingAgentKit
import Foundation

/// The app's one holder of what the fleet shipped, and of who may read it.
///
/// It keeps every server's ledger in memory for half a minute, so a second search, a chat's row
/// and a commit in the git panel all read the same answer without another round trip, and it is
/// the only place a model is asked to pick among commits. That ask keeps the rules a turn told in
/// short keeps: the device's own first (Apple Intelligence, never Private Cloud Compute) while the
/// app is in front and the device is neither hot nor saving power, unless another was picked by hand
/// (`DeviceLead`), and the filed one only at an address on this device or the person's own network
/// and only while its server already holds it in memory; never while a check or a bench has muted
/// the desk. A pick is kept for the words and commits it was made for, so the same
/// question is never asked twice. Nothing here is on a main thread and nothing waits on one.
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
    private let device: @Sendable () -> (any ShippedDeviceReader)?
    private var index: ShippedSearch.Index?
    private var loadedAt: Date?
    private var loading: Task<ShippedSearch.Index, Never>?
    private var muted = false
    private var sent = 0
    private var asleep: (key: String, at: Date)?
    private var verdicts: [String: Kept] = [:]
    private var deviceRestsUntil: Date?
    private var filingObserver: NSObjectProtocol?
    private var filed: Filing?

    /// Who the picks held were read under: the model filed, whether it goes before one in the device, and
    /// whether reading was on.
    private struct Filing: Equatable {
        let model: String?
        let isBeforeDevice: Bool
        let isOn: Bool
    }

    private var filing: Filing {
        let filed = helper()
        return Filing(
            model: filed?.identity, isBeforeDevice: !DeviceLead.leads(over: filed) && device() != nil, isOn: isOn())
    }

    /// A pick the reader made for one set of words over one set of commits, kept so the same
    /// question is never asked twice: a person who types a word, takes it back and types it again,
    /// or presses Return on words a model already read while they typed, gets the answer at once.
    private struct Kept {
        let verdict: ShippedAsk.Verdict
        let writer: String
        let place: String
        var at: Date
    }

    public init(
        transport: any NeuralGistTransport = NeuralGistURLTransport(),
        clock: @escaping @Sendable () -> Date = { Date() },
        helper: @escaping @Sendable () -> ImageGenHelper? = { YourModelStore.current() },
        isOn: @escaping @Sendable () -> Bool = { ShippedSetting.isOn },
        isReady: @escaping @Sendable (ImageGenHelper) async -> Bool = NeuralGistDesk.inMemory,
        device: @escaping @Sendable () -> (any ShippedDeviceReader)? = {
            NeuralGistDesk.shared.deviceModel as? any ShippedDeviceReader
        }
    ) {
        self.transport = transport
        self.clock = clock
        self.helper = helper
        self.isOn = isOn
        self.isReady = isReady
        self.device = device
        filed = filing
        filingObserver = NotificationCenter.default.addObserver(
            forName: ShippedSetting.didChange, object: nil, queue: nil
        ) { [weak self] _ in self?.refile() }
    }

    deinit {
        if let filingObserver { NotificationCenter.default.removeObserver(filingObserver) }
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

    /// Who reads the commits: the model the person runs themselves, or the one inside this device.
    public enum Reader: Sendable {
        case yours(ImageGenHelper)
        case device(any ShippedDeviceReader)

        /// Who it is, as a line beside the rows says it ("Pennyroyal", "Apple Intelligence").
        public var name: String {
            switch self {
            case .yours(let helper): helper.label ?? helper.model
            case .device(let model): model.name
            }
        }

        /// Where it reads, as the same line says it ("on desk", "on this iPhone").
        public var place: String {
            switch self {
            case .yours(let helper): YourModelWords.place(helper)
            case .device(let model): Localized.text("on %@", model.place)
            }
        }

        var isDevice: Bool {
            if case .device = self { return true }
            return false
        }
    }

    /// How long a server's word that the filed model is out of memory is believed. Typing asks at
    /// every pause.
    public static let readinessHolds: TimeInterval = 60
    /// The longest the device's own model may take over one pick before it is given up: a pick
    /// that lands after the person has read the rows for themselves is noise.
    public static let deviceLongest: TimeInterval = 10
    /// The fewest commits the device's own model is shown: its context is a few thousand tokens.
    static let deviceCandidates = 8
    static let keptVerdicts = 48

    /// The device's own model, when it can answer, the switch is on and the desk not muted.
    public var deviceReader: (any ShippedDeviceReader)? {
        guard !isMuted, isOn(), let model = device(), model.isAvailable else { return nil }
        return model
    }

    /// Whether anybody could read the rows this moment without the person doing anything: a
    /// model is filed, or the device has one of its own.
    public var hasReader: Bool { writer != nil || deviceReader != nil }

    /// Who reads now: the device's own model while the device may work (in front, not hot, not saving
    /// power) and is not at rest from the last pick, the filed one while its server holds it in memory,
    /// the filed one first where it was picked by hand, nobody otherwise. A filed model found out of memory is not
    /// looked for again for a minute; one found in memory is looked for before every pick, because a
    /// model its server swapped out since would be loaded by the ask itself.
    public func reader() async -> Reader? {
        let filed = writer
        let device = deviceReader.flatMap { $0.mayTell ? $0 : nil }
        if let device, DeviceLead.leads(over: filed), filed == nil || deviceRest == 0 { return .device(device) }
        if let filed, await ready(filed) { return .yours(filed) }
        return device.map(Reader.device)
    }

    private func ready(_ helper: ImageGenHelper) async -> Bool {
        let now = clock()
        if let asleep = lock.withLock({ asleep }), asleep.key == helper.identity,
            now.timeIntervalSince(asleep.at) < Self.readinessHolds
        {
            return false
        }
        let ready = await isReady(helper)
        lock.withLock { asleep = ready ? nil : (helper.identity, now) }
        return ready
    }

    /// How long the device's own model still rests after its last pick, zero when it may start.
    /// It shares the device with everything else, so it works at most a third of the time, and a
    /// ninth while the device is warm (`NeuralGistDevicePolicy`).
    public var deviceRest: TimeInterval {
        guard let until = lock.withLock({ deviceRestsUntil }) else { return 0 }
        return max(0, until.timeIntervalSince(clock()))
    }

    /// The board as a reader already ranked it for these words, without asking anyone. Nil when
    /// no pick for exactly these words over exactly these commits is held.
    public func kept(_ board: Board) -> Board? {
        guard board.rows.count > 1 else { return nil }
        let key = Self.key(board)
        guard let kept = lock.withLock({ () -> Kept? in
            guard let kept = verdicts[key] else { return nil }
            verdicts[key]?.at = clock()
            return kept
        }) else { return nil }
        return Self.apply(kept, to: board)
    }

    /// The board with the reader's pick first and its sentence on it. Nil when no model may be
    /// asked, when its server would have to load it, when there is nothing to choose between, or
    /// when what it wrote cannot be read: the board stays as matching left it. A pick already
    /// made for these words over these commits is given back without asking again.
    public func ranked(_ board: Board, by chosen: Reader? = nil) async -> Board? {
        await ranked(board, by: chosen, mayAskAnother: true)
    }

    private func ranked(_ board: Board, by chosen: Reader?, mayAskAnother: Bool) async -> Board? {
        if let kept = kept(board) { return kept }
        guard board.rows.count > 1 else { return nil }
        let found: Reader?
        if let chosen { found = chosen } else { found = await self.reader() }
        guard let reader = found else { return nil }
        let verdict: ShippedAsk.Verdict?
        switch reader {
        case .yours(let helper):
            guard let ask = ShippedAsk.make(query: board.query, rows: board.rows),
                let url = URL(string: helper.address + "/v1/chat/completions")
            else { return nil }
            lock.withLock { sent += 1 }
            let data = try? await transport.post(url, body: ask.body(model: helper.model))
            guard let read = data.flatMap(ask.read(completion:)) else {
                return mayAskAnother ? await stoodIn(for: helper, on: board) : nil
            }
            verdict = read
        case .device(let model):
            guard deviceRest == 0, model.mayTell,
                let ask = ShippedAsk.make(
                    query: board.query, rows: Array(board.rows.prefix(Self.deviceCandidates)))
            else { return nil }
            lock.withLock { sent += 1 }
            let began = clock()
            verdict = await Self.within(Self.deviceLongest) { await model.pick(ask) }
            let took = clock().timeIntervalSince(began)
            let rest = NeuralGistDevicePolicy.rest(afterTaking: took, warm: model.isWarm)
            lock.withLock { deviceRestsUntil = clock().addingTimeInterval(rest) }
            if verdict == nil, mayAskAnother, !Task.isCancelled, let filed = writer, await ready(filed) {
                return await ranked(board, by: .yours(filed), mayAskAnother: false)
            }
        }
        guard !Task.isCancelled, let verdict, !verdict.order.isEmpty else { return nil }
        let kept = Kept(verdict: verdict, writer: reader.name, place: reader.place, at: clock())
        lock.withLock {
            verdicts[Self.key(board)] = kept
            if verdicts.count > Self.keptVerdicts,
                let oldest = verdicts.min(by: { $0.value.at < $1.value.at })?.key
            {
                verdicts.removeValue(forKey: oldest)
            }
        }
        return Self.apply(kept, to: board)
    }

    /// The device's own model reads where the person's gave no answer, which is then left alone as long
    /// as one that is out of memory.
    private func stoodIn(for helper: ImageGenHelper, on board: Board) async -> Board? {
        guard !Task.isCancelled else { return nil }
        lock.withLock { asleep = (helper.identity, clock()) }
        guard let device = deviceReader, device.mayTell else { return nil }
        return await ranked(board, by: .device(device), mayAskAnother: false)
    }

    /// Forgets the picks once the filing they were read under has changed. The notice is shared
    /// with everything the image and model stores keep, so most of them change nothing here.
    private func refile() {
        let now = filing
        let changed = lock.withLock { () -> Bool in
            defer { filed = now }
            return filed != nil && filed != now
        }
        if changed { forgetPicks() }
    }

    /// Forgets every pick held: the person filed another model, or turned the reading off, and a
    /// pick one reader made is never shown as another's.
    public func forgetPicks() {
        lock.withLock {
            verdicts.removeAll()
            asleep = nil
        }
    }

    private static func apply(_ kept: Kept, to board: Board) -> Board {
        var ranked = board
        ranked.rows = ShippedAsk.apply(kept.verdict, to: board.rows)
        ranked.ranking = .ranked(writer: kept.writer, place: kept.place)
        return ranked
    }

    /// The words as a person means them and the commits they were matched to: the same
    /// question, whatever the spacing or the case.
    static func key(_ board: Board) -> String {
        let words = board.query.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words + "\u{1}" + board.rows.prefix(ShippedAsk.mostCandidates).map(\.id).joined(separator: "\u{2}")
    }

    private static func within<T: Sendable>(
        _ seconds: TimeInterval, _ work: @escaping @Sendable () async -> T?
    ) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(for: .seconds(seconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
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
        lock.withLock { asleep = nil }
    }

    /// Whether to ask the person to set up a model of their own under the rows: there is a
    /// choice to make between commits, nobody could read them, and they have not said not now.
    public var invites: Bool {
        !isMuted && isOn() && !ShippedSetting.inviteDeclined && helper() == nil && deviceReader == nil
    }
}
