import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// What a new chat was asked for in a check, whose starts all fail.
private final class FailedStarts: @unchecked Sendable {
    var folders: [String?] = []
}

extension SelfTest {
    /// A chat that could not be started, worked by key: the field gives up its letters, Enter takes the
    /// remedy the card names, letters reach its buttons, and Escape goes back to the question before it
    /// closes anything.
    static func checkAFailedChatByKey(_ expect: (Bool, String) throws -> Void) throws {
        let starts = FailedStarts()
        let failure = NewChatFailure(
            symbol: "bolt.slash", glyph: "⚡", title: "The server did not answer", detail: "It may be asleep.", fix: .retry,
            actionTitle: "Try again")
        NewChatWindow.present(
            servers: [NewChatServer(profileID: "keys-a", name: "arch", backend: .claudeCode, address: "http://127.0.0.1:9", canBrowse: false)],
            profiles: [], entries: [], preferredServer: "keys-a", parent: nil, onBrowse: { _, _, _ in }
        ) { _, folder, done in
            starts.folders.append(folder)
            done(failure)
        }
        guard let shown = NewChatWindow.open else { return try expect(false, "a new chat's window opens") }
        let window = shown.window
        let hand = KeyHand(on: window)
        defer {
            if NewChatWindow.open === shown {
                NewChatWindow.open = nil
                gtk_window_destroy(ptr(window))
            }
        }
        func failed(_ times: Int) -> Bool {
            brainPump(2, until: { starts.folders.count == times && says(failure.title, in: window) })
        }
        try expect(brainPump(2, until: { Gtk.focusTakesText(window) }), "a new chat asks for a folder at once")
        hand.press("~/work<CR>")
        try expect(failed(1), "Enter starts it, and says why it could not: \(starts.folders)")
        try expect(!Gtk.focusTakesText(window), "the field has let go of the letters")
        hand.press("<CR>")
        try expect(failed(2) && starts.folders[1] == starts.folders[0], "Enter takes the card's own remedy: \(starts.folders)")
        hand.press("<C-S-s>")
        let marks = KeyLayer.shared.readout.map(\.words)
        try expect(marks.contains("Try again") && marks.contains(Localized.text("Back")), "both of its buttons have letters: \(marks)")
        hand.press("<Esc>")
        try expect(hand.choose("Try again") && failed(3), "and they press them: \(starts.folders.count)")
        hand.press("<Esc>")
        try expect(
            brainPump(2, until: { !says(failure.title, in: window) && Gtk.focusTakesText(window) })
                && NewChatWindow.open === shown,
            "Escape goes back to the question, with the letters in its field again")
        hand.press("<Esc><Esc>")
        try expect(brainPump(2, until: { NewChatWindow.open == nil }), "and from there out of the window")
    }

    /// Whether a label in sight under `widget` reads `words`.
    static func says(_ words: String, in widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard gtk_widget_get_mapped(widget) != 0 else { return false }
        let instance = UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GTypeInstance.self)
        if g_type_check_instance_is_a(instance, gtk_label_get_type()) != 0,
            gtk_label_get_text(op(widget)).map({ String(cString: $0) }) == words
        {
            return true
        }
        var child = gtk_widget_get_first_child(widget)
        while let current = child {
            if says(words, in: current) { return true }
            child = gtk_widget_get_next_sibling(current)
        }
        return false
    }
}
