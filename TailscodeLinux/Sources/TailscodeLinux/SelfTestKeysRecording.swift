import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// A shortcut is changed with no pointer at hand. What is pressed is written down, Enter adds it, Tab
    /// goes on to the rest of the dialog without being written down itself, which is then worked like any
    /// other, and Escape closes it.
    static func checkAShortcutIsChanged(_ expect: (Bool, String) throws -> Void) throws {
        let id = "chat.new", extra = "ctrl+alt+n"
        let known = ShortcutSet.configDirectoryOverride
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tailscode-keys-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        ShortcutSet.configDirectoryOverride = folder
        let owner = gtk_window_new()!
        defer {
            gtk_window_destroy(ptr(owner))
            ShortcutSet.configDirectoryOverride = known
            try? FileManager.default.removeItem(at: folder)
        }
        let heard = KeyPresses()
        let context = SettingsContext(
            window: Gtk.WeakWidget(owner), onLayoutChanged: {}, onShortcutsChanged: {}, onShowCheatsheet: {}, onOrbChanged: {},
            onUsageKeysChanged: {}, onServersChanged: {}, onOpenUpdates: {}, isPaneShown: { _ in true }, setPaneShown: { _, _ in })
        let hand = try opened { KeyCaptureDialog.present(context: context, id: id) { heard.note("changed") } }
        func has(_ key: String) -> Bool { ShortcutBindings.load().keys(for: id).contains(key) }
        func records() -> Bool { hand.focus.map { gtk_widget_has_css_class($0, "key-capture") != 0 } ?? false }
        func shows(_ words: String) -> Bool { says(words, in: hand.window) }

        try expect(brainPump(1, until: records), "the dialog listens as soon as it is up: \(focused(hand))")
        try expect(worn(hand) == ["Done": cap("escape")], "and says how to leave it: \(worn(hand))")
        hand.press("<C-A-n>")
        try expect(
            records() && worn(hand) == ["Done": cap("escape"), "Add key": cap("enter")],
            "with a key pressed Enter is what adds it: \(worn(hand))")
        hand.press("<CR>")
        try expect(has(extra) && heard["changed"] == 1 && records(), "which it does, and the dialog listens on")
        hand.press("<CR>")
        try expect(!shows("Press the keys you want…") && records(), "with nothing pressed Enter is a key like any other")
        hand.press("<BS>")
        try expect(shows("Press the keys you want…"), "which Backspace takes back")
        hand.press("<Tab>")
        try expect(
            !records() && shows("Press the keys you want…"), "Tab goes on to the dialog's controls: \(focused(hand))")
        hand.press("s")
        let letters = KeyLayer.shared.readout.map(\.words)
        try expect(letters.contains("Done") && !letters.contains("Add key"), "where letters come up as in every window: \(letters)")
        hand.press("<Esc>")
        var way: [String] = []
        for _ in 0..<12 where !records() {
            hand.press("<Tab>")
            way.append(focused(hand))
        }
        try expect(records() && shows("Press the keys you want…"), "and Tab comes round to where the keys are pressed: \(way)")
        hand.press("<S-Tab>")
        try expect(
            hand.focus.flatMap(Tip.text) == "Remove this key", "one back from there is the key that was added: \(focused(hand))")
        hand.press("<Space>")
        try expect(brainPump(1, until: { !has(extra) && records() }), "which Space takes away again: \(focused(hand))")
        hand.press("<Esc>")
        try expect(brainPump(1, until: { !isUp(hand) }), "Escape closes the dialog")
    }

    /// The same for the chord that is taken from the whole machine.
    static func checkTheSummonIsChosen(_ expect: (Bool, String) throws -> Void) throws {
        let known = SummonSettings.chord
        defer { SummonSettings.setChord(known) }
        var hand = try opened { SummonRows.record(parent: nil) }
        hand.press("a")
        try expect(worn(hand) == ["Cancel": cap("escape")], "a plain letter is no chord, and nothing offers to take it: \(worn(hand))")
        hand.press("<Esc>")
        try expect(brainPump(1, until: { !isUp(hand) }) && SummonSettings.chord == known, "Escape leaves everything as it was")
        hand = try opened { SummonRows.record(parent: nil) }
        hand.press("<C-A-j>")
        try expect(
            worn(hand) == ["Cancel": cap("escape"), "Use it": cap("enter")], "one that nothing else wants is Enter's to take: \(worn(hand))")
        hand.press("<Tab>")
        try expect(isUp(hand) && worn(hand)["Use it"] == nil, "until Tab stands on something Enter presses: \(focused(hand))")
        hand.press("<S-Tab><CR>")
        try expect(
            brainPump(1, until: { !isUp(hand) }) && SummonSettings.chord.spec == "ctrl+alt+j",
            "and Enter takes it: \(SummonSettings.chord.spec)")
    }
}
