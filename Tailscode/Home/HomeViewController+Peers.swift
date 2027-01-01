import CodingAgentKit
import TailscodeCore
import UIKit

/// A lead's peers on Home (docs/model-swarm.md §8.1): which lines stand under it is
/// ``PeerLines``' to say, and how their runs stand is their lead's server's.
extension HomeViewController {
    /// How a line under a lead is dressed, by its registration and by a redraw in place alike.
    static func dress(_ cell: ChatRowCell, line: HomePeerLineConfiguration.Line, attention: Bool) {
        cell.wantsAttention = attention
        cell.contentConfiguration = HomePeerLineConfiguration(line: line)
    }

    /// Draws every peer of a lead under it, or counts them again.
    func pressPeers(of lead: String) {
        Theme.Haptics.selection()
        let opened = openPeers.insert(lead).inserted
        if !opened { openPeers.remove(lead) }
        renderSnapshot()
        UIAccessibility.post(
            notification: .layoutChanged,
            argument: opened ? String(localized: "Expanded") : String(localized: "Collapsed"))
    }

    /// Brings back the peers of a lead that are over, which take no room on the board, or puts them away.
    func peersAction(profileID: String, sessionID: String) -> UIAction? {
        let lead = HomeBoardWalk.key(profileID, sessionID)
        guard let offer = peerOffers[lead] else { return nil }
        return UIAction(title: offer, image: UIImage(systemName: "person.2")) { [weak self] _ in
            self?.pressPeers(of: lead)
        }
    }

    /// What this device watches of every chat, and under it what the leads' servers say of their
    /// peers' runs.
    func boardPresence() -> [String: SessionPresence] {
        peerRuns.presence(under: SessionActivity.shared.presenceSummary())
    }

    func approvalAsk(for sessionID: String) -> ApprovalAsk? {
        SessionActivity.shared.approvalAsk(for: sessionID) ?? peerRuns.asks[sessionID]
    }

    /// The whole question a chat waits on, saying whom it works for when it is a peer's.
    func askCard(
        for row: SessionRowModel, vocabulary: ChatListVocabulary, missed: MissedActivity.Reason?
    ) -> AskCard {
        var facts = ChatRowFacts(
            row: row, vocabulary: vocabulary, ask: approvalAsk(for: row.entry.session.id), missed: missed)
        facts.peerLine = row.entry.session.askedBy.map(PeerReading.forLead)
        return AskCard(row: row, facts: facts)
    }

    /// Asks the servers of the leads whose peers can have news how their runs stand
    /// (``PeerRunDesk``), all at once and never twice at a time, and draws the board again only when
    /// an answer changed something. A server that does not answer leaves its last word standing.
    func askPeerRuns() {
        let entries = viewModel.entries
        peerRuns.keep(entries)
        guard peerRunsTask == nil else { return }
        let asked = peerRuns.leadsToAsk(entries).compactMap { lead in
            viewModel.backend(for: lead).map { (lead: lead.session.id, backend: $0) }
        }
        guard !asked.isEmpty else { return }
        peerRunsTask = Task { [weak self] in
            await withTaskGroup(of: (String, [SubagentSummary]?).self) { group in
                for (lead, backend) in asked {
                    group.addTask { (lead, try? await backend.subagents(for: lead)) }
                }
                for await (lead, agents) in group {
                    guard let self, let agents else { continue }
                    var heard = self.peerRuns
                    heard.hear(agents, of: lead)
                    guard heard != self.peerRuns else { continue }
                    self.peerRuns = heard
                    self.applySnapshot(budgeted: true)
                }
            }
            self?.peerRunsTask = nil
        }
    }
}
