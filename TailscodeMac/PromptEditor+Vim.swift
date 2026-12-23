import AppKit
import TailscodeCore

/// Vim in the prompt box: the keys it is handed, the clipboard it reads and fills, and the caret
/// and the selection the text view draws for it. AppKit counts a draft in UTF-16 units and vim in
/// characters, which part as soon as there is an emoji in it.
extension PromptEditor {
    static var vimPreferred: Bool { UserDefaults.standard.bool(forKey: "tailscode.vimComposer") }

    var hasVim: Bool { Self.vimPreferred }

    /// The caret counted in characters, the way vim and the drafts count them.
    var caret: Int { Self.characters(before: textView.selectedRange().location, in: textView.string) }

    /// The draft as vim holds it, each model's chip a letter of its own.
    var vimText: String {
        let placed = placedChips
        guard !placed.isEmpty else {
            var words = textView.string
            words.makeContiguousUTF8()
            return words
        }
        let words = NSMutableString(string: textView.string)
        for (location, chip) in placed {
            words.replaceCharacters(in: NSRange(location: location, length: 1), with: chipLetters.letter(for: chip))
        }
        return words as String
    }

    static func characters(before units: Int, in text: String) -> Int {
        guard !isPlain(text) else { return min(units, text.utf8.count) }
        let end = text.utf16.index(text.startIndex, offsetBy: units, limitedBy: text.endIndex) ?? text.endIndex
        return text[..<end].count
    }

    static func units(before characters: Int, in text: String) -> Int {
        isPlain(text) ? min(characters, text.utf8.count) : text.prefix(characters).utf16.count
    }

    /// Whether every character is one unit and one byte, which nearly every draft is, so nothing has
    /// to be walked to turn one count into the other.
    private static func isPlain(_ text: String) -> Bool {
        text.utf8.allSatisfy { $0 < 0x80 && $0 != 0x0D }
    }

    func wireVim() {
        textView.addSubview(caretView)
        vim.drawnLine = { [weak self] offset, rows, aim in
            MainActor.assumeIsolated { self?.drawnRow(from: offset, rows: rows, aim: aim) }
        }
    }

    private func drawnRow(from offset: Int, rows: Int, aim: Double?) -> (offset: Int, aim: Double)? {
        let words = vim.document.text
        guard let drawn = DrawnRows(textView),
            let landed = drawn.step(from: Self.units(before: offset, in: words), by: rows, aim: aim.map { CGFloat($0) })
        else { return nil }
        return (Self.characters(before: wholeCharacter(at: landed.place).location, in: words), Double(landed.aim))
    }

    /// The character that covers a place, all the units it is made of.
    private func wholeCharacter(at place: Int) -> NSRange {
        let words = textView.string as NSString
        return place < words.length ? words.rangeOfComposedCharacterSequence(at: place) : NSRange(location: words.length, length: 0)
    }

    /// The key as vim names it and whose it is, while this box has the keyboard. Option writes the
    /// signs many keyboards have no key of their own for, so an Option chord the app has no use for
    /// is the sign it writes.
    func route(_ event: NSEvent, keys: ShortcutSet, pending: [KeyChord]) -> (key: VimKey, route: VimRoute) {
        let chord = MacKeys.chord(for: event)
        if !vim.mode.types || vim.awaitsMore, let sign = MacKeys.writtenChord(for: event), let chord,
            keys.resolve(chord, context: .normal, pending: pending, awaitingApproval: false) == .unbound
        {
            let key = VimKey(character: MacKeys.written(by: event))
            return (key, vim.route(key, chord: sign, keys: keys, pending: pending))
        }
        let key = MacKeys.vimKey(for: event, readsText: vim.readsText)
        return (key, vim.route(key, chord: chord, keys: keys, pending: pending))
    }

    /// Hands vim a key and shows what it made of it. False leaves the key to the text view, which
    /// types it.
    func press(_ key: VimKey) -> Bool {
        guard vim.readsClipboard(key), !offerOwnCopy() else { return play(key) }
        if !vim.mode.isVisual, onPaste?() == true {
            if vim.awaitsMore { _ = play(VimKey(isEscape: true)) }
            return true
        }
        vim.offerClipboard(NSPasteboard.general.string(forType: .string))
        return play(key)
    }

    /// What vim put on the clipboard itself is given back as it was, its chips still chips, as long as
    /// nothing else has been copied since.
    private func offerOwnCopy() -> Bool {
        guard let copied, copied.change == NSPasteboard.general.changeCount else { return false }
        vim.offerClipboard(copied.words)
        return true
    }

    /// A paste asked for by the menu or ⌘V. Over a selection of vim's it is vim's to make, because it
    /// knows whether whole lines go.
    func takesPaste() -> Bool {
        if onPaste?() == true { return true }
        guard hasVim, vim.mode.isVisual else { return false }
        if !offerOwnCopy() { vim.offerClipboard(NSPasteboard.general.string(forType: .string)) }
        return play(VimKey(character: "P"))
    }

    /// Puts words in place of what vim has selected, and says whether it had anything selected.
    func putOverSelection(_ words: String) -> Bool {
        guard hasVim, vim.mode.isVisual else { return false }
        vim.offerClipboard(words)
        return play(VimKey(character: "P"))
    }

    /// Starts vim on what the box holds now, typing, with nothing of what it held before to go back
    /// to: a draft restored, a message sent, a command picked.
    func restartVim() {
        chipLetters.forget()
        vim.reset(to: vimText, cursor: caret, mode: .insert)
        refreshMode()
    }

    private func play(_ key: VimKey) -> Bool {
        let outcome = vim.handle(key, text: vimText, cursor: caret)
        if let taken = vim.copied {
            RowKit.copyToClipboard(chipLetters.spelledOut(taken))
            copied = (NSPasteboard.general.changeCount, taken)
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
            _ = vim.handle(VimKey(isEscape: true), text: vimText, cursor: caret)
        }
        _ = play(key)
    }

    /// A press that brings the keyboard to the box is a hand about to type, whatever mode the box was
    /// left in; one in a box being commanded only moves the caret. Focus the keyboard gave without a
    /// press, by Tab or a chord, keeps the mode it had.
    func pointerFocused(vimEnabled: Bool = PromptEditor.vimPreferred) {
        guard vimEnabled, !vim.mode.types else { return }
        if vim.mode.isVisual || vim.awaitsMore { _ = play(VimKey(isEscape: true)) }
        _ = play(VimKey(character: "i"))
    }

    /// The caret or the selection went somewhere vim did not put it, which a pointer did.
    func followPointer() {
        guard hasVim, !showingVim, !isTakingBack, !vim.mode.types else { return }
        let words = vimText
        let range = textView.selectedRange()
        let isBackwards = dragStart.map { NSMaxRange(range) <= $0 } ?? false
        let span = Self.characters(before: range.location, in: words)..<Self.characters(before: NSMaxRange(range), in: words)
        let before = (vim.document.cursor, vim.selection, vim.pending)
        vim.followPointer(
            text: words, cursor: isBackwards ? span.lowerBound : span.upperBound, selected: span.isEmpty ? nil : span)
        guard before != (vim.document.cursor, vim.selection, vim.pending) else { return showCaret() }
        refreshMode()
        onVim?(.handled)
    }

    /// Tells vim about an edit it did not make, which `u` can then take back as one step.
    func tellVim() {
        guard hasVim, !showingVim else { return }
        vim.syncFromEditor(text: vimText, cursor: caret)
        refreshMode()
    }

    /// Words that changed under vim while letters are commands. While they type vim reads them itself
    /// when the typing ends, and a take tells it once, when it lands. ⌘Z selects what it brought back,
    /// which is no selection of vim's, so the box is shown as vim has it once that is over.
    func hearOutsideEdit() {
        guard hasVim, !showingVim, !dictating, !vim.mode.types else { return }
        guard isTakingBack else { return tellVim() }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hasVim, !self.vim.mode.types else { return }
            self.tellVim()
            self.showVim()
        }
    }

    private var isTakingBack: Bool {
        textView.undoManager.map { $0.isUndoing || $0.isRedoing } ?? false
    }

    /// The box may hold a little less than vim wrote, a chip's second copy being dropped. That is
    /// then what the command did.
    private func keepWhatTheBoxMade(of written: VimDocument) {
        let held = vimText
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
        showingVim = true
        defer {
            showingVim = false
            showCaret()
        }
        rewrite(to: vim.document.text)
        keepWhatTheBoxMade(of: vim.document)
        let document = vim.document
        let caret = Self.units(before: document.cursor, in: document.text)
        if let selection = vim.selection, !selection.isEmpty {
            let lower = Self.units(before: selection.lowerBound, in: document.text)
            let upper = Self.units(before: selection.upperBound, in: document.text)
            textView.setSelectedRange(NSRange(location: lower, length: upper - lower))
        } else {
            textView.setSelectedRange(NSRange(location: caret, length: 0))
        }
        textView.scrollRangeToVisible(NSRange(location: caret, length: 0))
    }

    /// Brings the box to `wanted` by writing only what differs, through the text view's own path, so
    /// ⌘Z takes a command back as `u` does and a chip elsewhere in the draft stays the one it is.
    private func rewrite(to wanted: String) {
        let held = vimText
        guard held != wanted else { return }
        let old = Array(held.utf16)
        let new = Array(wanted.utf16)
        let shorter = min(old.count, new.count)
        var head = 0
        while head < shorter, old[head] == new[head] { head += 1 }
        if head > 0, UTF16.isLeadSurrogate(old[head - 1]) { head -= 1 }
        var tail = 0
        while tail < shorter - head, old[old.count - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
        if tail > 0, UTF16.isTrailSurrogate(old[old.count - tail]) { tail -= 1 }
        let range = NSRange(location: head, length: old.count - head - tail)
        let piece = drawn(String(decoding: new[head..<(new.count - tail)], as: UTF16.self), outside: range)
        guard textView.shouldChangeText(in: range, replacementString: piece.string) else { return }
        textView.breakUndoCoalescing()
        textView.textStorage?.replaceCharacters(in: range, with: piece)
        textView.typingAttributes = baseAttributes
        textView.didChangeText()
        textView.breakUndoCoalescing()
    }

    /// Words of vim's as the box draws them, each chip the attachment it stands for. One that already
    /// stands in the draft outside `range`, or came earlier in these words, is left out.
    private func drawn(_ words: String, outside range: NSRange) -> NSAttributedString {
        guard PromptChipLetters.areAmong(words) else { return NSAttributedString(string: words, attributes: baseAttributes) }
        var standing = placedChips.filter { !NSLocationInRange($0.location, range) }.map(\.attachment)
        let piece = NSMutableAttributedString()
        for character in words {
            guard PromptChipLetters.isLetter(character) else {
                piece.append(NSAttributedString(string: String(character), attributes: baseAttributes))
                continue
            }
            guard let chip = chipLetters.chip(for: character), !standing.contains(where: { $0 === chip }) else { continue }
            standing.append(chip)
            piece.append(NSAttributedString(attachment: chip))
            piece.addAttributes(baseAttributes, range: NSRange(location: piece.length - 1, length: 1))
        }
        return piece
    }

    /// The caret and the edge of the box say whose the letters are, and only while the box has the
    /// keyboard: vim's block and a lit edge while they are commands, the system's beam and the edge at
    /// rest while they type.
    func refreshMode() {
        let commands = hasVim && hasKeyboard && !vim.mode.types
        let edge = commands ? (vim.mode.isVisual ? MacTheme.Color.info : MacTheme.Color.accent) : resting
        fieldContainer.layer?.borderColor = edge.cgColor
        showCaret()
    }

    /// Draws the caret the mode asks for: vim's block or underline on the character it stands on, or
    /// the system's own beam while letters type.
    func showCaret() {
        let shape: VimCaret = hasVim ? vim.caret : .beam
        textView.insertionPointColor = shape == .beam ? .textInsertionPointColor : .clear
        guard shape != .beam, hasKeyboard, !isPointing, window != nil else { return caretView.show(nil) }
        let words = textView.string as NSString
        let whole = wholeCharacter(at: Self.units(before: vim.document.cursor, in: vim.document.text))
        let unit = whole.length == 0 ? 0 : words.character(at: whole.location)
        let cell = caretCell(on: whole, unit: unit)
        let isInk = whole.length > 0 && !Self.isBlank(unit)
        caretView.show(
            PromptCaretView.Face(
                shape: shape, fill: vim.mode.isVisual ? MacTheme.Color.info : MacTheme.Color.accent,
                character: isInk ? inked(whole) : nil, baseline: baseline(at: whole.location, in: cell),
                isRing: textView.chip(at: whole.location) != nil), on: cell)
    }

    /// The character's cell in the text view. A tab counts as its last space and a line's end as one
    /// space after it, which is how wide vim draws a caret with nothing under it.
    private func caretCell(on whole: NSRange, unit: unichar) -> NSRect {
        let screen = textView.firstRect(forCharacterRange: whole, actualRange: nil)
        var cell = textView.convert(window?.convertFromScreen(screen) ?? .zero, from: nil)
        let space = ceil((" " as NSString).size(withAttributes: [.font: chipFont]).width)
        if unit == 0x09, cell.width > space { cell.origin.x = cell.maxX - space }
        if cell.width < 1 || unit == 0x09 { cell.size.width = space }
        cell.origin.x = min(cell.minX, max(0, textView.bounds.maxX - cell.width))
        return cell
    }

    private func baseline(at place: Int, in cell: NSRect) -> CGFloat {
        guard let drawn = DrawnRows(textView), let row = drawn.index(of: place) else { return chipFont.ascender }
        return textView.textContainerOrigin.y + drawn.rows[row].baseline - cell.minY
    }

    private func inked(_ range: NSRange) -> NSAttributedString? {
        guard let storage = textView.textStorage, NSMaxRange(range) <= storage.length else { return nil }
        let character = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
        character.addAttribute(
            .foregroundColor, value: MacTheme.Color.onAccent, range: NSRange(location: 0, length: character.length))
        return character
    }

    private static func isBlank(_ unit: unichar) -> Bool {
        [0x09, 0x0A, 0x0D, 0x20].contains(unit)
    }
}
