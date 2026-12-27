import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A hand on a real window: every key goes through the window's own handler, and one it leaves to
/// the focused widget is typed into the box the way GTK would.
private final class KeyboardHand {
    let host: MainWindow
    let window: UnsafeMutablePointer<GtkWidget>
    let pane: ChatPane

    init(host: MainWindow, window: UnsafeMutablePointer<GtkWidget>, pane: ChatPane) {
        self.host = host
        self.window = window
        self.pane = pane
    }

    /// Presses `keys`, written the way vim writes them: `dw`, `<Esc>`, `<C-w>`, `<CR>`.
    func press(_ keys: String) {
        var rest = Substring(keys)
        while let first = rest.first {
            if first == "<", let end = rest.firstIndex(of: ">"), let named = Self.named(rest[rest.index(after: rest.startIndex)..<end]) {
                key(named.keyval, named.state)
                rest = rest[rest.index(after: end)...]
            } else {
                key(gdk_unicode_to_keyval(first.unicodeScalars.first!.value), first.isUppercase ? KeyChord.shiftMask : 0)
                rest = rest.dropFirst()
            }
        }
    }

    private static func named(_ name: Substring) -> (keyval: UInt32, state: UInt32)? {
        if name.hasPrefix("C-"), let letter = name.last?.unicodeScalars.first {
            return (letter.value, KeyChord.controlMask)
        }
        switch name {
        case "Esc": return (Keymap.escape, 0)
        case "CR": return (Keymap.enter, 0)
        case "BS": return (Keymap.backspace, 0)
        case "Up": return (Keymap.up, 0)
        case "Down": return (Keymap.down, 0)
        default: return nil
        }
    }

    private func key(_ keyval: UInt32, _ state: UInt32) {
        guard !host.handleKey(keyval: keyval, state: state, in: window) else { return }
        guard pane.editor.hasKeyboard else { return }
        let buffer = gtk_text_view_get_buffer(ptr(pane.editor.textView))
        if keyval == Keymap.backspace {
            var at = GtkTextIter()
            gtk_text_buffer_get_iter_at_mark(buffer, &at, gtk_text_buffer_get_insert(buffer))
            gtk_text_buffer_backspace(buffer, &at, 1, 1)
        } else if let scalar = Unicode.Scalar(gdk_keyval_to_unicode(keyval)), scalar.value >= 0x20, state & KeyChord.controlMask == 0 {
            gtk_text_buffer_insert_at_cursor(buffer, String(Character(scalar)), -1)
        }
    }
}

extension SelfTest {
    /// Vim in the real window. The engine itself is held to Neovim in Core's own tests, so what is
    /// proved here is everything around it: the words, the caret and the selection the text view
    /// draws, the clipboard, chips and undo, and whose each key is by where the keyboard is.
    static func checkVim() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("vim: \(label)") }
            checks += 1
        }
        guard gtk_init_check() != 0 else { return checks }
        Gtk.installStyle()
        tailscode_set_animations_enabled(0)
        let kept = Preferences.vimComposer
        Preferences.setVimComposer(true)
        defer { Preferences.setVimComposer(kept) }

        let host = MainWindow()
        let tile = TileHost(host: host)
        host.installTiling(tile)
        defer { Seatbelts.shared.onDecision = nil }
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 900, 640)
        gtk_window_set_child(ptr(window), tile.container)
        host.window = window
        gtk_window_present(ptr(window))
        defer {
            host.window = nil
            gtk_window_destroy(ptr(window))
        }
        for pane in tile.orderedPanes { pane.kindOverride = .chat }
        _ = brainPump(4, until: { Int32(tile.canvas.size.width) == 900 })
        guard let pane = tile.orderedPanes.first else { throw SelfTestFailure("vim: no pane") }
        pane.detachStreamForScript()
        pane.clearComposer()
        pane.focusComposer()
        try expect(brainPump(3, until: { pane.editor.hasKeyboard }), "the box takes the keyboard")
        let hand = KeyboardHand(host: host, window: window, pane: pane)
        let editor = pane.editor

        try checkVimBox(editor, hand, expect: expect)
        try checkVimClipboard(pane, hand, expect: expect)
        try checkVimChips(pane, hand, expect: expect)
        try checkVimOwners(host, tile, pane, hand, expect: expect)
        try checkVimQuickAsk(expect: expect)
        return checks
    }

    /// The quick ask's box is the same box over a list instead of a conversation.
    private static func checkVimQuickAsk(expect: (Bool, String) throws -> Void) throws {
        defer {
            QuickAskWindow.open?.close()
            QuickAskPartyDemo.restore()
        }
        guard let ask = QuickAskPartyDemo.present(parent: nil) else { throw SelfTestFailure("vim: no quick ask") }
        ask.write("why now")
        ask.editor.focus()
        try expect(brainPump(3, until: { ask.editor.hasKeyboard }), "the quick ask's box takes the keyboard")
        func press(_ keyval: UInt32, _ state: UInt32 = 0) -> Bool? {
            defer { _ = brainPump(0.05) }
            return ask.vimKey(keyval: keyval, state: state)
        }
        func letter(_ character: Character) -> Bool? { press(character.unicodeScalars.first!.value) }
        try expect(letter("e") == nil, "a letter is left for the box to type")
        try expect(press(Keymap.escape) == true && ask.editor.vim.mode == .normal, "Esc makes letters commands")
        try expect(letter("K") == true && ask.editor.text == "why now", "one that means nothing is dropped")
        _ = brainPump(0.4)
        try expect(
            letter("j") == true && brainPump(1, until: { ask.menuCursor.index == 0 }),
            "j goes down the list under one row of words: \(String(describing: ask.menuCursor.index)) of \(ask.menuItems.count)")
        try expect(
            letter("k") == true && brainPump(1, until: { ask.menuCursor.index == nil }), "and k back up to the words")
        ask.clearSelection()
        try expect(letter("0") == true && letter("D") == true && ask.editor.text.isEmpty, "D empties the line")
        try expect(letter("u") == true && ask.editor.text == "why now", "and u brings it back")
        try expect(press(0x77, KeyChord.controlMask) == nil, "a chord is still the window's")
        try expect(press(Keymap.escape) == true, "Esc from normal mode is taken")
        try expect(brainPump(1, until: { QuickAskWindow.open == nil }), "and closes the window")
    }

    /// What the text view shows for what vim did.
    private static func checkVimBox(
        _ editor: PromptEditor, _ hand: KeyboardHand, expect: (Bool, String) throws -> Void
    ) throws {
        func fill(_ words: String) { fillVim(editor, words) }
        var rect = GdkRectangle()
        func block() -> Bool { tailscode_prompt_view_caret_rect(editor.textView, &rect) != 0 }

        hand.press("hello world")
        try expect(editor.text == "hello world" && editor.vim.mode == .insert, "letters type: \(editor.text)")
        try expect(!block(), "with GTK's own beam")
        hand.press("<Esc>")
        try expect(editor.vim.mode == .normal && editor.caret == 10, "Esc stands on the last letter: \(editor.caret)")
        _ = brainPump(0.1)
        try expect(block() && rect.width > 3, "and a block is drawn on it: \(rect)")
        hand.press("hhq")
        try expect(editor.text == "hello world", "no key types itself: \(editor.text)")
        hand.press("<Esc>")

        fill("hello world")
        hand.press("dw")
        try expect(editor.text == "world" && editor.caret == 0, "dw: \(editor.text)")
        hand.press("u")
        try expect(editor.text == "hello world", "u takes it back: \(editor.text)")
        hand.press("<C-r>")
        try expect(editor.text == "world", "ctrl+r does it again: \(editor.text)")

        fill("one two")
        try expect(block(), "a block is drawn before anything is selected")
        let first = rect.x
        hand.press("vl")
        var start = GtkTextIter()
        var end = GtkTextIter()
        let buffer = gtk_text_view_get_buffer(ptr(editor.textView))
        let selected = gtk_text_buffer_get_selection_bounds(buffer, &start, &end) != 0
        try expect(
            selected && gtk_text_iter_get_offset(&start) == 0 && gtk_text_iter_get_offset(&end) == 2,
            "v l lights two letters and not three: \(gtk_text_iter_get_offset(&start))–\(gtk_text_iter_get_offset(&end))")
        _ = brainPump(0.1)
        try expect(block() && rect.x > first, "and the caret still shows where the hand is: \(rect.x) after \(first)")
        hand.press("d")
        try expect(editor.text == "e two", "d takes the two: \(editor.text)")

        fill("one two three")
        gtk_text_buffer_get_iter_at_offset(buffer, &start, 4)
        gtk_text_buffer_place_cursor(buffer, &start)
        _ = brainPump(0.1)
        try expect(
            block() && rect.x > first && editor.vim.document.cursor == 4, "a press takes the block with it: \(rect.x)")
        gtk_text_buffer_get_iter_at_offset(buffer, &start, 4)
        gtk_text_buffer_get_iter_at_offset(buffer, &end, 7)
        gtk_text_buffer_select_range(buffer, &end, &start)
        try expect(
            editor.vim.mode == .visual && editor.vim.selection == 4..<7,
            "a drag is a selection of vim's: \(String(describing: editor.vim.selection))")
        hand.press("d")
        try expect(editor.text == "one  three", "which the next key works on: \(editor.text)")

        fill("👩🏽‍🚀 go")
        hand.press("x")
        try expect(editor.text == " go", "x takes a whole emoji: \(editor.text.debugDescription)")
        hand.press("u$")
        try expect(
            editor.text == "👩🏽‍🚀 go" && editor.caret == 3 && editor.cursor == 6,
            "and the caret past one is where vim says: \(editor.caret) \(editor.cursor)")

        let long = String(repeating: "word ", count: 60).trimmingCharacters(in: .whitespaces)
        fill(long)
        _ = brainPump(0.3)
        hand.press("j")
        try expect(editor.caret > 20 && editor.caret < 200, "j goes down one drawn row of a wrapped line: \(editor.caret)")
        hand.press("k")
        try expect(editor.caret == 0, "and k comes back: \(editor.caret)")

        fill("one two")
        hand.press("2d")
        try expect(editor.vim.pending == "2d", "a half-typed command says so: \(editor.vim.pending)")
        hand.press("<Esc>")
        try expect(editor.vim.pending.isEmpty && editor.vim.mode == .normal, "and Esc drops it")
    }

    /// The box holding `words` with the keyboard in it and vim standing on the first letter.
    private static func fillVim(_ editor: PromptEditor, _ words: String) {
        editor.setText(words)
        editor.vim.reset(to: words, cursor: 0, mode: .normal)
        editor.showVim()
        editor.focus()
        _ = brainPump(1, until: { editor.hasKeyboard })
        editor.refreshMode()
        _ = brainPump(0.05)
    }

    private static func checkVimClipboard(
        _ pane: ChatPane, _ hand: KeyboardHand, expect: (Bool, String) throws -> Void
    ) throws {
        let editor = pane.editor
        fillVim(editor, "alpha\nbeta")
        hand.press("yy")
        let held = tailscode_clipboard_own_text().map { text -> String in
            defer { g_free(text) }
            return String(cString: text)
        }
        try expect(held == "alpha\n", "yy puts the line on the clipboard: \(held.debugDescription)")
        hand.press("p")
        try expect(editor.text == "alpha\nalpha\nbeta", "p puts it under: \(editor.text.debugDescription)")
        Gtk.copyToClipboard("from elsewhere ")
        hand.press("P")
        _ = brainPump(0.6, until: { editor.heldKeys.isEmpty })
        try expect(
            editor.text.contains("from elsewhere alpha\nbeta"), "P reads what was copied since: \(editor.text.debugDescription)")

        fillVim(editor, "one two")
        pane.insertAtCaret("zero ")
        try expect(editor.text == "zero one two", "a paste lands at the caret: \(editor.text)")
        hand.press("u")
        try expect(editor.text == "one two", "and u takes it back whole: \(editor.text)")
    }

    private static func checkVimChips(
        _ pane: ChatPane, _ hand: KeyboardHand, expect: (Bool, String) throws -> Void
    ) throws {
        let editor = pane.editor
        pane.clearComposer()
        pane.focusComposer()
        hand.press("ask  about it")
        editor.placeCaret(at: 4)
        let chip = PeerChip(name: "Sonnet", model: "sonnet", label: "Sonnet 5.6",
            server: PeerServerRef(id: "vim-test", name: "vim", address: nil))
        pane.peerBox.insert(chip, replacing: nil)
        guard let mark = pane.peerBox.ordered(in: editor.text).first?.mark, let widget = pane.peerBox.widget(for: mark)
        else { throw SelfTestFailure("vim: no chip in the box") }
        hand.press("<Esc>$daw")
        try expect(
            pane.peerBox.widget(for: mark) == widget,
            "an edit elsewhere leaves a model's chip the widget it was: \(editor.text.debugDescription)")
        hand.press("yyp")
        try expect(
            pane.peerBox.widget(for: mark) != nil && pane.peerBox.ordered(in: editor.text).count == 1
                && editor.text.filter { $0 == mark }.count == 1,
            "a line put again keeps one of its chip: \(editor.text.debugDescription)")
        let doubled = editor.text
        hand.press("u")
        try expect(editor.text != doubled, "and one u goes back past it: \(editor.text.debugDescription)")
        hand.press("dd")
        try expect(pane.peerBox.isEmpty, "a deleted line takes its chip: \(editor.text.debugDescription)")
        hand.press("u")
        _ = brainPump(0.1)
        try expect(
            pane.peerBox.ordered(in: editor.text).map(\.chip.label) == [chip.label],
            "and u brings the chip home: \(editor.text.debugDescription)")
        hand.press("<Esc>")
        pane.clearComposer()
        try checkChipMenu(pane, expect: expect)
    }

    /// A chip's menu hangs from the box: it is drawn, and a chip that goes while it is open takes the
    /// menu with it and nothing else.
    private static func checkChipMenu(_ pane: ChatPane, expect: (Bool, String) throws -> Void) throws {
        let chat = PeerChip(
            name: "Film the launch clip", model: "sonnet", label: "Sonnet",
            server: PeerServerRef(id: "vim-test", name: "vim", address: nil),
            chat: PeerChatRef(sessionID: "vim-film", title: "Film the launch clip"))
        pane.peerBox.insert(chat, replacing: nil)
        _ = brainPump(0.2)
        guard let mark = pane.peerBox.ordered(in: pane.editor.text).first?.mark else {
            throw SelfTestFailure("vim: no chat's chip in the box")
        }
        pane.openPeerChipMenu(mark)
        _ = brainPump(0.4)
        try expect(PeerChipMenu.subject == chat && PeerChipMenu.isDrawn, "a chat's chip opens its menu")
        pane.peerBox.remove(mark)
        _ = brainPump(1, until: { PeerChipMenu.subject == nil })
        try expect(PeerChipMenu.subject == nil, "a chip that goes takes its open menu with it")
        pane.clearComposer()
        _ = brainPump(0.2)
    }

    /// Whose each key is: vim's while the box has the keyboard, the app's once it has let go.
    private static func checkVimOwners(
        _ host: MainWindow, _ tile: TileHost, _ pane: ChatPane, _ hand: KeyboardHand,
        expect: (Bool, String) throws -> Void
    ) throws {
        let editor = pane.editor
        pane.focusComposer()
        _ = brainPump(1, until: { editor.hasKeyboard })
        hand.press("draft<Esc>")
        try expect(editor.hasKeyboard && editor.vim.mode == .normal, "Esc over words stays in the box for commands")
        try expect(host.pendingChords.isEmpty, "with nothing half pressed")
        hand.press("<C-w>")
        try expect(host.pendingChords.count == 1, "ctrl+w is the app's from normal mode")
        hand.press("v")
        _ = brainPump(0.3)
        try expect(tile.orderedPanes.count == 2 && editor.vim.mode == .normal, "and its v splits, it does not select")
        host.splitHost.closeActive()
        _ = brainPump(0.3)
        tile.focus(pane, grabKeyboard: false)
        pane.focusComposer()
        _ = brainPump(1, until: { editor.hasKeyboard })

        hand.press("?")
        try expect(host.keySheet.isUp, "? opens the sheet of keys")
        hand.press("?")
        _ = brainPump(0.2)
        try expect(!host.keySheet.isUp && editor.hasKeyboard, "and closes it, and the box has the keyboard again")

        hand.press("<Esc>")
        try expect(!editor.hasKeyboard && editor.text == "draft", "Esc again gives the keys back and keeps the draft")
        try expect(String(cString: gtk_label_get_text(op(pane.vimBadge))) == Localized.text("KEYS"), "which the badge says")
        hand.press("jk")
        try expect(editor.text == "draft" && !editor.hasKeyboard, "the app's letters never type")
        hand.press("A!")
        _ = brainPump(0.3, until: { editor.hasKeyboard })
        try expect(editor.text == "draft!" && editor.vim.mode == .insert, "A writes at the end: \(editor.text)")
        hand.press("<Esc><Esc>")
        hand.press("o")
        try expect(editor.hasKeyboard && editor.text == "draft!\n", "o opens a line: \(editor.text.debugDescription)")
        hand.press("<Esc>ggdG")
        try expect(editor.text.isEmpty && editor.hasKeyboard, "a box vim emptied keeps the keyboard")
        hand.press("u")
        try expect(editor.text.hasPrefix("draft!"), "so u can bring the words back: \(editor.text.debugDescription)")
        hand.press("<Esc>")
        pane.clearComposer()
        pane.focusComposer()
        _ = brainPump(1, until: { editor.hasKeyboard })
        hand.press("<Esc>")
        try expect(!editor.hasKeyboard, "one Esc leaves an empty box")

        Preferences.setVimComposer(false)
        editor.applyPreferences()
        pane.updateVimBadge()
        pane.focusComposer()
        _ = brainPump(1, until: { editor.hasKeyboard })
        hand.press("dw")
        try expect(
            editor.text == "dw" && gtk_widget_get_visible(pane.vimBadge) == 0, "with vim off letters only type: \(editor.text)")
        hand.press("<Esc>")
        try expect(!editor.hasKeyboard, "and Esc leaves in one press")
        Preferences.setVimComposer(true)
        pane.clearComposer()
    }
}
