import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The chat list as keys work it. While the chats are walked the keyboard is on the list itself and
/// each opens as it is reached. Everything else the list holds, such as what a search found, a notice,
/// a fold or the doors at its foot, is stood on without being pressed, and Enter presses it.
extension MainWindow {
    private enum Stop {
        case chat(Int, UnsafeMutablePointer<GtkWidget>)
        case row(UnsafeMutablePointer<GtkWidget>)

        /// Whether pressing it goes to a conversation, rather than unfolding or lengthening the list.
        var leadsToChat: Bool {
            switch self {
            case .chat: true
            case .row(let button): gtk_widget_has_css_class(button, "session-row") != 0
            }
        }
    }

    /// Whether the keyboard is on the list of chats or on one of its rows.
    var listHasTheKeyboard: Bool {
        guard let focus = keyboardPlace else { return false }
        return focus == sidebarScroller || standing(in: stops) != nil
    }

    /// While the list has the keyboard, the keys that move through a conversation walk the chats and the
    /// one that opens a chat goes to it. In what a search found nothing opens on the way.
    func walksChats(_ action: KeyAction) -> Bool {
        guard listHasTheKeyboard else { return false }
        switch action {
        case .scrollDown: walk(by: 1)
        case .scrollUp: walk(by: -1)
        case .halfPageDown: walk(by: 5)
        case .halfPageUp: walk(by: -5)
        case .scrollTop: walk(by: -max(visible.count, stops.count))
        case .scrollBottom: walk(by: max(visible.count, stops.count))
        case .openSelected: pressStandingRow()
        default: return false
        }
        return true
    }

    /// Down in the filter goes to the rows under it: the first thing a search found, the first chat the
    /// words leave, or with no words the chat the list already stands on. While the list has the
    /// keyboard, the arrows go through everything in it, and with Shift they mark the chats they pass.
    func listTakesArrow(keyval: UInt32, state: UInt32) -> Bool {
        let key = Keymap.offKeypad(keyval)
        let down = key == Keymap.down
        let marking = state & Keymap.shift != 0
        guard down || key == Keymap.up, state & (Keymap.control | KeyChord.altMask) == 0 else { return false }
        if down, !marking, filterHasTheKeyboard {
            enterFromFilter()
            return true
        }
        guard listHasTheKeyboard else { return false }
        let stops = stops
        let step = down ? 1 : -1
        let at = standing(in: stops) ?? (down ? -1 : stops.count)
        if marking, stops.indices.contains(at), case .chat(let index, _) = stops[at] {
            extendMarks(from: index, by: step)
        } else if stops.indices.contains(at + step) {
            stand(on: stops[at + step])
        }
        return true
    }

    /// The run of marked chats grows or shrinks by one from where the marking began, which is the chat
    /// the keyboard is on when nothing was marked yet. The next one opens as it is reached.
    private func extendMarks(from index: Int, by step: Int) {
        if marks.isEmpty {
            marks.toggle(visible[index])
        } else if marks.anchorKey == nil {
            marks.anchor(on: visible[index])
        }
        let next = min(max(index + step, 0), visible.count - 1)
        mark(item: visible[next], shifted: true)
        cursor = next
        openCursor()
        focus(.chats)
    }

    /// Moves the cursor through the chats, each opening as it is reached.
    func move(by delta: Int) {
        guard !visible.isEmpty else { return }
        cursor = max(0, min(visible.count - 1, cursor + delta))
        if cursor >= sidebarLimit { sidebarLimit = cursor + 60 }
        openCursor()
        revealCursorRow()
    }

    func openCursor() {
        guard cursor < visible.count else { return }
        openItem(visible[cursor])
    }

    /// The menu of the row the keyboard is on, when that is not one of the chats the cursor walks.
    func presentStandingMenu() -> Bool {
        let stops = stops
        guard let at = standing(in: stops), case .row(let button) = stops[at] else { return false }
        return tailscode_key_menu(button) != 0
    }

    /// Lets go of the words that narrow the list, and of what a search found with them. Whether there was
    /// anything to let go of.
    func clearFilterWords() -> Bool {
        guard !filterWords.isEmpty || showsFindings else { return false }
        if listHasTheKeyboard, let sidebarScroller { gtk_widget_grab_focus(sidebarScroller) }
        gtk_editable_set_text(op(searchEntry), "")
        applyFilterFromEntry()
        return true
    }

    /// Reads the filter when it has been typed in since the list last did. The field tells of a change a
    /// moment after the last letter: a key pressed before that is about the words in it, and what the key
    /// began is not to be undone by hearing of them again.
    func catchUpWithFilter() {
        if filterWords != filter { applyFilterFromEntry() }
    }

    private var filterWords: String {
        gtk_editable_get_text(op(searchEntry)).map { String(cString: $0) } ?? ""
    }

    private var showsFindings: Bool { searchRunning || searchBoard != nil }

    private var keyboardPlace: UnsafeMutablePointer<GtkWidget>? {
        guard let window else { return nil }
        return tailscode_focused_widget(window)
    }

    private var filterHasTheKeyboard: Bool {
        guard let focus = keyboardPlace else { return false }
        return gtk_widget_is_ancestor(focus, searchEntry) != 0
    }

    private func enterFromFilter() {
        catchUpWithFilter()
        guard !showsFindings else {
            if let first = stops.first(where: \.leadsToChat) { stand(on: first) }
            return
        }
        if !filter.isEmpty { move(by: -visible.count) }
        enterListedChats()
    }

    /// Puts the keyboard on the chat the list stands on: the open one when it is listed, else the first,
    /// which opens.
    func enterListedChats() {
        guard !visible.isEmpty else { return }
        if let open = openRow { cursor = open } else { move(by: -visible.count) }
        focus(.chats)
    }

    private func walk(by delta: Int) {
        let stops = stops
        guard showsFindings else {
            guard leavesRow(stops, going: delta) else { return }
            move(by: delta)
            return focus(.chats)
        }
        guard !stops.isEmpty else { return }
        let at = standing(in: stops) ?? (delta > 0 ? -1 : stops.count)
        stand(on: stops[min(max(at + delta, 0), stops.count - 1)])
    }

    /// Puts the cursor where one step from the row the keyboard is on reaches the nearest chat that way.
    /// Whether there is one.
    private func leavesRow(_ stops: [Stop], going delta: Int) -> Bool {
        guard let at = standing(in: stops) else { return true }
        if case .chat(let index, _) = stops[at] {
            cursor = index
            return true
        }
        func chat(_ stop: Stop) -> Int? { if case .chat(let index, _) = stop { index } else { nil } }
        let above = stops[..<at].compactMap(chat).last
        guard delta > 0 else {
            cursor = (above ?? 0) + 1
            return above != nil
        }
        cursor = above ?? -1
        return true
    }

    private func pressStandingRow() {
        let stops = stops
        guard let at = standing(in: stops) else { return }
        switch stops[at] {
        case .chat(let index, _):
            cursor = index
            openCursor()
            focus(.transcript)
        case .row(let button):
            let leads = stops[at].leadsToChat
            tailscode_key_press(button, TAILSCODE_KEY_PRESS, nil)
            guard !leads else { return focus(.transcript) }
            let row = Gtk.WeakWidget(button)
            Gtk.after(120) { [weak self] in
                Gtk.onMain { [weak self] in self?.takeKeyboard(from: row) }
            }
        }
    }

    /// A row that is gone once it was pressed leaves the keyboard to the list it was in, and not to
    /// whatever part of another row the toolkit moved it to.
    private func takeKeyboard(from row: Gtk.WeakWidget) {
        guard row.widget.map({ gtk_widget_get_root($0) == nil }) ?? true, let sidebarScroller else { return }
        if let focus = keyboardPlace, gtk_widget_is_ancestor(focus, sidebarList) == 0 { return }
        gtk_widget_grab_focus(sidebarScroller)
    }

    private func stand(on stop: Stop) {
        switch stop {
        case .chat(let index, _):
            cursor = index
            openCursor()
            focus(.chats)
        case .row(let button):
            focused = .chats
            gtk_widget_grab_focus(button)
            bringIntoSight(button)
        }
    }

    /// Where the arrows stop, top to bottom: the chats, and every other row that can be pressed.
    private var stops: [Stop] {
        var chats: [UnsafeMutablePointer<GtkWidget>: Int] = [:]
        for (index, row) in sidebarRows.enumerated() {
            if let widget = row.widget { chats[widget] = index }
        }
        return Self.children(of: sidebarList).flatMap { row -> [Stop] in
            chats[row].map { [.chat($0, row)] } ?? Self.pressable(in: row, isRow: true).map(Stop.row)
        }
    }

    private func standing(in stops: [Stop]) -> Int? {
        guard let focus = keyboardPlace else { return nil }
        return stops.firstIndex { stop in
            switch stop {
            case .chat(let index, let row):
                focus == sidebarScroller ? index == cursor : gtk_widget_is_ancestor(focus, row) != 0
            case .row(let button): focus == button
            }
        }
    }

    private static func children(
        of widget: UnsafeMutablePointer<GtkWidget>
    ) -> [UnsafeMutablePointer<GtkWidget>] {
        guard let first = gtk_widget_get_first_child(widget) else { return [] }
        return Array(sequence(first: first) { gtk_widget_get_next_sibling($0) })
    }

    private static func pressable(
        in widget: UnsafeMutablePointer<GtkWidget>, isRow: Bool = false
    ) -> [UnsafeMutablePointer<GtkWidget>] {
        guard gtk_widget_get_mapped(widget) != 0, gtk_widget_is_sensitive(widget) != 0 else { return [] }
        let instance = UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GTypeInstance.self)
        if isRow || gtk_widget_has_css_class(widget, "session-row") != 0,
            g_type_check_instance_is_a(instance, gtk_button_get_type()) != 0
        {
            return [widget]
        }
        return children(of: widget).flatMap { pressable(in: $0) }
    }
}
