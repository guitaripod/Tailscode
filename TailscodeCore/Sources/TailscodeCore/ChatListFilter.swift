import CodingAgentKit
import Foundation

/// The two states a person narrows the chat list to. Everything else about a row is already a
/// section (PINNED, SAVED) or a landmark in time, apart from the model and the effort a chat runs
/// on, which a row only names where it differs from its neighbours and which ``ChatListFilter``
/// narrows by as facets of their own.
public enum ChatStateBucket: String, CaseIterable, Codable, Hashable, Sendable {
    case needsYou
    case working

    /// The bucket a row's state falls in, the way `groupIntoSections` files it: waiting on the
    /// person first, then anything in flight. A row at rest is in neither.
    public static func of(_ state: SessionRowState) -> ChatStateBucket? {
        if state.needsYou { return .needsYou }
        if state.isInFlight { return .working }
        return nil
    }

    public var title: String {
        switch self {
        case .needsYou: return Localized.text("Needs you")
        case .working: return Localized.text("Working")
        }
    }
}

/// Where the list is, which is a place rather than a predicate: every chat, the chats of one
/// machine, or the chats of one project on one machine. A list has one scope at a time, chosen by
/// its own control, and a filter narrows what is in it.
public enum ChatListScope: Hashable, Codable, Sendable {
    case all
    case machine(profileID: String)
    case project(ProjectScope)

    public func admits(_ entry: SessionEntry) -> Bool {
        switch self {
        case .all: return true
        case .machine(let profileID): return entry.profileID == profileID
        case .project(let scope): return scope.matches(entry)
        }
    }

    /// The machine the scope is on, when it is on one.
    public var profileID: String? {
        switch self {
        case .all: return nil
        case .machine(let profileID): return profileID
        case .project(let scope): return scope.profileID
        }
    }

    public var project: ProjectScope? {
        if case .project(let scope) = self { return scope }
        return nil
    }

    /// What the scope is called: the machine's name, or the project and the machine it is on.
    /// - Parameter serverName: the name a profile goes by now, nil for one that is gone.
    public func title(serverName: (String) -> String?) -> String {
        switch self {
        case .all:
            return Localized.text("All chats")
        case .machine(let profileID):
            return serverName(profileID) ?? Localized.text("A machine that is gone")
        case .project(let scope):
            guard let name = serverName(scope.profileID) else { return scope.name }
            return Localized.text("%@ on %@", scope.name, name)
        }
    }
}

/// What a person narrowed the list to: the states it keeps, whether it keeps only unread rows, the
/// models and efforts it keeps, and the words typed. The state facets admit a row that is any of
/// them — Needs you with Unread is the chats that want something — while a model and an effort are
/// what a chat is rather than what it wants, so each narrows whatever the others admitted: Opus,
/// Working and xhigh is the Opus chats at xhigh that are working. The words narrow what is left.
public struct ChatListFilter: Hashable, Sendable {
    public var states: Set<ChatStateBucket>
    /// Unread means the dot: a row at rest the person has not read. A row whose column wears a
    /// state is counted by its state, so every row the filter keeps shows on screen why it is kept.
    public var unreadOnly: Bool
    /// The model families kept, by ``ChatModelFacet/model(of:)``: "Opus", "Sonnet", "pennyroyal".
    public var models: Set<String>
    /// The efforts kept, by ``ChatModelFacet/effort(of:)``: "high", "xhigh".
    public var efforts: Set<String>
    public var text: String

    public static let none = ChatListFilter()

    public init(
        states: Set<ChatStateBucket> = [], unreadOnly: Bool = false, models: Set<String> = [],
        efforts: Set<String> = [], text: String = ""
    ) {
        self.states = states
        self.unreadOnly = unreadOnly
        self.models = models
        self.efforts = efforts
        self.text = text
    }

    /// Whether a facet narrows the list, apart from the words.
    public var narrows: Bool { narrowsByState || !models.isEmpty || !efforts.isEmpty }

    /// Whether a state facet or Unread is on.
    public var narrowsByState: Bool { !states.isEmpty || unreadOnly }

    /// Whether anything at all narrows the list.
    public var isActive: Bool { narrows || !ChatListMatcher(text).isEmpty }

    /// The same filter with no words typed, which is what a saved view keeps.
    public var facets: ChatListFilter { with(text: "") }

    /// The same facets with other words typed.
    public func with(text: String) -> ChatListFilter {
        var next = self
        next.text = text
        return next
    }

    public func admitsFacets(_ row: SessionRowModel) -> Bool {
        guard narrows else { return true }
        return admitsRun(row) && admitsState(row)
    }

    /// Whether the row's state or dot is among the state facets on, or none is on.
    func admitsState(_ row: SessionRowModel) -> Bool {
        guard narrowsByState else { return true }
        if unreadOnly, row.columnMark == .unread { return true }
        if let bucket = ChatStateBucket.of(row.state), states.contains(bucket) { return true }
        return false
    }

    /// Whether the row runs on a model and an effort kept, where either is narrowed.
    func admitsRun(_ row: SessionRowModel) -> Bool {
        if !models.isEmpty, !(row.modelFacet.map(models.contains) ?? false) { return false }
        if !efforts.isEmpty, !(row.effortFacet.map(efforts.contains) ?? false) { return false }
        return true
    }

    /// The facets in words, in the order the sections run, then the models and the efforts:
    /// "Needs you or unread · Opus · high or xhigh". Nil when no facet is on.
    public var facetTitle: String? {
        var titles = ChatStateBucket.allCases.filter(states.contains).map(\.title)
        if unreadOnly { titles.append(Localized.text("Unread")) }
        let parts = [
            Self.either(titles, lowering: true),
            Self.either(ChatModelFacet.ordered(models: models), lowering: false),
            Self.either(ChatModelFacet.ordered(efforts: efforts), lowering: false),
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "A", "A or b", "A, b or c", and past three the first two and how many more.
    private static func either(_ titles: [String], lowering: Bool) -> String? {
        let later = { (title: String) in lowering ? title.lowercased() : title }
        switch titles.count {
        case 0: return nil
        case 1: return titles[0]
        case 2: return Localized.text("%@ or %@", titles[0], later(titles[1]))
        case 3:
            return Localized.text("%@, %@ or %@", titles[0], later(titles[1]), later(titles[2]))
        default:
            return Localized.text("%@, %@ and %@ more", titles[0], later(titles[1]), "\(titles.count - 2)")
        }
    }

    public mutating func toggle(model: String) {
        if models.contains(model) { models.remove(model) } else { models.insert(model) }
    }

    public mutating func toggle(effort: String) {
        if efforts.contains(effort) { efforts.remove(effort) } else { efforts.insert(effort) }
    }

    /// Turns one facet on or off.
    public mutating func toggle(_ bucket: ChatStateBucket) {
        if states.contains(bucket) { states.remove(bucket) } else { states.insert(bucket) }
    }
}

/// The typed words matched against a row, folded the way the row's own words are: case and
/// accents set aside, every word typed found somewhere among the title, the project, the machine,
/// the agent and what a working turn is on. One matcher for three clients, so the same words find
/// the same chats everywhere.
public struct ChatListMatcher: Sendable {
    public let terms: [String]

    public init(_ text: String) {
        terms = Self.fold(text)
            .split(whereSeparator: { $0.isWhitespace || $0 == Self.separator })
            .map(String.init)
    }

    public var isEmpty: Bool { terms.isEmpty }

    public func matches(_ row: SessionRowModel) -> Bool {
        let haystack = row.haystack
        return terms.allSatisfy { haystack.contains($0) }
    }

    /// Between two fields, so a needle never matches across the end of one and the start of the
    /// next.
    static let separator: Character = "\u{1F}"

    /// The row's searchable words, folded and joined. It is paid on every row a keystroke reads,
    /// so the fields are written straight into one buffer: a plain ASCII field is lowered byte by
    /// byte, and only a field with anything else in it goes through Foundation's folding.
    public static func haystack(
        title: String, project: String?, server: String, agent: String, snippet: String?
    ) -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(
            title.utf8.count + (project?.utf8.count ?? 0) + server.utf8.count + agent.utf8.count
                + (snippet?.utf8.count ?? 0) + 4)
        append(title, to: &bytes)
        if let project { append(project, to: &bytes) }
        append(server, to: &bytes)
        append(agent, to: &bytes)
        if let snippet { append(snippet, to: &bytes) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func append(_ field: String, to bytes: inout [UInt8]) {
        guard !field.isEmpty else { return }
        if !bytes.isEmpty { bytes.append(0x1F) }
        let start = bytes.count
        for byte in field.utf8 {
            guard byte < 0x80 else {
                bytes.removeSubrange(start...)
                bytes.append(contentsOf: fold(field).utf8)
                return
            }
            bytes.append(byte &- 65 < 26 ? byte | 0x20 : byte)
        }
    }

    /// Lower case with accents set aside. Plain ASCII, which is most of what a list holds, takes
    /// the short way; anything else goes through Foundation's folding.
    public static func fold(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }
}

/// What a scope and a filter leave of a listing, with the figures the list says about it.
public struct ChatListNarrowed: Sendable {
    /// The rows that pass, in the order they came.
    public let rows: [SessionRowModel]
    /// The rows the scope holds before the filter, which is what a count is out of.
    public let candidates: Int
    /// Chats in the scope waiting on the person that the facets leave out though the words would
    /// keep them: what "2 need you outside this filter" counts.
    public let outsideNeedsYou: Int
    /// What the matched rows share, so none repeats it.
    public let vocabulary: ChatListVocabulary
    /// What each facet would show in the scope with the words typed.
    public let counts: ChatListFacetCounts
}

public enum ChatListNarrowing {
    /// Applied after the rows are made and before they are grouped, on the models the walk already
    /// built: a row's state needs its presence and when its machine was last heard, and the same
    /// models feed what the list says about the whole fleet.
    ///
    /// - Parameter held: the keys of chats a person is reading, which stay in the list whatever
    ///   the facets say so a chat never leaves the list under the person reading it. The typed
    ///   words still apply to them.
    public static func apply(
        _ rows: [SessionRowModel], scope: ChatListScope, filter: ChatListFilter,
        held: Set<String> = []
    ) -> ChatListNarrowed {
        let matcher = ChatListMatcher(filter.text)
        var kept: [SessionRowModel] = []
        kept.reserveCapacity(rows.count)
        var candidates = 0
        var outside = 0
        var counts = ChatListFacetCounts()
        for row in rows where scope.admits(row.entry) {
            candidates += 1
            guard matcher.isEmpty || matcher.matches(row) else { continue }
            let bucket = ChatStateBucket.of(row.state)
            switch bucket {
            case .needsYou?: counts.needsYou += 1
            case .working?: counts.working += 1
            case nil: break
            }
            let unread = row.columnMark == .unread
            if unread { counts.unread += 1 }
            if let model = row.modelFacet { counts.models[model, default: 0] += 1 }
            if let effort = row.effortFacet { counts.efforts[effort, default: 0] += 1 }
            let admitted =
                (filter.admitsRun(row)
                    && (!filter.narrowsByState || (filter.unreadOnly && unread)
                        || (bucket.map(filter.states.contains) ?? false)))
                || (!held.isEmpty && held.contains(SessionPinStore.key(row.entry.profileID, row.entry.session.id)))
            if admitted {
                kept.append(row)
            } else if bucket == .needsYou {
                outside += 1
            }
        }
        return ChatListNarrowed(
            rows: kept, candidates: candidates, outsideNeedsYou: outside,
            vocabulary: ChatListVocabulary(rows: kept), counts: counts)
    }
}

/// The line a filtered list wears: what narrows it, where it is, and how many of the chats there
/// it kept — `Unread · work-mac · 42 of 1,204`. It is part of the list's grammar and never a
/// preference: a filter nobody can see is a list that looks like it lost its chats.
public struct ChatListStatus: Equatable, Sendable {
    public let words: [String]
    public let matched: Int
    public let candidates: Int
    public let outsideNeedsYou: Int

    /// Nil while nothing narrows the list: the scope's own control says where it is.
    ///
    /// - Parameter view: the name of the saved view the list is showing, which says everything
    ///   the facets, the words and the place would.
    public static func reading(
        filter: ChatListFilter, scopeTitle: String?, matched: Int, candidates: Int, outsideNeedsYou: Int,
        view: String? = nil
    ) -> ChatListStatus? {
        if let view {
            return ChatListStatus(
                words: [view], matched: matched, candidates: candidates, outsideNeedsYou: outsideNeedsYou)
        }
        guard filter.isActive else { return nil }
        var words: [String] = []
        if let facets = filter.facetTitle { words.append(facets) }
        let typed = filter.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { words.append(Localized.text("“%@”", typed)) }
        if let scopeTitle { words.append(scopeTitle) }
        return ChatListStatus(
            words: words, matched: matched, candidates: candidates, outsideNeedsYou: outsideNeedsYou)
    }

    public static func reading(
        filter: ChatListFilter, scopeTitle: String?, narrowed: ChatListNarrowed, view: String? = nil
    ) -> ChatListStatus? {
        reading(
            filter: filter, scopeTitle: scopeTitle, matched: narrowed.rows.count,
            candidates: narrowed.candidates, outsideNeedsYou: narrowed.outsideNeedsYou, view: view)
    }

    /// "42 of 1,204": rows matched out of the rows the scope holds, never the rows drawn, so a list
    /// that draws its first sixty still counts honestly.
    public var tally: String {
        Localized.text("%@ of %@", Self.count(matched), Self.count(candidates))
    }

    public var line: String { (words + [tally]).joined(separator: " · ") }

    /// What a waiting chat the filter hides says, nil when none is hidden.
    public var outsideLine: String? {
        switch outsideNeedsYou {
        case 0: return nil
        case 1: return Localized.text("1 needs you outside this filter")
        default: return Localized.text("%@ need you outside this filter", Self.count(outsideNeedsYou))
        }
    }

    /// The press that brings them in.
    public static var includeTitle: String { Localized.text("Show them") }

    /// The way out of the filter, said to a screen reader.
    public static var clearTitle: String { Localized.text("Clear filter") }

    /// What an empty filtered list says: the filter by name, so an empty list is never mistaken
    /// for chats that went.
    public var emptyLine: String {
        Localized.text("Nothing matches %@", words.joined(separator: " · "))
    }

    public var spoken: String { line }

    /// What a screen reader hears once a facet, a view or the place has moved the list and the
    /// list has been drawn again: the line, then any chat waiting on the person that the filter
    /// hides. A typed word announces nothing, because the search field speaks for itself.
    public static func announcement(_ status: ChatListStatus?) -> String {
        guard let status else { return Localized.text("Showing every chat") }
        return [status.line, status.outsideLine].compactMap { $0 }.joined(separator: ". ")
    }

    /// A figure grouped the way the person's locale groups it: 1,204 or 1 204.
    public static func count(_ value: Int) -> String {
        formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private static let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        return formatter
    }()
}
