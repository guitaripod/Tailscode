import CodingAgentKit
import Foundation
import TailscodeCore

/// Everything the chat list decides by walking the whole fleet: a row for every chat, what the orb
/// and the Agents entry read, the sections the list is filed into, the words it shares and the
/// digest of the drawn order. A fleet that has been used for months lists two thousand chats, and
/// with a few agents at work the list was asked to draw most seconds; walking them was twelve to
/// fourteen milliseconds of the GTK thread each time, before a widget was touched. It is read from
/// values alone, so a draw the listing or a store asked for works it out on a dispatch worker and
/// the GTK thread only patches the rows it found moved.
struct SidebarWalk: Sendable {
    struct Input: Sendable {
        let entries: [SessionEntry]
        let pendingDeletes: Set<String>
        let unreachable: [String]
        let lastHeard: [String: Date]
        let savedChats: [SavedChat]
        let saved: Set<String>
        let pins: Set<String>
        let archived: Set<ArchivedChatStore.ChatKey>
        let unread: @Sendable (String, Date) -> Bool
        let presence: [String: SessionPresence]
        let scope: ChatListScope
        let filter: ChatListFilter
        let held: Set<String>
        let grouping: ChatListGrouping
        let showingArchive: Bool
        let splitTab: SplitTab?
        let observe: Bool
        let now: Date
        /// The calendar the rows are filed by, nil for the list filed by when.
        let calendar: ChatCalendarFocus?
    }

    struct Server: Sendable, Hashable {
        let profileID: String
        let name: String
    }

    /// The rows walked from the fleet and what they decide before any place or filter: the part
    /// of a walk that only a change in the fleet or the stores moves.
    struct Fleet: Sendable {
        let rows: [SessionRowModel]
        let servers: [Server]
        let rebuilt: Set<String>
        let orphanKeys: [String]
        let orbTarget: SessionEntry?
        let orbKinds: [ActivityKind?]
        let observations: [ActivityObservation]?
        /// The chats filed away, which the archive door counts in the place the list is on.
        let archived: [SessionEntry]
        /// The rows the list may show before any place or filter.
        let listed: [SessionRowModel]
    }

    /// What the fleet part of a walk was read from, so a press that only moves the place or the
    /// filter can narrow the rows walked last instead of walking two thousand chats again.
    struct FleetKey {
        let entries: [SessionEntry]
        let pendingDeletes: Set<String>
        let unreachable: [String]
        let lastHeard: [String: Date]
        let readings: Int
        let presence: [String: SessionPresence]
        let showingArchive: Bool
        let now: Date

        init(_ input: Input, readings: Int) {
            entries = input.entries
            pendingDeletes = input.pendingDeletes
            unreachable = input.unreachable
            lastHeard = input.lastHeard
            self.readings = readings
            presence = input.presence
            showingArchive = input.showingArchive
            now = input.now
        }

        /// Whether rows walked under `self` still say what a walk under `next` would: the same
        /// fleet, stores and presence and nothing to observe. The ages the rows print may be up to
        /// half a minute old, no older than a list nobody touched between two listings shows.
        func holds(for next: FleetKey, observing: Bool) -> Bool {
            !observing && readings == next.readings && showingArchive == next.showingArchive
                && abs(next.now.timeIntervalSince(now)) < 30 && entries == next.entries
                && pendingDeletes == next.pendingDeletes && unreachable == next.unreachable
                && lastHeard == next.lastHeard && presence == next.presence
        }
    }

    let fleet: Fleet
    let sections: [(ChatListSection, [ChatListItem])]
    let visible: [ChatListItem]
    let boardOfKey: [String: SessionSection]
    let archivedTotal: Int
    let vocabulary: ChatListVocabulary
    let order: Int
    /// The chats the scope holds before the filter, which is what the status line counts out of.
    let candidates: Int
    let matched: Int
    /// The chats waiting on the person that the facets leave out.
    let outsideNeedsYou: Int
    /// What each facet would show in the scope with the words typed.
    let counts: ChatListFacetCounts
    /// What every day of the narrowed rows holds, and the rows, read only for a calendar.
    let tally: ChatCalendarTally?
    let calendarRows: [SessionRowModel]

    var rows: [SessionRowModel] { fleet.rows }
    var listed: [SessionRowModel] { fleet.listed }

    /// The walk, on whatever thread asks, with the row cache it reads and writes handed in and out.
    static func make(_ input: Input, cache: inout SessionRowModelCache) -> SidebarWalk {
        narrow(walkFleet(input, cache: &cache), input)
    }

    /// The fleet part of a walk: a row for every chat through the cache, what the orb and the
    /// observations read, and which rows the list may show.
    static func walkFleet(_ input: Input, cache: inout SessionRowModelCache) -> Fleet {
        cache.beginPass()
        var known: [Server: (unreachable: Bool, observedAt: Date?)] = [:]
        var servers: [Server] = []
        var rows: [SessionRowModel] = []
        rows.reserveCapacity(input.entries.count)
        for entry in input.entries {
            let key = SessionPinStore.key(entry.profileID, entry.session.id)
            if !input.pendingDeletes.isEmpty, input.pendingDeletes.contains(key) { continue }
            let named = Server(profileID: entry.profileID, name: entry.profileName)
            let server: (unreachable: Bool, observedAt: Date?)
            if let found = known[named] {
                server = found
            } else {
                let label = ServerLabel.display(name: entry.profileName, backend: entry.backendType)
                server = (input.unreachable.contains(label), input.lastHeard[label])
                known[named] = server
                servers.append(named)
            }
            rows.append(
                cache.model(
                    for: entry, key: key, unreachable: server.unreachable,
                    unread: input.unread(entry.session.id, entry.session.updatedAt),
                    saved: input.saved.contains(entry.session.id),
                    pinned: input.pins.contains(key),
                    presence: input.presence[key] ?? .unobserved, observedAt: server.observedAt,
                    now: input.now))
        }
        cache.sweep()
        let rebuilt = cache.takeRebuilt()
        let listedCount = rows.count
        rows += MainWindow.orphanedSavedRows(input.savedChats, listed: input.entries)
        var orphanKeys: [String] = []
        for orphan in rows[listedCount...] {
            servers.append(Server(profileID: orphan.entry.profileID, name: orphan.entry.profileName))
            orphanKeys.append(SessionPinStore.key(orphan.entry.profileID, orphan.entry.session.id))
        }
        let orbTarget =
            rows.first { $0.state == .awaitingApproval }?.entry ?? rows.first { $0.state == .live }?.entry
        let observations =
            input.observe
            ? rows.map {
                ActivityObservation(profileID: $0.entry.profileID, session: $0.entry.session, title: $0.title)
            } : nil
        var archived: [SessionEntry] = []
        var listed: [SessionRowModel] = []
        listed.reserveCapacity(rows.count)
        let peers = PeerArchive(input.archived)
        for row in rows {
            let filed = input.archived.contains(
                ArchivedChatStore.ChatKey(profileID: row.entry.profileID, sessionID: row.entry.session.id))
                || peers.followsLead(row.entry.session)
            if filed { archived.append(row.entry) }
            if input.showingArchive ? filed : (!filed || row.isUnfinished) { listed.append(row) }
        }
        return Fleet(
            rows: rows, servers: servers, rebuilt: rebuilt, orphanKeys: orphanKeys, orbTarget: orbTarget,
            orbKinds: rows.map { $0.state.activity }, observations: observations, archived: archived,
            listed: listed)
    }

    /// The place and the filter laid over walked rows: the sections, the order and the counts.
    static func narrow(_ fleet: Fleet, _ input: Input) -> SidebarWalk {
        let narrowed = ChatListNarrowing.apply(
            fleet.listed, scope: input.scope, filter: input.filter, held: input.held)
        let calendar = input.showingArchive ? nil : input.calendar
        let sections: [(ChatListSection, [ChatListItem])]
        if let calendar {
            sections = ChatCalendarFiling.sections(
                narrowed.rows, focus: calendar, now: input.now, order: input.grouping.recentOrder
            ).map { ($0.0, $0.1.map(ChatListItem.chat)) }
        } else {
            let grouped: [(ChatListSection, [SessionRowModel])] =
                input.showingArchive
                ? [(ChatListSection.archived, narrowed.rows)].filter { !$0.1.isEmpty }
                : groupIntoListSections(narrowed.rows, now: input.now, grouping: input.grouping)
            sections = SplitTabGrouping.apply(to: grouped, tab: input.splitTab)
        }
        let visible = sections.flatMap(\.1)
        var boardOfKey: [String: SessionSection] = [:]
        for (section, members) in sections {
            guard let board = section.board else { continue }
            for item in members { boardOfKey[item.key] = board }
        }
        return SidebarWalk(
            fleet: fleet, sections: sections, visible: visible, boardOfKey: boardOfKey,
            archivedTotal: fleet.archived.count { input.scope.admits($0) },
            vocabulary: narrowed.vocabulary, order: order(of: visible), candidates: narrowed.candidates,
            matched: narrowed.rows.count, outsideNeedsYou: narrowed.outsideNeedsYou, counts: narrowed.counts,
            tally: calendar.map { _ in ChatCalendarFiling.tally(narrowed.rows, now: input.now) },
            calendarRows: calendar == nil ? [] : narrowed.rows)
    }

    /// The same walk with the fleet part taken from the last one: nothing rebuilt to dirty and
    /// nothing to observe, since the fleet has not moved.
    func narrowed(_ input: Input) -> SidebarWalk {
        let kept = Fleet(
            rows: fleet.rows, servers: fleet.servers, rebuilt: [], orphanKeys: fleet.orphanKeys,
            orbTarget: fleet.orbTarget, orbKinds: fleet.orbKinds, observations: nil, archived: fleet.archived,
            listed: fleet.listed)
        return Self.narrow(kept, input)
    }

    /// A 64-bit digest of the drawn order, hashed from the profile and session ids with no
    /// strings built.
    private static func order(of visible: [ChatListItem]) -> Int {
        var order = Hasher()
        order.combine(visible.count)
        for item in visible {
            switch item {
            case .chat(let row):
                order.combine(row.entry.profileID)
                order.combine(row.entry.session.id)
            case .tab(let row):
                order.combine(row.members.count)
                for member in row.members {
                    order.combine(member.entry.profileID)
                    order.combine(member.entry.session.id)
                }
            }
        }
        return order.finalize()
    }

    /// The CPU time the calling thread has used, so a walk on a worker can say what it cost.
    static func threadTime() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) * 1000 + Double(time.tv_nsec) / 1_000_000
    }
}
