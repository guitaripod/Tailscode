import AppKit
import TailscodeCore

/// Vim in the question's box: the same engine, the same badge and the same rule as a chat's, that a
/// mode is worn rather than remembered. Escape leaves INSERT before it closes the panel, because a hand
/// that pressed it meant the mode it was in.
extension QuickAskPanel {
    func wireVim() {
        editor.onVim = { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .handled, .passThrough: break
            case .send: self.submit()
            case .leave: self.cancelOperation(nil)
            }
            self.updateVimBadge()
        }
        editor.onKeyboardMoved = { [weak self] in self?.updateVimBadge() }
    }

    /// Takes a key for the box while vim is on. One it leaves goes on to what the panel does with any
    /// key: a letter, a send.
    ///
    /// The app's own letters have nothing to act on here, so in normal mode a key vim has no use for is
    /// dropped, and `j` and `k` on a one-row question walk the list under it. ⌘ chords stay the menu
    /// bar's, and a chord with ⌃ or ⌥ that means nothing never types into the question.
    func vimTakes(_ event: NSEvent) -> Bool {
        guard editor.hasVim, editor.hasFocus, !event.modifierFlags.contains(.command) else { return false }
        let (key, route) = editor.route(event, keys: shortcuts, pending: [])
        let types = editor.vim.mode.types
        switch route {
        case .vim: return editor.press(key)
        case .run(.scrollDown) where !types: moveSelection(by: 1)
        case .run(.scrollUp) where !types: moveSelection(by: -1)
        case .run, .pending, .text, .nothing: return !types
        }
        return true
    }

    func updateVimBadge() {
        editor.refreshMode()
        vimBadge.show(editor.hasVim ? VimBadge(editor.vim, hasKeyboard: editor.hasKeyboard) : nil)
        if !terminalUp, let said = footShown.last, said != escapeKey { renderFooter() }
    }

    /// What Escape does now, for the foot.
    var escapeKey: QuickAskFooter.Key {
        QuickAskFooter.escape(editor.hasVim && editor.hasKeyboard ? editor.vim : nil, holding: editor.text)
    }
}
