import CodingAgentKit
import Foundation

/// Which providers the account's quota picture shows, in what order, and whether the tightest
/// window leads it. The reading is the account's; the arrangement is the person's.
///
/// A board that re-sorts itself by pressure on every poll is a board whose cards move while
/// they are being read, so the default order is the person's own and it changes only when they
/// change it. A provider nobody spends against — a Grok login on a machine that never runs Grok,
/// a reseller whose window is a curiosity — is hidden here rather than scrolled past on every
/// visit, and the hiding follows the account wherever the account is glanced at, never where a
/// wall is in the way of a send: a hidden provider's used-up window still speaks above the chat
/// that would spend against it, because that is a fact about the next send rather than a card.
public struct QuotaBoardPreferences: Codable, Sendable, Equatable {
    /// The rule the visible cards are laid out by.
    public enum Arrangement: String, Codable, Sendable, CaseIterable {
        /// The person's own order — the default, because a card that stays put can be found.
        case custom
        /// The window closest to its wall first, re-sorted as the numbers move.
        case tightestFirst
        /// Alphabetical by provider.
        case byName

        public var title: String {
            switch self {
            case .custom: return Localized.text("My order")
            case .tightestFirst: return Localized.text("Tightest first")
            case .byName: return Localized.text("By name")
            }
        }
    }

    /// Provider keys the board leaves out.
    public var hidden: Set<String>
    /// Provider keys in the order the person put them; a key not listed follows in the catalog's
    /// own order, so a provider that appears for the first time lands where it belongs.
    public var order: [String]
    public var arrangement: Arrangement
    /// Whether the tightest window across the visible providers leads the board.
    public var leadsWithTightest: Bool
    /// Whether the meters wear their colours muted, the same walk at a fraction of its chroma, so a
    /// board that is read all day does not glare.
    public var calmColors: Bool
    /// Which colours the usage meters walk: the original spectrum or one of Tailscode's themes.
    public var meterTheme: UsageMeterTheme

    public init(
        hidden: Set<String> = [], order: [String] = [], arrangement: Arrangement = .custom,
        leadsWithTightest: Bool = true, calmColors: Bool = false,
        meterTheme: UsageMeterTheme = .hetero
    ) {
        self.hidden = hidden
        self.order = order
        self.arrangement = arrangement
        self.leadsWithTightest = leadsWithTightest
        self.calmColors = calmColors
        self.meterTheme = meterTheme
    }

    public static let `default` = QuotaBoardPreferences()

    public func isHidden(_ key: String) -> Bool { hidden.contains(key) }

    public mutating func setHidden(_ key: String, _ value: Bool) {
        if value { hidden.insert(key) } else { hidden.remove(key) }
    }

    /// Moves a provider one place toward the front or the back of the person's order. A move is
    /// a decision that the board is the person's, so it also switches the arrangement to custom —
    /// dragging a card while the list sorts itself by pressure would be a move nobody could see.
    public mutating func move(_ key: String, by offset: Int, among keys: [String]) {
        var ordered = QuotaBoard.customOrder(keys, preferences: self)
        guard let index = ordered.firstIndex(of: key) else { return }
        let target = min(max(index + offset, 0), ordered.count - 1)
        guard target != index else { return }
        ordered.remove(at: index)
        ordered.insert(key, at: target)
        order = ordered
        arrangement = .custom
    }
}

extension QuotaBoardPreferences {
    private enum StoredKeys: String, CodingKey {
        case hidden, order, arrangement, leadsWithTightest, calmColors, meterTheme
    }

    /// A board saved before the colour switch or the meter theme existed has no key for it, and
    /// reads it as off or as the spectrum rather than throwing the whole board away.
    public init(from decoder: Decoder) throws {
        let stored = try decoder.container(keyedBy: StoredKeys.self)
        self.init(
            hidden: try stored.decode(Set<String>.self, forKey: .hidden),
            order: try stored.decode([String].self, forKey: .order),
            arrangement: try stored.decode(Arrangement.self, forKey: .arrangement),
            leadsWithTightest: try stored.decode(Bool.self, forKey: .leadsWithTightest),
            calmColors: try stored.decodeIfPresent(Bool.self, forKey: .calmColors) ?? false,
            meterTheme: UsageMeterTheme.named(
                try stored.decodeIfPresent(String.self, forKey: .meterTheme)))
    }
}

/// Where the board's preferences live: one JSON value under the shared defaults, so the strip, the
/// panel and Home all read the same board, and a change anywhere is announced to all of them.
public enum QuotaBoardStore {
    public static let defaultsKey = "tailscode.quotaBoard"
    public static let didChange = Notification.Name("tailscode.quotaBoard.didChange")

    public static var current: QuotaBoardPreferences {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
            let stored = try? JSONDecoder().decode(QuotaBoardPreferences.self, from: data)
        else { return .default }
        return stored
    }

    public static func save(_ preferences: QuotaBoardPreferences) {
        let data = preferences == .default ? nil : try? JSONEncoder().encode(preferences)
        if let data {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        }
        if let suite = ThemeSelection.mirrorSuiteName, let shared = UserDefaults(suiteName: suite) {
            if let data {
                shared.set(data, forKey: defaultsKey)
            } else {
                shared.removeObject(forKey: defaultsKey)
            }
        }
        StoreNotice.post(didChange)
    }

    /// The board another process picked, read from the mirror the app repeats its choice into.
    public static func mirrored(suiteName: String) -> QuotaBoardPreferences {
        guard let data = UserDefaults(suiteName: suiteName)?.data(forKey: defaultsKey),
            let stored = try? JSONDecoder().decode(QuotaBoardPreferences.self, from: data)
        else { return .default }
        return stored
    }

    public static func update(_ change: (inout QuotaBoardPreferences) -> Void) {
        var preferences = current
        change(&preferences)
        save(preferences)
    }
}

/// The board's arithmetic: which providers a reader can choose between, which of them are shown,
/// in what order, and which window leads. Every client draws from these and decides nothing.
public enum QuotaBoard {
    /// A provider's key on the board — the brand where the name has one, else the name itself in
    /// lower case, so two servers spelling one house differently are one switch. The person's
    /// choices (hidden, order) are about providers, so two accounts of one provider share them;
    /// what a holding is, account included, is ``QuotaHolding/identity``.
    public static func key(providerName: String) -> String {
        ProviderBrand.slug(providerName) ?? providerName.lowercased()
    }

    public static func key(_ holding: QuotaHolding) -> String {
        key(providerName: holding.providerName)
    }

    /// The providers behind a list of holdings, once each and in the list's order: the keys a
    /// card is moved among, where two accounts of one provider are one place in the person's order.
    public static func keys(of holdings: [QuotaHolding]) -> [String] {
        var seen: Set<String> = []
        return holdings.map(key).filter { seen.insert($0).inserted }
    }

    /// The order the houses are listed in when the person has expressed none: the account
    /// subscriptions people actually run agents on, then the metered doors, then anything else
    /// a server reports, by name.
    public static let catalogOrder = ["claude", "opencode", "grok", "ollama-cloud", "deepseek"]

    /// One switch on the board: a provider the person can show or hide, whether the account
    /// reported numbers for it, and where its colour comes from.
    public struct Choice: Sendable, Equatable, Identifiable {
        public let key: String
        public let name: String
        public let isHidden: Bool
        /// Whether a card exists to show. A provider the client only knows how to ask for — a
        /// balance behind a key nobody has set — is offered so the invitation can be hidden too.
        public let isReported: Bool

        public var id: String { key }

        public init(key: String, name: String, isHidden: Bool, isReported: Bool) {
            self.key = key
            self.name = name
            self.isHidden = isHidden
            self.isReported = isReported
        }
    }

    /// A provider a client can offer the board without a reading: it exists as an invitation to
    /// add a key, and the person may not want to be invited.
    public struct Offer: Sendable, Equatable {
        public let key: String
        public let name: String

        public init(key: String, name: String) {
            self.key = key
            self.name = name
        }
    }

    /// Every provider the board could show, in the person's order — the reported ones and the
    /// offered ones together — so the switches are one row that does not rearrange itself as
    /// readings arrive.
    public static func choices(
        holdings: [QuotaHolding], offers: [Offer] = [], preferences: QuotaBoardPreferences
    ) -> [Choice] {
        var names: [String: String] = [:]
        var reported: Set<String> = []
        var keys: [String] = []
        for holding in holdings {
            let key = key(holding)
            if names[key] == nil {
                names[key] = holding.providerName
                keys.append(key)
            }
            reported.insert(key)
        }
        for offer in offers where names[offer.key] == nil {
            names[offer.key] = offer.name
            keys.append(offer.key)
        }
        return customOrder(keys, preferences: preferences).map { key in
            Choice(
                key: key, name: names[key] ?? key, isHidden: preferences.isHidden(key),
                isReported: reported.contains(key))
        }
    }

    /// The holdings a reader sees, in the order the board says.
    public static func arrange(
        _ holdings: [QuotaHolding], preferences: QuotaBoardPreferences
    ) -> [QuotaHolding] {
        let visible = holdings.filter { !preferences.isHidden(key($0)) }
        switch preferences.arrangement {
        case .custom:
            let keys = customOrder(visible.map(key), preferences: preferences)
            return visible.enumerated().sorted { lhs, rhs in
                let l = keys.firstIndex(of: key(lhs.element)) ?? .max
                let r = keys.firstIndex(of: key(rhs.element)) ?? .max
                return l == r ? lhs.offset < rhs.offset : l < r
            }.map(\.element)
        case .tightestFirst:
            return visible.enumerated().sorted { lhs, rhs in
                lhs.element.peak == rhs.element.peak
                    ? lhs.offset < rhs.offset : lhs.element.peak > rhs.element.peak
            }.map(\.element)
        case .byName:
            return visible.enumerated().sorted { lhs, rhs in
                switch lhs.element.providerName.localizedCaseInsensitiveCompare(
                    rhs.element.providerName)
                {
                case .orderedAscending: return true
                case .orderedDescending: return false
                case .orderedSame: return lhs.offset < rhs.offset
                }
            }.map(\.element)
        }
    }

    /// Whether an offer is shown: hidden switches it off like any card.
    public static func shows(_ offer: Offer, preferences: QuotaBoardPreferences) -> Bool {
        !preferences.isHidden(offer.key)
    }

    /// The window that leads the board: across the visible providers, the one closest to its
    /// wall. A balance never leads on its own account — money with no ceiling is not a window
    /// and has no countdown — except an empty one, which is a wall like any other. Nil when the
    /// person has switched the lead off or nothing is visible.
    public static func lead(
        _ visible: [QuotaHolding], preferences: QuotaBoardPreferences
    ) -> (holding: QuotaHolding, gauge: UsageQuota.Gauge)? {
        guard preferences.leadsWithTightest else { return nil }
        let candidates = visible.flatMap { holding in
            holding.gauges
                .filter { !isBalance($0) || $0.fraction >= QuotaSurface.exhaustedFloor }
                .map { (holding, $0) }
        }
        return candidates.max { $0.1.fraction < $1.1.fraction }
    }

    /// Money with no ceiling is a balance rather than a window — the same rule every renderer
    /// recognises one by.
    public static func isBalance(_ gauge: UsageQuota.Gauge) -> Bool {
        gauge.usedUSD != nil && gauge.limitUSD == nil
    }

    /// The person's order over a set of keys: the ones they placed first, in their order, then
    /// the rest in the catalog's, then anything the catalog does not know by name.
    public static func customOrder(_ keys: [String], preferences: QuotaBoardPreferences)
        -> [String]
    {
        var seen: Set<String> = []
        var out: [String] = []
        for key in preferences.order where keys.contains(key) && seen.insert(key).inserted {
            out.append(key)
        }
        for key in catalogOrder where keys.contains(key) && seen.insert(key).inserted {
            out.append(key)
        }
        for key in keys.sorted() where seen.insert(key).inserted {
            out.append(key)
        }
        return out
    }
}
