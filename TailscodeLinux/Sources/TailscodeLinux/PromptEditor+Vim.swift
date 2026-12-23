import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Vim in the prompt box: the keys it is handed, the clipboard it reads and fills, and the caret
/// and the selection the text view draws for it.
extension PromptEditor {
    var hasVim: Bool { Preferences.vimComposer }

    var hasKeyboard: Bool { gtk_widget_has_focus(textView) != 0 }

    /// The caret counted in characters, the way vim and the drafts count them. GTK counts Unicode
    /// scalars, which is more of them as soon as there is an emoji with a skin tone in the draft.
    var caret: Int { Self.characters(before: cursor, in: text) }

    static func characters(before scalars: Int, in text: String) -> Int {
        isPlain(text) ? min(scalars, text.utf8.count) : String(text.unicodeScalars.prefix(scalars)).count
    }

    static func scalars(before characters: Int, in text: String) -> Int {
        isPlain(text) ? min(characters, text.utf8.count) : text.prefix(characters).unicodeScalars.count
    }

    /// Whether every character is one scalar and one byte, which nearly every draft is, so nothing
    /// has to be walked to turn one count into the other.
    private static func isPlain(_ text: String) -> Bool {
        text.utf8.allSatisfy { $0 < 0x80 && $0 != 0x0D }
    }

    func wireVim() {
        vim.drawnLine = { [weak self] offset, rows, aim in self?.drawnRow(from: offset, rows: rows, aim: aim) }
        Gtk.onNotify(UnsafeMutableRawPointer(textView), property: "has-focus") { [weak self] in
            guard let self else { return }
            if self.hasKeyboard { self.showKeyHint(nil) }
            self.showCaret()
            self.onKeyboardMoved?()
        }
        Gtk.onPressCapture(textView) { [weak self] _, _ in
            guard let self else { return }
            guard self.hasKeyboard else { return self.typeFromPointer() }
            if self.hasVim { self.vim.awaitPointer(text: self.text, cursor: self.caret) }
        }
        let buffer = UnsafeMutableRawPointer(gtk_text_view_get_buffer(ptr(textView))!)
        for moved in ["cursor-position", "has-selection"] {
            Gtk.onNotify(buffer, property: moved) { [weak self] in self?.followPointer() }
        }
    }

    /// The caret or the selection went somewhere vim did not put it, which a pointer did.
    private func followPointer() {
        guard hasVim, !showingVim, !vim.mode.types else { return }
        let words = text
        let selected = selectedScalars.map { span in
            Self.characters(before: span.lowerBound, in: words)..<Self.characters(before: span.upperBound, in: words)
        }
        let before = (vim.document.cursor, vim.selection, vim.pending)
        vim.followPointer(text: words, cursor: caret, selected: selected)
        guard before != (vim.document.cursor, vim.selection, vim.pending) else { return }
        onVim?(.handled)
    }

    private var selectedScalars: Range<Int>? {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        var start = GtkTextIter()
        var end = GtkTextIter()
        guard gtk_text_buffer_get_selection_bounds(buffer, &start, &end) != 0 else { return nil }
        return Int(gtk_text_iter_get_offset(&start))..<Int(gtk_text_iter_get_offset(&end))
    }

    private func drawnRow(from offset: Int, rows: Int, aim: Double?) -> (offset: Int, aim: Double)? {
        let words = text
        var aimed = 0.0
        let landed = tailscode_prompt_view_row(
            textView, Int32(Self.scalars(before: offset, in: words)), Int32(rows), aim ?? -1, &aimed)
        return landed < 0 ? nil : (Self.characters(before: Int(landed), in: words), aimed)
    }

    /// The key as vim names it and whose it is, while this box has the keyboard.
    func route(
        keyval: UInt32, state: UInt32, keys: ShortcutSet, pending: [KeyChord]
    ) -> (key: VimKey, route: VimRoute) {
        let key = Self.vimKey(keyval: keyval, state: state)
        guard heldKeys.isEmpty else { return (key, .vim) }
        let chord = KeyChord.canonical(keyval: keyval, state: state)
        return (key, vim.route(key, chord: chord, keys: keys, pending: pending))
    }

    static func vimKey(keyval: UInt32, state: UInt32) -> VimKey {
        let written = Unicode.Scalar(gdk_keyval_to_unicode(keyval)).flatMap { $0.value == 0 ? nil : Character($0) }
        return VimKey(keyval: keyval, control: state & Keymap.control != 0, character: written)
    }

    /// Hands vim a key and shows what it made of it. False leaves the key to the text view, which
    /// types it. Another app's clipboard is only read when a key wants it, and that takes a moment,
    /// so the keys pressed meanwhile wait their turn.
    func press(_ key: VimKey) -> Bool {
        guard heldKeys.isEmpty else {
            heldKeys.append(key)
            return true
        }
        guard vim.readsClipboard(key) else { return play(key) }
        if Gtk.clipboardHoldsThings, let attach = onPasteThings {
            if vim.awaitsMore { _ = play(VimKey(isEscape: true)) }
            attach()
            return true
        }
        if let own = tailscode_clipboard_own_text() {
            offer(String(cString: own))
            g_free(own)
            return play(key)
        }
        heldKeys = [key]
        readForHeldKeys()
        return true
    }

    private func offer(_ words: String?) {
        vim.offerClipboard(words == copied?.outside ? copied?.inside : words)
    }

    /// How long a key waits for a clipboard that does not answer before it goes on with what vim
    /// last took itself.
    private static let clipboardPatience: UInt32 = 400

    private func readForHeldKeys() {
        clipboardAsked += 1
        let asked = clipboardAsked
        Gtk.readClipboardText { words in
            Gtk.onMain { [weak self] in self?.releaseHeldKeys(asked, words: words) }
        }
        Gtk.after(Self.clipboardPatience) { [weak self] in
            Gtk.onMain { [weak self] in self?.releaseHeldKeys(asked, words: nil) }
        }
    }

    private func releaseHeldKeys(_ asked: Int, words: String?) {
        guard asked == clipboardAsked, !heldKeys.isEmpty else { return }
        clipboardAsked += 1
        offer(words)
        var keys = heldKeys
        heldKeys = []
        if let words, !vim.mode.isVisual, onLongPaste?(words) == true {
            keys.removeFirst()
            if vim.awaitsMore { _ = play(VimKey(isEscape: true)) }
        }
        for (index, key) in keys.enumerated() {
            if index > 0, vim.readsClipboard(key) {
                heldKeys = Array(keys[index...])
                return readForHeldKeys()
            }
            if !play(key) { typeHeld(key) }
        }
    }

    /// A key that waited behind a paste and turned out to be typing: the text view never saw it, so
    /// it is written here.
    private func typeHeld(_ key: VimKey) {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        if key.isBackspace {
            var at = GtkTextIter()
            gtk_text_buffer_get_iter_at_mark(buffer, &at, gtk_text_buffer_get_insert(buffer))
            gtk_text_buffer_backspace(buffer, &at, 1, 1)
        } else if let written = key.isEnter ? "\n" : key.control ? nil : key.character.map(String.init) {
            gtk_text_buffer_insert_at_cursor(buffer, written, -1)
        }
    }

    /// Puts what the clipboard was just said to hold in place of the selection, and keeps it.
    func playPaste() -> Bool { play(VimKey(character: "P")) }

    private func play(_ key: VimKey) -> Bool {
        let outcome = vim.handle(key, text: text, cursor: caret)
        if let taken = vim.copied {
            let outside = wordsForClipboard?(taken) ?? taken
            copied = (outside, taken)
            Gtk.copyToClipboard(outside)
        }
        if outcome == .handled { showVim() }
        refreshMode()
        onVim?(outcome)
        return outcome != .passThrough
    }

    /// Goes from the app's keys into the box the way `key` says: `i` where the caret was, `a` past
    /// it, `A` at the line's end, `o` on a line of its own.
    func enter(with key: VimKey) {
        focus()
        guard hasVim else { return }
        if vim.mode.isVisual || vim.awaitsMore { _ = play(VimKey(isEscape: true)) }
        if vim.mode.types {
            guard key.character != "i" else { return refreshMode() }
            _ = vim.handle(VimKey(isEscape: true), text: text, cursor: caret)
        }
        _ = play(key)
    }

    /// A press that brings the keyboard to the box is a hand about to type, whatever mode the box
    /// was left in. A press in a box being commanded only moves the caret.
    private func typeFromPointer() {
        guard hasVim, !vim.mode.types else { return }
        if vim.mode.isVisual || vim.awaitsMore { _ = play(VimKey(isEscape: true)) }
        _ = play(VimKey(character: "i"))
    }

    /// Tells vim about an edit it did not make, which `u` can then take back as one step.
    func tellVim() {
        guard !showingVim else { return }
        vim.syncFromEditor(text: text, cursor: caret)
        refreshMode()
    }

    /// The box may hold a little less than vim wrote, a chip's second copy being dropped. That is
    /// then what the command did.
    private func keepWhatTheBoxMade(of written: VimDocument) {
        let held = text
        guard held != written.text else { return }
        var left = held[...]
        var caret = 0
        for character in written.text.prefix(written.cursor) where left.first == character {
            left.removeFirst()
            caret += 1
        }
        vim.amendFromEditor(text: held, cursor: caret)
    }

    /// Brings the box to what vim holds: its words, its caret and what it has selected.
    func showVim() {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        showingVim = true
        defer { showingVim = false }
        rewrite(to: vim.document.text)
        keepWhatTheBoxMade(of: vim.document)
        let document = vim.document
        var caret = iter(at: document.cursor, in: document.text)
        if let selection = vim.selection, !selection.isEmpty {
            var start = iter(at: selection.lowerBound, in: document.text)
            var end = iter(at: selection.upperBound, in: document.text)
            let isBackwards = document.cursor - selection.lowerBound < selection.upperBound - document.cursor
            if isBackwards {
                gtk_text_buffer_select_range(buffer, &start, &end)
            } else {
                gtk_text_buffer_select_range(buffer, &end, &start)
            }
        } else {
            gtk_text_buffer_place_cursor(buffer, &caret)
        }
        let mark = gtk_text_buffer_get_mark(buffer, Self.caretMark)
        if let mark {
            gtk_text_buffer_move_mark(buffer, mark, &caret)
        } else {
            gtk_text_buffer_create_mark(buffer, Self.caretMark, &caret, 1)
        }
        gtk_text_view_scroll_mark_onscreen(ptr(textView), gtk_text_buffer_get_mark(buffer, Self.caretMark))
    }

    private static let caretMark = "vim-caret"

    private func iter(at character: Int, in text: String) -> GtkTextIter {
        var iter = GtkTextIter()
        gtk_text_buffer_get_iter_at_offset(
            gtk_text_view_get_buffer(ptr(textView)), &iter, Int32(Self.scalars(before: character, in: text)))
        return iter
    }

    /// Brings the buffer to `wanted` by writing only what differs, so a model's chip elsewhere in
    /// the draft stays the widget it is and the rest of the words are not laid out again.
    private func rewrite(to wanted: String) {
        let held = text
        guard held != wanted else { return }
        let old = Array(held.unicodeScalars)
        let new = Array(wanted.unicodeScalars)
        let shorter = min(old.count, new.count)
        var head = 0
        while head < shorter, old[head] == new[head] { head += 1 }
        var tail = 0
        while tail < shorter - head, old[old.count - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        var start = GtkTextIter()
        var end = GtkTextIter()
        gtk_text_buffer_get_iter_at_offset(buffer, &start, Int32(head))
        gtk_text_buffer_get_iter_at_offset(buffer, &end, Int32(old.count - tail))
        editing {
            gtk_text_buffer_begin_user_action(buffer)
            if head < old.count - tail { gtk_text_buffer_delete(buffer, &start, &end) }
            if head < new.count - tail {
                var written = String.UnicodeScalarView()
                written.append(contentsOf: new[head..<(new.count - tail)])
                gtk_text_buffer_insert(buffer, &start, String(written), -1)
            }
            gtk_text_buffer_end_user_action(buffer)
        }
    }

    /// Draws the caret the mode asks for: vim's block or underline on the character it stands on,
    /// or GTK's own beam while letters type.
    func showCaret() {
        let caret = hasVim ? vim.caret : .beam
        let palette = MatrixTheme.palette
        var fill = Self.color(vim.mode.isVisual ? palette.info : palette.accent)
        var ink = Self.color(palette.onAccent)
        let shape = caret == .beam ? TAILSCODE_CARET_BEAM : caret == .block ? TAILSCODE_CARET_BLOCK : TAILSCODE_CARET_UNDERLINE
        let place = caret == .beam ? 0 : Self.scalars(before: vim.document.cursor, in: vim.document.text)
        tailscode_prompt_view_set_caret(textView, shape, Int32(place), &fill, &ink)
    }

    private static func color(_ hex: String) -> GdkRGBA {
        let ink = PartyInk(hex: hex)
        return GdkRGBA(red: Float(ink.red), green: Float(ink.green), blue: Float(ink.blue), alpha: 1)
    }
}
