import CodingAgentKit

/// Peer chats under their lead (docs/model-swarm.md §8): a chat a peer worked in leaves the list's
/// sections and waits behind its lead's fold, so recents hold only the person's own chats. A peer
/// chat whose lead is not in the list (its server is not here) stays where it was and says which
/// chat on which machine it works for.
public struct PeerNesting: Sendable {
    public var sections: [(ChatListSection, [ChatListItem])]
    /// The peer chats under each lead, by the lead's session id, newest first as the list had them.
    public var peers: [String: [SessionRowModel]]
    /// The line each peer chat with no lead here wears, by its session id.
    public var orphanLines: [String: String]

    public static func nest(_ sections: [(ChatListSection, [ChatListItem])]) -> PeerNesting {
        let chats = sections.flatMap(\.1).flatMap { item -> [SessionRowModel] in
            switch item {
            case .chat(let row): return [row]
            case .tab(let tab): return tab.members
            }
        }
        let leads = Set(chats.filter { $0.entry.session.askedBy == nil }.map(\.entry.session.id))
        var peers: [String: [SessionRowModel]] = [:]
        var orphanLines: [String: String] = [:]
        for chat in chats {
            guard let asked = chat.entry.session.askedBy else { continue }
            if leads.contains(asked.sessionID) {
                peers[asked.sessionID, default: []].append(chat)
            } else {
                orphanLines[chat.entry.session.id] = PeerReading.forLead(asked)
            }
        }
        guard !peers.isEmpty else { return PeerNesting(sections: sections, peers: [:], orphanLines: orphanLines) }
        let nested = Set(peers.values.flatMap { $0.map(\.entry.session.id) })
        let kept = sections.compactMap { section, items -> (ChatListSection, [ChatListItem])? in
            let left = items.filter { item in
                guard case .chat(let row) = item else { return true }
                return !nested.contains(row.entry.session.id)
            }
            return left.isEmpty ? nil : (section, left)
        }
        return PeerNesting(sections: kept, peers: peers, orphanLines: orphanLines)
    }
}

/// What stands under one lead in a chat list: the line that counts its peer chats and the ones drawn.
public struct PeerFold: Equatable, Sendable {
    public let shown: [SessionRowModel]
    public let count: Int
    public let open: Bool
}

/// Which leads show their peer chats. The live ones stand under their lead by themselves, in a fold
/// the person can shut. What is over takes no room at all: no row and no line that counts it, until
/// the person asks for all of a lead's peers from its menu or a filter or a search finds them.
public struct PeerFolds: Equatable, Sendable {
    private var opened: Set<String> = []
    private var closed: Set<String> = []

    public init() {}

    /// - Parameter narrowed: whether a filter or a search chose these chats, so each of them was looked for.
    public func fold(_ lead: String, peers: [SessionRowModel], narrowed: Bool = false) -> PeerFold? {
        let counted = showsAll(lead) || narrowed ? peers : peers.filter(\.earnsPeerLine)
        guard !counted.isEmpty else { return nil }
        let open = !closed.contains(lead)
        return PeerFold(shown: open ? counted : [], count: counted.count, open: open)
    }

    /// Whether the person asked for every peer of a lead, the ones that are over among them.
    public func showsAll(_ lead: String) -> Bool { opened.contains(lead) }

    /// What a lead's menu offers about its peers, nil when the list already draws every one.
    public func offer(_ lead: String, peers: [SessionRowModel]) -> String? {
        if showsAll(lead) { return peers.isEmpty ? nil : PeerReading.hidePeers }
        return (fold(lead, peers: peers)?.shown.count ?? 0) < peers.count ? PeerReading.showPeers(peers.count) : nil
    }

    /// A press on the line: shuts what stands open and opens what was shut. Where only peers that are
    /// over stood open, the line goes with them and nothing is remembered as shut.
    public mutating func toggle(_ lead: String, peers: [SessionRowModel]) {
        if opened.remove(lead) != nil, !peers.contains(where: \.earnsPeerLine) { return }
        if closed.remove(lead) == nil { closed.insert(lead) }
    }

    /// The menu's press: every peer of a lead, or only the live ones again.
    public mutating func toggleAll(_ lead: String) {
        closed.remove(lead)
        if opened.remove(lead) == nil { opened.insert(lead) }
    }
}

/// A lead's peer chats are filed with it (docs/model-swarm.md §7.3): archived while the lead is,
/// and back the moment it is unarchived, on every device the archive reaches.
public struct PeerArchive: Sendable {
    private let leads: Set<String>

    public init(_ archived: Set<ArchivedChatStore.ChatKey>) {
        leads = Set(archived.map(\.sessionID))
    }

    public init(keys archived: Set<String>) {
        leads = Set(archived.compactMap { $0.split(separator: "/", maxSplits: 1).last.map(String.init) })
    }

    /// Whether a chat is archived because the lead that asked for it is.
    public func followsLead(_ session: AgentSession) -> Bool {
        guard let lead = session.askedBy?.sessionID else { return false }
        return leads.contains(lead)
    }
}
