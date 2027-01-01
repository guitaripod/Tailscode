import CodingAgentKit
import Foundation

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
        QuotaUnitLoan.lend(form.unit)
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

extension QuotaUnitSetting {
    public static func choose(_ unit: QuotaUnit) { MarkLookStore.choose(unit: unit.settled) }
}
