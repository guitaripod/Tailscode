import CodingAgentKit
import TailscodeCore

/// Peer chats under their lead (docs/model-swarm.md §8): a chat a peer worked in leaves the list's
/// sections and waits behind its lead's fold, so recents hold only the person's own chats. A peer
/// chat whose lead is not in the list (its server is not here) stays where it was and says which
/// chat on which machine it works for.
struct SidebarPeerNesting {
    var sections: [(ChatListSection, [ChatListItem])]
    /// The peer chats under each lead, by the lead's session id, newest first as the list had them.
    var peers: [String: [SessionRowModel]]
    /// The line each peer chat with no lead here wears, by its session id.
    var orphanLines: [String: String]

    static func nest(_ sections: [(ChatListSection, [ChatListItem])]) -> SidebarPeerNesting {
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
        guard !peers.isEmpty else { return SidebarPeerNesting(sections: sections, peers: [:], orphanLines: orphanLines) }
        let nested = Set(peers.values.flatMap { $0.map(\.entry.session.id) })
        let kept = sections.compactMap { section, items -> (ChatListSection, [ChatListItem])? in
            let left = items.filter { item in
                guard case .chat(let row) = item else { return true }
                return !nested.contains(row.entry.session.id)
            }
            return left.isEmpty ? nil : (section, left)
        }
        return SidebarPeerNesting(sections: kept, peers: peers, orphanLines: orphanLines)
    }
}
