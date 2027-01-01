import AppKit
import CodingAgentKit
import TailscodeCore

extension PromptEditor {
    /// The chips in the box, in the order they stand, each with its UTF-16 offset.
    var placedChips: [(location: Int, attachment: PeerChipAttachment)] {
        guard let storage = chipTextView.textStorage else { return [] }
        var found: [(Int, PeerChipAttachment)] = []
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if let chip = value as? PeerChipAttachment { found.append((range.location, chip)) }
        }
        return found
    }

    var chipAttachments: [PeerChipAttachment] { placedChips.map(\.attachment) }

    /// The box's words with every chip written as the `@handle` the lead reads.
    func text(handles: [String]) -> String {
        let chips = placedChips
        guard !chips.isEmpty else { return ChipSeats.bare(text) }
        let words = NSMutableString(string: text)
        for (index, placed) in chips.enumerated().reversed() where handles.indices.contains(index) {
            words.replaceCharacters(in: NSRange(location: placed.location, length: 1), with: "@" + handles[index])
        }
        return ChipSeats.bare(words as String)
    }

    /// Puts a chip where `range` stands (the `@` and its letters), followed by one space so typing
    /// goes on after it unless words that bring their own come next, through the text view so it is
    /// one ⌘Z away.
    func insertChip(_ chip: PeerChip, replacing range: NSRange, spaced: Bool = true) {
        let attachment = PeerChipAttachment(chip: chip, font: chipFont)
        let piece = NSMutableAttributedString(attachment: attachment)
        piece.addAttributes(chipBaseAttributes, range: NSRange(location: 0, length: piece.length))
        if spaced { piece.append(NSAttributedString(string: " ", attributes: chipBaseAttributes)) }
        let view = chipTextView
        guard view.shouldChangeText(in: range, replacementString: piece.string) else { return }
        view.textStorage?.replaceCharacters(in: range, with: piece)
        view.didChangeText()
        view.setSelectedRange(NSRange(location: range.location + piece.length, length: 0))
        view.typingAttributes = chipBaseAttributes
    }

    /// Puts chips back over the `@handle` text a kept draft holds, last first so earlier offsets
    /// stay true. A chip whose handle was not found goes at the end.
    func placeChips(_ placed: [PlacedChip]) {
        guard !placed.isEmpty, let storage = chipTextView.textStorage else { return }
        let words = text
        let characters = Array(words)
        var orphans: [PeerChip] = []
        storage.beginEditing()
        for chip in placed.reversed() {
            guard let start = chip.start, start + chip.length <= characters.count else {
                orphans.insert(chip.chip, at: 0)
                continue
            }
            let lower = String(characters[..<start]).utf16.count
            let length = String(characters[start..<(start + chip.length)]).utf16.count
            let piece = NSMutableAttributedString(attachment: PeerChipAttachment(chip: chip.chip, font: chipFont))
            piece.addAttributes(chipBaseAttributes, range: NSRange(location: 0, length: piece.length))
            storage.replaceCharacters(in: NSRange(location: lower, length: length), with: piece)
        }
        for chip in orphans {
            let piece = NSMutableAttributedString(string: storage.length == 0 ? "" : " ", attributes: chipBaseAttributes)
            piece.append(NSAttributedString(attachment: PeerChipAttachment(chip: chip, font: chipFont)))
            piece.addAttributes(chipBaseAttributes, range: NSRange(location: 0, length: piece.length))
            storage.append(piece)
        }
        storage.endEditing()
        chipTextView.setSelectedRange(NSRange(location: storage.length, length: 0))
        chipTextView.didChangeText()
    }

    /// Takes `range` out through the text view, so it is one ⌘Z away.
    func deleteRange(_ range: NSRange) {
        let view = chipTextView
        guard range.length > 0, view.shouldChangeText(in: range, replacementString: "") else { return }
        view.textStorage?.replaceCharacters(in: range, with: "")
        view.didChangeText()
        view.setSelectedRange(NSRange(location: range.location, length: 0))
    }

    /// Removes the chip at `location`, and the one space typed after it.
    func removeChip(at location: Int) {
        let view = chipTextView
        guard view.chip(at: location) != nil else { return }
        let string = view.string as NSString
        var range = NSRange(location: location, length: 1)
        if location + 1 < string.length, string.character(at: location + 1) == 0x20 { range.length = 2 }
        guard view.shouldChangeText(in: range, replacementString: "") else { return }
        view.textStorage?.replaceCharacters(in: range, with: "")
        view.didChangeText()
        view.setSelectedRange(NSRange(location: location, length: 0))
    }

    /// The chip the selection is exactly, for Return to open its menu.
    var selectedChipLocation: Int? {
        let selection = chipTextView.selectedRange()
        guard selection.length == 1, chipTextView.chip(at: selection.location) != nil else { return nil }
        return selection.location
    }

    /// Every chip the selection covers wears the ring; the others lose it.
    func markSelectedChips() {
        let selection = chipTextView.selectedRange()
        for placed in placedChips {
            let marked = selection.length > 0 && NSLocationInRange(placed.location, selection)
            guard placed.attachment.isMarked != marked else { continue }
            placed.attachment.isMarked = marked
            refreshChip(at: placed.location)
        }
    }

    /// Puts the ring round the face of every chat at work now, and takes it off the rest.
    func showWorking(_ sessions: Set<String>) {
        for placed in placedChips {
            let working = placed.attachment.chip.chat.map { sessions.contains($0.sessionID) } ?? false
            guard placed.attachment.isWorking != working else { continue }
            placed.attachment.isWorking = working
            refreshChip(at: placed.location)
        }
    }

    /// Draws a chip again after its copies or role changed.
    func refreshChip(at location: Int) {
        guard let storage = chipTextView.textStorage, location < storage.length else { return }
        storage.beginEditing()
        storage.edited(.editedAttributes, range: NSRange(location: location, length: 1), changeInLength: 0)
        storage.endEditing()
    }

    /// The ring on a chip for a moment: a pick that merged into it, so the eye finds where it went.
    func flashChip(at location: Int) {
        guard let chip = chipTextView.chip(at: location) else { return }
        chip.isMarked = true
        refreshChip(at: location)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self, weak chip] in
            guard let self, let chip else { return }
            chip.isMarked = false
            if let now = self.placedChips.first(where: { $0.attachment === chip }) { self.refreshChip(at: now.location) }
        }
    }

    /// The `@` word the caret stands at the end of: its range and the letters after the `@`. An `@`
    /// counts only at the start of the box or after a space, so an address is never a mention.
    var mentionToken: (range: NSRange, query: String)? {
        let view = chipTextView
        let selection = view.selectedRange()
        guard selection.length == 0 else { return nil }
        let string = view.string as NSString
        var start = selection.location
        while start > 0 {
            let unit = string.character(at: start - 1)
            if unit == 0x40 {
                let before = start - 1
                guard before == 0 || Self.isSpace(string.character(at: before - 1)) else { return nil }
                let range = NSRange(location: before, length: selection.location - before)
                let query = string.substring(with: NSRange(location: start, length: selection.location - start))
                return (range, query)
            }
            if Self.isSpace(unit) || unit == 0xFFFC { return nil }
            start -= 1
        }
        return nil
    }

    /// Whether the box holds chips and nothing but spaces beside them.
    var holdsOnlyChips: Bool {
        let string = chipTextView.string
        guard string.contains("\u{FFFC}") else { return false }
        return string.allSatisfy { $0 == "\u{FFFC}" || $0.isWhitespace }
    }

    /// How far the chips reach on the first line, for the words that follow them.
    var chipsWidth: CGFloat {
        guard let storage = chipTextView.textStorage, storage.length > 0 else { return 0 }
        let size = storage.attributedSubstring(from: NSRange(location: 0, length: storage.length)).size()
        return ceil(size.width) + 2
    }

    private static func isSpace(_ unit: unichar) -> Bool {
        unit == 0x20 || unit == 0x0A || unit == 0x09
    }
}
