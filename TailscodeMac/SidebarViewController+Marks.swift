import AppKit
import CodingAgentKit
import TailscodeCore

/// The chat list's table, which hands ⇧↑ and ⇧↓ to the marks instead of moving its highlight:
/// a single-selection table would otherwise spend the chord on a highlight the next redraw puts
/// back on the open chat.
@MainActor
final class SidebarTableView: NSTableView {
    var onExtendMarks: ((Int) -> Void)?
    /// The keyboard has gone elsewhere.
    var onLeave: (() -> Void)?

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        onLeave?()
        return true
    }

    override func keyDown(with event: NSEvent) {
        if let step = Self.extensionStep(event), let onExtendMarks {
            onExtendMarks(step)
            return
        }
        super.keyDown(with: event)
    }

    private static func extensionStep(_ event: NSEvent) -> Int? {
        let modifiers = event.modifierFlags.intersection([.shift, .command, .option, .control])
        guard modifiers == .shift else { return nil }
        switch event.keyCode {
        case 125: return 1
        case 126: return -1
        default: return nil
        }
    }
}

extension SidebarViewController {
    /// The conversation a table row stands for, as its place among the rows the keyboard and the
    /// marks act on. Headings, banners and the places above the chats make the two counts differ,
    /// so a table row is never used as an index into `visible`.
    func listedIndex(ofRow row: Int) -> Int? {
        guard row >= 0, row < rows.count else { return nil }
        let key: String
        switch rows[row] {
        case .session(let model, _, _): key = ChatSelection.key(model.entry)
        case .tab(let model, _): key = "split:\(model.tab.identity)"
        default: return nil
        }
        return visible.firstIndex { $0.key == key }
    }

    /// Where the open conversation sits among the listed ones, which is what the highlight is on
    /// and therefore what a Mac list treats as already selected.
    private var openListedIndex: Int? {
        guard let selectedID else { return nil }
        return visible.firstIndex { item in item.entries.contains { $0.session.id == selectedID } }
    }

    /// A press on a chat row read the way Finder and Mail read one: ⌘ adds the row to what is
    /// held, ⇧ holds the span from the anchor to it, and a first ⌘ or ⇧ press counts the open
    /// chat as already held because the highlight says it is. A plain press ends the gesture and
    /// opens the row. Answers whether the press was spent on the marks.
    func markClick(onRow row: Int, modifiers: NSEvent.ModifierFlags) -> Bool {
        let extending = modifiers.contains(.shift)
        let adding = modifiers.contains(.command)
        guard let index = listedIndex(ofRow: row) else { return false }
        guard extending || adding else {
            if !selection.isEmpty {
                selection.clear()
                listNeedsRebuild = true
                render()
            }
            return false
        }
        if selection.isEmpty, let open = openListedIndex, open != index {
            selection.toggle(visible[open])
        }
        if extending {
            selection.rangeSelect(visible[index], in: visible)
        } else {
            toggleMark(visible[index])
        }
        cursor = index
        markHead = visible[index].key
        listNeedsRebuild = true
        render()
        return true
    }

    /// ⇧↑ and ⇧↓: the span grows or shrinks a row at a time from where the keyboard started,
    /// which is the open chat when nothing was held yet.
    func extendMarks(by step: Int) {
        guard !visible.isEmpty else { return }
        cursor = min(max(cursor, 0), visible.count - 1)
        if selection.isEmpty {
            selection.toggle(visible[cursor])
        } else if selection.anchorKey == nil {
            selection.anchor(on: visible[cursor])
        }
        let next = min(max(cursor + step, 0), visible.count - 1)
        cursor = next
        markHead = visible[next].key
        if hasTheKeyboard, let row = rows.indices.first(where: { listedIndex(ofRow: $0) == next }) {
            standing = rows[row].standing
        }
        selection.rangeSelect(visible[next], in: visible)
        listNeedsRebuild = true
        render()
        if let lead = visible[next].lead, let row = rowIndex(of: lead.entry.session.id) {
            tableView.scrollRowToVisible(row)
        }
    }
}
