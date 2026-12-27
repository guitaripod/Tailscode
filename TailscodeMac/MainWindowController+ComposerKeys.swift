import AppKit
import TailscodeCore

/// The keys of the prompt box, in the order a hand means them: a list that is open over the box, vim
/// when it is on, then Return-to-send.
extension MainWindowController {
    /// Decided here rather than in the text view, so the same press means the same thing whether a
    /// person typed it or a binding sent it. Nil means no box has the keyboard, or the box has no
    /// meaning for the key, and the window keeps looking; false hands it to the text view, which types.
    func composerKey(_ event: NSEvent) -> Bool? {
        guard let pane = splitPanes.orderedPanes.first(where: { $0.composer.editorHasFocus })
        else { return nil }
        splitPanes.focus(pane, grabKeyboard: false)
        focused = .transcript
        let composer = pane.composer
        guard !composer.editorIsComposing else { return false }
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if event.modifierFlags.contains(.command) {
            guard isReturn else { return nil }
            composer.sendNow()
            return true
        }
        let control = event.modifierFlags.contains(.control)
        let shift = event.modifierFlags.contains(.shift)
        let option = event.modifierFlags.contains(.option)

        if let slot = Self.partySlotChord(event) {
            composer.insertPartySlot(slot)
            return true
        }
        if composer.mentionVisible, let taken = mentionKey(event, in: composer) { return taken }
        if isReturn, !shift, !control, let chip = composer.selectedChipLocation {
            composer.openChipMenu(at: chip)
            return true
        }
        if composer.completionVisible, let taken = completionKey(event, in: composer) { return taken }
        if event.keyCode == 48, !control, !shift, !option, composer.acceptPrediction() { return true }
        if isReturn, option, !shift, !control {
            presentAskLater(from: pane)
            return true
        }
        if composer.vimEnabled, let taken = vimKey(event, in: pane) { return taken }
        if takesBackLastWritten(event, control: control, shift: shift, in: composer) { return true }
        if isReturn, !shift, ComposerView.sendOnReturn || control {
            composer.sendNow()
            return true
        }
        if isReturn, shift || !ComposerView.sendOnReturn { return false }
        return nil
    }

    /// A key for the box while vim is on. Nil lets it go on to what the box does with any key: a
    /// letter, a send. A key that means nothing in normal mode stops here, so it never types itself
    /// into the draft.
    private func vimKey(_ event: NSEvent, in pane: TranscriptViewController) -> Bool? {
        let editor = pane.composer.editor
        let (key, route) = editor.route(event, keys: shortcuts, pending: pendingChords)
        let types = editor.vim.mode.types
        switch route {
        case .vim:
            pendingChords = []
            return editor.press(key) ? true : nil
        case .run(let action):
            guard !types else { return nil }
            pendingChords = []
            if action.changesChat { pane.leaveComposer() }
            _ = command(action)
            return true
        case .pending(let chords):
            guard !types else { return nil }
            pendingChords = chords
            return true
        case .text: return nil
        case .nothing:
            pendingChords = []
            return true
        }
    }

    /// ↑ in an empty box takes the last thing written back for rewriting. Only from an empty box: in a
    /// half-typed paragraph that key is moving the caret, and taking it would be the worse bug by far.
    private func takesBackLastWritten(
        _ event: NSEvent, control: Bool, shift: Bool, in composer: ComposerView
    ) -> Bool {
        event.keyCode == 126 && !control && !shift && composer.takeBackQueued()
    }

    /// The keys of the command list over the box. While it only shows what a command takes there is
    /// nothing to choose, and the arrows and Tab stay the draft's. Esc closes either, and with vim on
    /// it leaves INSERT in the same press, the way vim closes a menu of its own.
    private func completionKey(_ event: NSEvent, in composer: ComposerView) -> Bool? {
        if event.keyCode == 53 {
            composer.dismissCompletion()
            return composer.vimEnabled ? nil : true
        }
        guard !composer.completionMatches.isEmpty else { return nil }
        let letter = event.modifierFlags.contains(.control) ? event.charactersIgnoringModifiers : nil
        switch event.keyCode {
        case 48:
            if event.modifierFlags.contains(.shift) {
                composer.moveCompletion(by: -1)
            } else {
                composer.acceptCompletion()
            }
        case 125: composer.moveCompletion(by: 1)
        case 126: composer.moveCompletion(by: -1)
        case _ where letter == "n": composer.moveCompletion(by: 1)
        case _ where letter == "p": composer.moveCompletion(by: -1)
        default: return nil
        }
        return true
    }

    /// The `@` list's keys while it shows: the arrows and ^N/^P walk it, Tab and Return take the
    /// highlighted row, Escape closes it. Anything else types.
    private func mentionKey(_ event: NSEvent, in composer: ComposerView) -> Bool? {
        let letter = event.modifierFlags.contains(.control) ? event.charactersIgnoringModifiers : nil
        let shift = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 48:
            if shift { composer.moveMention(by: -1) } else { composer.acceptMention() }
        case 36, 76:
            guard !shift else { return nil }
            composer.acceptMention()
        case 125: composer.moveMentionRow(by: 1)
        case 126: composer.moveMentionRow(by: -1)
        case 124 where composer.mentionIsParty: composer.moveMention(by: 1)
        case 123 where composer.mentionIsParty: composer.moveMention(by: -1)
        case 53:
            composer.dismissMention()
            return composer.vimEnabled ? nil : true
        case _ where letter == "n": composer.moveMention(by: 1)
        case _ where letter == "p": composer.moveMention(by: -1)
        default: return nil
        }
        return true
    }

    /// ⌃⌥⇧1…6: the digit row's key codes, read by key so Shift's symbols never hide the number.
    static func partySlotChord(_ event: NSEvent) -> Int? {
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        guard flags == [.control, .option, .shift] else { return nil }
        let digits: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6]
        return digits[event.keyCode]
    }
}
