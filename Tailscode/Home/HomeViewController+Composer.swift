import TailscodeCore
import CodingAgentKit
import CodingAgentKitApple
import UIKit

extension HomeViewController: HomeComposerBarDelegate {
    func homeComposer(_ bar: HomeComposerBar, didSend text: String) {
        composerSend(text)
    }

    func homeComposerDidTapDestination(_ bar: HomeComposerBar) {
        guard let aim = composerAim else { return }
        Theme.Haptics.tap()
        chooseComposeTarget(profile: aim.profile)
    }

    func homeComposerDidSummonActions(_ bar: HomeComposerBar) {
        presentActions()
    }

    func homeComposerDidBeginEditing(_ bar: HomeComposerBar) {
        composerFollowsKeyboard(true)
        updateCommandPalette(for: bar.currentText)
        updateSuggestions()
        enhancement.prewarm()
    }

    func homeComposerTextDidChange(_ text: String) {
        if askLane == .video {
            ForgeRunner.shared.describe(text)
            updateSuggestions()
            return
        }
        if askLane == .image {
            ImageStudio.shared.rememberDraft(text)
            enhancement.updateInput(text)
            enhanceOverlay?.requestDismiss()
            composerBar.setEnhanceHint(enhancement.hasFreshSuggestions)
            updateSuggestions()
            return
        }
        updateCommandPalette(for: composerBar.currentText)
        updateSuggestions()
        releaseActionHoldIfEmptied()
        enhancement.updateInput(composerBar.currentText)
        enhanceOverlay?.requestDismiss()
        guard let scope = composerDraftScope else { return }
        DraftStore.record(PasteFold.draft(text, pastes: composePastes), for: scope)
    }

    /// Puts a kept or sent text in the box: the words where they are typed and each fold it
    /// carried back beside it as a card, never its tags.
    func fillComposer(_ text: String) {
        let kept = PasteFold.undraft(text)
        composePastes = kept.pastes
        refreshAttachments()
        composerBar.setText(kept.words)
    }

    /// What the box is kept as between visits: the keystrokes, then each fold as its block.
    var composerDraftText: String { PasteFold.draft(composerBar.rawText, pastes: composePastes) }

    private func recordComposerDraft() {
        guard let scope = composerDraftScope else { return }
        DraftStore.record(composerDraftText, for: scope)
    }

    func removeComposePaste(_ id: String) {
        composePastes.removeAll { $0.id == id }
        refreshAttachments()
        recordComposerDraft()
    }

    func readComposePaste(_ id: String) {
        guard let paste = composePastes.first(where: { $0.id == id }) else { return }
        present(
            PastedTextViewController.sheet(paste) { [weak self] in
                guard let self else { return }
                self.composePastes.removeAll { $0.id == id }
                self.refreshAttachments()
                self.composerBar.insertText(paste.text)
                self.composerBar.focus()
                self.recordComposerDraft()
            }, animated: true)
    }

    /// The bar has already thrown itself; what the lane means is decided here.
    func homeComposerDidToggleLane(_ bar: HomeComposerBar) {
        setLane(bar.lane, animated: false)
    }

    /// Photos and files are different errands, and only the ones this aim can carry out are
    /// offered: a model that cannot see is never handed a photo picker.
    func homeComposerAttachOptions() -> [UIMenuElement] {
        var actions: [UIMenuElement] = []
        if abilities.vision {
            actions.append(
                UIAction(
                    title: VideoPicking.photosTitle(abilities),
                    image: UIImage(systemName: "photo.on.rectangle")
                ) { [weak self] _ in self?.presentPhotoPicker() })
        } else if abilities.attachments {
            actions.append(
                UIAction(
                    title: String(localized: "Photo Library"),
                    subtitle: String(localized: "This model can't see images."),
                    image: UIImage(systemName: "photo.on.rectangle"), attributes: .disabled
                ) { _ in })
        }
        if abilities.camera {
            actions.append(
                UIAction(title: VideoPicking.cameraTitle(abilities), image: UIImage(systemName: "camera")
                ) { [weak self] _ in self?.presentCamera() })
        }
        if abilities.attachments {
            actions.append(
                UIAction(title: String(localized: "Files"), image: UIImage(systemName: "folder")
                ) { [weak self] _ in self?.presentDocumentPicker() })
        }
        if UIPasteboard.general.hasImages || UIPasteboard.general.hasStrings
            || PhoneClipboard.holdsThings(UIPasteboard.general)
        {
            actions.append(
                UIAction(
                    title: String(localized: "Paste"),
                    image: UIImage(systemName: "doc.on.clipboard")
                ) { [weak self] _ in self?.pasteFromClipboard() })
        }
        guard askLane == .chat || askLane == .ask else { return actions }
        var last = [BarPillMenu.editAction { [weak self] in self?.editBar() }]
        if asksLater {
            last.insert(
                UIAction(title: ScheduleWords.askLaterMenu, image: UIImage(systemName: "clock")) { [weak self] _ in
                    guard let self else { return }
                    self.askLater(text: self.composerBar.currentText)
                }, at: 0)
        }
        actions.append(UIMenu(options: .displayInline, children: last))
        return actions
    }

    /// A screenshot in hand is the commonest thing a phone has to show an agent, so pasting one
    /// attaches it rather than doing nothing at all, and so does a file copied in Files.
    func homeComposerDidPasteThings(_ providers: [NSItemProvider]) {
        take(providers)
    }

    /// A paste too large to read as a sentence is read by the same intake every client uses: past
    /// the file limits it becomes the file it already is, and below them, in a lane that starts a
    /// conversation, it folds into a card beside the box that still goes out as words.
    func homeComposerDidPasteLargeText(_ text: String) {
        let plan = PasteIntake.plan(
            for: ClipboardOffer(text: text), abilities: abilities,
            alreadyNamed: pastedImageCount, folding: askLane == .chat || askLane == .ask)
        pastedImageCount = plan.named
        if let words = plan.text {
            composerBar.insertText(words)
            return
        }
        composerBar.deleteSelection()
        if let fold = plan.fold {
            composePastes.append(fold)
            refreshAttachments()
            recordComposerDraft()
            Theme.Haptics.selection()
            return
        }
        guard !plan.attachments.isEmpty else {
            if let notice = plan.notices.first { toast(notice) }
            return
        }
        for attachment in plan.attachments {
            attach(data: attachment.data, name: attachment.name, mime: attachment.mime)
        }
        toast(
            String(
                localized: "Attached \(text.count.formatted()) characters — sent with the message."))
    }

    /// Holding Send raises the on-device enhancement deck for words worth sharpening — the same
    /// gesture the chat's composer answers, because the front door is exactly where a vague
    /// sentence costs a whole round trip. In the picture lane the deck holds the brief written out
    /// by the machine that paints, which is the Enhance chip's own answer.
    func homeComposerDidLongPressSend(from view: UIView) {
        let text = composerBar.currentText
        guard !text.isEmpty else { return }
        guard askLane == .chat || askLane == .ask else { return enhanceFromHold(text) }
        presentSendHold(text: text, from: view)
    }

    func enhanceFromHold(_ text: String) {
        Task { [weak self] in
            guard let self else { return }
            await enhancement.refreshAvailability()
            enhancement.requestNow(for: text)
            presentEnhanceOverlay(original: text)
        }
    }

    /// What the aimed machine can be told to do, read from memory first and corrected by the
    /// machine afterwards. Fetched with no directory even when the composer is aimed at a project:
    /// the catalog answers what this server knows, and the words that read a transcript are dropped
    /// because the conversation this send mints has none.
    func loadCommandsIfNeeded(for profile: ConnectionProfile) {
        guard catalogProfileID != profile.id else { return }
        catalogProfileID = profile.id
        commands = CommandCatalogStore.forQuickAsk(CommandCatalogStore.cached(profile.id))
        updateCommandPalette(for: composerBar.currentText)
        guard let backend = viewModel.backend(forProfileID: profile.id),
            backend.capabilities.supportsCommands
        else {
            commands = []
            hideCommandPalette()
            return
        }
        Task { [weak self] in
            let fetched = await CommandCatalogStore.refresh(
                profileID: profile.id, backend: backend)
            guard let self, self.catalogProfileID == profile.id else { return }
            self.commands = CommandCatalogStore.forQuickAsk(fetched)
            self.updateCommandPalette(for: self.composerBar.currentText)
        }
    }

    /// The same reading the chat composer answers, drawn in the same list: candidates while the
    /// command is being named, that one command's signature once it is settled, and a word the
    /// catalog lacks said out loud rather than left to vanish under the caret.
    func updateCommandPalette(for text: String) {
        guard composerBar.isEditing, !composerBar.isHidden else { return hideCommandPalette() }
        switch SlashPresentation.of(
            text: text, commands: commands, recents: SlashRecents.surviving(in: commands))
        {
        case .hidden:
            hideCommandPalette()
        case .naming(let matches):
            commandPalette.update(
                with: .commands([
                    SlashCommandSection(
                        title: "",
                        commands: matches.map { paletteRow(for: $0.command, highlight: $0.highlight) })
                ]))
            showCommandPalette()
        case .arguments(let command, let typed):
            commandPalette.update(
                with: .arguments(command: paletteRow(for: command), typed: typed))
            showCommandPalette()
        case .noMatch(let query):
            commandPalette.update(
                with: .noMatch(
                    wording: SlashPresentation.noMatchWording("/\(query)", hasProject: false),
                    browse: nil))
            showCommandPalette()
        }
    }

    private func paletteRow(for command: AgentCommand, highlight: [Int] = []) -> SlashCommand {
        SlashCommand(
            id: "server:\(command.name)",
            keywords: [command.name.lowercased()],
            title: "/\(command.name)",
            subtitle: command.details,
            symbol: CommandSymbol.of(command),
            highlight: highlight.map { $0 + 1 },
            argumentHint: command.argumentHint,
            badge: command.scope,
            runsOnServer: true
        ) { [weak self] in self?.selectCommand(command) }
    }

    private func selectCommand(_ command: AgentCommand) {
        Theme.Haptics.selection()
        hideCommandPalette()
        composerBar.setText(command.takesArguments ? "/\(command.name) " : "/\(command.name)")
        composerBar.focus()
    }

    private func showCommandPalette() {
        guard commandPalette.isHidden else { return }
        commandPalette.alpha = 0
        commandPalette.isHidden = false
        UIView.animate(withDuration: 0.18) { self.commandPalette.alpha = 1 }
        updateSuggestions()
    }

    func hideCommandPalette() {
        guard !commandPalette.isHidden else { return }
        UIView.animate(
            withDuration: 0.15, animations: { self.commandPalette.alpha = 0 },
            completion: { _ in
                self.commandPalette.isHidden = true
                self.updateSuggestions()
            })
    }

    /// Home's composer has no session to belong to, so what is written in it belongs to where it
    /// is aimed: re-aiming the chip — or throwing the lane switch — stashes the text under the
    /// destination it was written for and hands back whatever was left unsent for the new one, the
    /// way switching chats does in a pane.
    func syncComposerDraft(to scope: DraftScope) {
        guard composerDraftScope != scope else { return }
        let carried = composerDraftText
        guard let previous = composerDraftScope else {
            composerDraftScope = scope
            if composerBar.currentText.isEmpty, composePastes.isEmpty {
                fillComposer(DraftStore.text(for: scope))
            } else {
                DraftStore.record(carried, for: scope)
            }
            return
        }
        DraftStore.record(carried, for: previous)
        composerDraftScope = scope
        fillComposer(DraftStore.text(for: scope))
    }
}
