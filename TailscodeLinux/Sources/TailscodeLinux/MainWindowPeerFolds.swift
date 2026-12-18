import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension MainWindow {
    /// Whether a lead's fold shows its peer chats right now: open whenever the person opened it,
    /// closed whenever they closed it, and otherwise open while any of them works or waits.
    func peerFoldOpen(_ lead: String) -> Bool {
        if openedPeerFolds.contains(lead) { return true }
        if closedPeerFolds.contains(lead) { return false }
        return (sidebarPeers[lead] ?? []).contains { Self.peerWorking($0.state) }
    }

    /// A peer chat counts as working while its turn runs, carries work between turns or waits on
    /// the person; a failed, offline or idle one does not hold its lead's fold open.
    static func peerWorking(_ state: SessionRowState) -> Bool {
        switch state {
        case .live, .awaitingApproval, .background: return true
        default: return false
        }
    }

    /// The fold's line: "▾ 4 peers" while open, "▸ 4 peers" while closed.
    static func peerFoldLine(count: Int, open: Bool) -> String {
        (open ? "▾ " : "▸ ") + PeerReading.peers(count)
    }

    /// The fold under a lead's row, "▸ 4 peers", and its peer chats indented beneath it while it is
    /// open. The rows are ordinary chat rows: pressing one opens that peer's chat.
    func appendPeerFold(
        under lead: SessionRowModel, vocabulary: ChatListVocabulary, rowWidth: Double
    ) {
        let leadID = lead.entry.session.id
        guard let peers = sidebarPeers[leadID], !peers.isEmpty else { return }
        let open = peerFoldOpen(leadID)
        let fold = gtk_button_new()!
        Gtk.addClass(fold, "flat")
        Gtk.addClass(fold, "peer-fold")
        let words = Self.peerFoldLine(count: peers.count, open: open)
        gtk_button_set_child(ptr(fold), Gtk.label(words, css: "row-detail", selectable: false))
        tailscode_set_accessible_label(fold, words)
        Gtk.connect(UnsafeMutableRawPointer(fold), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.togglePeerFold(leadID) }
        }
        gtk_widget_set_halign(fold, GTK_ALIGN_START)
        Gtk.margins(fold, leading: 22)
        gtk_box_append(ptr(sidebarList), fold)
        guard open else { return }
        for peer in peers {
            let item = ChatListItem.chat(peer)
            let widget = makeSidebarItem(item, vocabulary: vocabulary)
            Gtk.addClass(widget, "peer-nested")
            Gtk.margins(widget, leading: 18)
            if let plan = sidebarFace(of: item, vocabulary: vocabulary)?.plan {
                SidebarRow.fit(widget, plan: plan, listWidth: rowWidth - 18)
            }
            gtk_box_append(ptr(sidebarList), widget)
            sidebarPeerRows.append(
                SidebarRowWidget(key: item.key, sessionIDs: [peer.entry.session.id], widget: widget, face: nil))
        }
    }

    /// The person opens or closes a fold by hand, which holds until they press it again.
    func togglePeerFold(_ lead: String) {
        if peerFoldOpen(lead) {
            openedPeerFolds.remove(lead)
            closedPeerFolds.insert(lead)
        } else {
            closedPeerFolds.remove(lead)
            openedPeerFolds.insert(lead)
        }
        lastSidebar = nil
        renderSidebar()
    }

    /// What about the nested peer chats a redraw has to follow: which chats sit under which lead,
    /// whether each fold is open, and each peer chat's state and title. A peer row is not one of
    /// the rows patched in place, so any change here rebuilds the list.
    func peerDigest() -> String {
        sidebarPeers.keys.sorted().map { lead in
            let peers = (sidebarPeers[lead] ?? []).map { "\($0.entry.session.id)=\($0.state)=\($0.title)=\($0.unread)" }
            return "\(lead)\(peerFoldOpen(lead) ? "+" : "-")[\(peers.joined(separator: ","))]"
        }.joined(separator: ";") + "|" + sidebarPeerOrphans.keys.sorted().joined(separator: ",")
    }
}
