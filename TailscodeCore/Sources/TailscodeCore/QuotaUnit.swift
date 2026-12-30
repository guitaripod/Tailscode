import CodingAgentKit
import Foundation

/// What a limit and a cost are counted in: the percent a provider reports, the money the turns would
/// have cost, or a unit the person made up.
///
/// Nothing here is a guess dressed as a number. A provider reports how much of a window is gone, and
/// the servers count what the turns in it would have cost at list prices (``QuotaWorthBook``), so a
/// full window has a price. A made-up unit is then a currency whose exchange rate is one sentence:
/// a full week is so many of it. The week itself needs no price at all, because its share of the
/// whole is what the provider said.
public struct QuotaUnit: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case percent, money, own }

    public var kind: Kind
    /// Whether a window says what is left of it instead of what is gone.
    public var showsLeft: Bool
    public var name: String
    public var symbol: String
    /// How many of the unit a full week is.
    public var week: Double

    public init(
        kind: Kind = .percent, showsLeft: Bool = false, name: String = "", symbol: String = "", week: Double = 10_000
    ) {
        self.kind = kind
        self.showsLeft = showsLeft
        self.name = name
        self.symbol = symbol
        self.week = week
    }

    public static let standard = QuotaUnit()

    public static let longestName = 20
    public static let longestSymbol = 4
    public static let weekRange = 1.0...1_000_000_000

    /// The unit with nothing in it that could not be drawn: a name and a symbol of a sane length, one
    /// of the two there, and a week that is a number.
    public var settled: QuotaUnit {
        var unit = self
        unit.name = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(Self.longestName))
        unit.symbol = String(symbol.filter { !$0.isWhitespace }.prefix(Self.longestSymbol))
        unit.week = week.isFinite ? min(max(week, Self.weekRange.lowerBound), Self.weekRange.upperBound) : 10_000
        if unit.kind == .own, unit.name.isEmpty, unit.symbol.isEmpty { unit.kind = .percent }
        return unit
    }

    private enum CodingKeys: String, CodingKey { case kind, showsLeft, name, symbol, week }

    /// A kind a later version added reads as the percent here, and nothing else is lost.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            kind: (try? values.decode(Kind.self, forKey: .kind)) ?? .percent,
            showsLeft: (try? values.decode(Bool.self, forKey: .showsLeft)) ?? false,
            name: (try? values.decode(String.self, forKey: .name)) ?? "",
            symbol: (try? values.decode(String.self, forKey: .symbol)) ?? "",
            week: (try? values.decode(Double.self, forKey: .week)) ?? 10_000)
        self = settled
    }
}

extension QuotaUnit {
    /// Units to start from, each a real one the moment it is picked and a form to change after.
    public static var presets: [QuotaUnit] {
        [
            QuotaUnit(kind: .own, name: Localized.text("Gold"), symbol: "\u{1F4B0}", week: 10_000),
            QuotaUnit(kind: .own, showsLeft: true, name: Localized.text("Mana"), symbol: "\u{1F4A7}", week: 1_000),
            QuotaUnit(kind: .own, showsLeft: true, name: Localized.text("Fuel"), symbol: "\u{26FD}", week: 60),
            QuotaUnit(kind: .own, name: Localized.text("Pizza slices"), symbol: "\u{1F355}", week: 100),
            QuotaUnit(kind: .own, name: Localized.text("Coffees"), symbol: "\u{2615}", week: 50),
            QuotaUnit(kind: .own, name: Localized.text("Share of the week"), symbol: "%", week: 100),
        ]
    }

    /// Whether the unit is the week in hundredths, which is written as a percent is.
    var isShare: Bool { kind == .own && symbol == "%" && week == 100 }

    /// What stands behind a number: the symbol, or the name where there is none.
    var mark: String { symbol.isEmpty ? name : symbol }

    /// The unit as a list of choices shows it.
    public var label: String {
        switch kind {
        case .percent: return Localized.text("Percent")
        case .money: return Localized.text("Money")
        case .own: return symbol.isEmpty || name.isEmpty ? mark : "\(symbol) \(name)"
        }
    }

    private func marked(_ number: String) -> String { isShare ? number + "%" : "\(number) \(mark)" }

    /// Whether a window is told by what is left of it. Money always is: what matters of money is how much
    /// there still is to spend.
    public var countsDown: Bool { showsLeft || kind == .money }

    /// A window with all there is to say of it: what is gone and what a full one holds, or what is left.
    public func amount(of gauge: UsageQuota.Gauge) -> String {
        let share = min(max(gauge.fraction, 0), 1)
        switch kind {
        case .percent:
            if !showsLeft, let used = gauge.usedUSD, let limit = gauge.limitUSD {
                return QuotaSurface.spendAmount(used, limit, currency: gauge.currency)
            }
        case .money:
            break
        case .own:
            if !showsLeft, !isShare, let whole = gauge.weeks.map({ $0 * week }) {
                return "\(Self.number(whole * share, of: whole)) / \(marked(Self.number(whole, of: whole)))"
            }
        }
        return brief(of: gauge)
    }

    /// A window as one figure, for a ring, a strip and a widget.
    public func brief(of gauge: UsageQuota.Gauge) -> String {
        let used = min(max(gauge.fraction, 0), 1)
        let share = countsDown ? 1 - used : used
        let figure: String
        switch kind {
        case .percent: figure = Self.percent(share)
        case .money:
            if let used = gauge.usedUSD, let limit = gauge.limitUSD {
                figure = QuotaGlance.money(max(limit - used, 0), gauge.currency)
            } else if let worth = gauge.worthUSD {
                figure = "~" + Money.price(worth * share)
            } else {
                figure = Self.percent(share)
            }
        case .own:
            figure = gauge.weeks.map { marked(Self.short(share * $0 * week, of: $0 * week)) } ?? Self.percent(share)
        }
        return countsDown ? Localized.text("%@ left", figure) : figure
    }

    /// What `usd` is in the unit, at `weekUSD` for a full week. Nil where the unit is no currency.
    public func cost(_ usd: Double, weekUSD: Double?) -> String? {
        guard kind == .own, let weekUSD, weekUSD > 0 else { return nil }
        return marked(Self.number(usd / weekUSD * week))
    }

    private static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }

    /// A part of a window whose whole is `whole`, at the precision the whole can carry.
    static func number(_ value: Double, of whole: Double) -> String {
        written(value, places: whole >= 1000 ? 0 : whole >= 20 ? 1 : 2)
    }

    /// The same part where there is only room for a few digits.
    static func short(_ value: Double, of whole: Double) -> String {
        for (size, letter) in [(1e9, "B"), (1e6, "M"), (1e4, "k")] where value >= size {
            let unit = letter == "k" ? 1e3 : size
            return written(value / unit, places: value / unit < 100 ? 1 : 0) + letter
        }
        return number(value, of: whole)
    }

    /// An amount that stands alone, from thousands to a small part of one: two digits that mean
    /// something under one, and a floor so that nothing that cost something reads as free.
    static func number(_ value: Double) -> String {
        guard value > 0, value.isFinite else { return "0" }
        if value < 0.001 { return "<" + written(0.001, places: 3) }
        if value < 0.1 { return written(value, places: 3) }
        return written(value, places: value < 10 ? 2 : value < 100 ? 1 : 0)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var formatters: [String: NumberFormatter] = [:]

    /// A number as the person's locale writes it, with up to `places` decimals. The formatter is kept,
    /// since one costs an ICU object and a page of costs asks for dozens.
    private static func written(_ value: Double, places: Int) -> String {
        lock.withLock {
            let locale = Locale.current
            let formatter = formatters[locale.identifier] ?? {
                let made = NumberFormatter()
                made.locale = locale
                made.numberStyle = .decimal
                made.roundingMode = .halfUp
                formatters[locale.identifier] = made
                return made
            }()
            formatter.maximumFractionDigits = places
            return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.\(places)f", value)
        }
    }
}

/// The unit the person counts in, on every device of theirs: it is one of the choices the devices
/// share (``MarkLookLedger``), so it follows them the way a chosen icon does.
public enum QuotaUnitSetting {
    /// Percent while a check or a bench runs, so it reads the same everywhere.
    public static var current: QuotaUnit { Money.speaksDollarsOnly ? .standard : chosen }

    public static var chosen: QuotaUnit { MarkLookStore.unit }

    public static func choose(_ unit: QuotaUnit) { MarkLookStore.choose(unit: unit.settled) }

    public static var title: String { Localized.text("Count limits and costs in") }
    public static var ownTitle: String { Localized.text("Your own unit…") }
    public static var nameTitle: String { Localized.text("Name") }
    public static var symbolTitle: String { Localized.text("Symbol") }
    public static var weekTitle: String { Localized.text("A full week is") }
    public static var leftTitle: String { Localized.text("Show what is left") }

    public static var explanation: String {
        Localized.text(
            "Percent, money, or a unit you make up. Say how many a full week holds, and your limits and what each chat costs are told in it on every device.")
    }

}

/// What a choice comes to right now: the person's own week as the Usage page draws it, or one made up
/// for the page before any server has answered.
public struct QuotaUnitPreview: Sendable {
    public let title: String
    public let detail: String
    public let amount: String
    public let row: PaceRow
    /// What a cost is in the unit, or when costs will be told in it. Nil for percent and money.
    public let note: String?

    init(_ unit: QuotaUnit, book: QuotaWorthBook = QuotaWorthStore.book, trail: QuotaTrail? = nil, now: Date = Date()) {
        let unit = unit.settled
        let own = book.weekGauge.flatMap { gauge in gauge.resetsAt.map { $0 > now } ?? true ? gauge : nil }
        let gauge = own ?? UsageQuota.Gauge(
            key: "weekly_all", label: "Weekly", fraction: 0.42, resetsAt: nil, trustedReset: false, weeks: 1)
        let provider = book.week.map { String($0.holding.prefix { $0 != "\u{1F}" }) } ?? "claude"
        row = PaceRow.window(provider: provider, slug: ProviderBrand.brand(provider), gauge: gauge, now: now, trail: trail)
        title = own == nil ? Localized.text("For example") : row.title
        detail = row.detail
        amount = unit.amount(of: gauge)
        guard unit.kind == .own else {
            note = nil
            return
        }
        note = unit.cost(1, weekUSD: book.weekUSD).map {
            Localized.text("%@ of work at API prices: %@", Money.price(1), $0)
        } ?? Localized.text("What a chat costs joins in once your servers have counted a tenth of a week.")
    }

    public var accessibilityLabel: String {
        [title, amount, detail, note ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// The setting as every client lays it out: one list to pick from, and under it the fields of a unit
/// of the person's own.
public struct QuotaUnitForm: Sendable, Equatable {
    public private(set) var unit: QuotaUnit
    private let presets: [QuotaUnit]
    /// The unit that was made up here before another was looked at.
    private var made: QuotaUnit?

    /// What the list's last entry starts from: a unit nobody would keep, so it asks to be named.
    private static var blank: QuotaUnit {
        QuotaUnit(kind: .own, name: Localized.text("Points"), symbol: "\u{2B50}", week: 10_000)
    }

    public init(unit: QuotaUnit = QuotaUnitSetting.chosen) {
        self.unit = unit
        presets = QuotaUnit.presets
    }

    public var options: [String] {
        [QuotaUnit(kind: .percent).label, QuotaUnit(kind: .money).label] + presets.map(\.label)
            + [QuotaUnitSetting.ownTitle]
    }

    /// Which entry the unit is. A preset is still itself with another week, and its own unit once it
    /// is called something else.
    public var selected: Int {
        switch unit.kind {
        case .percent: return 0
        case .money: return 1
        case .own: return 2 + (presets.firstIndex { $0.name == unit.name && $0.symbol == unit.symbol } ?? presets.count)
        }
    }

    /// Whether the choice between what is gone and what is left is the person's to make.
    public var offersLeft: Bool { unit.kind != .money }

    /// Whether there is a unit to name.
    public var isOwn: Bool { unit.kind == .own }

    /// Takes an entry of the list. What was made up before is still there when it is gone back to.
    public mutating func pick(_ index: Int) {
        guard index != selected else { return }
        let isPreset = presets.contains { $0.name == unit.name && $0.symbol == unit.symbol }
        if !unit.name.isEmpty || !unit.symbol.isEmpty, !isPreset { made = unit }
        switch index {
        case 0: unit.kind = .percent
        case 1: unit.kind = .money
        case 2..<(2 + presets.count): unit = presets[index - 2]
        default:
            unit = made ?? Self.blank
            unit.kind = .own
        }
    }

    public mutating func name(_ text: String) { unit.name = text }
    public mutating func symbol(_ text: String) { unit.symbol = text }
    public mutating func week(_ count: Double) { unit.week = count }
    public mutating func showsLeft(_ value: Bool) { unit.showsLeft = value }

    /// A week as it was typed, in the way the person's locale writes a number.
    public static func week(from text: String, locale: Locale = .current) -> Double? {
        let bare = text.filter { !$0.isWhitespace && $0 != "'" && $0 != "\u{2019}" }
        let grouping = locale.groupingSeparator ?? ","
        let plain = bare.replacingOccurrences(of: grouping, with: "")
            .replacingOccurrences(of: locale.decimalSeparator ?? ".", with: ".")
        guard let count = Double(plain), QuotaUnit.weekRange.contains(count) else { return nil }
        return count
    }

    /// The week as a field shows it.
    public var weekText: String { unit.week.formatted(.number.precision(.fractionLength(0...2))) }

    /// `TAILSCODE_QUOTA_UNIT=<entry>` counts a demo's launch in that entry of the list, for a picture of
    /// it, and writes nothing down.
    static func stage(_ environment: [String: String] = ProcessInfo.processInfo.environment) {
        var form = QuotaUnitForm(unit: .standard)
        guard let entry = environment["TAILSCODE_QUOTA_UNIT"].flatMap(Int.init), form.options.indices.contains(entry)
        else { return }
        form.pick(entry)
        MarkLookStore.lend(unit: form.unit)
    }

    public var preview: QuotaUnitPreview { QuotaUnitPreview(unit, trail: RangeStore.trail) }

    /// Keeps the unit, on every device, unless it is still half typed.
    public func keep() {
        guard unit.settled.kind == unit.kind else { return }
        QuotaUnitSetting.choose(unit)
    }

    /// One press beside the limits themselves: counts in that entry of the list from now on. True when
    /// the entry is a unit of the person's own, which is named and sized on the setting's own page.
    public static func take(_ index: Int) -> Bool {
        var form = QuotaUnitForm()
        form.pick(index)
        form.keep()
        return index == form.options.count - 1
    }
}
