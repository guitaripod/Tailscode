import CodingAgentKit
import Foundation

/// What a full window of each plan is worth at list prices, worked out from what the person's own
/// machines spent in it.
///
/// A provider says how much of a window is gone and never of what. Each server counts what the turns
/// on its machine would have cost since the window opened, so the sum over the machines, over the
/// share that is gone, is the whole. Three things keep that honest:
///
/// - Every machine heard from in the last two weeks has to have said its part of *this* window. A
///   machine that is asleep spends nothing, so its last word stands for it, and one that cannot read
///   the plan hands over what it spent and when.
/// - A window tells its worth once a quarter of it is gone. Before that a percent rounded to a whole
///   one is coarse to divide by, and the windows before it speak instead. Where there are none, a tenth
///   of a window is enough to begin with: it is right to within a twentieth, and soon better.
/// - Work no server saw, a chat in a browser or a computer without one, only ever makes a window look
///   smaller than it is. So of the windows held, the one worth the most is the nearest to the truth.
public struct QuotaWorthBook: Codable, Sendable, Equatable {
    struct Sample: Codable, Sendable, Equatable {
        var fraction: Double
        var usd: Double
        var worth: Double { usd / fraction }
    }

    struct Window: Codable, Sendable, Equatable {
        var holding: String
        var label: String
        var plan: String
        var fraction: Double
        var resetsAt: Date?
        /// Where the money is counted from: the window's opening, or an early reset of it.
        var since: Date?
        /// When a machine last spoke of it.
        var heardAt: Date?
        /// What each machine last said it spent in this window.
        var spent: [String: Double] = [:]
        /// The last whole reading of this window, and of the ones before it, the newest last.
        var sample: Sample?
        var past: [Sample] = []
        /// The ceiling the provider states itself, for a window that is sold in money.
        var stated: Double?

        /// Nil until something is known.
        var worth: Double? {
            if let stated { return stated }
            let samples = past + [sample].compactMap { $0 }
            if let whole = samples.filter({ $0.fraction >= QuotaWorthBook.enough }).map(\.worth).max() { return whole }
            return samples.filter { $0.fraction >= QuotaWorthBook.begins }.max { $0.fraction < $1.fraction }?.worth
        }
    }

    static let enough = 0.25
    static let begins = 0.1
    static let remembers: TimeInterval = 14 * 86_400
    static let pastWindows = 3

    private(set) var windows: [String: Window] = [:]
    /// When each machine was last heard from about each account.
    private(set) var machines: [String: [String: Date]] = [:]

    public init() {}

    static func key(_ holding: String, _ gauge: UsageQuota.Gauge) -> String {
        holding + "/" + gauge.label.lowercased()
    }

    /// Whether a gauge is a whole plan's week rather than one model's part of it.
    static func isWeek(_ label: String) -> Bool {
        let label = label.lowercased()
        return label.hasPrefix("weekly") && (!label.contains("·") || label.contains("all models"))
    }

    /// Takes in what the machines said just now. `reports` are theirs one by one, the ones that could
    /// not read the plan among them, and `holdings` the same readings as one account each. Returns
    /// whether anything is worth writing down.
    @discardableResult
    mutating func note(_ reports: [(String, UsageQuota)], holdings: [QuotaHolding], now: Date) -> Bool {
        let before = self
        windows = windows.filter { $0.value.heardAt.map { now.timeIntervalSince($0) < Self.remembers } ?? true }
        for holding in holdings {
            let own = reports.filter { Self.holding(of: $0.1, among: holdings)?.identity == holding.identity }
            hear(own, of: holding.identity, now: now)
            for gauge in holding.gauges where !QuotaReset.isReopened(gauge) {
                note(gauge, of: holding, reports: own.map(\.1), now: now)
            }
        }
        return self != before
    }

    /// The holding a machine's report went into: its account's, or the only one its provider has.
    private static func holding(of quota: UsageQuota, among holdings: [QuotaHolding]) -> QuotaHolding? {
        let own = QuotaRollup.identity(providerName: quota.providerName, accountID: quota.accountID)
        if let exact = holdings.first(where: { $0.identity == own }) { return exact }
        let family = QuotaRollup.identity(providerName: quota.providerName, accountID: nil)
        let kin = holdings.filter { QuotaRollup.identity(providerName: $0.providerName, accountID: nil) == family }
        return kin.count == 1 ? kin[0] : nil
    }

    /// Writes down who works on an account. A server from before they counted money is one too: it
    /// goes by its name until it is new enough to have an id, and its part is owed until then.
    private mutating func hear(_ reports: [(String, UsageQuota)], of holding: String, now: Date) {
        var heard = machines[holding] ?? [:]
        for (name, quota) in reports {
            if let machine = quota.spentBy {
                heard[name] = nil
                heard[machine] = now
            } else if holding.hasPrefix("claude") {
                heard[name] = now
            }
        }
        heard = heard.filter { now.timeIntervalSince($0.value) < Self.remembers }
        machines[holding] = heard.isEmpty ? nil : heard
    }

    private mutating func note(_ gauge: UsageQuota.Gauge, of holding: QuotaHolding, reports: [UsageQuota], now: Date) {
        let isSold = gauge.limitUSD != nil && (gauge.currency ?? "USD").uppercased() == "USD"
        guard isSold || Self.isWeek(gauge.label) || reports.contains(where: { $0.spentBy != nil }) else { return }
        let readings = reports.compactMap { quota in
            quota.gauges.first { Self.isSame($0, gauge) }.map { (quota, $0) }
        }
        let since = readings.lazy.compactMap(\.1.spentSince).max() ?? Self.opening(of: gauge)
        var held = turned(to: gauge, since: since, plan: holding.quota.subtitle, holding: holding.identity)
        held.fraction = gauge.fraction
        held.heardAt = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 3600).rounded(.down) * 3600)
        held.stated = isSold ? gauge.limitUSD : nil
        for (quota, reading) in readings where quota.live {
            if let machine = quota.spentBy { held.spent[machine] = reading.spentUSD }
        }
        if let since {
            for quota in reports {
                guard let machine = quota.spentBy, let spend = quota.spend else { continue }
                held.spent[machine] = Self.sum(spend, since: since, of: gauge)
            }
        }
        let owed = (machines[holding.identity] ?? [:]).keys
        let usd = held.spent.values.reduce(0, +)
        if !owed.isEmpty, owed.allSatisfy({ held.spent[$0] != nil }), usd > 0, gauge.fraction > 0, gauge.fraction <= 1 {
            held.sample = Sample(fraction: gauge.fraction, usd: usd)
        }
        windows[Self.key(holding.identity, gauge)] = held
    }

    /// The page a reading is written on: the one held, or a new one when the window is another one
    /// than that, with the pages before it forgotten when the plan is another.
    private func turned(to gauge: UsageQuota.Gauge, since: Date?, plan: String, holding: String) -> Window {
        guard var held = windows[Self.key(holding, gauge)] else {
            return Window(
                holding: holding, label: gauge.label, plan: plan, fraction: gauge.fraction, resetsAt: gauge.resetsAt,
                since: since)
        }
        func isMoved(_ before: Date?, _ after: Date?) -> Bool {
            guard let before, let after else { return false }
            return abs(before.timeIntervalSince(after)) >= QuotaRollup.distinctWindows
        }
        let isOther = !plan.isEmpty && !held.plan.isEmpty && held.plan != plan
        if isOther || isMoved(held.resetsAt, gauge.resetsAt) || isMoved(held.since, since) {
            held.past = isOther ? [] : Array((held.past + [held.sample].compactMap { $0 }).suffix(Self.pastWindows))
            held.sample = nil
            held.spent = [:]
        }
        if !plan.isEmpty { held.plan = plan }
        held.resetsAt = gauge.resetsAt ?? held.resetsAt
        held.since = since ?? held.since
        return held
    }

    private static func isSame(_ reading: UsageQuota.Gauge, _ gauge: UsageQuota.Gauge) -> Bool {
        guard reading.label.lowercased() == gauge.label.lowercased() else { return false }
        guard let one = reading.resetsAt, let other = gauge.resetsAt else { return true }
        return abs(one.timeIntervalSince(other)) < QuotaRollup.distinctWindows
    }

    /// Where a window opened when nobody says: a week or a session before it ends.
    private static func opening(of gauge: UsageQuota.Gauge) -> Date? {
        if let startsAt = gauge.startsAt { return startsAt }
        let label = gauge.label.lowercased()
        let span: TimeInterval? = label.hasPrefix("weekly") ? 7 * 86_400 : label.contains("5-hour") ? 5 * 3600 : nil
        guard let span, gauge.trustedReset else { return nil }
        return gauge.resetsAt?.addingTimeInterval(-span)
    }

    /// A machine's own table added up from where the window opened, for the model the window is of.
    private static func sum(_ spend: [UsageQuota.Spend], since: Date, of gauge: UsageQuota.Gauge) -> Double {
        let first = Int(since.timeIntervalSince1970.rounded()) - 150
        let parts = gauge.label.components(separatedBy: " · ")
        let family = parts.count > 1 && !isWeek(gauge.label) ? parts.last?.lowercased() : nil
        return spend.reduce(0) { sum, model in
            if let family, !model.model.lowercased().contains(family) { return sum }
            return zip(model.at, model.usd).reduce(sum) { $1.0 >= first ? $0 + $1.1 : $0 }
        }
    }

    /// The window a made-up unit is measured by: Claude's week where there is one, else the plan
    /// whose week is worth the most.
    var week: Window? {
        windows.values.filter { Self.isWeek($0.label) }.max {
            let (left, right) = (Self.rank($0), Self.rank($1))
            return left != right ? left.lexicographicallyPrecedes(right) : $0.holding > $1.holding
        }
    }

    private static func rank(_ window: Window) -> [Double] {
        [window.holding.hasPrefix("claude") ? 1 : 0, window.worth ?? 0]
    }

    public var weekUSD: Double? { week?.worth }

    /// The week as a gauge, for a preview.
    var weekGauge: UsageQuota.Gauge? {
        week.map {
            UsageQuota.Gauge(
                key: "week", label: $0.label, fraction: $0.fraction, resetsAt: $0.resetsAt, trustedReset: false,
                worthUSD: $0.worth, weeks: 1)
        }
    }

    /// The account a holding is filed under: its own, or where a stored reading lost whose it is, the
    /// only one its provider has.
    private func known(_ holding: String) -> String {
        guard !windows.values.contains(where: { $0.holding == holding }) else { return holding }
        let family = holding.prefix { $0 != "\u{1F}" }
        let kin = Set(windows.values.map(\.holding).filter { $0.prefix { $0 != "\u{1F}" } == family })
        return kin.count == 1 ? kin.first ?? holding : holding
    }

    /// Lays beside each window what a full one is worth and how many weeks that is.
    func price(_ quota: UsageQuota, holding: String) -> UsageQuota {
        guard !windows.isEmpty, !quota.gauges.isEmpty else { return quota }
        let week = week
        let holding = known(holding)
        var quota = quota
        quota.gauges = quota.gauges.map { gauge in
            guard !(gauge.usedUSD != nil && gauge.limitUSD == nil) else { return gauge }
            let key = Self.key(holding, gauge)
            var gauge = gauge
            gauge.worthUSD = windows[key]?.worth
            if let week, Self.key(week.holding, gauge) == key, week.label.lowercased() == gauge.label.lowercased() {
                gauge.weeks = 1
            } else if let worth = gauge.worthUSD, let whole = week?.worth, whole > 0 {
                gauge.weeks = worth / whole
            }
            return gauge
        }
        return quota
    }
}

/// Keeps the book on the device. A few windows of a few numbers, so it sits with the settings, where
/// a launch reads it without waiting for a server.
public enum QuotaWorthStore {
    static let key = "tailscode.money.worth"
    private static let unitKey = "tailscode.money.unit"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var held: Held?
    /// What the demo's machines spent, which is nobody's money and is never written down.
    nonisolated(unsafe) private static var staged = Held(book: QuotaWorthBook())

    private struct Held {
        var book: QuotaWorthBook
        var weekUSD: Double?

        init(book: QuotaWorthBook) {
            self.book = book
            weekUSD = book.weekUSD
        }
    }

    public static var book: QuotaWorthBook { lock.withLock { heldLocked().book } }

    /// What a full week is worth, for a cost told in the person's unit. Read for every figure drawn.
    static var weekUSD: Double? { lock.withLock { heldLocked().weekUSD } }

    private static func heldLocked() -> Held {
        if DemoMode.isActive { return staged }
        if let held { return held }
        let book = UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(QuotaWorthBook.self, from: $0) } ?? QuotaWorthBook()
        let read = Held(book: book)
        held = read
        return read
    }

    private static func keepLocked(_ next: Held) {
        guard !DemoMode.isActive else {
            staged = next
            return
        }
        held = next
        if let data = try? JSONEncoder().encode(next.book) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// Writes the unit and the book where the app's widgets can read them.
    public static func lend(to suite: String) {
        guard !DemoMode.isActive else { return }
        let defaults = UserDefaults(suiteName: suite)
        defaults?.set(try? JSONEncoder().encode(QuotaUnitSetting.chosen), forKey: unitKey)
        defaults?.set(try? JSONEncoder().encode(book), forKey: key)
    }

    /// Takes them up in a widget's process, before it draws.
    public static func borrow(from suite: String) {
        let defaults = UserDefaults(suiteName: suite)
        func read<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
        MarkLookStore.lend(unit: read(QuotaUnit.self, unitKey) ?? .standard)
        let book = read(QuotaWorthBook.self, key) ?? QuotaWorthBook()
        lock.withLock { held = Held(book: book) }
    }

    /// Takes in what every machine answered in one poll, before anything folds them together.
    public static func learn(_ reports: [(String, UsageQuota)]) {
        note(reports, holdings: QuotaRollup.account(from: reports))
    }

    /// Takes in a poll's reports. What a full week is worth moves by a hair with every one of them, so
    /// the screens are told only when it became known or moved by a hundredth.
    static func note(_ reports: [(String, UsageQuota)], holdings: [QuotaHolding], now: Date = Date()) {
        let isNews = lock.withLock { () -> Bool in
            let before = heldLocked()
            var book = before.book
            guard book.note(reports, holdings: holdings, now: now) else { return false }
            let next = Held(book: book)
            keepLocked(next)
            guard let week = next.weekUSD else { return before.weekUSD != nil }
            return before.weekUSD.map { abs($0 - week) > $0 * 0.01 } ?? true
        }
        if isNews, QuotaUnitSetting.chosen.kind != .percent { StoreNotice.post(MoneySetting.didChange) }
    }
}
