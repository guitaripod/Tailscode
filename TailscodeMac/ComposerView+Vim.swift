import AppKit
import TailscodeCore

/// Vim in a chat's prompt box: what the pane does when it says to send or to let go, and the badge
/// beside the box that says whose the letters are.
extension ComposerView {
    var vimEnabled: Bool { editor.hasVim }

    func wireVim() {
        editor.textView.wears("composer.write")
        editor.onVim = { [weak self] outcome in self?.answerVim(outcome) }
        editor.onKeyboardMoved = { [weak self] in self?.updateVimUI() }
    }

    private func answerVim(_ outcome: VimOutcome) {
        switch outcome {
        case .handled, .passThrough: break
        case .send:
            sendNow()
            if !holdsWords { onLetGo?() }
        case .leave: onLeave?()
        }
        updateVimUI()
    }

    /// Beside the box: the mode, and the command typed so far. With the keyboard elsewhere it says the
    /// keys are the app's, so nobody has to try one to find out.
    func updateVimUI() {
        editor.refreshMode()
        pills.setVim(editor.hasVim ? VimBadge(vim, hasKeyboard: editor.hasKeyboard) : nil)
    }
}
