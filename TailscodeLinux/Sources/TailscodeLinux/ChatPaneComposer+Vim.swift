import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Vim in a chat's prompt box: which keys it gets while the box has the keyboard, and what the
/// pane does when it says to send or to let go.
extension ChatPane {
    func wireComposerVim() {
        editor.onVim = { [weak self] outcome in self?.answerVim(outcome) }
        editor.onKeyboardMoved = { [weak self] in self?.updateVimBadge() }
        editor.wordsForClipboard = { [weak self] words in self?.peerBox.outgoing(words).text ?? words }
        editor.onPasteThings = { [weak self] in self?.pasteIntoComposer() }
        editor.onLongPaste = { [weak self] words in self?.foldsPaste(words) ?? false }
    }

    private func answerVim(_ outcome: VimOutcome) {
        switch outcome {
        case .handled, .passThrough: break
        case .send:
            sendFromComposer()
            if !composerHoldsWords { leaveComposer() }
        case .leave: _ = host?.perform(.leaveInsert)
        }
        updateVimBadge()
    }

    /// Beside the box: the mode, and the command typed so far. With the keyboard elsewhere it says
    /// the keys are the app's, so nobody has to try one to find out.
    func updateVimBadge() {
        editor.refreshMode()
        gtk_widget_set_visible(vimBadge, editor.hasVim ? 1 : 0)
        guard editor.hasVim else { return }
        VimBadgeLabel.show(VimBadge(vim, hasKeyboard: editor.hasKeyboard), on: vimBadge)
    }

    /// A key for the box while vim is on. Nil lets it go on to what the box does with any key: a
    /// letter, a paste, a send. A key that means nothing in normal mode stops here, so it never
    /// types itself into the draft.
    func handleVimKey(keyval: UInt32, state: UInt32) -> Bool? {
        guard let host else { return nil }
        let (key, route) = editor.route(
            keyval: keyval, state: state, keys: host.shortcuts, pending: host.pendingChords)
        let types = vim.mode.types
        switch route {
        case .vim:
            host.pendingChords = []
            return editor.press(key) ? true : nil
        case .run(let action):
            guard !types else { return nil }
            host.pendingChords = []
            if action.changesChat { leaveComposer() }
            _ = host.command(action)
            return true
        case .pending(let chords):
            guard !types else { return nil }
            host.pendingChords = chords
            return true
        case .text: return nil
        case .nothing:
            host.pendingChords = []
            return true
        }
    }

    /// Whether words a key was about to put in name a chat, or are long enough to wait beside the box
    /// instead, which is what a paste of them does.
    private func foldsPaste(_ words: String) -> Bool {
        if pasteLinksChat(words) { return true }
        let plan = PasteIntake.plan(
            for: ClipboardOffer(text: words), abilities: abilities, alreadyNamed: pastedImageCount, folding: true)
        guard plan.text == nil else { return false }
        pastedImageCount = plan.named
        if !plan.attachments.isEmpty {
            attachments.append(contentsOf: plan.attachments)
            renderAttachments()
        }
        if let fold = plan.fold { addPaste(fold) }
        if let notice = plan.notices.first { setNotice(notice) }
        return true
    }
}

/// The badge beside a prompt box, drawn the same way in a chat and in the quick ask.
enum VimBadgeLabel {
    static func show(_ badge: VimBadge, on label: UnsafeMutablePointer<GtkWidget>) {
        gtk_label_set_width_chars(op(label), Int32(VimBadge.width))
        gtk_label_set_xalign(op(label), 0.5)
        gtk_label_set_text(op(label), badge.face)
        Tip.set(label, badge.help)
        for tone in VimBadge.Tone.allCases {
            if tone == badge.tone { Gtk.addClass(label, css(tone)) } else { Gtk.removeClass(label, css(tone)) }
        }
    }

    private static func css(_ tone: VimBadge.Tone) -> String {
        switch tone {
        case .typing: return "vim-badge-insert"
        case .commanding: return "vim-badge-normal"
        case .selecting: return "vim-badge-visual"
        case .app: return "vim-badge-app"
        }
    }
}
