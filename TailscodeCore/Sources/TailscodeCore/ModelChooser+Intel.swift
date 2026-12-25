import CodingAgentKit
import Foundation

/// The one quiet word a row may wear because of what the rest of the world is doing with it:
/// rising through OpenRouter's traffic this week, or out only days ago. It is only ever worn by a
/// model the person has not used, and by no more than three rows of a machine's list, so the list
/// stays the person's own and the word stays worth reading.
public enum ModelPulse: Sendable, Hashable {
    case rising(percent: Int)
    case fresh(days: Int)

    /// What the row shows: a short figure or a word, never more than five characters.
    public var word: String {
        switch self {
        case .rising(let percent): return "↑" + (percent >= 1000 ? "\(percent / 100 / 10)k" : "\(percent)") + "%"
        case .fresh: return Localized.text("New")
        }
    }

    /// What a reader hears.
    public var spoken: String {
        switch self {
        case .rising(let percent):
            return Localized.text("Up %@ on OpenRouter this week", "\(percent)%")
        case .fresh(let days):
            return days == 0
                ? Localized.text("Released today") : Localized.text("Released %@ ago", ModelIntelWords.days(days))
        }
    }
}

/// The one model a machine's list suggests, and the reason said in a few words.
public struct ModelLook: Sendable, Hashable {
    public let candidateID: String
    public let key: String
    public let reason: String
}

/// Everything the world's facts change about one opening of the chooser, worked out once when it
/// opens: which candidate matches which facts and, per machine, every model worth a mark in the
/// order it deserves one. Which of them wear the mark, and which one is suggested, is settled on
/// every rebuild from the rows actually shown, so a door, a folded family or a search never hides
/// all of them.
struct ModelIntelReading: Sendable, Equatable {
    /// One model worth a mark, with the words its suggestion would say.
    struct Ranked: Sendable, Hashable {
        let candidateID: String
        let key: String
        let pulse: ModelPulse
        let reason: String
    }

    /// Where a turned-down suggestion is remembered.
    var desk: ModelIntelDesk?
    var facts: [String: ModelIntel] = [:]
    /// The ways in that cost nothing right now, by selection.
    var free: [String: FreeModel] = [:]
    /// The facts of the model behind each of those, which a name reused for a newer release has none of.
    var freeFacts: [String: ModelIntel] = [:]
    /// Per machine, every candidate worth a mark, best first, one per model.
    var ranked: [String: [Ranked]] = [:]
    var skipped: Set<String> = []
    var resting = false
    /// The marks the rows shown now wear, and the suggestion shown now, by machine.
    var pulses: [String: ModelPulse] = [:]
    var looks: [String: ModelLook] = [:]
    var weekEnding: Date?
    var ranksAreCurrent = false
    /// The model each line a person uses was last used at, by lineage family, for the comparison
    /// a peek draws.
    var lines: [String: ModelIntel] = [:]
    var lineNames: [String: String] = [:]

    static func == (lhs: ModelIntelReading, rhs: ModelIntelReading) -> Bool {
        lhs.desk === rhs.desk && lhs.facts == rhs.facts && lhs.free == rhs.free && lhs.freeFacts == rhs.freeFacts
            && lhs.ranked == rhs.ranked
            && lhs.skipped == rhs.skipped && lhs.resting == rhs.resting && lhs.pulses == rhs.pulses
            && lhs.looks == rhs.looks && lhs.weekEnding == rhs.weekEnding
            && lhs.ranksAreCurrent == rhs.ranksAreCurrent && lhs.lines == rhs.lines
            && lhs.lineNames == rhs.lineNames
    }

    static let pulseLimit = 3
    static let risingFloor = 0.4
    static let risingRank = 50
    static let freshDays = 14

    static func read(
        candidates: [ModelCandidate], book: ModelIntelBook?, used: Set<String>, desk: ModelIntelDesk,
        now: Date
    ) -> ModelIntelReading {
        guard let book else { return ModelIntelReading() }
        var reading = ModelIntelReading()
        reading.desk = desk
        reading.skipped = desk.skipped()
        reading.resting = desk.isResting()
        reading.weekEnding = book.weekEnding
        reading.ranksAreCurrent = book.ranksAreCurrent(now: now)
        for candidate in candidates {
            for offer in candidate.offers {
                guard let gift = book.freeModel(for: offer, now: now) else { continue }
                reading.free[offer.selection.rawValue] = gift
                reading.freeFacts[offer.selection.rawValue] = book.entries[gift.key]
            }
            guard let intel = intel(of: candidate, in: book) else { continue }
            reading.facts[candidate.id] = intel
            if isUsed(candidate, used: used), let family = family(of: intel) {
                if reading.lines[family].map({ older($0, than: intel) }) ?? true {
                    reading.lines[family] = intel
                    reading.lineNames[family] = candidate.name
                }
            }
        }
        var scored: [String: [(ModelCandidate, Ranked, Double)]] = [:]
        for candidate in candidates where !isUsed(candidate, used: used) {
            guard let intel = reading.facts[candidate.id], !isRetiring(intel, now: now),
                let pulse = pulse(for: intel, reading: reading, now: now)
            else { continue }
            let mine = family(of: intel).flatMap { family in
                reading.lines[family].flatMap { held in
                    newer(intel, than: held) ? reading.lineNames[family] : nil
                }
            }
            var score = Double(intel.intelligence ?? 0) / 10
            switch pulse {
            case .rising: score += 100 + min(intel.weekChange ?? 0, 10) * 10
            case .fresh(let days): score += 60 - Double(days) * 2
            }
            if mine != nil { score += 1000 }
            let entry = Ranked(
                candidateID: candidate.id, key: intel.key, pulse: pulse,
                reason: reason(pulse: pulse, intel: intel, newerThan: mine))
            scored[candidate.profileID, default: []].append((candidate, entry, score))
        }
        for (profileID, entries) in scored {
            var seen = Set<String>()
            reading.ranked[profileID] = entries.sorted { lhs, rhs in
                lhs.2 != rhs.2 ? lhs.2 > rhs.2 : lhs.0.name < rhs.0.name
            }.filter { seen.insert(ModelChooser.fleetKey($0.0)).inserted }.map(\.1)
        }
        return reading
    }

    /// The model a machine's list suggests among the candidates it holds: the best one not turned
    /// down and not already listed above, while suggestions are not resting.
    func look(on machine: String, among held: Set<String>, covered: Set<String>) -> ModelLook? {
        guard !resting else { return nil }
        return ranked[machine]?.first {
            held.contains($0.candidateID) && !covered.contains($0.candidateID) && !skipped.contains($0.key)
        }.map { ModelLook(candidateID: $0.candidateID, key: $0.key, reason: $0.reason) }
    }

    /// The marks the rows shown wear: the best few among them, whatever is folded or filtered away.
    func marks(on machine: String, shown: Set<String>) -> [String: ModelPulse] {
        var marks: [String: ModelPulse] = [:]
        for entry in ranked[machine] ?? [] where shown.contains(entry.candidateID) {
            marks[entry.candidateID] = entry.pulse
            if marks.count == Self.pulseLimit { break }
        }
        return marks
    }

    /// The facts of the model a pick of this candidate would run.
    func facts(of candidate: ModelCandidate) -> ModelIntel? {
        let door = candidate.selection.rawValue
        return free[door] == nil ? facts[candidate.id] : freeFacts[door]
    }

    static func intel(of candidate: ModelCandidate, in book: ModelIntelBook) -> ModelIntel? {
        for offer in candidate.offers {
            let gift = book.freeModel(for: offer, now: book.fetchedAt)
            if let found = gift.map({ book.entries[$0.key] }) ?? book.intel(for: offer.selection.modelID) { return found }
        }
        return nil
    }

    static func isUsed(_ candidate: ModelCandidate, used: Set<String>) -> Bool {
        candidate.offers.contains { used.contains($0.selection.rawValue) }
    }

    static func family(of intel: ModelIntel) -> String? {
        let parts = intel.key.split(separator: "|", maxSplits: 1)
        return parts.count == 2 ? String(parts[0]) : nil
    }

    static func version(of intel: ModelIntel) -> [Int] {
        let parts = intel.key.split(separator: "|", maxSplits: 1)
        guard parts.count == 2 else { return [] }
        return parts[1].split(separator: ".").compactMap { Int($0) }
    }

    static func newer(_ one: ModelIntel, than other: ModelIntel) -> Bool {
        ModelLineage(family: "", version: version(of: one))
            .isNewer(than: ModelLineage(family: "", version: version(of: other)))
    }

    private static func older(_ one: ModelIntel, than other: ModelIntel) -> Bool {
        newer(other, than: one)
    }

    static func isRetiring(_ intel: ModelIntel, now: Date) -> Bool {
        guard let expires = intel.expires else { return false }
        return expires.timeIntervalSince(now) < 30 * 86_400
    }

    static func pulse(for intel: ModelIntel, reading: ModelIntelReading, now: Date) -> ModelPulse? {
        if reading.ranksAreCurrent, let rank = intel.rank, rank <= risingRank,
            let change = intel.weekChange, change >= risingFloor
        {
            return .rising(percent: Int((change * 100).rounded()))
        }
        if let days = intel.age(now: now), days <= freshDays { return .fresh(days: days) }
        return nil
    }

    static func reason(pulse: ModelPulse, intel: ModelIntel, newerThan name: String?) -> String {
        var parts: [String] = []
        if let name { parts.append(Localized.text("Newer than your %@", name)) }
        switch pulse {
        case .rising(let percent): parts.append(Localized.text("up %@ this week", "\(percent)%"))
        case .fresh(let days):
            parts.append(days == 0 ? Localized.text("out today") : Localized.text("out %@", ModelIntelWords.days(days)))
        }
        if name == nil, let score = intel.intelligence { parts.append(Localized.text("index %@", "\(score)")) }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// Small words every surface that speaks of the world's facts says the same way.
public enum ModelIntelWords {
    public static func days(_ count: Int) -> String {
        count == 1 ? Localized.text("1 day") : Localized.text("%@ days", "\(count)")
    }

    /// A price per million tokens, as an estimate in the person's currency.
    public static func price(_ perMillion: Double) -> String {
        perMillion == 0 ? Localized.text("no cost") : Money.estimate(perMillion)
    }

    public static func change(_ fraction: Double) -> String {
        let percent = Int((fraction * 100).rounded())
        return (percent > 0 ? "+" : "") + "\(percent)%"
    }

    public static let source = "OpenRouter"
}

extension ModelChooser {
    public static let lookID = "·look"
    /// The section of the pairs a person pinned.
    public static let pinnedID = "·pinned"
    /// The section of what a person runs, starred or used lately.
    public static let yoursID = "·yours"

    /// The suggestion on the shown machine, as a section of one row under Yours. Folding it turns
    /// the suggestion down: that model is never suggested again here, and nothing is for a week.
    func lookSection(_ look: ModelLook?, in mine: [ModelCandidate]) -> [ModelChooserSection] {
        guard let look, let candidate = mine.first(where: { $0.id == look.candidateID }) else { return [] }
        let rows = self.rows(for: candidate, section: Self.lookID, highlight: []).prefix(1).map { row in
            ModelChooserRow(
                kind: row.kind, profileID: row.profileID, serverName: row.serverName,
                isElsewhere: row.isElsewhere, sectionID: row.sectionID, title: row.title,
                detail: row.detail.isEmpty ? look.reason : look.reason + " · " + row.detail,
                highlight: [], facts: row.facts, isSelected: row.isSelected, isExpanded: false,
                canExpand: false, isNested: false, wall: row.wall, isPinned: row.isPinned)
        }
        return [
            ModelChooserSection(
                id: Self.lookID, title: Localized.text("Worth a look"),
                detail: Localized.text("From OpenRouter's week · fold to skip"), rows: Array(rows),
                canCollapse: true, isCollapsed: false, count: 1)
        ]
    }

    /// The pulse a row wears: none in the suggestion's own section, which already says why, and
    /// none on a row that wears New because a server published it on a line the person uses.
    /// A model listed under more than one heading wears its mark once, where it is met first.
    func pulse(of row: ModelChooserRow, marked: inout Set<String>) -> ModelPulse? {
        guard row.sectionID != Self.lookID, !row.isNew, !row.isNested else { return nil }
        guard case .candidate(let candidate) = row.kind, let pulse = intelReading.pulses[candidate.id],
            marked.insert(candidate.id).inserted
        else { return nil }
        return pulse
    }

    /// Settles which shown rows wear a mark, before the rows are dressed.
    mutating func markShown(_ sections: [ModelChooserSection], fresh: Set<String>) {
        let shown = Set(
            sections.filter { $0.id != Self.lookID }.flatMap(\.rows)
                .filter { row in
                    !row.isNested && !(row.selection.map { fresh.contains(row.profileID + "·" + $0.rawValue) } ?? false)
                }
                .compactMap { row -> String? in
                    if case .candidate(let candidate) = row.kind { return candidate.id }
                    return nil
                })
        intelReading.pulses = intelReading.marks(on: machine, shown: shown)
    }

    /// The suggestion turned down where it stands, in the list or beside it: never suggested
    /// again here, and nothing is for a week.
    public mutating func skipSuggestion() {
        let anchor = focused?.anchor
        skipLook()
        cursor = rows.firstIndex { $0.anchor == anchor && $0.sectionID != Self.lookID }
            ?? min(cursor, max(0, rows.count - 1))
    }

    /// Puts the cursor on the suggested model where the list keeps it, opening its family and
    /// letting go of a door that hides it, so the pane beside the list reads it.
    @discardableResult
    public mutating func focusSuggestion() -> Bool {
        guard let candidate = suggestion?.candidate else { return false }
        func listed() -> Int? {
            rows.firstIndex {
                $0.candidate?.id == candidate.id && ![Self.lookID, Self.freeID].contains($0.sectionID) && !$0.isNested
            }
        }
        if listed() == nil, door != nil { setDoor(nil) }
        if listed() == nil { setCollapsed(false, section: home(of: candidate)) }
        guard let at = listed() else { return false }
        cursor = at
        return true
    }

    /// The suggestion was folded away: remember it, and rebuild without it.
    mutating func skipLook() {
        guard let look = intelReading.looks[machine] else { return }
        intelReading.desk?.skip(look.key)
        intelReading.skipped.insert(look.key)
        intelReading.resting = true
        rebuild()
    }

    /// The world's facts about a row's model, said against the model the person uses on the same
    /// line, else against the one this chat runs. A row that goes through a free door costs nothing
    /// whatever the model costs elsewhere. Nil when OpenRouter does not know the model.
    public func intelCard(for row: ModelChooserRow?) -> ModelIntelCard? {
        guard let row, let candidate = row.candidate, let intel = intelReading.facts(of: candidate)
        else { return nil }
        return intelCard(for: candidate, intel: intel)
    }

    func intelCard(for candidate: ModelCandidate, intel: ModelIntel) -> ModelIntelCard {
        var intel = intel
        if intelReading.free[candidate.selection.rawValue] != nil {
            intel.inputPrice = 0
            intel.outputPrice = 0
        }
        let family = ModelIntelReading.family(of: intel)
        var baseline: ModelIntel?
        var baselineName: String?
        if let family, let held = intelReading.lines[family], held.key != intel.key {
            baseline = held
            baselineName = intelReading.lineNames[family]
        } else if let selected, let running = candidates.first(where: { !$0.isElsewhere && $0.carries(selected) }),
            running.id != candidate.id, let facts = intelReading.facts[running.id], facts.key != intel.key
        {
            baseline = facts
            baselineName = running.name
        }
        return ModelIntelCard.of(
            intel, against: baseline, named: baselineName,
            weekEnding: intelReading.ranksAreCurrent ? intelReading.weekEnding : nil)
    }

    /// Whether there is anything for the week's board to say, for a client deciding whether to offer it.
    public var knowsTheWeek: Bool { intelReading.ranksAreCurrent || !intelReading.free.isEmpty }

    /// The week's board for this person's fleet.
    public func intelBoard(order: ModelIntelBoard.Order, book: ModelIntelBook? = ModelIntelDesk.shared.book())
        -> ModelIntelBoard
    {
        ModelIntelBoard.build(
            book: book, order: order, candidates: candidates, sources: sources,
            used: intelUsed, lines: intelReading.lines, lineNames: intelReading.lineNames, now: Date())
    }
}

extension ModelChooserRow {
    /// The candidate a row stands for, whichever way it is listed.
    public var candidate: ModelCandidate? {
        switch kind {
        case .candidate(let candidate), .alternate(let candidate, _): return candidate
        case .auto, .literal: return nil
        }
    }
}
