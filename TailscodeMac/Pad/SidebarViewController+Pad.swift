import AppKit
import TailscodeCore

extension SidebarViewController: PadItems {
    /// A chat is named by what it is, so the ring stays with it when the list is put in another order.
    func padItem(at row: Int) -> AnyHashable? {
        guard rows.indices.contains(row) else { return nil }
        switch rows[row] {
        case .session(let model, _, _): return model.entry.session.id
        case .tab(let model, _): return model.members.map(\.entry.session.id)
        case .peerFold(let lead, _, _): return "fold \(lead)"
        default: return row
        }
    }

    /// The row of the chat in front.
    var padOpenRow: NSView? {
        let index = selectedID.flatMap(rowIndex) ?? rows.firstIndex { if case .session = $0 { true } else { false } }
        return index.flatMap { tableView.rowView(atRow: $0, makeIfNecessary: false) }
    }
}
