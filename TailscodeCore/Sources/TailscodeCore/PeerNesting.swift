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

    /// The rows with every peer chat whose lead is among them left out: Home's bands show the lead,
    /// never its peers' chats as rows of their own.
    public static func leadsOnly<Row: HomeRow>(_ rows: [Row]) -> [Row] {
        let leads = Set(rows.filter { $0.entry.session.askedBy == nil }.map(\.entry.session.id))
        return rows.filter { row in
            guard let lead = row.entry.session.askedBy?.sessionID else { return true }
            return !leads.contains(lead)
        }
    }
}

/// Which leads show their peer chats: a fold stands open by itself while any of its peers works or
/// waits for the person, and stays however the person last set it once they have touched it.
public struct PeerFolds: Equatable, Sendable {
    private var opened: Set<String> = []
    private var closed: Set<String> = []

    public init() {}

    public func isOpen(_ lead: String, peers: [SessionRowModel]) -> Bool {
        if closed.contains(lead) { return false }
        if opened.contains(lead) { return true }
        return peers.contains { Self.busy($0.state) }
    }

    public mutating func toggle(_ lead: String, peers: [SessionRowModel]) {
        let open = isOpen(lead, peers: peers)
        opened.remove(lead)
        closed.remove(lead)
        if open { closed.insert(lead) } else { opened.insert(lead) }
    }

    private static func busy(_ state: SessionRowState) -> Bool {
        switch state {
        case .awaitingApproval, .live, .background, .stalled, .pending: return true
        case .idle, .offline, .failed: return false
        }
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
