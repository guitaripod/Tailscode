import CodingAgentKit
import Foundation

/// One provider's quota as the account holds it, with the machines that answered for it.
public struct QuotaHolding: Sendable, Equatable {
    public let quota: UsageQuota
    public let machines: [String]
    /// The machines that tried to read this account and could not. They are not provenance for a
    /// live card, but they are the answer when the card has no numbers.
    public let failedMachines: [String]
    /// The account this holding belongs to, when the provider names one. Two machines on different
    /// accounts of one provider are separate holdings even though they wear the same provider name.
    public let accountID: String?

    public init(
        quota: UsageQuota, machines: [String], failedMachines: [String] = [],
        accountID: String? = nil
    ) {
        self.quota = quota
        self.machines = machines
        self.failedMachines = failedMachines
        self.accountID = accountID
    }

    /// The hottest window in this provider's quota — how close the account is to a wall, and the
    /// order a reader wants these in.
    public var peak: Double {
        quota.gauges.map(\.fraction).max() ?? 0
    }

    public var isShared: Bool { machines.count > 1 }

    /// Who this holding is: its provider and, when the provider names one, its account. Two
    /// accounts of one provider are two holdings, so anything that keys state to a holding — the
    /// strip's lines, the widget's stored snapshot — keys it by this rather than by the provider.
    public var identity: String {
        QuotaRollup.identity(
            providerName: quota.providerName, accountID: accountID ?? quota.accountID)
    }
}

/// A limit belongs to the account, not to the machine that happened to be asked. Every server
/// signed into the same provider reports the same windows, so a card per machine says one true
/// thing three times and wears a hostname that carries no information — the reader already knows
/// which machines they own. The rollup folds every server's report into one holding per provider,
/// keeping the reading of each window that knows the most (``fold(_:live:_:live:)``) and the most
/// trustworthy reset, and remembers who answered so a surface can name machines only when there is
/// more than one to name.
public enum QuotaRollup {
    /// One holding per provider, tightest window first, from every server's report. A window
    /// whose stated reset has passed by `now` is read as reset before anything is folded
    /// (``QuotaReset``).
    ///
    /// Each window leaves with what a full one is worth, where `book` knows (``QuotaWorthBook``).
    public static func account(
        from reports: [(String, UsageQuota)], now: Date = Date(), book: QuotaWorthBook = QuotaWorthStore.book
    ) -> [QuotaHolding] {
        let reports = reports.map { ($0.0, QuotaReset.settled($0.1, now: now)) }
        let knownAccounts = reports.reduce(into: [String: Set<String>]()) { result, report in
            let family = family(of: report.1)
            guard let account = report.1.accountID, !account.isEmpty else { return }
            result[family, default: []].insert(account)
        }
        var order: [String] = []
        var folded: [String: UsageQuota] = [:]
        var machines: [String: [String]] = [:]
        var failures: [String: [String]] = [:]
        var failureRanks: [String: Int] = [:]
        var accounts: [String: String] = [:]
        var liveWindows: [String: Set<String>] = [:]
        for (server, quota) in reports {
            let key = holdingKey(for: quota, knownAccounts: knownAccounts)
            if let existing = folded[key] {
                var live = liveWindows[key] ?? []
                folded[key] = fold(existing, quota, liveWindows: &live)
                liveWindows[key] = live
            } else {
                folded[key] = quota
                liveWindows[key] = quota.live ? Set(quota.gauges.map(window)) : []
                order.append(key)
            }
            if let account = quota.accountID, !account.isEmpty {
                accounts[key] = account
            } else if accounts[key] == nil,
                let only = knownAccounts[family(of: quota)], only.count == 1,
                let account = only.first
            {
                accounts[key] = account
            }
            if quota.gauges.isEmpty, quota.error != nil {
                var failed = failures[key] ?? []
                if !server.isEmpty {
                    let rank = Self.rank(of: quota.errorCode)
                    let leads = rank < (failureRanks[key] ?? Int.max)
                    if leads { failureRanks[key] = rank }
                    failed.removeAll { $0 == server }
                    if leads { failed.insert(server, at: 0) } else { failed.append(server) }
                }
                failures[key] = failed
            } else {
                var reporters = machines[key] ?? []
                if !server.isEmpty, !reporters.contains(server) { reporters.append(server) }
                machines[key] = reporters
            }
        }
        return
            order
            .compactMap { key in
                folded[key].map { quota in
                    var named = quota
                    if named.accountID == nil { named.accountID = accounts[key] }
                    let identity = identity(providerName: named.providerName, accountID: named.accountID)
                    return QuotaHolding(
                        quota: book.price(named, holding: identity), machines: machines[key] ?? [],
                        failedMachines: failures[key] ?? [], accountID: accounts[key])
                }
            }
            .enumerated()
            .sorted { lhs, rhs in
                lhs.element.peak == rhs.element.peak
                    ? lhs.offset < rhs.offset : lhs.element.peak > rhs.element.peak
            }
            .map(\.element)
    }

    /// A provider's account is part of its identity. A report that does not name an account —
    /// an old bridge or a failed read — joins the only account that provider has; when there are
    /// several, it stays in its own unknown-account bucket rather than guessing.
    private static func holdingKey(
        for quota: UsageQuota, knownAccounts: [String: Set<String>]
    ) -> String {
        let family = family(of: quota)
        if let account = quota.accountID, !account.isEmpty {
            return identity(providerName: quota.providerName, accountID: account)
        }
        if let only = knownAccounts[family], only.count == 1, let account = only.first {
            return identity(providerName: quota.providerName, accountID: account)
        }
        return family
    }

    /// The one spelling of a holding's identity: the provider's brand (or its lower-cased name)
    /// and, when the provider names one, the account.
    public static func identity(providerName: String, accountID: String?) -> String {
        let family = ProviderBrand.slug(providerName) ?? providerName.lowercased()
        guard let accountID, !accountID.isEmpty else { return family }
        return "\(family)\u{1F}\(accountID)"
    }

    /// How actionable a failure is, smallest first: a key that needs replacing or an account that
    /// does not exist outranks a service that was merely out of reach, because only the first
    /// kind is the same on every machine and has a button to press. A machine with no sign-in says the
    /// least: another one tried.
    private static func rank(of code: String?) -> Int {
        switch code {
        case "key_expired": return 0
        case "no_subscription": return 1
        case "no_account": return 2
        case "rate_limited": return 3
        case "server_error": return 4
        case "unreachable": return 5
        case "no_sign_in": return 7
        default: return 6
        }
    }

    /// The window across the whole account that is closest to its wall — the one that decides
    /// when the next send unlocks.
    public static func tightest(in holdings: [QuotaHolding])
        -> (holding: QuotaHolding, gauge: UsageQuota.Gauge)?
    {
        holdings
            .flatMap { holding in holding.gauges.map { (holding, $0) } }
            .max { $0.1.fraction < $1.1.fraction }
    }

    /// Where the numbers came from: the provider's own source, and the machines that answered
    /// only when more than one did — naming the single server a person has is noise.
    public static func provenance(_ holding: QuotaHolding) -> String {
        guard holding.isShared else { return holding.quota.source }
        return "\(holding.quota.source) · \(holding.machines.joined(separator: ", "))"
    }

    private static func family(of quota: UsageQuota) -> String {
        ProviderBrand.slug(quota.providerName) ?? quota.providerName.lowercased()
    }

    /// Two reports of one account. A live report outranks an estimated one for the identity the
    /// card wears; the windows themselves merge one by one. `liveWindows` names the windows whose
    /// folded reading came from a live report, so whether a window is live is a fact about the
    /// reading that won it and never about the order the machines answered in.
    private static func fold(
        _ base: UsageQuota, _ next: UsageQuota, liveWindows: inout Set<String>
    ) -> UsageQuota {
        var result = base
        if !base.live, next.live {
            result.providerName = next.providerName
            result.source = next.source
            result.subtitle = next.subtitle.isEmpty ? base.subtitle : next.subtitle
        } else if result.subtitle.isEmpty {
            result.subtitle = next.subtitle
        }
        result.live = base.live || next.live

        var gauges = base.gauges
        for gauge in next.gauges {
            let name = window(gauge)
            if let index = gauges.firstIndex(where: { window($0) == name }) {
                let (merged, live) = folded(
                    gauges[index], live: liveWindows.contains(name), gauge, live: next.live)
                gauges[index] = merged
                if live { liveWindows.insert(name) } else { liveWindows.remove(name) }
            } else {
                gauges.append(gauge)
                if next.live { liveWindows.insert(name) }
            }
        }
        result.gauges = gauges
        if let error = next.error,
            base.error == nil || rank(of: next.errorCode) < rank(of: base.errorCode)
        {
            result.error = error
            result.errorCode = next.errorCode
        }
        if result.accountID == nil { result.accountID = next.accountID }

        var details = base.details
        for detail in next.details where !details.contains(where: { $0.key == detail.key }) {
            details.append(detail)
        }
        result.details = details
        return result
    }

    /// Two readings of one kind of window, in the order that decides between them:
    ///
    /// - When the provider stated both resets and they are far enough apart to be two different
    ///   windows, the later window is the one the account is in and the earlier is history; an
    ///   estimated reset can be off by hours and says nothing of the kind.
    /// - A window read as reset (``QuotaReset``) is a placeholder for the window that opened, and a
    ///   measured reading of that window, one ending after the reset, replaces it.
    /// - A window the limiter is refusing outranks one it is not: a refusal is a verdict, and a
    ///   figure just short of the wall from another machine's older turn does not lift it.
    /// - A live reading speaks over one served from a machine's last good answer.
    /// - Two figures that agree to within a whole percent are one measurement, and the finer one
    ///   carries more of it — a figure rounded up to 100 % beside 99.5 % from the same limiter is the
    ///   same number said less exactly, not a fuller account.
    /// - Otherwise the account has spent the larger of the two.
    ///
    /// A reset the provider actually stated beats one a backend guessed.
    static func fold(
        _ base: UsageQuota.Gauge, live baseLive: Bool, _ next: UsageQuota.Gauge, live nextLive: Bool
    ) -> UsageQuota.Gauge {
        folded(base, live: baseLive, next, live: nextLive).gauge
    }

    /// ``fold(_:live:_:live:)`` with whether the reading that won came from a live report.
    private static func folded(
        _ base: UsageQuota.Gauge, live baseLive: Bool, _ next: UsageQuota.Gauge, live nextLive: Bool
    ) -> (gauge: UsageQuota.Gauge, live: Bool) {
        if base.trustedReset, next.trustedReset, let baseReset = base.resetsAt,
            let nextReset = next.resetsAt,
            abs(baseReset.timeIntervalSince(nextReset)) >= distinctWindows
        {
            return nextReset > baseReset ? (next, nextLive) : (base, baseLive)
        }
        if measures(next, windowOpenedBy: base) { return (next, nextLive) }
        if measures(base, windowOpenedBy: next) { return (base, baseLive) }
        let nextLeads: Bool
        if (base.refused == true) != (next.refused == true) {
            nextLeads = next.refused == true
        } else if baseLive != nextLive {
            nextLeads = nextLive
        } else if let finer = finer(base.fraction, next.fraction) {
            nextLeads = finer == next.fraction
        } else {
            nextLeads = next.fraction > base.fraction
        }
        var winner = nextLeads ? next : base
        let other = nextLeads ? base : next
        var adoptedReset = false
        if other.trustedReset, !winner.trustedReset, let reset = other.resetsAt {
            winner.resetsAt = reset
            winner.trustedReset = true
            adoptedReset = true
        } else if winner.resetsAt == nil, let reset = other.resetsAt {
            winner.resetsAt = reset
            winner.trustedReset = other.trustedReset
            adoptedReset = true
        }
        if adoptedReset {
            winner.startsAt = other.startsAt
        } else if winner.startsAt == nil, winner.resetsAt == other.resetsAt {
            winner.startsAt = other.startsAt
        }
        if winner.usedUSD == nil { winner.usedUSD = other.usedUSD }
        if winner.limitUSD == nil { winner.limitUSD = other.limitUSD }
        if winner.key == "rolling", other.key == "five_hour" { winner.key = "five_hour" }
        return (winner, nextLeads ? nextLive : baseLive)
    }

    /// Whether `reading` is a measurement of the window that `placeholder`, a window read as reset,
    /// stands in for: it names a reset after the moment the placeholder's window opened.
    private static func measures(
        _ reading: UsageQuota.Gauge, windowOpenedBy placeholder: UsageQuota.Gauge
    ) -> Bool {
        guard QuotaReset.isReopened(placeholder), !QuotaReset.isReopened(reading),
            let opened = placeholder.startsAt, let reset = reading.resetsAt
        else { return false }
        return reset > opened
    }

    /// Two resets this far apart belong to two windows; the closest two windows of one kind any
    /// provider reports are five hours apart, while one window's reset read twice moves by seconds.
    static let distinctWindows: TimeInterval = 1800

    /// The finer of two figures that are one measurement said twice: within a whole percent of
    /// each other, one of them a whole percent and the other not. Nil when they are two readings.
    private static func finer(_ lhs: Double, _ rhs: Double) -> Double? {
        guard lhs != rhs, abs(lhs - rhs) <= 0.01 else { return nil }
        switch (isWholePercent(lhs), isWholePercent(rhs)) {
        case (true, false): return rhs
        case (false, true): return lhs
        default: return nil
        }
    }

    private static func isWholePercent(_ fraction: Double) -> Bool {
        let percent = fraction * 100
        return abs(percent - percent.rounded()) < 1e-6
    }

    private static func window(_ gauge: UsageQuota.Gauge) -> String {
        let key = gauge.key.isEmpty ? gauge.label.lowercased() : gauge.key
        if key == "rolling", gauge.label.lowercased().contains("5-hour") {
            return "five_hour"
        }
        return key
    }
}

extension QuotaHolding {
    public var gauges: [UsageQuota.Gauge] { quota.gauges }
    public var providerName: String { quota.providerName }
    public var slug: String? { ProviderBrand.slug(quota.providerName) }
}
