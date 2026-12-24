import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// The dialogs: what closes one wears Escape and what goes ahead wears its key, each for as long as
    /// that key would press it, and no Escape that only meant to stop typing takes words along.
    static func checkKeysOfDialogs(_ expect: (Bool, String) throws -> Void) throws {
        let caps = Preferences.showsKeys
        KeyLayer.shared.showCaps(true)
        defer { KeyLayer.shared.showCaps(caps) }
        try checkEveryWindowIsDrawn(expect)
        try checkAPrompt(expect)
        try checkAQuestion(expect)
        try checkADesign(expect)
        try checkADesignBoard(expect)
        try checkTheWayAhead(expect)
        try checkAShortcutIsChanged(expect)
        try checkTheSummonIsChosen(expect)
    }

    /// The letters and the controller's ring each take over how a kind of window is drawn, and a second
    /// window of that kind used to make the two call each other and neither the window: it came up as an
    /// empty sheet, and so did the window under it.
    private static func checkEveryWindowIsDrawn(_ expect: (Bool, String) throws -> Void) throws {
        PadDriver.install()
        let windows = ["One", "Two"].map { title in
            let window = gtk_window_new()!
            gtk_window_set_title(ptr(window), title)
            gtk_window_set_child(ptr(window), Gtk.label(title))
            gtk_window_present(ptr(window))
            return window
        }
        defer { windows.forEach { gtk_window_destroy(ptr($0)) } }
        let drawn = brainPump(2, until: { windows.allSatisfy { WindowShot.wording(of: $0).contains("text {") } })
        try expect(drawn, "every window of a kind is drawn with what is in it, not only the first")
    }

    private static func checkAPrompt(_ expect: (Bool, String) throws -> Void) throws {
        let heard = KeyPresses()
        func ask(_ initial: String) throws -> KeyHand {
            try opened {
                Dialogs.prompt(
                    title: "Rename", body: nil, placeholder: "", initial: initial, confirmLabel: "Rename", parent: nil
                ) { heard.note($0) }
            }
        }
        var hand = try ask("old")
        try expect(Gtk.focusTakesText(hand.window), "a prompt is typed in at once")
        try expect(
            worn(hand) == ["Rename": cap("enter")],
            "and shows that Enter goes ahead, not Escape, which would only stop the typing: \(worn(hand))")
        hand.press("<Esc>")
        try expect(
            isUp(hand) && worn(hand) == ["Cancel": cap("escape")],
            "Escape leaves the words first, and then says it closes: \(worn(hand))")
        hand.press("<Esc>")
        try expect(brainPump(1, until: { !isUp(hand) }), "which it does")
        hand = try ask("")
        try expect(
            worn(hand) == ["Rename": cap("enter"), "Cancel": cap("escape")], "with no words to leave it says so at once: \(worn(hand))")
        hand.press("new")
        try expect(worn(hand) == ["Rename": cap("enter")], "until one has been typed: \(worn(hand))")
        hand.press("<CR>")
        try expect(brainPump(1, until: { !isUp(hand) && heard["new"] == 1 }), "and Enter goes ahead with it")
    }

    private static func checkAQuestion(_ expect: (Bool, String) throws -> Void) throws {
        let heard = KeyPresses()
        let hand = try opened {
            Dialogs.confirm(title: "Sure?", body: "It goes.", confirmLabel: "Delete", parent: nil) { heard.note("Delete") }
        }
        try expect(worn(hand) == ["Cancel": cap("escape")], "a question shows the way back alone: \(worn(hand))")
        hand.press("<Esc>")
        try expect(brainPump(1, until: { !isUp(hand) }) && heard["Delete"] == 0, "and Escape takes it")
    }

    private static func checkADesign(_ expect: (Bool, String) throws -> Void) throws {
        let hand = try opened { Dialogs.designPreflight(parent: nil, request: "a page") { _ in } }
        hand.press("<Esc>")
        try expect(isUp(hand), "Escape among a design's words stops the typing")
        let asked = try opened { hand.press("<Esc>") }
        try expect(isUp(hand), "then it asks, for the words left the chat's box for this window")
        asked.press("<Esc>")
        try expect(brainPump(1, until: { !isUp(asked) }) && isUp(hand), "and Escape there keeps them")
        gtk_window_destroy(ptr(hand.window))
    }

    /// Ctrl and Enter press what a window is there for, out of the words of a box that Enter alone
    /// breaks into lines.
    private static func checkTheWayAhead(_ expect: (Bool, String) throws -> Void) throws {
        let heard = KeyPresses()
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 360, 240)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        let words = gtk_text_view_new()!
        gtk_widget_set_vexpand(words, 1)
        let go = Gtk.button("Go", css: []) { heard.note("Go") }
        go.goesAhead()
        for each in [words, go] { gtk_box_append(ptr(column), each) }
        gtk_window_set_child(ptr(window), column)
        defer { gtk_window_destroy(ptr(window)) }
        let hand = try opened { gtk_window_present(ptr(window)) }
        gtk_widget_grab_focus(words)
        hand.press("one<C-CR>")
        try expect(heard["Go"] == 1, "Ctrl and Enter go ahead out of a box of lines")
        try expect(worn(hand) == ["Go": cap("ctrl+enter")], "which the button says: \(worn(hand))")
        gtk_widget_set_sensitive(go, 0)
        hand.press("<C-CR>")
        try expect(heard["Go"] == 1, "and never while it cannot be pressed")
    }

    /// The window something opens, with a hand on it.
    static func opened(_ open: () -> Void) throws -> KeyHand {
        let before = Set(KeyLayer.windows.map { UInt(bitPattern: $0) })
        open()
        func new() -> UnsafeMutablePointer<GtkWidget>? {
            KeyLayer.windows.first { !before.contains(UInt(bitPattern: $0)) && gtk_widget_get_height($0) > 40 }
        }
        _ = brainPump(2, until: { new() != nil })
        guard let window = new() else { throw SelfTestFailure("keys: no window came up") }
        _ = brainPump(0.1)
        return KeyHand(on: window)
    }

    static func isUp(_ hand: KeyHand) -> Bool { KeyLayer.windows.contains(hand.window) }

    static func cap(_ key: String) -> String { SurfaceKey(key)?.chord.shortCap(on: .linux) ?? key }

    /// What each button of a window shows now, by what the button reads.
    static func worn(_ hand: KeyHand) -> [String: String] {
        let caps = KeyLayer.shared.worn(on: hand.window)
        return KeyTarget.tagged(on: hand.window).reduce(into: [:]) { found, tag in
            found[Tip.visibleWords(in: tag.widget)] = caps.first { $0.id == tag.id }?.cap
        }
    }
}
