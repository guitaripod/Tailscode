import CodingAgentKit
import Foundation

/// The world's facts about one model, laid out for the card a person presses a row to read: each
/// figure beside the same figure for a model they use, so every number answers "compared with
/// what I have". A figure OpenRouter does not publish is left out, never guessed.
public struct ModelIntelCard: Sendable, Equatable {
    public enum Tone: Sendable, Equatable {
        case better
        case worse
        case same
        case plain
    }

    public struct Line: Sendable, Equatable, Identifiable {
        public let label: String
        public let value: String
        /// The same figure for the model it is said against.
        public let baseline: String?
        public let tone: Tone
        /// Lengths for the two bars, as fractions of the longer; nil where bars would mean nothing.
        public let bar: Double?
        public let baselineBar: Double?

        public var id: String { label }
    }

    /// "Against your GLM 5.3", or nil when there is nothing of the person's to compare with.
    public let against: String?
    public let lines: [Line]
    /// Short facts that need no comparison: how long it has been out, open weights, retirement.
    public let tags: [String]
    /// Whether the retirement tag is in `tags`, for a client that colours it.
    public let retires: Bool
    public let source: String

    /// Everything a reader hears, in one sentence per line.
    public var spoken: String {
        var parts = against.map { [$0] } ?? []
        parts += lines.map { line in
            line.baseline.map { "\(line.label) \(line.value), \(Localized.text("yours")) \($0)" }
                ?? "\(line.label) \(line.value)"
        }
        parts += tags
        return parts.joined(separator: ". ")
    }

    static func of(
        _ intel: ModelIntel, against baseline: ModelIntel?, named: String?, weekEnding: Date?,
        now: Date = Date()
    ) -> ModelIntelCard {
        var lines: [Line] = []
        if let score = intel.codingAgent {
            lines.append(
                line(
                    Localized.text("Coding agent"), value: Double(score),
                    baseline: baseline?.codingAgent.map(Double.init), higherIsBetter: true, text: { "\(Int($0))" }))
        }
        if let score = intel.intelligence {
            let theirs = baseline?.intelligence
            lines.append(
                line(
                    Localized.text("Intelligence"), value: Double(score), baseline: theirs.map(Double.init),
                    higherIsBetter: true, text: { "\(Int($0))" }))
        }
        if let price = intel.outputPrice {
            lines.append(
                line(
                    Localized.text("Output / 1M"), value: price, baseline: baseline?.outputPrice,
                    higherIsBetter: false, text: ModelIntelWords.price))
        }
        if let context = intel.contextLength {
            lines.append(
                line(
                    Localized.text("Context"), value: Double(context),
                    baseline: baseline?.contextLength.map(Double.init), higherIsBetter: true,
                    text: { StatusFacts.tokens(Int($0)) }))
        }
        if weekEnding != nil, let change = intel.weekChange {
            lines.append(
                Line(
                    label: Localized.text("This week"), value: ModelIntelWords.change(change),
                    baseline: nil, tone: change > 0.05 ? .better : change < -0.05 ? .worse : .same,
                    bar: nil, baselineBar: nil))
        } else if weekEnding != nil, let rank = intel.rank {
            lines.append(
                Line(
                    label: Localized.text("This week"), value: Localized.text("#%@ by tokens", "\(rank)"),
                    baseline: nil, tone: .plain, bar: nil, baselineBar: nil))
        }
        var tags: [String] = []
        if let days = intel.age(now: now) {
            if days == 0 {
                tags.append(Localized.text("Out today"))
            } else if days <= 60 {
                tags.append(Localized.text("Out %@", ModelIntelWords.days(days)))
            } else {
                tags.append(Localized.text("Out %@", Self.month(intel.released ?? now)))
            }
        }
        if intel.openWeights { tags.append(Localized.text("Open weights")) }
        var retires = false
        if let expires = intel.expires, expires > now.addingTimeInterval(-86_400) {
            tags.append(Localized.text("OpenRouter retires it %@", Self.dayMonth(expires)))
            retires = true
        }
        let sources = intel.intelligence == nil && intel.codingAgent == nil
            ? ModelIntelWords.source : ModelIntelWords.source + " · Artificial Analysis"
        return ModelIntelCard(
            against: named.flatMap { baseline == nil ? nil : Localized.text("Against your %@", $0) },
            lines: lines, tags: tags, retires: retires, source: sources)
    }

    private static func line(
        _ label: String, value: Double, baseline: Double?, higherIsBetter: Bool,
        text: (Double) -> String
    ) -> Line {
        guard let baseline else {
            return Line(label: label, value: text(value), baseline: nil, tone: .plain, bar: nil, baselineBar: nil)
        }
        let top = max(value, baseline)
        let shown = text(value)
        let theirs = text(baseline)
        let tone: Tone
        if shown == theirs || abs(value - baseline) <= max(abs(baseline) * 0.02, 0.0001) {
            tone = .same
        } else {
            tone = (value > baseline) == higherIsBetter ? .better : .worse
        }
        return Line(
            label: label, value: shown, baseline: theirs, tone: tone,
            bar: top > 0 ? value / top : nil, baselineBar: top > 0 ? baseline / top : nil)
    }

    private static func month(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate("MMMyyyy")
        return formatter.string(from: date)
    }

    private static func dayMonth(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        return formatter.string(from: date)
    }
}

/// The week on OpenRouter, said for one person: every model marked as theirs, as one they can
/// reach on a machine they have, or as one that is elsewhere, the reachable ones first.
public struct ModelIntelBoard: Sendable, Equatable {
    public enum Order: String, Sendable, CaseIterable {
        case rising
        case fresh
        case used
        case free

        public var title: String {
            switch self {
            case .rising: return Localized.text("Rising")
            case .fresh: return Localized.text("New")
            case .used: return Localized.text("Most used")
            case .free: return Localized.text("Free now")
            }
        }
    }

    public enum Relation: Sendable, Equatable {
        case yours
        case reachable
        case elsewhere
    }

    public struct Entry: Sendable, Equatable, Identifiable {
        public let key: String
        public let title: String
        /// The figure the board is ordered by: +65%, 3 days, 4.9%.
        public let figure: String
        public let figureTone: ModelIntelCard.Tone
        /// What it is to the person, then where it runs or what it is.
        public let detail: String
        public let relation: Relation
        /// Where a press takes the person: the machine and door that run it. Nil for elsewhere.
        public let route: ModelRoute?
        /// The maker's mark, read once when the board is built.
        public let mark: MarkLook?

        public var id: String { key }
    }

    public let order: Order
    public let reachable: [Entry]
    public let elsewhere: [Entry]
    /// "Week to 10 Dec · OpenRouter", what a free offer is worth, or why there is no board.
    public let caption: String
    /// Whether the caption has to be read with the list, so a column that names its source in its
    /// own heading still says it.
    public var captionStands: Bool { isEmpty || order == .free }

    public var isEmpty: Bool { reachable.isEmpty && elsewhere.isEmpty }

    static let length = 24
    static let elsewhereLength = 12

    static func build(
        book: ModelIntelBook?, order: Order, candidates: [ModelCandidate], sources: [ModelSource],
        used: Set<String>, lines: [String: ModelIntel], lineNames: [String: String], now: Date
    ) -> ModelIntelBoard {
        if order == .free {
            return free(book: book, candidates: candidates, sources: sources, used: used, now: now)
        }
        guard let book, book.ranksAreCurrent(now: now) || order == .fresh else {
            return ModelIntelBoard(
                order: order, reachable: [], elsewhere: [],
                caption: Localized.text("OpenRouter's week has not been read yet"))
        }
        var reach: [String: (ModelCandidate, Bool)] = [:]
        for candidate in candidates {
            guard let intel = ModelIntelReading.intel(of: candidate, in: book) else { continue }
            let mine = ModelIntelReading.isUsed(candidate, used: used)
            if let held = reach[intel.key] {
                let better = (mine && !held.1) || (mine == held.1 && held.0.isElsewhere && !candidate.isElsewhere)
                reach[intel.key] = (better ? candidate : held.0, mine || held.1)
            } else {
                reach[intel.key] = (candidate, mine)
            }
        }
        let pool: [ModelIntel]
        switch order {
        case .rising:
            pool = book.entries.values
                .filter { ($0.rank ?? .max) <= 60 && ($0.weekChange ?? -1) > 0 }
                .sorted { ($0.weekChange ?? 0, $1.key) > ($1.weekChange ?? 0, $0.key) }
        case .fresh:
            pool = book.entries.values
                .filter { ($0.age(now: now) ?? .max) <= 30 }
                .sorted { ($0.released ?? .distantPast, $1.key) > ($1.released ?? .distantPast, $0.key) }
        case .used:
            pool = book.entries.values.filter { $0.rank != nil }.sorted { ($0.rank ?? .max) < ($1.rank ?? .max) }
        case .free:
            pool = []
        }
        var reachable: [Entry] = []
        var elsewhere: [Entry] = []
        for intel in pool where !ModelIntelReading.isRetiring(intel, now: now) {
            let mark = MarkLook.maker(id: "openrouter/" + intel.openRouterID, name: intel.name)
            let figure: String
            let tone: ModelIntelCard.Tone
            switch order {
            case .rising:
                figure = ModelIntelWords.change(intel.weekChange ?? 0)
                tone = .better
            case .fresh:
                let days = intel.age(now: now) ?? 0
                figure = days == 0 ? Localized.text("today") : Localized.text("%@d", "\(days)")
                tone = .plain
            case .used, .free:
                figure = book.share(of: intel).map(StatusFacts.share) ?? "—"
                tone = .plain
            }
            if let (candidate, mine) = reach[intel.key] {
                guard reachable.count < length else { continue }
                let source = sources.first { $0.profileID == candidate.profileID }
                let route = source.map {
                    ModelRoutes.route(candidate.selection, on: $0, use: ModelRouteUse())
                }
                var parts: [String] = []
                if mine {
                    parts.append(Localized.text("yours"))
                } else if let family = ModelIntelReading.family(of: intel), let held = lines[family],
                    ModelIntelReading.newer(intel, than: held), let name = lineNames[family]
                {
                    parts.append(Localized.text("newer than your %@", name))
                } else {
                    parts.append(Localized.text("you can reach it"))
                }
                parts.append(route?.place ?? candidate.serverName)
                reachable.append(
                    Entry(
                        key: intel.key, title: candidate.name, figure: figure, figureTone: tone,
                        detail: parts.filter { !$0.isEmpty }.joined(separator: " · "),
                        relation: mine ? .yours : .reachable, route: route, mark: mark))
            } else {
                guard elsewhere.count < elsewhereLength else { continue }
                var parts: [String] = []
                if let score = intel.intelligence { parts.append(Localized.text("index %@", "\(score)")) }
                if let price = intel.outputPrice {
                    parts.append(Localized.text("%@ per 1M out", ModelIntelWords.price(price)))
                }
                if intel.openWeights { parts.append(Localized.text("open weights")) }
                elsewhere.append(
                    Entry(
                        key: intel.key, title: intel.name, figure: figure, figureTone: tone,
                        detail: parts.joined(separator: " · "), relation: .elsewhere, route: nil, mark: mark))
            }
            if reachable.count >= length && elsewhere.count >= elsewhereLength { break }
        }
        let caption = book.weekEnding.map {
            Localized.text("Week to %@ · OpenRouter", Self.dayMonth($0))
        } ?? ModelIntelWords.source
        return ModelIntelBoard(order: order, reachable: reachable, elsewhere: elsewhere, caption: caption)
    }

    private static func dayMonth(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        return formatter.string(from: date)
    }
}
