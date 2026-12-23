import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// The chat list by key, on the real window with no server: from the filter into it, chat by chat
    /// along it, over the rows that are not chats, through what a search found, and back out of each a
    /// step at a time.
    static func checkTheListByKey(_ expect: (Bool, String) throws -> Void) throws {
        let host = MainWindow()
        let known = mainWindow
        mainWindow = host
        let tile = TileHost(host: host)
        host.installTiling(tile)
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 1100, 720)
        let root = gtk_overlay_new()!
        let across = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        let list = host.makeSidebarPane()
        gtk_widget_set_size_request(list, 340, -1)
        gtk_box_append(ptr(across), list)
        gtk_widget_set_hexpand(tile.container, 1)
        gtk_box_append(ptr(across), tile.container)
        gtk_overlay_set_child(op(root), across)
        gtk_window_set_child(ptr(window), root)
        host.window = window
        host.installKeymap(on: window)
        host.installKeyLayer(in: root)
        host.installSidebarLifecycle(on: window)
        gtk_window_present(ptr(window))
        defer {
            forgetWhatWasKept(host.entries)
            Seatbelts.shared.onDecision = nil
            host.window = nil
            gtk_window_destroy(ptr(window))
            mainWindow = known
        }
        for pane in tile.orderedPanes { pane.kindOverride = .chat }
        host.entries = ["Release notes", "Retry the upload", "Dark mode", "Refresh the token", "Ship it"].enumerated().map {
            listedChat($0.element, minutesAgo: Double($0.offset))
        }
        forgetWhatWasKept(host.entries)
        host.renderSidebar()
        try expect(brainPump(4, until: { gtk_widget_get_height(host.sidebarList) > 200 }), "the list is laid out")
        guard let pane = tile.orderedPanes.first else { throw SelfTestFailure("keys: no pane") }
        let hand = KeyHand(on: window)
        try checkFromTheFilter(host, pane, hand, expect)
        try checkRowsThatAreNotChats(host, pane, hand, expect)
        try checkMarking(host, pane, hand, expect)
        try checkWhatMarksAreSpentOn(host, pane, hand, expect)
        try checkLettersStay(host, pane, hand, expect)
        try checkLettersReachWhatComesLate(host, hand, expect)
        try checkWhatASearchFound(host, pane, hand, expect)
        try checkTheCalendarByKey(host, pane, hand, expect)
    }

    /// The stores outlive a run, and one that ended half way leaves its chats saved or filed away.
    private static func forgetWhatWasKept(_ chats: [SessionEntry]) {
        for chat in chats {
            SavedChatStore.remove(profileID: chat.profileID, sessionID: chat.session.id)
            guard ArchivedChatStore.contains(profileID: chat.profileID, sessionID: chat.session.id) else { continue }
            ArchivedChatStore.toggle(profileID: chat.profileID, sessionID: chat.session.id)
        }
    }

    private static func listedChat(_ id: String, minutesAgo: Double, reading title: String? = nil) -> SessionEntry {
        let at = Date().addingTimeInterval(-minutesAgo * 60)
        return SessionEntry(
            profileID: "list-test", profileName: "list", host: "list", backendType: .claudeCode,
            session: AgentSession(
                id: id, agentType: .claudeCode, title: title ?? id, directory: "/tmp/list", createdAt: at, updatedAt: at))
    }

    private static func checkFromTheFilter(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        hand.press("/")
        try expect(Gtk.focusTakesText(hand.window), "/ is typed into the filter: \(focused(hand))")
        hand.press("re<Down>")
        try expect(host.visible.count == 3, "Down takes the words in before the field has told of them: \(host.visible.count)")
        try expect(host.listHasTheKeyboard && pane.sessionID == "Release notes", "and opens the first chat they leave: \(pane.sessionID ?? "-")")
        hand.press("j")
        try expect(pane.sessionID == "Retry the upload", "j opens the next: \(pane.sessionID ?? "-")")
        hand.press("<Down>")
        try expect(pane.sessionID == "Refresh the token" && host.listHasTheKeyboard, "and so does an arrow: \(pane.sessionID ?? "-")")
        hand.press("j")
        try expect(pane.sessionID == "Refresh the token", "j goes no further than the last: \(pane.sessionID ?? "-")")
        hand.press("k")
        try expect(pane.sessionID == "Retry the upload", "and k turns back from it: \(pane.sessionID ?? "-")")
        hand.press("<CR>")
        try expect(!host.listHasTheKeyboard && host.visible.count == 3, "Enter goes to the conversation: \(focused(hand))")
        hand.press("<Esc>")
        try expect(host.visible.count == 5 && host.filter.isEmpty, "and Escape, with nothing typed, lets go of the words")
        try expect(pane.sessionID == "Retry the upload", "with the chat left open")
        hand.press("/<Down>")
        try expect(
            host.listHasTheKeyboard && pane.sessionID == "Retry the upload",
            "Down out of an empty filter stands on the open chat: \(pane.sessionID ?? "-")")
    }

    private static func checkRowsThatAreNotChats(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        host.sidebarLimit = 3
        host.lastSidebar = nil
        host.renderSidebar()
        _ = brainPump(0.2)
        hand.press("<Down><Down>")
        try expect(
            focused(hand).contains("2 more chats") && pane.sessionID == "Dark mode",
            "an arrow stands on the row under the last chat drawn: \(focused(hand)), \(pane.sessionID ?? "-")")
        hand.press("k")
        try expect(pane.sessionID == "Dark mode", "k goes from there to the chat above: \(pane.sessionID ?? "-")")
        hand.press("<Down><CR>")
        _ = brainPump(0.4)
        try expect(
            host.sidebarLimit > 3 && host.listHasTheKeyboard, "Enter draws the rest and the list keeps the keyboard: \(focused(hand))")
        hand.press("j")
        try expect(pane.sessionID == "Refresh the token", "where j goes on: \(pane.sessionID ?? "-")")
    }

    private static func checkMarking(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        func marked() -> [String] { host.visible.flatMap(\.entries).filter(host.marks.contains).map(\.session.id) }
        hand.press("gg<Space>J<Space>")
        try expect(marked() == ["Release notes", "Retry the upload"], "Space marks the chat it is on, and the next once J has gone there: \(marked())")
        hand.press("<Esc>")
        try expect(marked().isEmpty, "Escape lets go of them: \(marked())")
        hand.press("<S-Down><S-Down>")
        try expect(
            marked() == ["Retry the upload", "Dark mode", "Refresh the token"] && host.listHasTheKeyboard,
            "Shift+Down marks the chats it passes: \(marked())")
        hand.press("<S-Up>")
        try expect(
            marked() == ["Retry the upload", "Dark mode"] && pane.sessionID == "Dark mode",
            "and Shift+Up gives one back: \(marked()), \(pane.sessionID ?? "-")")
        hand.press("<Esc>")
        try expect(marked().isEmpty && host.listHasTheKeyboard, "Escape lets go of those too, and the list keeps the keyboard")
    }

    /// A chat's own keys are about every marked chat, and spend the marks.
    private static func checkWhatMarksAreSpentOn(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        func listed() -> [String] { host.visible.flatMap(\.entries).map(\.session.id) }
        func kept(_ holds: (SessionEntry) -> Bool) -> Set<String> { Set(host.entries.filter(holds).map(\.session.id)) }
        let whole = Set(listed())
        let both: Set = ["Release notes", "Retry the upload"]
        hand.press("gg<Space>J<Space>")
        try expect(host.marks.count == 2, "two chats are marked: \(host.marks.count)")
        hand.press("b")
        try expect(kept(SavedChatStore.contains) == both && host.marks.isEmpty, "b saves both and spends the marks: \(kept(SavedChatStore.contains))")
        hand.press("gg<Space>J<Space>b")
        try expect(kept(SavedChatStore.contains).isEmpty, "and lets go of both when both are saved: \(kept(SavedChatStore.contains))")
        func unread() -> Set<String> {
            let isUnread = SessionSeenStore.unreadEvaluator()
            return kept { isUnread($0.session.id, $0.session.updatedAt) }
        }
        hand.press("<C-a>u")
        let first = unread()
        hand.press("<C-a>u")
        try expect(
            first.isEmpty != unread().isEmpty && first.union(unread()) == whole, "u turns them all at once: \(first), then \(unread())")
        func comesTo(_ chats: Set<String>) -> Bool { brainPump(1, until: { Set(listed()) == chats }) }
        hand.press("gg<Space>J<Space>e")
        try expect(comesTo(whole.subtracting(both)) && host.marks.isEmpty, "e archives both: \(listed())")
        hand.press("E<C-a>")
        try expect(
            brainPump(1, until: { both.isSubset(of: listed()) }) && host.marks.count == listed().count,
            "E shows the archive and ctrl+a marks all of it: \(listed()), \(host.marks.count)")
        hand.press("<Esc>gg<Space>J<Space>")
        try expect(
            Set(host.visible.flatMap(\.entries).filter(host.marks.contains).map(\.session.id)) == both,
            "Space marks the two in there as well: \(host.marks.count)")
        hand.press("eE")
        try expect(comesTo(whole) && !host.showingArchive, "where e takes them all out again: \(listed())")
        hand.press("gg")
    }

    private static func checkLettersStay(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        func row() -> UnsafeMutablePointer<GtkWidget>? { host.sidebarRows.first { $0.sessionIDs == ["Ship it"] }?.widget }
        func draw(_ title: String, minutesAgo: Double) {
            host.entries = (host.entries.filter { $0.session.id != "Ship it" } + [listedChat("Ship it", minutesAgo: minutesAgo, reading: title)])
                .sorted { $0.session.updatedAt > $1.session.updatedAt }
            host.lastSidebar = nil
            host.renderSidebar()
            _ = brainPump(0.3)
        }
        hand.press("s")
        _ = brainPump(KeyHints.secondLook * 2)
        let before = row()
        let letters = KeyLayer.shared.readout.first { $0.words.contains("Ship it") }?.label ?? ""
        try expect(!letters.isEmpty && host.visible.last?.entries.first?.session.id == "Ship it", "the last chat of the list has letters: \(letters)")
        draw("Shipped at last", minutesAgo: -1)
        try expect(
            row() != before && host.visible.first?.entries.first?.session.id == "Ship it",
            "with them up it is drawn anew, at the top and under another title")
        let now = KeyLayer.shared.readout.first { $0.label == letters }?.words ?? "-"
        try expect(now.contains("Shipped at last"), "its letters go with it: \(letters) on \(now)")
        hand.press(letters)
        try expect(brainPump(1, until: { pane.sessionID == "Ship it" }), "and open it: \(pane.sessionID ?? "-")")
        draw("Ship it", minutesAgo: 4)
        hand.press("<Esc>")
    }

    /// Rows drawn in the very moment the letters go up have no place on the screen yet.
    private static func checkLettersReachWhatComesLate(
        _ host: MainWindow, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        let layer = KeyLayer.shared
        let chats = host.entries.map(\.session.id)
        func lettered() -> Int { chats.filter { chat in layer.readout.contains { $0.words.contains(chat) } }.count }
        func beginWhileDrawing() {
            host.lastSidebar = nil
            host.sidebarRows = []
            host.renderSidebar()
            layer.begin(in: hand.window)
        }
        beginWhileDrawing()
        let first = lettered()
        try expect(first < chats.count, "a list drawn that very moment is not all there yet: \(first) of \(chats.count)")
        try expect(brainPump(1, until: { lettered() == chats.count }), "and has all its letters a moment later: \(lettered())")
        hand.press("<Esc>")
        let crowd = crowd(over: host)
        defer { gtk_widget_unparent(crowd) }
        try expect(brainPump(1, until: { gtk_widget_get_height(crowd) > 0 }), "there is more to press than there are letters")
        beginWhileDrawing()
        let pair = layer.readout.last { $0.label.count > 1 }?.label ?? ""
        try expect(!pair.isEmpty, "so that some of it takes two: \(layer.readout.count)")
        hand.press(String(pair.prefix(1)))
        _ = brainPump(KeyHints.secondLook * 2)
        try expect(
            layer.isHinting && lettered() == first,
            "but not once one has been typed: \(lettered()) of \(first), \(layer.isHinting ? "up" : "gone")")
        hand.press("<Esc>")
        try expect(!layer.isHinting, "and Escape takes them all away")
    }

    /// Rows of small buttons over the window's end, as many as there are letters and more, for a check
    /// that needs a letter typed which does not press anything yet.
    private static func crowd(over host: MainWindow) -> UnsafeMutablePointer<GtkWidget> {
        let crowd = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_halign(crowd, GTK_ALIGN_END)
        gtk_widget_set_valign(crowd, GTK_ALIGN_END)
        for _ in 0..<6 {
            let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 2)
            for _ in 0..<6 { gtk_box_append(ptr(row), gtk_button_new_with_label("+")) }
            gtk_box_append(ptr(crowd), row)
        }
        if let root = host.window.flatMap({ gtk_window_get_child(ptr($0)) }) { gtk_overlay_add_overlay(op(root), crowd) }
        return crowd
    }

    private static func checkWhatASearchFound(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        let open = pane.sessionID
        func find() {
            host.searchBoard = TranscriptSearch.Board(
                query: "it",
                rows: ["Ship it", "Release notes"].map {
                    TranscriptSearch.Row(
                        profileID: "list-test", profileName: "list", sessionID: $0, title: $0, directory: "/tmp/list",
                        updatedAt: Date(), matches: [], total: 0)
                }, outcomes: [])
            host.lastSidebar = nil
            host.renderSidebar()
            _ = brainPump(0.2)
        }
        hand.press("/")
        find()
        hand.press("<Down>")
        try expect(focused(hand).contains("Ship it"), "Down out of the filter stands on the first thing found: \(focused(hand))")
        hand.press("j")
        try expect(focused(hand).contains("Release notes") && pane.sessionID == open, "j goes on without opening it: \(focused(hand))")
        find()
        try expect(focused(hand).contains("Release notes"), "a list drawn again keeps the keyboard's place: \(focused(hand))")
        hand.press("<CR>")
        try expect(
            brainPump(1, until: { pane.sessionID == "Release notes" }) && host.searchBoard == nil,
            "Enter opens it: \(pane.sessionID ?? "-")")
        try expect(!host.listHasTheKeyboard, "and goes there: \(focused(hand))")
        find()
        hand.press("<Esc>")
        try expect(host.searchBoard == nil && host.visible.count == 5, "Escape leaves what a search found")
    }

    private static func checkTheCalendarByKey(
        _ host: MainWindow, _ pane: ChatPane, _ hand: KeyHand, _ expect: (Bool, String) throws -> Void
    ) throws {
        host.entries.append(listedChat("Long ago", minutesAgo: 60 * 24 * 70))
        host.renderSidebar()
        _ = brainPump(0.2)
        func shown() -> String { host.calendarFocus?.day.map { "\($0.year)-\($0.month)-\($0.day)" } ?? "\(String(describing: host.calendarFocus))" }
        hand.press("C")
        _ = brainPump(0.2)
        guard let opened = host.calendarFocus?.day else { throw SelfTestFailure("keys: C opened no day: \(shown())") }
        try expect(host.calendarPanel?.hasTheKeyboard == true, "C puts the keyboard on the open chat's day: \(focused(hand))")
        hand.press("<Left>")
        _ = brainPump(0.1)
        try expect(host.calendarFocus?.day == opened.adding(days: -1, calendar: .current), "an arrow goes to the day before: \(shown())")
        hand.press("k")
        _ = brainPump(0.1)
        try expect(host.calendarFocus?.day == opened.adding(days: -8, calendar: .current), "k goes up a week: \(shown())")
        try expect(
            host.calendarPanel?.hasTheKeyboard == true && host.visible.isEmpty,
            "and the grid keeps the keyboard over a day without chats: \(focused(hand))")
        hand.press("<CR>")
        try expect(host.calendarPanel?.hasTheKeyboard == true, "which Enter does not leave: \(focused(hand))")
        hand.press("jl")
        _ = brainPump(0.1)
        try expect(host.calendarFocus?.day == opened, "j and l come back: \(shown())")
        hand.press("<CR>")
        try expect(
            host.listHasTheKeyboard && host.visible.contains { $0.entries.contains { $0.session.id == pane.sessionID } },
            "Enter goes to that day's chats: \(focused(hand)), \(pane.sessionID ?? "-")")
        hand.press("MC")
        _ = brainPump(0.1)
        try expect(host.calendarFocus == nil && host.visible.count == 6, "and C puts the list back: \(shown())")
        hand.press("<Esc>CM")
        _ = brainPump(0.2)
        try expect(host.calendarFocus?.mode == .year && host.calendarPanel?.hasTheKeyboard == true, "M widens the grid to its year: \(shown())")
        hand.press("h")
        _ = brainPump(0.1)
        let month = host.calendarFocus?.month
        try expect(month == opened.chatMonth.adding(months: -1, calendar: .current), "where h goes to the month before: \(String(describing: month))")
        hand.press("<CR>")
        _ = brainPump(0.1)
        try expect(host.calendarFocus?.mode == .month && host.calendarFocus?.month == month, "and Enter opens it: \(shown())")
        hand.press("C")
        _ = brainPump(0.1)
        try expect(host.calendarFocus == nil && !host.listHasTheKeyboard, "C gives the keyboard back to the conversation: \(focused(hand))")
    }
}
