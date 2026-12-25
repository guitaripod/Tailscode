import Foundation
import Synchronization

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// What the world knows about a model that its own catalog does not say: when it came out, what
/// it costs by the token, how it scores, whether its weights are open, when it is being retired,
/// and how much of OpenRouter's traffic it carried over the last week.
///
/// It comes from OpenRouter's two public, keyless reads, the model catalog and the weekly token
/// ranking, and is matched to a row by the model's identity alone (`ModelIntel.key`), so a model
/// reached through Anthropic, OpenCode Go, Ollama or a person's own GPU wears the same facts as
/// the one OpenRouter sells. A build that is not the same model (an uncensored finetune, a
/// renamed quantization) has a different key and wears nothing.
public struct ModelIntel: Sendable, Hashable, Codable {
    public let key: String
    public let name: String
    public let openRouterID: String
    public let released: Date?
    public let contextLength: Int?
    /// Dollars per million tokens, as OpenRouter lists them. Zero is free; nil is unpublished.
    public var inputPrice: Double?
    public var outputPrice: Double?
    /// Artificial Analysis's intelligence index, as OpenRouter carries it.
    public let intelligence: Int?
    /// Artificial Analysis's coding agent index: how well it does the work an agent is given.
    public let codingAgent: Int?
    public let openWeights: Bool
    public let expires: Date?
    /// The model's tokens over the ranking's week, all its snapshots and variants together.
    public var weekTokens: Double?
    /// The week against the one before, as a fraction: 0.65 is up 65%. Nil for a model with no
    /// week before it.
    public var weekChange: Double?
    /// Its place in the week by tokens, counted from 1.
    public var rank: Int?

    public init(
        key: String, name: String, openRouterID: String, released: Date? = nil,
        contextLength: Int? = nil, inputPrice: Double? = nil, outputPrice: Double? = nil,
        intelligence: Int? = nil, codingAgent: Int? = nil, openWeights: Bool = false, expires: Date? = nil,
        weekTokens: Double? = nil, weekChange: Double? = nil, rank: Int? = nil
    ) {
        self.key = key
        self.name = name
        self.openRouterID = openRouterID
        self.released = released
        self.contextLength = contextLength
        self.inputPrice = inputPrice
        self.outputPrice = outputPrice
        self.intelligence = intelligence
        self.codingAgent = codingAgent
        self.openWeights = openWeights
        self.expires = expires
        self.weekTokens = weekTokens
        self.weekChange = weekChange
        self.rank = rank
    }

    static let dropWords: Set<String> = ModelChooser.servingWords.union(["batch", "beta", "alpha", "stable"])

    /// The identity a model id is matched by on every catalog: the id's last path segment with
    /// its serving tag (`:free`, `:cloud`), date and build stamps and serving words taken off,
    /// then read as a line and a release (`ModelLineage`) so `claude-opus-5-5`,
    /// `anthropic/claude-opus-5.5` and `claude-opus-5-5-20260921` are one model. An id that has
    /// no release number is matched by its remaining words exactly. Nil for an id that says
    /// nothing, and for OpenRouter's own aliases (`~google/gemini-neon-latest`, `openrouter/auto`).
    public static func key(for modelID: String) -> String? {
        let lowered = modelID.lowercased().trimmingCharacters(in: .whitespaces)
        guard !lowered.isEmpty, !lowered.hasPrefix("~"), !lowered.hasPrefix("openrouter/") else {
            return nil
        }
        var tail = lowered.split(separator: "/").last.map(String.init) ?? lowered
        if let colon = tail.firstIndex(of: ":") { tail = String(tail[..<colon]) }
        let tokens = tail.split(whereSeparator: { "-_. @+".contains($0) }).map(String.init).filter { token in
            !dropWords.contains(token) && !(token.count >= 4 && token.allSatisfy(\.isNumber))
        }
        guard !tokens.isEmpty else { return nil }
        let cleaned = tokens.joined(separator: "-")
        if let lineage = ModelLineage.of(cleaned) {
            return lineage.family + "|" + lineage.version.map(String.init).joined(separator: ".")
        }
        guard tokens.contains(where: { $0.contains(where: \.isLetter) }) else { return nil }
        return tokens.joined(separator: " ")
    }

    /// Whole days since release on `now`'s calendar day, or nil without a date.
    public func age(now: Date) -> Int? {
        released.map { max(0, Int(now.timeIntervalSince($0) / 86_400)) }
    }
}

/// One read of OpenRouter, kept whole: every model by its key, the week the ranking covers, and what
/// it and OpenCode Zen give away.
public struct ModelIntelBook: Sendable, Equatable, Codable {
    public let entries: [String: ModelIntel]
    public let fetchedAt: Date
    /// The last day the ranking's week counted, when a ranking came with the catalog.
    public let weekEnding: Date?
    /// Every token the ranking's week counted, the share's denominator.
    public let weekTotal: Double?
    /// The models that cost nothing, by ``FreeModel/route``. Nil in a book an older version kept.
    public let free: [String: FreeModel]?

    public init(
        entries: [String: ModelIntel], fetchedAt: Date, weekEnding: Date?, weekTotal: Double?, free: [FreeModel]? = nil
    ) {
        self.entries = entries
        self.fetchedAt = fetchedAt
        self.weekEnding = weekEnding
        self.weekTotal = weekTotal
        self.free = free.map { Dictionary($0.map { ($0.route, $0) }, uniquingKeysWith: { first, _ in first }) }
    }

    public func intel(for modelID: String) -> ModelIntel? {
        ModelIntel.key(for: modelID).flatMap { entries[$0] }
    }

    /// A model's share of the week, as a fraction.
    public func share(of intel: ModelIntel) -> Double? {
        guard let tokens = intel.weekTokens, let total = weekTotal, total > 0 else { return nil }
        return tokens / total
    }

    /// Whether the ranking is recent enough to say what is rising: a week read more than ten
    /// days ago is history, not news.
    public func ranksAreCurrent(now: Date) -> Bool {
        guard weekTotal != nil else { return false }
        return now.timeIntervalSince(fetchedAt) < 10 * 86_400
    }

    /// Reads the catalog (`/api/v1/models`) and, when there is one, the ranking. Nil when the
    /// catalog is not the shape OpenRouter publishes, so a changed or failed read keeps the last
    /// good book rather than replacing it with nothing. A model that is only listed as a free one
    /// is an entry too. `zen` is OpenCode Zen's model list; without it what `previous` read of it
    /// stands, for as long as a price list is good for.
    public static func read(
        models: Data, rankings: Data?, zen: Data? = nil, previous: ModelIntelBook? = nil, now: Date
    ) -> ModelIntelBook? {
        guard let root = try? JSONSerialization.jsonObject(with: models) as? [String: Any],
            let list = root["data"] as? [[String: Any]]
        else { return nil }
        var entries: [String: ModelIntel] = [:]
        var tails: [String: Int] = [:]
        for item in list {
            guard let id = item["id"] as? String, !id.contains(":"), let key = ModelIntel.key(for: id)
            else { continue }
            let tail = id.split(separator: "/").last.map(\.count) ?? id.count
            if let held = tails[key], held <= tail { continue }
            tails[key] = tail
            entries[key] = intel(item, id: id, key: key)
        }
        var free: [FreeModel] = []
        for item in list {
            guard let gift = FreeModel.openRouter(item, now: now) else { continue }
            free.append(gift)
            if entries[gift.key] == nil { entries[gift.key] = intel(item, id: gift.id, key: gift.key) }
        }
        free += zen.flatMap { FreeModel.zen($0, knowing: entries, now: now) }
            ?? (previous?.free ?? [:]).values.filter { $0.service == .zen }
        guard entries.count >= 10 else { return nil }
        var weekEnding: Date?
        var weekTotal: Double?
        if let rankings, let week = Self.week(rankings) {
            weekEnding = week.ending
            weekTotal = week.total
            for (key, sum) in week.byKey {
                guard var held = entries[key] else { continue }
                held.weekTokens = sum.tokens
                held.weekChange = sum.previous > 0 ? sum.tokens / sum.previous - 1 : nil
                held.rank = sum.rank
                entries[key] = held
            }
        }
        return ModelIntelBook(
            entries: entries, fetchedAt: now, weekEnding: weekEnding, weekTotal: weekTotal, free: free)
    }

    private static func intel(_ item: [String: Any], id: String, key: String) -> ModelIntel {
        let pricing = item["pricing"] as? [String: Any]
        let benchmarks = item["benchmarks"] as? [String: Any]
        let analysis = benchmarks?["artificial_analysis"] as? [String: Any]
        let rawName = item["name"] as? String ?? id
        let name = rawName.range(of: ": ").map { String(rawName[$0.upperBound...]) } ?? rawName
        return ModelIntel(
            key: key, name: FreeModel.plain(name), openRouterID: id,
            released: number(item["created"]).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil },
            contextLength: number(item["context_length"]).map { Int($0) }.flatMap { $0 > 0 ? $0 : nil },
            inputPrice: perMillion(pricing?["prompt"]), outputPrice: perMillion(pricing?["completion"]),
            intelligence: number(analysis?["intelligence_index"]).map { Int($0.rounded()) },
            codingAgent: number(analysis?["coding_agent_index"]).map { Int($0.rounded()) },
            openWeights: item["is_open_weight"] as? Bool ?? false,
            expires: (item["expiration_date"] as? String).flatMap(day))
    }

    struct WeekSum {
        var tokens: Double = 0
        var previous: Double = 0
        var rank = 0
    }

    /// The ranking's rows summed per model key: a model's snapshots and its free, batch and
    /// enclave variants are one model, and the week before is worked back from each row's change.
    static func week(_ data: Data) -> (byKey: [String: WeekSum], total: Double, ending: Date?)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rows = root["data"] as? [[String: Any]], !rows.isEmpty
        else { return nil }
        var byKey: [String: WeekSum] = [:]
        var total = 0.0
        var ending: Date?
        for row in rows {
            guard let slug = row["model_permaslug"] as? String else { continue }
            let tokens = number(row["rankingMetricValue"])
                ?? ((number(row["total_prompt_tokens"]) ?? 0) + (number(row["total_completion_tokens"]) ?? 0))
            guard tokens > 0 else { continue }
            total += tokens
            if let stamp = (row["date"] as? String).flatMap({ day(String($0.prefix(10))) }),
                ending.map({ stamp > $0 }) ?? true
            {
                ending = stamp
            }
            guard let key = ModelIntel.key(for: slug) else { continue }
            var sum = byKey[key] ?? WeekSum()
            sum.tokens += tokens
            if let change = number(row["change"]), change > -1 { sum.previous += tokens / (1 + change) }
            byKey[key] = sum
        }
        guard total > 0 else { return nil }
        for (place, key) in byKey.keys.sorted(by: { byKey[$0]!.tokens > byKey[$1]!.tokens }).enumerated() {
            byKey[key]?.rank = place + 1
        }
        return (byKey, total, ending)
    }

    static func number(_ value: Any?) -> Double? {
        switch value {
        case let value as Double: return value.isFinite ? value : nil
        case let value as Int: return Double(value)
        case let value as NSNumber: return value.doubleValue
        case let value as String: return Double(value)
        default: return nil
        }
    }

    private static func perMillion(_ value: Any?) -> Double? {
        guard let perToken = number(value), perToken >= 0 else { return nil }
        return perToken * 1_000_000
    }

    static func day(_ text: String) -> Date? {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

/// Keeps the book: read from disk once, refreshed from OpenRouter at most twice a day and only
/// when something asks for it, one request at a time, a failure left alone for an hour. Nothing
/// about the person is sent: every read is a plain public GET.
public final class ModelIntelDesk: @unchecked Sendable {
    /// A unit test process never reads the book an installed app left on the same machine, so a
    /// list built under test is the same list everywhere.
    public static let shared = ModelIntelDesk(folder: TailscodeFolder.isUnderTest ? nil : defaultFolder)
    public static let catalogURL = URL(string: "https://openrouter.ai/api/v1/models")!
    public static let rankingURL = URL(string: "https://openrouter.ai/api/frontend/v1/public/stats/rankings/models")!
    public static let zenURL = URL(string: "https://opencode.ai/zen/v1/models")!
    public static let didChange = Notification.Name("tailscode.modelIntel.didChange")
    static let refreshEvery: TimeInterval = 12 * 3600
    static let retryAfter: TimeInterval = 3600
    /// Past this a book's prices and scores are too old to show at all.
    static let goodFor: TimeInterval = 30 * 86_400

    /// A check, a bench or a demo is running: no fetch, no book, so every list reads the same on
    /// every machine.
    nonisolated(unsafe) public static var isMuted = false


    /// After a suggestion is turned down, none is offered for a week.
    static let restAfterSkip: TimeInterval = 7 * 86_400

    private struct State {
        var book: ModelIntelBook?
        var planted = false
        var loaded = false
        var fetching = false
        var lastAttempt: Date?
        var skipped = Skipped()
        var skippedLoaded = false
    }

    private let state = Mutex(State())
    private let clock: @Sendable () -> Date
    private let fetch: @Sendable (URL) async -> Data?
    private let folder: URL?

    public init(
        folder: URL? = ModelIntelDesk.defaultFolder, clock: @escaping @Sendable () -> Date = { Date() },
        fetch: @escaping @Sendable (URL) async -> Data? = ModelIntelDesk.download
    ) {
        self.folder = folder
        self.clock = clock
        self.fetch = fetch
    }

    public static let defaultFolder: URL? = TailscodeFolder.support
        .appendingPathComponent("ModelIntel", isDirectory: true)

    public static let download: @Sendable (URL) async -> Data? = { url in
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return data
    }

    struct Skipped: Codable, Equatable {
        var keys: Set<String> = []
        var restUntil: Date?
    }

    private var bookFile: URL? { folder?.appendingPathComponent("book.json") }
    private var skippedFile: URL? { folder?.appendingPathComponent("skipped.json") }

    /// The book, when one is held and young enough to show. Never fetches.
    public func book() -> ModelIntelBook? {
        if let planted = state.withLock({ $0.planted ? $0.book : nil }) { return planted }
        guard !Self.isMuted else { return nil }
        let now = clock()
        let held = state.withLock { state -> ModelIntelBook? in
            if !state.loaded {
                state.loaded = true
                state.book = bookFile.flatMap { try? Data(contentsOf: $0) }
                    .flatMap { try? JSONDecoder().decode(ModelIntelBook.self, from: $0) }
            }
            return state.book
        }
        guard let held, now.timeIntervalSince(held.fetchedAt) < Self.goodFor else { return nil }
        return held
    }

    /// Asks OpenRouter again when the book is older than half a day. Safe to call on every open
    /// of a list: it returns at once and posts `didChange` when a new book lands.
    public func refreshIfStale() {
        guard !Self.isMuted, folder != nil else { return }
        let now = clock()
        let current = book()
        let due = state.withLock { state -> Bool in
            guard !state.fetching else { return false }
            if let current, current.free != nil, now.timeIntervalSince(current.fetchedAt) < Self.refreshEvery { return false }
            if let last = state.lastAttempt, now.timeIntervalSince(last) < Self.retryAfter { return false }
            state.fetching = true
            state.lastAttempt = now
            return true
        }
        guard due else { return }
        Task.detached { [self] in
            async let catalog = fetch(Self.catalogURL)
            async let ranking = fetch(Self.rankingURL)
            async let gifts = fetch(Self.zenURL)
            let (models, rankings, zen) = await (catalog, ranking, gifts)
            let read = models.flatMap {
                ModelIntelBook.read(models: $0, rankings: rankings, zen: zen, previous: current, now: clock())
            }
            let landed = state.withLock { state -> Bool in
                state.fetching = false
                guard let read, !state.planted else { return false }
                state.book = read
                state.loaded = true
                return true
            }
            guard landed, let read else { return }
            write(read)
            StoreNotice.post(Self.didChange)
        }
    }

    /// Puts a book in place as if it had just been read, for a check or a planted demo.
    public func plant(_ book: ModelIntelBook?) {
        state.withLock {
            $0.book = book
            $0.planted = book != nil
            $0.loaded = book != nil
        }
        StoreNotice.post(Self.didChange)
    }

    private func write(_ book: ModelIntelBook) {
        guard let folder, let file = bookFile, let data = try? JSONEncoder().encode(book) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// The models a person said not to suggest again, by key.
    public func skipped() -> Set<String> { heldSkips().keys }

    /// Whether suggestions are resting after one was turned down.
    public func isResting() -> Bool {
        guard let until = heldSkips().restUntil else { return false }
        return clock() < until
    }

    private func heldSkips() -> Skipped {
        state.withLock { state in
            if !state.skippedLoaded {
                state.skippedLoaded = true
                state.skipped = skippedFile.flatMap { try? Data(contentsOf: $0) }
                    .flatMap { try? JSONDecoder().decode(Skipped.self, from: $0) } ?? Skipped()
            }
            return state.skipped
        }
    }

    /// Never suggest this model again on this device, and suggest nothing for a week.
    public func skip(_ key: String) {
        var next = heldSkips()
        next.keys.insert(key)
        next.restUntil = clock().addingTimeInterval(Self.restAfterSkip)
        keep(next)
    }

    /// Takes a turn-down back and ends the rest it began, for a check that made one.
    public func unskip(_ key: String) {
        var next = heldSkips()
        next.keys.remove(key)
        next.restUntil = nil
        keep(next)
    }

    private func keep(_ next: Skipped) {
        state.withLock { $0.skipped = next }
        if let folder, let file = skippedFile, let data = try? JSONEncoder().encode(next) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        StoreNotice.post(Self.didChange)
    }
}
