import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// Everything the chat list column decides by walking the whole fleet: each chat's row model
/// (through the row cache), which of them the scope, the filter and the typed words keep, the sections
/// and their order, the words the list shares, the sidebar's digest and whether Mark read has
/// anything to do. The column stands beside a conversation on a phone held sideways and on every
/// iPad, and with four agents working it drew all two thousand chats on the main thread twice a
/// second — 43-72 ms a draw on an iPad Pro, worst waits past a hundred milliseconds. It is read from
/// values alone, so a draw the listing asks for works it out away from the main thread.
struct ChatListWalk: Sendable {
    struct Input: Sendable {
        let entries: [SessionEntry]
        let archived: Set<String>
        let scope: ChatListScope
        /// The facets and the typed words the list is narrowed by.
        let filter: ChatListFilter
        /// The chat open beside the list, which the facets never take out from under its reader.
        let held: Set<String>
        let grouping: ChatListGrouping
        let saved: Set<String>
        let savedChats: [SavedChat]
        let unreachable: Set<String>
        let pins: [String]
        let unread: @Sendable (String, Date) -> Bool
        let presence: [String: SessionPresence]
        let observedAt: [String: Date]
        let cache: SessionRowModelCache
        let boards: [String: SessionSection]
        let servers: [ConnectionProfile]
        let notices: Int
        let offersReadAll: Bool
        let now: Date
        /// The calendar the rows are filed by, nil for the list filed by when.
        let calendar: ChatCalendarFocus?
        /// Which leads show their peers' chats under them.
        var folds = PeerFolds()
    }

    /// The row under a lead that opens and closes its peers' chats.
    struct PeerFoldRow: Equatable, Sendable {
        static let prefix = "peer-fold\u{1F}"

        let lead: String
        let count: Int
        let open: Bool

        static func key(lead: String) -> String { prefix + lead }
    }

    var cache: SessionRowModelCache
    let rebuilt: Set<String>?
    let sections: [(ChatListSection, [SessionRowModel])]
    let rowModels: [String: SessionRowModel]
    let keys: [[String]]
    let visible: [SessionEntry]
    let vocabulary: ChatListVocabulary
    let headings: [ChatListSection: SectionHeading]
    let boards: [String: SessionSection]
    let boardsMoved: Set<String>
    let readAll: Bool
    let digest: ChatListDigest
    /// How many chats the scope holds, how many the filter kept, and how many that need the
    /// person it left out: what the status line says.
    let candidates: Int
    let outsideNeedsYou: Int
    /// What every day of the narrowed rows holds, read only for a calendar.
    let tally: ChatCalendarTally?
    /// Every row the scope and the filter kept, which a calendar's day and month verbs act on.
    let calendarRows: [SessionRowModel]
    /// What each facet would show in the scope with the words typed.
    let counts: ChatListFacetCounts
    /// The rows the list may show before any scope or filter, which the places are counted from.
    let listed: [SessionRowModel]
    /// The fold rows drawn under leads, by their key.
    var peerFolds: [String: PeerFoldRow] = [:]
    /// The peer chats under each lead, by the lead's session id, for a fold the person toggles.
    var nestedPeers: [String: [SessionRowModel]] = [:]
    /// The line a peer chat with no lead in the list wears, by its session id.
    var peerLines: [String: String] = [:]

    /// The walk, on whatever thread asks. A draw the listing asked for calls ``away(_:)``.
    static func make(_ input: Input) -> ChatListWalk {
        var cache = input.cache
        let entries = unarchived(input)
        let pins = Set(input.pins)
        cache.beginPass()
        let rows = entries.map { entry in
            let key = SessionPinStore.key(entry.profileID, entry.session.id)
            return cache.model(
                for: entry, key: key, unreachable: input.unreachable.contains(entry.profileID),
                unread: input.unread(entry.session.id, entry.session.updatedAt),
                saved: input.saved.contains(key), pinned: pins.contains(key),
                presence: presence(of: entry, in: input),
                observedAt: input.observedAt[entry.profileID], now: input.now)
        }
        cache.sweep()
        let rebuilt = cache.takeRebuilt()
        let narrowed = ChatListNarrowing.apply(rows, scope: input.scope, filter: input.filter, held: input.held)
        guard let focus = input.calendar else {
            let nesting = nest(groupIntoListSections(narrowed.rows, now: input.now, grouping: input.grouping))
            var walk = laid(
                nesting.sections, cache: cache,
                rebuilt: rebuilt, boards: input.boards, digest: digest(input, pins: pins), readAll: readAll(input),
                candidates: narrowed.candidates, outsideNeedsYou: narrowed.outsideNeedsYou,
                counts: narrowed.counts, listed: rows, peers: nesting.peers, folds: input.folds,
                narrowed: input.filter.isActive)
            walk.peerLines = nesting.orphanLines
            return walk
        }
        return laid(
            ChatCalendarFiling.sections(
                narrowed.rows, focus: focus, now: input.now, order: input.grouping.recentOrder),
            cache: cache, rebuilt: rebuilt, boards: input.boards, digest: digest(input, pins: pins),
            readAll: readAll(input), candidates: narrowed.candidates, outsideNeedsYou: narrowed.outsideNeedsYou,
            tally: ChatCalendarFiling.tally(narrowed.rows, now: input.now), calendarRows: narrowed.rows,
            counts: narrowed.counts, listed: rows)
    }

    /// The tables a draw reads, laid out from rows already grouped. The screenshot fixture, whose
    /// rows are made up rather than walked, comes straight here with no rows rebuilt to name.
    static func laid(
        _ sections: [(ChatListSection, [SessionRowModel])], cache: SessionRowModelCache,
        rebuilt: Set<String>? = nil, boards previous: [String: SessionSection], digest: ChatListDigest,
        readAll: Bool, candidates: Int? = nil, outsideNeedsYou: Int = 0, tally: ChatCalendarTally? = nil,
        calendarRows: [SessionRowModel] = [], counts: ChatListFacetCounts = ChatListFacetCounts(),
        listed: [SessionRowModel] = [], peers: [String: [SessionRowModel]] = [:], folds: PeerFolds = PeerFolds(),
        narrowed: Bool = false
    ) -> ChatListWalk {
        var peerFolds: [String: PeerFoldRow] = [:]
        var rowModels: [String: SessionRowModel] = [:]
        var keys: [[String]] = []
        var boards: [String: SessionSection] = [:]
        var visible: [SessionEntry] = []
        var headings: [ChatListSection: SectionHeading] = [:]
        for (section, members) in sections {
            headings[section] = SectionHeading(
                section: section, rows: members.count, fresh: members.count { $0.unread })
            var sectionKeys: [String] = []
            sectionKeys.reserveCapacity(members.count)
            for row in members {
                let key = ChatSelection.key(row.entry)
                sectionKeys.append(key)
                if rowModels[key] == nil { rowModels[key] = row }
                if let board = section.board { boards[key] = board }
                visible.append(row.entry)
                let lead = row.entry.session.id
                guard let under = peers[lead], let stands = folds.fold(lead, peers: under, narrowed: narrowed)
                else { continue }
                let fold = PeerFoldRow(lead: lead, count: stands.count, open: stands.open)
                let foldKey = PeerFoldRow.key(lead: key)
                peerFolds[foldKey] = fold
                sectionKeys.append(foldKey)
                for peer in stands.shown {
                    let peerKey = ChatSelection.key(peer.entry)
                    sectionKeys.append(peerKey)
                    if rowModels[peerKey] == nil { rowModels[peerKey] = peer }
                    visible.append(peer.entry)
                }
            }
            keys.append(sectionKeys)
        }
        var boardsMoved: Set<String> = []
        for (key, board) in boards where previous[key] != board { boardsMoved.insert(key) }
        for key in previous.keys where boards[key] == nil { boardsMoved.insert(key) }
        return ChatListWalk(
            cache: cache, rebuilt: rebuilt, sections: sections, rowModels: rowModels, keys: keys,
            visible: visible, vocabulary: ChatListVocabulary(rows: sections.flatMap(\.1)),
            headings: headings, boards: boards, boardsMoved: boardsMoved, readAll: readAll, digest: digest,
            candidates: candidates ?? visible.count, outsideNeedsYou: outsideNeedsYou, tally: tally,
            calendarRows: calendarRows, counts: counts, listed: listed, peerFolds: peerFolds, nestedPeers: peers)
    }

    /// Peer chats out of the sections and under their lead (docs/model-swarm.md §8.1).
    private static func nest(
        _ sections: [(ChatListSection, [SessionRowModel])]
    ) -> (sections: [(ChatListSection, [SessionRowModel])], peers: [String: [SessionRowModel]], orphanLines: [String: String]) {
        let nesting = PeerNesting.nest(sections.map { ($0.0, $0.1.map(ChatListItem.chat)) })
        let kept = nesting.sections.map { section, items in
            (section, items.compactMap { item -> SessionRowModel? in
                if case .chat(let row) = item { return row }
                return nil
            })
        }
        return (kept, nesting.peers, nesting.orphanLines)
    }

    /// The walk on the cooperative pool, never on the main actor.
    @concurrent
    static func away(_ input: Input) async -> ChatListWalk {
        make(input)
    }

    /// What this device witnesses about a conversation, and otherwise what the listing says.
    private static func presence(of entry: SessionEntry, in input: Input) -> SessionPresence {
        input.presence[entry.session.id] ?? .unobserved
    }

    private static func isLive(_ entry: SessionEntry, in input: Input) -> Bool {
        ChatArchiveRule.isUnfinished(presence: presence(of: entry, in: input), session: entry.session)
    }

    /// The chats the list draws rows for: everything but the archive, which still lets a chat that
    /// is going on through. Scope and filter are applied to the rows, never to the entries, because
    /// a row's state needs its presence and when its machine was last heard.
    private static func unarchived(_ input: Input) -> [SessionEntry] {
        guard !input.archived.isEmpty else { return input.entries }
        let peers = PeerArchive(keys: input.archived)
        return input.entries.filter {
            !(input.archived.contains(ArchivedChatStore.key($0.profileID, $0.session.id))
                || peers.followsLead($0.session))
                || isLive($0, in: input)
        }
    }

    private static func readAll(_ input: Input) -> Bool {
        guard input.offersReadAll else { return false }
        var summary: [String: SessionPresence] = [:]
        for (id, presence) in input.presence {
            if case .running = presence { summary[id] = .running(nil) } else { summary[id] = presence }
        }
        return !ReadSweep.reading(
            entries: input.entries, saved: input.savedChats, presence: summary,
            unreachable: input.unreachable, notices: input.notices, isUnread: input.unread
        ).isEmpty
    }

    private static func digest(_ input: Input, pins: Set<String>) -> ChatListDigest {
        let live = input.entries.filter { isLive($0, in: input) }
        let ranks = Dictionary(
            input.pins.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let pinned = input.entries
            .compactMap { entry in
                ranks[SessionPinStore.key(entry.profileID, entry.session.id)].map { (rank: $0, entry: entry) }
            }
            .sorted { $0.rank < $1.rank }
            .map { pin in
                let entry = pin.entry
                let row = SessionRowModel(
                    entry: entry, unreachable: input.unreachable.contains(entry.profileID),
                    unread: input.unread(entry.session.id, entry.session.updatedAt), saved: false,
                    pinned: true, presence: presence(of: entry, in: input),
                    observedAt: input.observedAt[entry.profileID])
                return ChatListDigest.Pinned(
                    key: ChatSelection.key(entry), title: entry.session.title, backend: entry.backendType,
                    activity: row.state.activity,
                    unread: input.unread(entry.session.id, entry.session.updatedAt))
            }
        return ChatListDigest(
            servers: input.servers.map { profile in
                ChatListDigest.Server(
                    id: profile.id, name: profile.name, backend: profile.backend,
                    live: live.count { $0.profileID == profile.id },
                    unreachable: input.unreachable.contains(profile.id))
            },
            live: live.count,
            archived: input.entries.count {
                input.archived.contains(ArchivedChatStore.key($0.profileID, $0.session.id))
            },
            pinned: pinned,
            signal: PresenceSignal.aggregate(
                live.map { PresenceSignal.kind(presence: presence(of: $0, in: input), session: $0.session) }
                    + input.unreachable.map { _ in .offline }))
    }
}
