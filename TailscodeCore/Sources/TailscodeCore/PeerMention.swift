import CodingAgentKit
import Foundation

/// A model the `@` list can offer: a filled party slot, or a ready model on a server this device
/// holds, in the fold the model chooser already made. The client builds these; the matching and the
/// order are decided here once for every client.
public struct PeerCandidate: Sendable, Hashable {
    /// The party slot, 1 to 6, for a slot; nil for a model from the chooser.
    public var slot: Int?
    /// The slot's name, or the model's word.
    public var title: String
    /// The model's badge word (`ModelBadge.word`), matched beside the title.
    public var word: String
    /// The second line: model, door, agent and machine.
    public var detail: String
    public var chip: PeerChip
    /// The server answers `/status` with `peers`, so it can take a run.
    public var takesCalls: Bool

    public init(slot: Int? = nil, title: String, word: String, detail: String, chip: PeerChip, takesCalls: Bool) {
        self.slot = slot
        self.title = title
        self.word = word
        self.detail = detail
        self.chip = chip
        self.takesCalls = takesCalls
    }
}

/// One model row in the `@` list.
public struct PeerMentionRow: Sendable, Hashable {
    public var candidate: PeerCandidate
    /// Offsets into the title of the letters that found it; empty when the word found it.
    public var highlight: [Int]
    public var tier: FuzzyTier
}

/// The model half of an `@` answer. The file half is ``MentionShelf/answer(_:limit:)`` as before.
public struct PeerMentionAnswer: Sendable, Hashable {
    /// `@` alone: the filled party slots in order, one row of balls.
    public var party: [PeerMentionRow]
    /// Letters: the models they find, slots first, at most ``PeerMention/modelLimit``.
    public var models: [PeerMentionRow]
    /// Letters found a model, but this chat's own server cannot lead others: the section shows one
    /// dimmed row saying so instead of the models.
    public var leadCannotLead: Bool

    public static let empty = PeerMentionAnswer(party: [], models: [], leadCannotLead: false)
}

/// How `@` finds a model (docs/model-swarm.md §3.1). Letters match a slot's name or a model's word
/// at the start of a word, never mid-word, in `FuzzyRank`'s order; the Models section exists only
/// while they match a model, so `@MainActor` still finds only files.
public enum PeerMention {
    public static let modelLimit = 4
    static let separators: Set<Character> = [" ", "-", ".", "_", "/", "(", ")"]

    public static func answer(_ query: String, in candidates: [PeerCandidate], leadTakesCalls: Bool = true)
        -> PeerMentionAnswer
    {
        let letters = query.trimmingCharacters(in: .whitespaces)
        guard !letters.isEmpty else {
            let party = candidates.filter { $0.slot != nil }.sorted { ($0.slot ?? 0) < ($1.slot ?? 0) }
                .map { PeerMentionRow(candidate: $0, highlight: [], tier: .prefix) }
            return PeerMentionAnswer(party: party, models: [], leadCannotLead: false)
        }
        guard letters.first?.isLetter == true || letters.first?.isNumber == true, !letters.contains("/") else {
            return .empty
        }
        var rows: [(row: PeerMentionRow, order: Int)] = []
        for (order, candidate) in candidates.enumerated() {
            guard let row = row(letters, candidate) else { continue }
            rows.append((row, order))
        }
        guard !rows.isEmpty else { return .empty }
        guard leadTakesCalls else { return PeerMentionAnswer(party: [], models: [], leadCannotLead: true) }
        rows.sort { left, right in
            let leftSlot = left.row.candidate.slot != nil
            let rightSlot = right.row.candidate.slot != nil
            if leftSlot != rightSlot { return leftSlot }
            if left.row.tier != right.row.tier { return left.row.tier < right.row.tier }
            return left.order < right.order
        }
        var kept: [PeerMentionRow] = []
        for (row, _) in rows where kept.count < modelLimit {
            let duplicate = kept.contains { $0.candidate.chip.isSameModel(as: row.candidate.chip) && $0.candidate.slot != nil }
            if !duplicate { kept.append(row) }
        }
        return PeerMentionAnswer(party: [], models: kept, leadCannotLead: false)
    }

    /// The candidate's row when the letters find its title or its word at the start of a word.
    private static func row(_ letters: String, _ candidate: PeerCandidate) -> PeerMentionRow? {
        let title = FuzzyRank.hit(letters, in: candidate.title, separators: separators)
        if let title, title.tier <= .segment {
            return PeerMentionRow(candidate: candidate, highlight: title.highlight, tier: title.tier)
        }
        guard candidate.word != candidate.title,
            let word = FuzzyRank.hit(letters, in: candidate.word, separators: separators), word.tier <= .segment
        else { return nil }
        return PeerMentionRow(candidate: candidate, highlight: [], tier: word.tier)
    }
}
