import AppKit
import TailscodeCore

extension SidebarViewController: KeyRows {
    func answersPress(onRow row: Int, of list: NSView) -> Bool {
        rows.indices.contains(row) && rows[row].isPressable
    }

    func nameOfRow(_ row: Int, of list: NSView) -> String? { rows.indices.contains(row) ? rows[row].standing : nil }
}

/// The chat list as keys work it.
extension SidebarViewController {
    /// Whether the list itself has the keyboard, so the keys that scroll a conversation walk it.
    var hasTheKeyboard: Bool { view.window?.firstResponder === tableView }

    /// The first nine chats of the list that are in sight, each with the number that opens it.
    var numberedRows: [(view: NSView, frame: NSRect, tag: KeyTag)] {
        var found: [(view: NSView, frame: NSRect, tag: KeyTag)] = []
        tableView.enumerateAvailableRowViews { rowView, row in
            guard let index = self.listedIndex(ofRow: row), index < 9 else { return }
            let seen = rowView.seenRect
            guard seen.height > rowView.bounds.height / 2 else { return }
            found.append((rowView, rowView.convert(seen, to: nil), .shortcut("chat.open\(index + 1)")))
        }
        return found.sorted { $0.tag.name < $1.tag.name }
    }

    /// Opens the menu of the row the cursor is on, under it, and says whether there was one.
    func presentCursorMenu() -> Bool {
        guard let row = standingRow ?? rows.indices.first(where: { listedIndex(ofRow: $0) == cursor }) else { return false }
        return presentRowMenu(row)
    }

    /// Whether the event being dealt with is the pointer's. A press on a chat that only marks it leaves
    /// the highlight on the open one.
    static var isPointing: Bool {
        NSApp.currentEvent.map { [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains($0.type) } ?? false
    }

    /// Forgets the row the arrows stood on and the row last marked, for the keyboard is on the open chat.
    func leaveStandingPlaces() {
        standing = nil
        markHead = nil
    }

    /// The keyboard has left the list, so what is done to "the chat" from here on is done to the open one,
    /// and the highlight goes back to it with the cursor.
    func leaveRows() {
        guard standing != nil else { return }
        standing = nil
        syncCursorToSelection()
        reselect()
    }

    /// The row the arrows stand on, while the list has the keyboard and it is still in the list.
    var standingRow: Int? {
        guard hasTheKeyboard, let standing else { return nil }
        return rows.firstIndex { $0.standing == standing }
    }

    /// The chat of the row the arrows stand on, while the list has the keyboard. A split's row stands for
    /// the pane in focus.
    var standingChat: SessionEntry? {
        guard let row = standingRow, let index = listedIndex(ofRow: row) else { return nil }
        let entries = visible[index].entries
        return entries.first { $0.session.id == selectedID } ?? entries.first
    }

    /// From the filter field into the rows under it: onto the first thing a search found or the words
    /// leave, or with no words onto the open chat.
    func enterFromFilter() -> Bool {
        let hasWords = !searchField.stringValue.isEmpty
        return enterRows(at: hasWords ? nil : selectedID.flatMap(rowIndex))
    }

    /// Puts the keyboard on the chat the list stands on: the open one when it is listed, else the first,
    /// which opens.
    func enterListedChats() {
        let open = selectedID.flatMap(rowIndex)
        guard enterRows(at: open), open == nil else { return }
        openCursor()
    }

    private func enterRows(at wanted: Int?) -> Bool {
        guard let row = wanted ?? rows.firstIndex(where: \.leadsToChat) else { return false }
        takeFocus()
        stand(on: row)
        return true
    }

    private func stand(on row: Int) {
        tableView.selectRowIndexes([row], byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    /// The keys that move through a conversation, while the list has the keyboard: chat by chat, each
    /// opening as it is reached, or row by row through what a search found, where only Return opens.
    func walk(by delta: Int) {
        guard visible.isEmpty else { return move(by: delta) }
        let stops = rows.indices.filter { rows[$0].isPressable }
        guard !stops.isEmpty else { return }
        let at = stops.firstIndex(of: tableView.selectedRow) ?? (delta > 0 ? -1 : stops.count)
        stand(on: stops[min(max(at + delta, 0), stops.count - 1)])
    }

    /// Return in the list presses the row it stands on. Whether that leads to a chat, which takes the
    /// keyboard along; what folds or lengthens the list leaves it here.
    func pressStandingRow() -> Bool {
        guard selection.isEmpty, let row = standingRow else {
            openCursor()
            return true
        }
        let leads = rows[row].leadsToChat
        press(row: row, modifiers: [])
        return leads
    }

    /// Lets go of the words that narrow the list, and of what a search found with them. Whether there
    /// was anything to let go of.
    func clearFilterWords() -> Bool {
        guard !searchField.stringValue.isEmpty || searchBoard != nil || searchRunning else { return false }
        searchField.stringValue = ""
        filterChanged()
        return true
    }

    func presentRowMenu(_ row: Int) -> Bool {
        let menu = NSMenu()
        fillRowMenu(menu, row: row)
        guard !menu.items.isEmpty else { return false }
        tableView.scrollRowToVisible(row)
        let cell = tableView.rect(ofRow: row)
        menu.popUp(positioning: nil, at: NSPoint(x: cell.minX + 20, y: cell.maxY - 4), in: tableView)
        return true
    }
}
