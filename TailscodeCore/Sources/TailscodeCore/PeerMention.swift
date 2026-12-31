import CodingAgentKit
import Foundation

/// A model the `@` list can offer: a filled party slot, or a ready model on a server this device
/// holds, in the fold the model chooser already made. Or one of the person's chats
/// (``PeerCandidates/chats(_:servers:asking:)``). The client builds these; the matching and the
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
    /// How the chat stands, for a row that is one; nil for a model.
    public var standing: PeerChatStanding?
    /// Whether the model runs through the door this chat already runs. The same name through
    /// another door is another account's bill, so the chat's own door is what a bare name means
    /// before any other row that spells it as well.
    public var leadDoor: Bool
    var keys: PeerMatchKeys

    public init(
        slot: Int? = nil, title: String, word: String, detail: String, chip: PeerChip, takesCalls: Bool,
        refusal: ModelRefusal? = nil, recent: Int? = nil, standing: PeerChatStanding? = nil,
        leadDoor: Bool = false
    ) {
        self.standing = standing
        self.slot = slot
        self.title = title
        self.word = word
        self.detail = detail
        self.chip = chip
        self.takesCalls = takesCalls
        self.refusal = refusal
        self.recent = recent
        self.leadDoor = leadDoor
        keys = PeerMatchKeys(title: title, word: word)
    }

    /// The row can be picked: its server takes runs, or it is the lead's own.
    public var pickable: Bool { takesCalls || (chip.chat == nil && chip.server.address == nil) }

    /// The row is worth offering first: it can be picked and nothing says its provider refuses it.
    public var ready: Bool { pickable && refusal?.blocks != true }

    public var tone: Tone {
        if !pickable { return .dimmed }
        guard let refusal else { return .plain }
        return refusal.blocks ? .refused : .warning
    }

    /// The second line as the row shows it: why it cannot run or may fail, else its detail.
    public func note(now: Date = Date()) -> String {
        if !pickable {
            return chip.chat == nil
                ? PeerReading.cannotTakeCalls(machine: chip.server.name)
                : PeerReading.cannotLinkChats(machine: chip.server.name)
        }
        if let standing { return [standing.words(now: now), detail].filter { !$0.isEmpty }.joined(separator: " · ") }
        if let refusal { return PeerReading.refusal(refusal, machine: chip.server.name, now: now) }
        return detail
    }
}

/// A candidate's title and word lowered once, so a keystroke matches bytes instead of lowering
/// every name again, with a hyphen read as the space it is in another door's spelling of the
/// same name — "GLM-5.3" and "GLM 5.3" are one model two doors spell differently, and the
/// letters a person types must find their own model whichever door spelled it. A pure function
/// of the two, so it takes no part in equality.
struct PeerMatchKeys: Sendable, Hashable {
    let title: FuzzyKey
    let word: FuzzyKey?

    init(title: String, word: String) {
        let even = { (text: String) in text.replacingOccurrences(of: "-", with: " ") }
        let evenTitle = even(title)
        let evenWord = even(word)
        self.title = FuzzyKey(evenTitle)
        self.word = evenWord == evenTitle ? nil : FuzzyKey(evenWord)
    }

    static func == (_: PeerMatchKeys, _: PeerMatchKeys) -> Bool { true }
    func hash(into _: inout Hasher) {}
}

/// How a chat the `@` list offers stands: at work or at rest since when, and how it may be found.
public struct PeerChatStanding: Sendable, Hashable {
    /// What finds the chat: everything, only its name, or only its session ID.
    public enum Reach: Sendable, Hashable {
        case always
        case byName
        case byID
    }

    public var working: Bool
    public var movedAt: Date
    public var reach: Reach

    public init(working: Bool, movedAt: Date, reach: Reach = .always) {
        self.working = working
        self.movedAt = movedAt
        self.reach = reach
    }

    public func words(now: Date = Date()) -> String {
        working ? Localized.text("Working") : Elapsed.ago(movedAt, asOf: now)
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
    /// Letters: the models they find, slots first, at most ``PeerMention/modelLimit``. `@` alone
    /// with an empty party: the models sent lately.
    public var models: [PeerMentionRow]
    /// The person's other chats: the ones the letters find, at most ``PeerMention/chatLimit``, or
    /// for `@` alone the ones at work or moved last.
    public var chats: [PeerMentionRow]
    /// Letters found a model, but this chat's own server cannot lead others: the section shows one
    /// dimmed row saying so instead of the models.
    public var leadCannotLead: Bool

    public init(
        party: [PeerMentionRow], models: [PeerMentionRow], chats: [PeerMentionRow] = [], leadCannotLead: Bool
    ) {
        self.party = party
        self.models = models
        self.chats = chats
        self.leadCannotLead = leadCannotLead
    }

    public static let empty = PeerMentionAnswer(party: [], models: [], leadCannotLead: false)

    /// Every row that can be under the cursor, in the order they are drawn.
    public var rows: [PeerMentionRow] { party + models + chats }

    /// Whether the chats stand above the project's files. They do, unless the letters begin a
    /// file's name and no chat's: a person typing a file they know is never handed a chat instead.
    public func chatsLead(over files: MentionAnswer, query: String) -> Bool {
        guard let best = chats.map(\.tier).min() else { return true }
        guard best > .prefix, !query.isEmpty else { return true }
        let letters = query.lowercased()
        return !files.rows.contains { $0.entry.name.lowercased().hasPrefix(letters) }
    }
}

/// How `@` finds a model (docs/model-swarm.md §3.1). Letters match a slot's name or a model's word
/// at the start of a word, never mid-word, in `FuzzyRank`'s order, with a hyphen read as a space
/// on either side; the Models section exists only while they match a model, so `@MainActor`
/// still finds only files.
///
/// The order: party slots, then models that will run before ones whose provider refused them
/// lately, then the model this chat already runs and every other row through the same door —
/// the same name through another door is another account's bill, so a bare name means the model
/// in hand before any other door that spells it as well — then how well the letters fit, then
/// the ones sent lately, then the catalog's own order with the lead's server first. One model
/// offered by several servers is one row, on the server that ranks best; the chip's Runs on
/// menu moves it.
public enum PeerMention {
    public static let modelLimit = 4
    public static let chatLimit = 4
    /// How many chats `@` alone offers, and how many two letters may: enough to help and too few to
    /// push the files away.
    public static let chatGlance = 3
    static let separators: Set<Character> = [" ", "-", ".", "_", "/", "(", ")"]
    static let separatorKeys = FuzzySeparators(separators)

    /// - Parameter chats: the person's other chats, empty while this chat's own server cannot link one.
    public static func answer(
        _ query: String, in candidates: [PeerCandidate], chats: [PeerCandidate] = [], leadTakesCalls: Bool = true
    ) -> PeerMentionAnswer {
        var answer = models(query, in: candidates, leadTakesCalls: leadTakesCalls)
        answer.chats = found(query, in: chats)
        return answer
    }

    /// The chats an `@` finds: with no letters the ones at work and then the ones that moved last,
    /// and with letters the ones a word of whose title begins with them, a hyphen typed for a space
    /// reading as one. An archived chat is found by its name alone, a peer's own chat by neither.
    private static func found(_ query: String, in chats: [PeerCandidate]) -> [PeerMentionRow] {
        let letters = query.trimmingCharacters(in: .whitespaces)
        guard !letters.isEmpty else {
            return chats.filter { $0.standing?.reach == .always && $0.pickable }.sorted(by: standsBefore)
                .prefix(chatGlance).map { PeerMentionRow(candidate: $0, highlight: [], tier: .prefix) }
        }
        guard letters.first?.isLetter == true || letters.first?.isNumber == true, !letters.contains("/") else { return [] }
        let needle = FuzzyKey(letters.replacingOccurrences(of: "-", with: " "))
        let hits = chats.compactMap { chat -> PeerMentionRow? in
            guard chat.standing?.reach != .byID,
                let hit = FuzzyRank.hit(needle, in: chat.keys.title, separators: separatorKeys), hit.tier <= .segment
            else { return nil }
            return PeerMentionRow(candidate: chat, highlight: hit.highlight, tier: hit.tier)
        }
        let ranked = hits.sorted { left, right in
            if left.candidate.pickable != right.candidate.pickable { return left.candidate.pickable }
            if left.tier != right.tier { return left.tier < right.tier }
            return standsBefore(left.candidate, right.candidate)
        }
        return Array(ranked.prefix(letters.count < 3 ? chatGlance : chatLimit))
    }

    /// Chats at work first, then the ones that moved last, an archived one after both.
    private static func standsBefore(_ left: PeerCandidate, _ right: PeerCandidate) -> Bool {
        guard let first = left.standing, let second = right.standing else { return false }
        if (first.reach == .always) != (second.reach == .always) { return first.reach == .always }
        if first.working != second.working { return first.working }
        return first.movedAt > second.movedAt
    }

    private static func models(
        _ query: String, in candidates: [PeerCandidate], leadTakesCalls: Bool
    ) -> PeerMentionAnswer {
        let letters = query.trimmingCharacters(in: .whitespaces)
        guard !letters.isEmpty else { return alone(candidates) }
        guard letters.first?.isLetter == true || letters.first?.isNumber == true, !letters.contains("/") else {
            return .empty
        }
        let needle = FuzzyKey(letters.replacingOccurrences(of: "-", with: " "))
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

    /// Whether one found candidate goes before another. After the party and the rows that will
    /// run, the chat's own model leads, then any row through the door the chat already runs: a
    /// bare name means the model in hand, and the same name through another door is another
    /// account's bill — a pick made off a name alone must never move the work onto a door nobody
    /// chose. How well the letters fit comes only after those are settled.
    private static func precedes(
        _ left: PeerCandidate, _ leftTier: FuzzyTier, _ leftOrder: Int,
        _ right: PeerCandidate, _ rightTier: FuzzyTier, _ rightOrder: Int
    ) -> Bool {
        if (left.slot != nil) != (right.slot != nil) { return left.slot != nil }
        if left.ready != right.ready { return left.ready }
        if left.chip.leadModel != right.chip.leadModel { return left.chip.leadModel }
        if left.leadDoor != right.leadDoor { return left.leadDoor }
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
