import TailscodeCore
import UIKit

/// What is handed to a chat from outside the box's own words: pictures and files pasted, dropped
/// anywhere on the conversation, or brought in from another app. All of it is read by
/// `PhoneClipboard` and planned by `PasteIntake`, the same decision every client makes.
extension ChatViewController {
    func take(_ providers: [NSItemProvider]) {
        guard !providers.isEmpty else { return }
        gathering.onChange = { [weak self] in self?.updateAttachmentStrip() }
        gathering.gather(providers, carrying: viewModel.abilities.uploads) { [weak self] holding in
            self?.take(holding)
        }
    }

    /// The attach menu's Paste: what the pasteboard holds besides words, for a box whose keyboard
    /// is down and so has no edit menu to paste from.
    func pasteThingsFromClipboard() {
        let providers = UIPasteboard.general.itemProviders
        take(providers.filter { PhoneClipboard.shape(of: $0) != .words })
    }

    /// Something another app handed over, placed in this chat from the sheet that asked where it
    /// goes: the files beside the box and the words in it, unsent.
    func take(_ handoff: Handoff) {
        Task { @MainActor [weak self] in
            let holding = await handoff.holding()
            await UploadLauncher.ask(self?.viewModel.backend)
            guard let self else { return holding.release() }
            self.take(holding)
            if let words = handoff.words {
                if PasteFold.folds(words) {
                    self.composerDidPasteLargeText(words)
                } else {
                    self.composer.insertText(words)
                }
            }
            self.composer.focus()
        }
    }

    func take(_ holding: PhoneClipboard.Holding) {
        defer { holding.release() }
        let plan = PasteIntake.plan(
            for: holding.offer, abilities: viewModel.abilities, alreadyNamed: pastedImageCount)
        pastedImageCount = plan.named
        let notices = holding.notices + plan.notices
        guard !plan.attachments.isEmpty else {
            if let notice = notices.first { presentToast(notice) }
            return
        }
        let taken = Array(plan.attachments.prefix(room(for: plan.attachments.count)))
        guard !taken.isEmpty else { return }
        pendingAttachments.append(contentsOf: taken.map(\.prompt))
        composer.showsAttach = true
        updateAttachmentStrip()
        recordComposerDraft()
        Theme.Haptics.success()
        if let notice = notices.first { presentToast(notice) }
        UIAccessibility.post(
            notification: .announcement,
            argument: taken.count == 1
                ? String(localized: "\(taken[0].name) attached.")
                : String(localized: "\(taken.count) attached."))
    }
}

/// A picture or a file dragged onto the conversation joins the message being written, wherever on
/// the screen it lands: aiming at a paperclip with something held in the other hand is not a
/// gesture anybody should have to make. Words dragged in go into the box at the caret.
extension ChatViewController: UIDropInteractionDelegate {
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        !composer.isHidden && composer.textView.isEditable
    }

    func dropInteraction(
        _ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession
    ) -> UIDropProposal {
        let things = session.items.contains { PhoneClipboard.shape(of: $0.itemProvider) != .words }
        guard !things || canAttachAnything else { return UIDropProposal(operation: .forbidden) }
        return UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        let providers = session.items.map(\.itemProvider)
        take(providers.filter { PhoneClipboard.shape(of: $0) != .words })
        for provider in providers where PhoneClipboard.shape(of: provider) == .words {
            _ = provider.loadObject(ofClass: String.self) { [weak self] words, _ in
                guard let words, !words.isEmpty else { return }
                Task { @MainActor in self?.composer.insertText(words) }
            }
        }
    }
}
