import CodingAgentKit
import Foundation

/// A model the `@` list can offer: a filled party slot, or a ready model on a server this device
/// holds, in the fold the model chooser already made. The client builds these; the matching and the
/// order are decided here once for every client.
public struct PeerCandidate: Sendable, Hashable {
    /// How the row's second line reads.
    public enum Tone: Sendable, Hashable {
        /// The model, its door and its machine.
        case plain
        /// It runs, but its provider is limiting requests for now.
        case warning
        /// Its provider refused it lately: picking it is allowed, and the line says why it may fail.
        case refused
        /// Its server cannot take a run at all, so the row cannot be picked.
        case dimmed
    }

    /// The party slot, 1 to 6, for a slot; nil for a model from the chooser.
    public var slot: Int?
    /// The slot's name, or the model's word.
    public var title: String {
        didSet { keys = PeerMatchKeys(title: title, word: word) }
    }
    /// The model's badge word (`ModelBadge.word`), matched beside the title.
    public var word: String {
        didSet { keys = PeerMatchKeys(title: title, word: word) }
    }
    /// The second line: model, door, agent and machine.
    public var detail: String
    public var chip: PeerChip
    /// The server answers `/status` with `peers`, so it can take a run.
    public var takesCalls: Bool
    /// Why the model's provider would not answer lately, while that still stands.
    public var refusal: ModelRefusal?
    /// Its place among the models sent lately, 0 the newest; nil when not among them.
    public var recent: Int?
    var keys: PeerMatchKeys

    public init(
        slot: Int? = nil, title: String, word: String, detail: String, chip: PeerChip, takesCalls: Bool,
        refusal: ModelRefusal? = nil, recent: Int? = nil
    ) {
        self.slot = slot
        self.title = title
        self.word = word
        self.detail = detail
        self.chip = chip
        self.takesCalls = takesCalls
        self.refusal = refusal
        self.recent = recent
        keys = PeerMatchKeys(title: title, word: word)
    }

    /// The row can be picked: its server takes runs, or it is the lead's own.
    public var pickable: Bool { takesCalls || chip.server.address == nil }

    /// The row is worth offering first: it can be picked and nothing says its provider refuses it.
    public var ready: Bool { pickable && refusal?.blocks != true }

    public var tone: Tone {
        if !pickable { return .dimmed }
        guard let refusal else { return .plain }
        return refusal.blocks ? .refused : .warning
    }

    /// The second line as the row shows it: why it cannot run or may fail, else its detail.
    public func note(now: Date = Date()) -> String {
        if !pickable { return PeerReading.cannotTakeCalls(machine: chip.server.name) }
        if let refusal { return PeerReading.refusal(refusal, machine: chip.server.name, now: now) }
        return detail
    }
}

/// A candidate's title and word lowered once, so a keystroke matches bytes instead of lowering
/// every name again. A pure function of the two, so it takes no part in equality.
struct PeerMatchKeys: Sendable, Hashable {
    let title: FuzzyKey
    let word: FuzzyKey?

    init(title: String, word: String) {
        self.title = FuzzyKey(title)
        self.word = word == title ? nil : FuzzyKey(word)
    }

    static func == (_: PeerMatchKeys, _: PeerMatchKeys) -> Bool { true }
    func hash(into _: inout Hasher) {}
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
    /// Letters: the models they find, slots first, at most ``PeerMention/modelLimit``. `@` alone
    /// with an empty party: the models sent lately.
    public var models: [PeerMentionRow]
    /// Letters found a model, but this chat's own server cannot lead others: the section shows one
    /// dimmed row saying so instead of the models.
    public var leadCannotLead: Bool

    public static let empty = PeerMentionAnswer(party: [], models: [], leadCannotLead: false)
}

/// How `@` finds a model (docs/model-swarm.md §3.1). Letters match a slot's name or a model's word
/// at the start of a word, never mid-word, in `FuzzyRank`'s order; the Models section exists only
/// while they match a model, so `@MainActor` still finds only files.
///
/// The order: party slots, then models that will run before ones whose provider refused them
/// lately, then how well the letters fit, then the ones sent lately, then the catalog's own order
/// with the lead's server first. One model offered by several servers is one row, on the server
/// that ranks best; the chip's Runs on menu moves it.
public enum PeerMention {
    public static let modelLimit = 4
    static let separators: Set<Character> = [" ", "-", ".", "_", "/", "(", ")"]
    static let separatorKeys = FuzzySeparators(separators)

    public static func answer(_ query: String, in candidates: [PeerCandidate], leadTakesCalls: Bool = true)
        -> PeerMentionAnswer
    {
        let letters = query.trimmingCharacters(in: .whitespaces)
        guard !letters.isEmpty else { return alone(candidates) }
        guard letters.first?.isLetter == true || letters.first?.isNumber == true, !letters.contains("/") else {
            return .empty
        }
        let needle = FuzzyKey(letters)
        var found: [(index: Int, tier: FuzzyTier, byWord: Bool)] = []
        for index in candidates.indices {
            guard let hit = tier(needle, candidates[index]) else { continue }
            found.append((index, hit.tier, hit.byWord))
        }
        guard !found.isEmpty else { return .empty }
        guard leadTakesCalls else { return PeerMentionAnswer(party: [], models: [], leadCannotLead: true) }
        found.sort { left, right in
            precedes(candidates[left.index], left.tier, left.index, candidates[right.index], right.tier, right.index)
        }
        var kept: [PeerMentionRow] = []
        var seen: Set<String> = []
        for entry in found where kept.count < modelLimit {
            let candidate = candidates[entry.index]
            guard seen.insert(candidate.chip.model).inserted else { continue }
            let highlight = entry.byWord
                ? [] : (FuzzyRank.hit(needle, in: candidate.keys.title, separators: separatorKeys)?.highlight ?? [])
            kept.append(PeerMentionRow(candidate: candidate, highlight: highlight, tier: entry.tier))
        }
        return PeerMentionAnswer(party: [], models: kept, leadCannotLead: false)
    }

    /// `@` alone: the party in slot order, or with no party the models sent lately that are still
    /// offered, newest first.
    private static func alone(_ candidates: [PeerCandidate]) -> PeerMentionAnswer {
        let party = candidates.filter { $0.slot != nil }.sorted { ($0.slot ?? 0) < ($1.slot ?? 0) }
            .map { PeerMentionRow(candidate: $0, highlight: [], tier: .prefix) }
        guard party.isEmpty else { return PeerMentionAnswer(party: party, models: [], leadCannotLead: false) }
        var seen: Set<String> = []
        let recent = candidates.enumerated().filter { $0.element.recent != nil }
            .sorted { ($0.element.recent ?? 0, $0.offset) < ($1.element.recent ?? 0, $1.offset) }
            .filter { seen.insert($0.element.chip.model).inserted }
            .prefix(modelLimit)
            .map { PeerMentionRow(candidate: $0.element, highlight: [], tier: .prefix) }
        return PeerMentionAnswer(party: [], models: Array(recent), leadCannotLead: false)
    }

    /// Whether one found candidate goes before another.
    private static func precedes(
        _ left: PeerCandidate, _ leftTier: FuzzyTier, _ leftOrder: Int,
        _ right: PeerCandidate, _ rightTier: FuzzyTier, _ rightOrder: Int
    ) -> Bool {
        if (left.slot != nil) != (right.slot != nil) { return left.slot != nil }
        if left.ready != right.ready { return left.ready }
        if leftTier != rightTier { return leftTier < rightTier }
        let leftRecent = left.recent ?? Int.max
        let rightRecent = right.recent ?? Int.max
        if leftRecent != rightRecent { return leftRecent < rightRecent }
        return leftOrder < rightOrder
    }

    /// How well the letters find the candidate's title, or its word, at the start of a word.
    private static func tier(_ needle: FuzzyKey, _ candidate: PeerCandidate) -> (tier: FuzzyTier, byWord: Bool)? {
        if let title = FuzzyRank.tier(needle, in: candidate.keys.title, separators: separatorKeys), title <= .segment {
            return (title, false)
        }
        guard let word = candidate.keys.word,
            let tier = FuzzyRank.tier(needle, in: word, separators: separatorKeys), tier <= .segment
        else { return nil }
        return (tier, true)
    }
}
