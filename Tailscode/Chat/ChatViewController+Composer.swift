import MidgarCore
import TailscodeCore
import CodingAgentKit
import PhotosUI
import UIKit

extension ChatViewController {
    /// Puts a waiting message in the composer to be rewritten. The entry stays in the queue and
    /// keeps its place; only sending replaces it.
    func editQueued(_ row: QueueRow) {
        guard row.canEdit else { return }
        let send = row.editable
        editingQueued = row.id
        composer.isEditingQueued = true
        fillComposer(send.text)
        composer.becomeFirstResponder()
        if !send.attachments.isEmpty {
            pendingAttachments = send.attachments
            composer.showsAttach = canAttachAnything
            updateAttachmentStrip()
        }
        Theme.Haptics.selection()
        renderPending()
    }

    /// ↑ in an empty composer takes back the last thing written — the one being reconsidered.
    /// Only from an empty box: in a half-typed paragraph that key is moving the caret, and taking
    /// it would be the worse bug.
    @objc func takeBackLastQueued() {
        let display = viewModel.queueDisplay
        guard
            QueueReading.upArrowOpensLast(composerText: composedText, display: display),
            let last = display.last
        else { return }
        editQueued(last)
    }

    private func finishQueuedEdit(_ text: String) -> Bool {
        guard let id = editingQueued else { return false }
        editingQueued = nil
        let row = viewModel.queueDisplay.row(id: id)
        composer.isEditingQueued = false
        let attachments = pendingAttachments
        pendingAttachments = []
        composer.showsAttach = canAttachAnything
        updateAttachmentStrip()
        guard let row else {
            giveBackEditedWords(text, attachments: attachments)
            viewModel.onError?(QueueReading.alreadySent)
            return true
        }
        viewModel.replaceQueued(row, text: text, attachments: attachments) { [weak self] in
            self?.giveBackEditedWords(text, attachments: attachments)
        }
        DraftStore.clear(draftScope)
        return true
    }

    /// The words of a message the server started while it was being rewritten go back into the
    /// box, because the rewrite can no longer land and losing them would be the worse outcome.
    private func giveBackEditedWords(_ text: String, attachments: [PromptAttachment]) {
        fillComposer(text)
        guard !attachments.isEmpty else { return }
        pendingAttachments = attachments
        composer.showsAttach = canAttachAnything
        updateAttachmentStrip()
    }
}

extension ChatViewController: ComposerViewDelegate, PendingSendCellDelegate {
    /// A typed slash goes where the palette would have sent it — the person who types the whole
    /// command should not get different behaviour from the person who tapped the row. Anything
    /// the server has never heard of goes out as the words that were written: the server is the
    /// authority on its own grammar.
    func composerDidSend(_ typed: String) {
        noteOftenSaid(typed)
        clearPredictionForSend()
        endMentions()
        hideCommandPalette()
        let text = PasteFold.wrap(typed, pastes: pendingPastes)
        let commandText = PasteFold.inline(typed, pastes: pendingPastes)
        if !pendingPastes.isEmpty {
            pendingPastes = []
            updateAttachmentStrip()
        }
        if finishQueuedEdit(text) { return }
        switch SlashDispatch.decide(
            text: commandText, commands: viewModel.composerCommands,
            supportsCompaction: viewModel.supportsCompaction,
            resolvesFromPromptText: viewModel.resolvesCommandsFromPromptText,
            supportsDesign: viewModel.supportsDesign, supportsDelegate: viewModel.supportsDelegate)
        {
        case .compactPreflight(let instruction):
            DraftStore.clear(draftScope)
            SlashRecents.record("compact")
            presentCompactPreflight(instruction: instruction)
        case .designPreflight(let request):
            DraftStore.clear(draftScope)
            SlashRecents.record(SlashDispatch.designWord)
            composer.clear()
            presentDesignPreflight(request: request)
        case .delegatePreflight(let goal):
            DraftStore.clear(draftScope)
            SlashRecents.record(SlashDispatch.delegateWord)
            composer.clear()
            handOff(goal: goal)
        case .run(let command, let arguments):
            runServerCommand(command, arguments: arguments)
        case .plainText:
            let chips = sendingPeerChips
            sendingPeerChips = []
            if chips.isEmpty { sendDraft(text) } else { sendWithPeers(text, chips: chips) }
        }
    }

    /// - Parameter carrying: pictures and files that came with the words from somewhere other
    ///   than the composer — a quick ask handing its question over. The composer's own strip is
    ///   then left alone: what is clipped to a half-typed prompt belongs to that prompt.
    func sendDraft(
        _ text: String, model: ModelSelection? = nil, effort: String? = nil,
        attachments carrying: [PromptAttachment]? = nil, peers: [PeerRosterEntry]? = nil
    ) {
        guard
            SteerGate.steer(from: self, { [weak self] in
                self?.sendDraft(text, model: model, effort: effort, attachments: carrying, peers: peers)
            })
        else { return }
        let attachments = carrying ?? pendingAttachments
        if carrying == nil {
            pendingAttachments = []
            composer.showsAttach = canAttachAnything
            updateAttachmentStrip()
        }
        userScrolledUp = false
        animateNextRender = true
        isHandingOffEmptyState = isEmptyStateShown && emptyState.alpha > 0
        DraftStore.clear(draftScope)
        viewModel.send(text, model: model, effort: effort, attachments: attachments, peers: peers)
    }

    /// The one action a turn that said nothing offers: the same words, sent again the ordinary
    /// way. The pictures that went with them are bytes on the server rather than in this
    /// transcript, so they are deliberately not carried over — which is also the remedy when a
    /// picture is what the turn choked on.
    func askAgain(_ turn: AnswerlessTurn) {
        guard turn.offersRemedy, !viewModel.isBusy else { return }
        sendAgain(turn.prompt)
    }

    /// The last words once more, to whoever they were for: the guests they were spoken to, or the
    /// chat's own model.
    private func sendAgain(_ words: String) {
        let guests = viewModel.state.messages.last { $0.role == .user }?.addressed ?? []
        guard !guests.isEmpty else { return sendDraft(words) }
        let servers = peerServers()
        sendWithPeers(words, chips: guests.map { PeerChip(guest: $0, servers: servers) })
    }

    /// The same words again after a turn that stopped with an error, through the ordinary send.
    func retryFailed(_ turn: FailedTurn) {
        guard turn.offersRemedy, !viewModel.isBusy else { return }
        sendAgain(turn.prompt)
    }

    /// What a row that did not go offers. Sending again is the ordinary send — it keeps the row,
    /// so the words never move; editing hands them and whatever was clipped to them back to the
    /// composer and takes the row away, because two copies of the same message on screen is the
    /// confusion this row exists to prevent.
    func pendingSend(_ id: UUID, act: PendingSend.Act) {
        switch act {
        case .retry:
            Theme.Haptics.tap()
            announcedFailedSends.remove(id)
            userScrolledUp = false
            canvasForcedSend = id
            viewModel.retryPending(id: id)
        case .edit:
            guard !composerHoldsWords else {
                presentToast(Localized.text("Send or clear what is in the composer first."))
                return
            }
            guard let taken = viewModel.takeBackPending(id: id) else { return }
            announcedFailedSends.remove(id)
            fillComposer(PeerMark.handedBack(CarriedText.typed(taken.text), peers: taken.peers))
            composer.becomeFirstResponder()
            if !taken.attachments.isEmpty {
                pendingAttachments = taken.attachments
                composer.showsAttach = canAttachAnything
                updateAttachmentStrip()
            }
            Theme.Haptics.selection()
        case .discard:
            announcedFailedSends.remove(id)
            viewModel.discardPending(id: id)
            Theme.Haptics.tap()
        }
    }

    /// What a message being held for a window offers. Sending now is the ordinary send; editing
    /// hands the words back to the composer and takes the row away; not waiting leaves the words
    /// exactly where they are as the ordinary not-sent row they were before the wait.
    func pendingSend(_ id: UUID, resume act: ResumeReading.Act) {
        switch act {
        case .sendNow:
            Theme.Haptics.tap()
            announcedFailedSends.remove(id)
            userScrolledUp = false
            canvasForcedSend = id
            _ = viewModel.actOnResume(id, .sendNow)
        case .edit:
            guard !composerHoldsWords else {
                presentToast(Localized.text("Send or clear what is in the composer first."))
                return
            }
            guard let taken = viewModel.actOnResume(id, .edit) else { return }
            announcedFailedSends.remove(id)
            fillComposer(PeerMark.handedBack(CarriedText.typed(taken.text), peers: taken.peers))
            composer.becomeFirstResponder()
            if !taken.attachments.isEmpty {
                pendingAttachments = taken.attachments
                composer.showsAttach = canAttachAnything
                updateAttachmentStrip()
            }
            Theme.Haptics.selection()
        case .stopWaiting:
            _ = viewModel.actOnResume(id, .stopWaiting)
            Theme.Haptics.tap()
        }
    }

    func composerTextDidChange(_ text: String) {
        DraftStore.record(keptComposerDraft, for: draftScope)
        predictionBoxChanged()
        updateComposerPalette(for: text)
        modelDesk.draftMoved(text)
        guard !isApplyingEnhancedPrompt else { return }
        enhancement.updateInput(text)
        enhanceOverlay?.requestDismiss()
    }

    /// Holding Send always raises the on-device enhancement deck for a non-empty
    /// draft; `requestNow` decides whether to generate, ask for a little more
    /// detail, or explain that Apple Intelligence is unavailable. Model/effort
    /// selection lives on the nav bar, never here.
    func composerDidLongPressSend(from view: UIView) {
        let text = composer.currentText
        if text.isEmpty, viewModel.isBusy, !livePeerRuns.isEmpty {
            stopLeadKeepingPeers()
            return
        }
        guard !text.isEmpty else { return }
        presentSendHold(text: text, from: view)
    }

    func enhanceFromHold(_ text: String) {
        Task { [weak self] in
            guard let self else { return }
            await enhancement.refreshAvailability()
            MidgarLog.info(
                "enhance: long-press chars=\(text.count) available=\(enhancement.isAvailable) enhanceable=\(PromptEnhancementController.isEnhanceable(text))", category: .ui)
            enhancement.requestNow(for: text)
            presentEnhanceOverlay(original: text)
        }
    }

    func composerDidPasteThings(_ providers: [NSItemProvider]) {
        take(providers)
    }

    /// A paste too long for the box is read by the same intake every client uses: past the file
    /// limits it becomes the file it already is, and below them it folds into a card beside the
    /// box that still goes out as words.
    func composerDidPasteLargeText(_ text: String) {
        let plan = PasteIntake.plan(
            for: ClipboardOffer(text: text), abilities: viewModel.abilities,
            alreadyNamed: pastedImageCount, folding: true)
        pastedImageCount = plan.named
        if let words = plan.text {
            composer.insertText(words)
            return
        }
        composer.deleteSelection()
        if let fold = plan.fold {
            pendingPastes.append(fold)
            updateAttachmentStrip()
            recordComposerDraft()
            Theme.Haptics.selection()
            return
        }
        guard !plan.attachments.isEmpty else {
            if let notice = plan.notices.first { presentToast(notice) }
            return
        }
        pendingAttachments.append(contentsOf: plan.attachments.map(\.prompt))
        composer.showsAttach = true
        updateAttachmentStrip()
        Theme.Haptics.success()
        presentToast(
            String(
                localized:
                    "Attached \(text.count.formatted()) characters — sent with your next message."))
    }

    /// What the composer would send: the typed words, then each folded paste as its block.
    var composedText: String { PasteFold.wrap(composer.currentText, pastes: pendingPastes) }

    /// Whether the composer holds anything to send: typed words or a fold beside them.
    var composerHoldsWords: Bool { !composer.currentText.isEmpty || !pendingPastes.isEmpty }

    /// Puts a message's text in the composer: the words in the box and each fold it carried back
    /// beside it as a card, never its tags. Kept as the draft at once, folds and all.
    func fillComposer(_ text: String, focus: Bool = true, cursorAtEnd: Bool = false) {
        let kept = PeerMark.open(CarriedText.typed(text))
        pendingPastes = kept.pastes
        updateAttachmentStrip()
        composer.setDraft(kept.chips.isEmpty ? PeerMark.words(kept.words) : kept.words, focus: focus, cursorAtEnd: cursorAtEnd)
        composer.restoreChips(kept.chips)
        refreshPeerLines()
        recordComposerDraft()
    }

    /// A change to the folds is a change to the draft that no keystroke announced.
    func recordComposerDraft() {
        DraftStore.record(keptComposerDraft, for: draftScope)
    }

    func removePaste(_ id: String) {
        pendingPastes.removeAll { $0.id == id }
        updateAttachmentStrip()
        recordComposerDraft()
    }

    /// A fold someone wants to change goes back into the box as the words it is, where the caret
    /// is, and stops being a card.
    func unfoldPaste(_ id: String) {
        guard let paste = pendingPastes.first(where: { $0.id == id }) else { return }
        pendingPastes.removeAll { $0.id == id }
        updateAttachmentStrip()
        composer.insertText(paste.text)
        composer.focus()
        recordComposerDraft()
    }

    func readPaste(_ id: String) {
        guard let paste = pendingPastes.first(where: { $0.id == id }) else { return }
        present(
            PastedTextViewController.sheet(paste) { [weak self] in self?.unfoldPaste(id) },
            animated: true)
    }

    func composerDidTapStop() {
        Theme.Haptics.tap()
        stopLeadAndPeers()
    }

    func composerSelectionDidChange() {
        caretMoved()
    }

    /// The newest prompt in the transcript, whoever's device sent it: the words a person most
    /// often wants back are the ones they just wrote. Read from the message rather than from the
    /// row that draws it, so a paste the prompt folded comes back with it, and never a line the
    /// harness wrote in the person's place.
    func composerLastPrompt() -> String? {
        for message in viewModel.state.messages.reversed()
        where message.role == .user && !message.reportsWorkBack {
            let text = message.parts.compactMap(\.text).joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return nil
    }

    func composerDidAskForLastPrompt() {
        guard !composerHoldsWords, let last = composerLastPrompt() else { return }
        fillComposer(last, cursorAtEnd: true)
        Theme.Haptics.selection()
    }

    func composerDidBeginEditing() {
        enhancement.prewarm()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.canvasPromptIDs.isEmpty, !self.canvasRising else { return }
            self.scrollToBottom(animated: true)
        }
    }

    private func presentEnhanceOverlay(original: String) {
        hideCommandPalette()
        enhanceOverlay?.removeFromSuperview()
        let overlay = PromptEnhanceOverlay()
        overlay.delegate = self
        overlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: composer.topAnchor),
        ])
        enhanceOverlay = overlay
        overlay.render(enhancement.status, original: original)
        view.layoutIfNeeded()
        let anchor = composer.sendControlAnchor
        let origin = anchor.convert(
            CGPoint(x: anchor.bounds.midX, y: anchor.bounds.midY), to: overlay)
        overlay.animateIn(fromButtonCenter: origin)
        MidgarLog.info("enhance: overlay presented", category: .ui)
    }

    func handleEnhancementStatus(_ status: PromptEnhancementController.Status) {
        composer.setEnhanceHint(enhancement.hasFreshSuggestions)
        enhanceOverlay?.render(status, original: enhancement.latestInput)
    }

    /// Photos and files are different enough errands to be asked about rather
    /// than guessed at: an image goes to the model's vision input, a file lands
    /// on the server for the agent to open. Only the sources the current model
    /// can actually accept are offered.
    func composerAttachOptions() -> [UIMenuElement] {
        view.window?.endEditing(true)
        var actions: [UIMenuElement] = []
        if viewModel.canAttachImages {
            actions.append(
                UIAction(
                    title: VideoPicking.photosTitle(viewModel.abilities),
                    image: UIImage(systemName: "photo.on.rectangle")
                ) { [weak self] _ in self?.presentPhotoPicker() })
        } else if viewModel.canAttachFiles {
            actions.append(
                UIAction(
                    title: String(localized: "Photo Library"),
                    subtitle: String(localized: "This model can't see images."),
                    image: UIImage(systemName: "photo.on.rectangle"), attributes: .disabled
                ) { _ in })
        }
        if viewModel.canAttachFiles {
            actions.append(
                UIAction(
                    title: String(localized: "Files"), image: UIImage(systemName: "folder")
                ) { [weak self] _ in
                    self?.presentDocumentPicker()
                })
        }
        if viewModel.canAttachImages, UIImagePickerController.isSourceTypeAvailable(.camera) {
            actions.insert(
                UIAction(
                    title: VideoPicking.cameraTitle(viewModel.abilities), image: UIImage(systemName: "camera")
                ) { [weak self] _ in
                    self?.presentCamera()
                }, at: 0)
        }
        if let scan = composer.scanTextAction() { actions.append(scan) }
        if canAttachAnything, PhoneClipboard.holdsThings(UIPasteboard.general) {
            actions.append(
                UIAction(
                    title: String(localized: "Paste"), image: UIImage(systemName: "doc.on.clipboard")
                ) { [weak self] _ in self?.pasteThingsFromClipboard() })
        }
        let doors = composer.doorActions
        if !doors.isEmpty { actions.append(UIMenu(options: .displayInline, children: doors)) }
        var last = [BarPillMenu.editAction { [weak self] in self?.editBar() }]
        if asksLater {
            last.insert(
                UIAction(title: ScheduleWords.askLaterMenu, image: UIImage(systemName: "clock")) { [weak self] _ in
                    guard let self else { return }
                    self.askLater(text: self.composer.currentText, sessionID: nil)
                }, at: 0)
        }
        actions.append(UIMenu(options: .displayInline, children: last))
        return actions
    }

    /// A question with pictures usually has more than one of them, and going back through the sheet,
    /// the menu and the library for each is the same decision made four times. One pass takes as
    /// many as the send can carry.
    func presentPhotoPicker() {
        Theme.Haptics.tap()
        let picker = PHPickerViewController(
            configuration: VideoPicking.photos(viewModel.abilities, limit: Self.attachmentCountLimit))
        picker.delegate = self
        present(picker, animated: true)
    }

    /// What is in front of the phone is the other thing it has in hand: a board, a second screen,
    /// a page. One shot goes straight to the strip.
    func presentCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return }
        guard room(for: 1) > 0 else { return }
        Theme.Haptics.tap()
        let picker = VideoPicking.camera(viewModel.abilities)
        picker.delegate = self
        present(picker, animated: true)
    }

    func presentDocumentPicker() {
        Theme.Haptics.tap()
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = true
        present(picker, animated: true)
    }

    /// The whole selection rides base64-encoded inside one send, so the number is capped as well as
    /// each file's size — a picker that let someone choose thirty pictures would be offering a turn
    /// that cannot leave the phone.
    static let attachmentCountLimit = 10

    /// The words this chat knows, read from the tail of what it holds when the microphone opens.
    func dictationVocabulary() -> DictationVocabulary {
        let project = viewModel.session.directory.map { ($0 as NSString).lastPathComponent }
        return DictationVocabulary.read(
            messages: viewModel.state.messages, project: project,
            commands: viewModel.composerCommands.map(\.name))
    }
}

extension ChatViewController: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        picker.dismiss(animated: true)
        switch VideoPicking.recorded(info, number: pastedImageCount + 1) {
        case .success(let video)?:
            pastedImageCount += 1
            pendingAttachments.append(video.prompt)
            composer.showsAttach = true
            updateAttachmentStrip()
            Theme.Haptics.success()
            return
        case .failure(let refusal)?:
            presentToast(refusal.message)
            return
        case nil: break
        }
        guard let image = info[.originalImage] as? UIImage,
            let data = image.jpegData(compressionQuality: 0.9)
        else { return }
        guard data.count <= Self.attachmentSizeLimit else {
            let size = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
            presentToast(String(localized: "That picture is \(size) — attachments are capped at 8 MB."))
            return
        }
        pastedImageCount += 1
        pendingAttachments.append(
            PromptAttachment(mime: "image/jpeg", filename: "photo-\(pastedImageCount).jpg", data: data))
        composer.showsAttach = true
        updateAttachmentStrip()
        Theme.Haptics.success()
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
    }
}
