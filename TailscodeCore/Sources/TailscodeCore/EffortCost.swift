import CodingAgentKit
import Foundation

/// What a turn has cost at each effort level of each model on this device, remembered across
/// sessions, so the ladder can put a price beside every level.
///
/// Every figure is the server's own `costUSD` for a settled turn: metered API prices, never a
/// bill. A level with enough turns of its own quotes their mean; a level with a few quotes that
/// mean as an estimate; a level with none is scaled from the model's best-known level by its
/// tier (`relativeCost`), and says it is an estimate. A level nobody can place, and a model this
/// device has not watched, quote nothing rather than a number made up.
public final class EffortCostLedger: @unchecked Sendable {
    public static let shared = EffortCostLedger()

    public struct Quote: Sendable, Equatable {
        public let dollars: Double
        public let measured: Bool
        public let turns: Int
    }

    struct Account: Codable, Equatable {
        var samples: Int = 0
        var dollars: Double = 0
        var mean: Double { samples > 0 ? dollars / Double(samples) : 0 }
    }

    private struct Book: Codable {
        var accounts: [String: [String: Account]] = [:]
        var recorded: [String] = []
    }

    static let defaultsKey = "tailscode.effort.cost"
    /// Turns a level needs of its own before its mean is a measurement rather than an estimate.
    static let measuredQuorum = 20
    /// Turns a level needs before its mean is worth quoting at all, or scaling another level from.
    static let anchorQuorum = 5
    static let decayThreshold = 256
    static let recordedRing = 512
    static let serverKey = "·server"

    private let lock = NSLock()
    private var book: Book
    private var seen: Set<String>
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.defaultsKey),
            let decoded = try? JSONDecoder().decode(Book.self, from: data)
        {
            book = decoded
        } else {
            book = Book()
        }
        seen = Set(book.recorded)
    }

    /// Feeds one transcript message. Only a settled, priced assistant turn with a model and the
    /// level it ran at counts, and each turn once, so a row build may call it on every message
    /// every time. A turn whose server did not say its level (a bridge before 1.65.0) is left out
    /// rather than counted against a level it may not have run at.
    public func note(_ message: ChatMessage) {
        guard message.role == .assistant, !message.isStreaming, message.error == nil,
            let cost = message.costUSD, let model = message.modelID,
            let effort = message.reasoningEffort, !effort.isEmpty
        else { return }
        record(turnID: message.id, model: model, effort: effort, cost: cost)
    }

    public func record(turnID: String, model: String, effort: String?, cost: Double) {
        let model = Self.modelKey(model)
        guard cost > 0, cost.isFinite, !model.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        guard !seen.contains(turnID) else { return }
        seen.insert(turnID)
        book.recorded.append(turnID)
        if book.recorded.count > Self.recordedRing {
            let dropped = book.recorded.prefix(book.recorded.count - Self.recordedRing)
            seen.subtract(dropped)
            book.recorded.removeFirst(dropped.count)
        }
        let level = Self.levelKey(effort)
        var account = book.accounts[model, default: [:]][level] ?? Account()
        if account.samples >= Self.decayThreshold {
            account.samples /= 2
            account.dollars /= 2
        }
        account.samples += 1
        account.dollars += cost
        book.accounts[model, default: [:]][level] = account
        if let data = try? JSONEncoder().encode(book) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    /// What a turn of this model at this level runs here, or nil where nothing honest can be said.
    public func quote(model: String?, level: String?) -> Quote? {
        guard let model else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let accounts = Self.accounts(for: Self.modelKey(model), in: book.accounts) else {
            return nil
        }
        let own = accounts[Self.levelKey(level)]
        if let own, own.samples >= Self.anchorQuorum {
            return Quote(
                dollars: own.mean, measured: own.samples >= Self.measuredQuorum, turns: own.samples)
        }
        guard let level, let target = Self.relativeCost(level) else { return nil }
        let anchor = accounts
            .filter { $0.value.samples >= Self.anchorQuorum && $0.key != Self.serverKey }
            .compactMap { key, account in Self.relativeCost(key).map { (account, $0) } }
            .max { $0.0.samples < $1.0.samples }
        guard let (account, weight) = anchor else { return nil }
        return Quote(dollars: account.mean * target / weight, measured: false, turns: 0)
    }

    /// How much a turn at a level costs against a turn at medium, for scaling a level this device
    /// has not watched from one it has. Thinking is most of the difference between levels, and
    /// these are its typical ratios; the power and a word asking the model to decide have no tier
    /// and so no estimate.
    static func relativeCost(_ level: String) -> Double? {
        guard let entry = EffortVocabulary.entry(level) else { return nil }
        switch entry.role {
        case .off: return 0.35
        case .floor: return 0.45
        case .automatic, .power: return nil
        case .level: break
        }
        switch entry.tier {
        case 1: return 0.6
        case 2: return 1
        case 3: return 1.6
        case 4: return 2.4
        case 5: return 3.4
        default: return nil
        }
    }

    static func levelKey(_ level: String?) -> String {
        level.map(EffortVocabulary.key) ?? serverKey
    }

    /// A model's name without its provider, in one case, so a selection's id and a turn's id meet.
    static func modelKey(_ model: String) -> String {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.split(separator: "/").last.map(String.init) ?? trimmed
    }

    private static func accounts(
        for model: String, in all: [String: [String: Account]]
    ) -> [String: Account]? {
        if let exact = all[model] { return exact }
        return all.filter { $0.key.hasPrefix(model) || model.hasPrefix($0.key) }
            .max { $0.key.count < $1.key.count }?.value
    }
}

/// The price beside a rung, in the person's currency.
public enum EffortCostQuote {
    public static func line(_ quote: EffortCostLedger.Quote) -> String {
        let money = Money.estimate(quote.dollars)
        return quote.measured
            ? Localized.text("avg %@ a turn", money)
            : Localized.text("est. %@ a turn", money)
    }

    public static func line(model: String?, level: String?, ledger: EffortCostLedger = .shared)
        -> String?
    {
        ledger.quote(model: model, level: level).map(line)
    }
}

/// The one-time word when a level is chosen that costs clearly more than the one it replaces.
///
/// It speaks while the person has not turned it off, at most once a run, and only when both levels
/// can be priced and the new one is at least half again the old: a step that costs about the same
/// is not news. Turning it off is for good, kept with the other effort settings.
public enum EffortCostTip {
    public struct Notice: Sendable, Equatable {
        public let title: String
        public let message: String
        public static var keep: String { Localized.text("OK") }
        public static var silence: String { Localized.text("Don't show again") }
    }

    static let defaultsKey = "tailscode.effort.costTip.off"
    static let threshold = 1.5
    nonisolated(unsafe) private static var spokenThisRun = false
    private static let lock = NSLock()

    public static func notice(
        model: String?, from old: String?, to new: String?,
        ledger: EffortCostLedger = .shared, defaults: UserDefaults = .standard
    ) -> Notice? {
        guard !defaults.bool(forKey: defaultsKey), let new, !EffortVocabulary.same(old, new),
            let before = ledger.quote(model: model, level: old),
            let after = ledger.quote(model: model, level: new), before.dollars > 0
        else { return nil }
        let ratio = after.dollars / before.dollars
        guard ratio >= threshold else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard !spokenThisRun else { return nil }
        spokenThisRun = true
        let oldWord = old ?? Localized.text("server decides")
        return Notice(
            title: Localized.text(
                "%@ costs about %@× %@", new, String(format: "%.1f", ratio), oldWord),
            message: Localized.text(
                "A turn at %@ has run about %@ here, against %@ at %@. Prices are metered API rates; a subscription bills a flat fee. The ladder shows each level's price.",
                new, Money.estimate(after.dollars), Money.estimate(before.dollars), oldWord))
    }

    public static func silence(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: defaultsKey)
    }

    static func resetRun() {
        lock.lock()
        spokenThisRun = false
        lock.unlock()
    }
}
