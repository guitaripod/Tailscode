import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What was pressed in a window made for a check, by name.
final class KeyPresses: @unchecked Sendable {
    private var counts: [String: Int] = [:]
    func note(_ name: String) { counts[name, default: 0] += 1 }
    subscript(_ name: String) -> Int { counts[name] ?? 0 }
}

/// A page with one of everything a hand on the keys can meet in a list.
private final class KeysPage {
    let window = gtk_window_new()!
    let presses = KeyPresses()
    let hand: KeyHand
    private(set) var rows: [String: UnsafeMutablePointer<GtkWidget>] = [:]
    private let page = adw_preferences_page_new()!

    init() {
        hand = KeyHand(on: window)
        gtk_window_set_default_size(ptr(window), 640, 620)
        gtk_window_set_child(ptr(window), page)
        group([
            "Switch": adw_switch_row_new()!, "Number": adw_spin_row_new_with_range(1, 40, 1)!,
            "Words": adw_entry_row_new()!, "One button": holding("Ping"), "Deletes": holding("Remove", destructive: true),
        ], order: ["Switch", "Number", "Words", "One button", "Deletes"])
        adw_spin_row_set_value(op(rows["Number"]!), 12)
        grid()
        group(["Last": holding("Pong")], order: ["Last"])
    }

    private func group(_ made: [String: UnsafeMutablePointer<GtkWidget>], order: [String]) {
        let group = adw_preferences_group_new()!
        for title in order {
            guard let row = made[title] else { continue }
            adw_preferences_row_set_title(ptr(row), title)
            adw_preferences_group_add(ptr(group), row)
            rows[title] = row
        }
        adw_preferences_page_add(ptr(page), ptr(group))
    }

    private func holding(_ title: String, destructive: Bool = false) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        let button = button(title, css: destructive ? ["destructive-action"] : [])
        if destructive { button.isKeyPart(TAILSCODE_KEY_GUARDED) }
        adw_action_row_add_suffix(ptr(row), button)
        return row
    }

    private func button(_ title: String, css: [String] = []) -> UnsafeMutablePointer<GtkWidget> {
        let presses = presses
        let button = Gtk.button(title, css: css) { presses.note(title) }
        Gtk.onRightClick(button) { _, _ in presses.note("\(title) menu") }
        rows[title] = button
        return button
    }

    private func grid() {
        let group = adw_preferences_group_new()!
        let grid = gtk_flow_box_new()!
        gtk_flow_box_set_min_children_per_line(op(grid), 3)
        gtk_flow_box_set_max_children_per_line(op(grid), 3)
        gtk_flow_box_set_selection_mode(op(grid), GTK_SELECTION_NONE)
        for title in ["a1", "a2", "a3", "b1", "b2", "b3"] { gtk_flow_box_append(op(grid), button(title)) }
        adw_preferences_group_add(ptr(group), grid)
        adw_preferences_page_add(ptr(page), ptr(group))
    }

    func open() {
        gtk_window_present(ptr(window))
        _ = SelfTest.brainPump(3, until: { gtk_widget_get_height(self.window) > 300 })
        _ = SelfTest.brainPump(0.1)
    }

    /// Closes the window unless a key already has.
    func close() {
        if KeyLayer.windows.contains(window) { gtk_window_destroy(ptr(window)) }
    }

    var number: Int { Int(adw_spin_row_get_value(op(rows["Number"]!))) }

    func words(in title: String) -> String {
        rows[title].flatMap { gtk_editable_get_text(op($0)) }.map { String(cString: $0) } ?? ""
    }
}

extension SelfTest {
    /// The two stages about the keyboard, for a run over everything: how many of them failed.
    static func checkKeyboard() -> Int {
        var failures = 0
        for (name, check) in [("vim", checkVim), ("keys", checkKeys)] {
            do { report("\(name): \(try check()) claims hold") } catch {
                report("\(name): \(error)")
                failures += 1
            }
        }
        return failures
    }

    /// The keyboard as the only way in: every window, list, grid and menu worked with keys that go
    /// through the listeners the app installed, letters on everything a pointer could press, and the
    /// rules that keep a typed word from ever deleting or approving anything.
    static func checkKeys() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("keys: \(label)") }
            checks += 1
        }
        guard gtk_init_check() != 0 else { return checks }
        adw_init()
        Gtk.installStyle()
        tailscode_set_animations_enabled(0)
        let vim = Preferences.vimComposer
        let caps = Preferences.showsKeys
        KeyLayer.shared.install()
        defer {
            tailscode_set_animations_enabled(1)
            Preferences.setVimComposer(vim)
            KeyLayer.shared.leave()
            KeyLayer.shared.showCaps(caps)
        }
        Preferences.setVimComposer(true)
        try checkKeysInAList(expect)
        try checkLettersInAList(expect)
        try checkKeysInAMenu(expect)
        try checkKeyboardKeepsItsPlace(expect)
        try checkKeysThatHold(expect)
        try checkHelpWaitsForThePointer(expect)
        try checkKeysInSettings(expect)
        try checkKeysInTheMainWindow(expect)
        try checkTheListByKey(expect)
        try checkAFailedChatByKey(expect)
        return checks
    }

    /// j, k and the arrows go row by row and grid by grid, never into a field on their way; Enter goes
    /// in and Escape comes back out, and only then closes.
    private static func checkKeysInAList(_ expect: (Bool, String) throws -> Void) throws {
        let page = KeysPage()
        let hand = page.hand
        page.open()
        defer { page.close() }
        gtk_widget_grab_focus(page.rows["Switch"]!)
        try expect(hand.isOn(page.rows["Switch"]), "a row takes the keyboard")
        hand.press("j")
        try expect(hand.isOn(page.rows["Number"]), "j goes to the next row and not into its number: \(focused(hand))")
        hand.press("jk")
        try expect(hand.isOn(page.rows["Number"]) && page.number == 12, "j and k past a number leave it alone: \(page.number)")
        hand.press("<CR>")
        try expect(Gtk.focusTakesText(page.window), "Enter goes into the number")
        hand.press("<Esc>")
        try expect(hand.isOn(page.rows["Number"]), "Esc comes back onto its row: \(focused(hand))")
        hand.press("<Down>")
        try expect(hand.isOn(page.rows["Words"]), "an arrow goes the way j does: \(focused(hand))")
        hand.press("<CR>just j<Esc>")
        try expect(
            page.words(in: "Words") == "just j" && hand.isOn(page.rows["Words"]),
            "letters type in the field Enter opened, and Esc keeps them: \(page.words(in: "Words"))")
        hand.press("j")
        try expect(hand.isOn(page.rows["One button"]), "a row that holds a button is stood on: \(focused(hand))")
        hand.press("<CR>")
        try expect(brainPump(1, until: { page.presses["Ping"] == 1 }), "Enter on it presses the button")
        hand.press("j<CR>")
        _ = brainPump(0.4)
        try expect(
            page.presses["Remove"] == 0 && hand.isOn(page.rows["Remove"]),
            "Enter on a row that deletes only goes to the button")
        hand.press("<CR>")
        try expect(brainPump(1, until: { page.presses["Remove"] == 1 }), "and Enter again presses it")
        hand.press("j")
        try expect(hand.isOn(page.rows["a1"]), "j goes on into a grid: \(focused(hand))")
        hand.press("j")
        try expect(hand.isOn(page.rows["b1"]), "down it by rows: \(focused(hand))")
        hand.press("j")
        try expect(hand.isOn(page.rows["Last"]), "and out of it into the next list: \(focused(hand))")
        hand.press("jjj")
        try expect(hand.isOn(page.rows["Last"]), "the end is the end: \(focused(hand))")
        hand.press("kkkkkkkkkkkk")
        try expect(hand.isOn(page.rows["Switch"]), "and k goes all the way back up: \(focused(hand))")

        var seen: Set<UInt> = []
        for _ in 0..<24 {
            hand.press("<Tab>")
            if let focus = hand.focus { seen.insert(UInt(bitPattern: focus)) }
        }
        try expect(seen.count >= 9, "Tab goes round everything and is never kept: \(seen.count) places")

        var hasWords = true
        KeyLayer.shared.guards(page.window) { hasWords }
        gtk_widget_grab_focus(page.rows["Switch"]!)
        hand.press("<Esc>")
        let asked = KeyLayer.windows.first { $0 != page.window && gtk_window_get_transient_for(ptr($0)) == ptr(page.window) }
        try expect(asked != nil && gtk_widget_get_mapped(page.window) != 0, "Esc asks before it throws words away")
        if let asked {
            let answer = KeyHand(on: asked)
            try expect(
                answer.focus.map { gtk_widget_has_css_class($0, "destructive-action") == 0 } == true,
                "with the answer that keeps them under the keyboard")
            answer.press("<Esc>")
            try expect(
                brainPump(1, until: { gtk_widget_get_mapped(page.window) != 0 && !KeyLayer.windows.contains(asked) }),
                "and Esc there keeps them")
        }
        hasWords = false
        hand.press("<Esc>")
        try expect(
            brainPump(1, until: { !KeyLayer.windows.contains(page.window) }), "with nothing to lose Esc closes the window")
    }

    /// Letters go on everything that can be pressed, press exactly it, and are never put on what
    /// cannot be taken back.
    private static func checkLettersInAList(_ expect: (Bool, String) throws -> Void) throws {
        let page = KeysPage()
        let hand = page.hand
        page.open()
        defer { page.close() }
        gtk_widget_grab_focus(page.rows["Switch"]!)
        hand.press("s")
        try expect(KeyLayer.shared.isHinting, "s puts letters up where nothing is being written")
        let read = KeyLayer.shared.readout
        for title in ["Ping", "a1", "b3", "Pong"] {
            try expect(read.contains { $0.words == title }, "\(title) has letters: \(read.map(\.words))")
        }
        try expect(!read.contains { $0.words == "Remove" }, "what cannot be taken back has none")
        try expect(Set(read.map(\.label)).count == read.count, "no two controls share letters")
        try expect(
            !read.contains { one in read.contains { $0.label != one.label && $0.label.hasPrefix(one.label) } },
            "and none begins another's")
        hand.press("<Esc>")
        try expect(!KeyLayer.shared.isHinting && KeyLayer.windows.contains(page.window), "Esc takes them away and nothing else")
        try expect(hand.choose("b2") && page.presses["b2"] == 1, "a control's letters press it")
        try expect(!KeyLayer.shared.isHinting, "and are gone")
        try expect(hand.choose("a2", menu: true), "a2 has letters")
        try expect(page.presses["a2 menu"] == 1 && page.presses["a2"] == 0, "Shift on the last of them opens its menu instead")
        gtk_widget_grab_focus(page.rows["Words"]!)
        hand.press("s")
        try expect(
            !KeyLayer.shared.isHinting && page.words(in: "Words") == "s", "s types where words are being written")
        hand.press("<C-S-s>")
        try expect(KeyLayer.shared.isHinting && page.words(in: "Words") == "s", "ctrl+shift+s puts letters up from there")
        hand.press("<Esc>")
        let finding = KeyAudit.look(at: page.window)
        try expect(finding.misses.isEmpty && finding.answering >= 12, "nothing a pointer could press is missed: \(finding.misses)")
    }

    /// An open menu has the keyboard, keeps letters that mean nothing to itself, and gives the
    /// keyboard back.
    private static func checkKeysInAMenu(_ expect: (Bool, String) throws -> Void) throws {
        let presses = KeyPresses()
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 420, 420)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        let before = Gtk.button("Before", css: []) { presses.note("Before") }
        let menu = Gtk.menuButton("Menu") {
            ["One", "Two", "Three"].map { name in (name, nil, { presses.note(name) }) }
        }
        gtk_box_append(ptr(column), before)
        gtk_box_append(ptr(column), menu)
        gtk_window_set_child(ptr(window), column)
        gtk_window_present(ptr(window))
        defer { gtk_window_destroy(ptr(window)) }
        let hand = KeyHand(on: window)
        func isOpen() -> Bool { tailscode_key_popover(window) != nil }
        _ = brainPump(1, until: { gtk_widget_get_height(window) > 300 })

        func open() throws {
            gtk_widget_grab_focus(before)
            try expect(hand.choose("Menu"), "the menu's button has letters")
            try expect(brainPump(1, until: isOpen), "which open it, with the keyboard in it")
        }
        try open()
        hand.press("xz")
        try expect(isOpen() && presses["Before"] == 0, "a letter that means nothing to a menu does nothing at all")
        hand.press("g")
        try expect(hand.focus.map(Tip.visibleWords(in:)) == "One", "g is its first row: \(focused(hand))")
        hand.press("jj")
        try expect(hand.focus.map(Tip.visibleWords(in:)) == "Three", "j goes down it: \(focused(hand))")
        hand.press("k<CR>")
        try expect(brainPump(1, until: { presses["Two"] == 1 }), "and Enter does the row it is on")
        try expect(
            brainPump(1, until: { !isOpen() && hand.isOn(before) }), "then the keyboard is where it was: \(focused(hand))")
        try open()
        hand.press("s")
        try expect(
            KeyLayer.shared.isHinting && Set(KeyLayer.shared.readout.map(\.words)) == ["One", "Two", "Three"],
            "letters in a menu are on the menu alone: \(KeyLayer.shared.readout.map(\.words))")
        hand.press("<Esc>")
        try expect(isOpen(), "Esc takes the letters away first")
        hand.press("<Esc>")
        try expect(brainPump(1, until: { !isOpen() && hand.isOn(before) }), "and then the menu: \(focused(hand))")
        try expect(presses["One"] == 0 && presses["Three"] == 0, "nothing else was pressed on the way")
    }

    /// A page that draws itself again leaves the keyboard on the same thing, or on the one that took
    /// its place.
    private static func checkKeyboardKeepsItsPlace(_ expect: (Bool, String) throws -> Void) throws {
        let window = gtk_window_new()!
        let page = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        let after = Gtk.button("after", css: []) {}
        gtk_box_append(ptr(page), column)
        gtk_box_append(ptr(page), after)
        gtk_window_set_child(ptr(window), page)
        func fill(_ names: [String]) {
            Gtk.emptying(column) {
                Gtk.removeChildren(of: column)
                for name in names { gtk_box_append(ptr(column), Gtk.button(name, css: []) {}) }
            }
        }
        fill(["one", "two", "three", "four"])
        gtk_window_present(ptr(window))
        defer { gtk_window_destroy(ptr(window)) }
        let hand = KeyHand(on: window)
        _ = brainPump(1, until: { gtk_widget_get_height(column) > 60 })
        func reads(_ words: String) -> Bool { hand.focus.map(Tip.visibleWords(in:)) == words }
        gtk_widget_grab_focus(gtk_widget_get_first_child(column))
        hand.press("jj")
        try expect(reads("three"), "j goes down a column of buttons: \(focused(hand))")
        fill(["zero", "one", "two", "three", "four"])
        try expect(brainPump(1, until: { reads("three") }), "a redraw leaves the keyboard on the same words: \(focused(hand))")
        fill(["zero", "one", "two", "four"])
        try expect(
            brainPump(1, until: { reads("four") }), "and on what took their place when they are gone: \(focused(hand))")
        fill(["zero"])
        try expect(brainPump(1, until: { reads("zero") }), "or on what is left: \(focused(hand))")
        fill(["zero", "one"])
        gtk_widget_grab_focus(after)
        _ = brainPump(0.1)
        try expect(hand.isOn(after), "but not when it was put somewhere meanwhile: \(focused(hand))")
        gtk_widget_grab_focus(gtk_widget_get_first_child(column))
        fill([])
        try expect(brainPump(1, until: { hand.isOn(after) }), "and with nothing left it is on what comes next: \(focused(hand))")
    }

    /// A control that has to be held is held by the last of its letters, and a tap comes to nothing.
    private static func checkKeysThatHold(_ expect: (Bool, String) throws -> Void) throws {
        let presses = KeyPresses()
        let window = gtk_window_new()!
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        let hold = Gtk.button("Hold", css: []) { presses.note("click") }
        gtk_box_append(ptr(column), hold)
        gtk_box_append(ptr(column), Gtk.button("Other", css: []) { presses.note("other") })
        gtk_window_set_child(ptr(window), column)
        KeyLayer.shared.holding(hold, down: { presses.note("down") }, up: { presses.note("up") })
        gtk_window_present(ptr(window))
        defer { gtk_window_destroy(ptr(window)) }
        let hand = KeyHand(on: window)
        _ = brainPump(1, until: { gtk_widget_get_height(column) > 30 })
        hand.press("<C-S-s>")
        guard let label = hand.letters(on: "Hold"), let last = label.last else { throw SelfTestFailure("keys: Hold has no letters") }
        hand.press(label)
        try expect(presses["down"] == 1 && presses["up"] == 0 && presses["click"] == 0, "its letters hold it down")
        hand.press(String(last))
        try expect(presses["down"] == 1, "a key that repeats is the same press")
        hand.lifts(last)
        try expect(presses["up"] == 1, "and letting go lets go")
        hand.press("<C-S-s>\(label)x")
        try expect(presses["down"] == 2 && presses["up"] == 2, "as does any other key")
    }

    /// Every page of the real Settings window: nothing on it is out of reach, and what a letter
    /// means there follows vim.
    private static func checkKeysInSettings(_ expect: (Bool, String) throws -> Void) throws {
        SettingsWindow.present(
            parent: nil, page: .appearance, onLayoutChanged: {}, onShortcutsChanged: {}, onShowCheatsheet: {},
            onOrbChanged: {}, onUsageKeysChanged: {}, onServersChanged: {}, onOpenUpdates: {},
            isPaneShown: { _ in true }, setPaneShown: { _, _ in })
        guard let shell = SettingsWindow.openShell,
            let window = KeyLayer.windows.first(where: { gtk_widget_has_css_class($0, "tailscode-settings") != 0 })
        else { throw SelfTestFailure("keys: Settings did not open") }
        defer { gtk_window_destroy(ptr(window)) }
        let hand = KeyHand(on: window)
        _ = brainPump(3, until: { gtk_widget_get_height(window) > 400 })
        for page in SettingsPage.allCases {
            shell.show(page)
            _ = brainPump(0.25)
            let finding = KeyAudit.look(at: window)
            try expect(
                finding.misses.isEmpty && finding.answering > SettingsPage.allCases.count,
                "nothing on Settings ▸ \(page.rawValue) is out of reach: \(finding.misses)")
        }

        shell.show(.keyboard)
        _ = brainPump(0.2)
        guard let row = shell.sidebarRow(.keyboard) else { throw SelfTestFailure("keys: no row for Keyboard") }
        gtk_widget_grab_focus(row)
        try expect(hand.isOn(row), "the list of pages takes the keyboard")
        hand.press("<CR>")
        try expect(
            hand.focus.map { gtk_widget_is_ancestor($0, shell.pageWidget(.keyboard)) != 0 } == true,
            "Enter goes into the page: \(focused(hand))")
        let caps = Preferences.showsKeys
        hand.press("gk")
        try expect(Preferences.showsKeys != caps, "g k shows keys on controls from here too")
        hand.press("gk")
        try expect(Preferences.showsKeys == caps, "and takes them away")
        hand.press("<Left>")
        try expect(hand.isOn(row), "Left goes back to the list: \(focused(hand))")
        hand.press("<Tab>")
        try expect(
            hand.focus.map { gtk_widget_is_ancestor($0, shell.pageWidget(.keyboard)) != 0 } == true,
            "Tab goes on from the list into the page: \(focused(hand))")
        hand.press("<S-Tab>")
        try expect(hand.isOn(row), "and Shift+Tab comes back to it: \(focused(hand))")
        hand.press("<S-Tab>")
        try expect(Gtk.focusTakesText(window), "and goes on to the search: \(focused(hand))")
        gtk_widget_grab_focus(row)
        hand.press("j")
        try expect(!Gtk.focusTakesText(window) && !hand.isOn(row), "with vim on j walks the list: \(focused(hand))")
        Preferences.setVimComposer(false)
        defer { Preferences.setVimComposer(true) }
        let walked = hand.focus
        hand.press("j")
        try expect(hand.isOn(walked), "without vim a letter is left to the search: \(focused(hand))")
    }

    /// What has the keyboard, for a claim that did not hold.
    static func focused(_ hand: KeyHand) -> String {
        hand.focus.map { "\(Tip.typeName($0)) “\(Tip.visibleWords(in: $0).prefix(40))”" } ?? "nothing"
    }
}
