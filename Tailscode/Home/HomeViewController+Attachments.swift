import TailscodeCore
import CodingAgentKit
import PhotosUI
import UIKit

/// The ask lane's own furniture: what it offers while it is empty, what it can be handed, and what
/// it says when the machine on the other end refuses to mint a conversation.
extension HomeViewController {
    /// The ask lane keeps nothing above the box: its actions and the questions asked before are
    /// one summon away on the bar's bolt. All that is said here is that there is no machine yet.
    func updateSuggestions() {
        let stranded = askLane == .ask && !composerBar.isHidden && composerAim == nil
        if stranded { suggestions.update(note: QuickAskWords.noServers) }
        setAccessory(suggestions, visible: stranded)
    }

    /// Gives what stands over the box its place at once and fades it in there, so one that comes and goes
    /// within a fade is never left standing on the row of pills.
    private func setAccessory(_ view: UIView, visible: Bool) {
        guard view.isHidden == visible else { return }
        UIView.performWithoutAnimation {
            view.isHidden = !visible
            view.alpha = 0
            self.view.layoutIfNeeded()
        }
        guard visible else { return }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            view.alpha = 1
        }
    }

    /// What the aim can be handed, re-read whenever either half of it moves. A picture already in
    /// the strip that the new model cannot read is dropped out loud rather than carried to a send
    /// the other machine would refuse.
    func refreshAbilities(for aim: ComposerAim) {
        let backend = viewModel.backend(forProfileID: aim.profile.id)
        let abilities = self.abilities
        Task { await UploadLauncher.ask(backend) }
        composerBar.showsAttach = abilities.attachments
        offerBar()
        let kept = attachments.filter { abilities.accepts(mime: $0.mime) }
        let dropped = attachments.count - kept.count
        if dropped > 0 {
            for gone in attachments where !abilities.accepts(mime: gone.mime) { UploadLauncher.drop(gone, on: backend) }
            attachments = kept
            toast(QuickAskComposition.droppedNotice(count: dropped))
        }
        refreshAttachments()
    }

    /// What the aim takes, read as it is asked for: a server says what it can do a moment after the box
    /// is aimed at it.
    var abilities: ModelAbilities {
        guard let aim = composerAim else { return .words }
        let backend = viewModel.backend(forProfileID: aim.profile.id)
        return ModelAbilities.resolve(
            supportsAttachments: backend?.capabilities.supportsAttachments ?? false,
            model: modelCapabilities(for: aim),
            camera: UIImagePickerController.isSourceTypeAvailable(.camera),
            uploads: backend?.capabilities.supportsUploads ?? false)
    }

    private func modelCapabilities(for aim: ComposerAim) -> ModelCapabilities? {
        guard let selection = modelChoices[aim.memoryKey]?.model else { return nil }
        return ModelCatalog.cached(for: aim.profile.id).first {
            $0.providerID == selection.providerID && $0.id == selection.modelID
        }?.capabilities
    }

    /// The machine the box is aimed at, which its large files go to while the words are written.
    var composerBackend: (any CodingAgentBackend)? {
        composerAim.flatMap { viewModel.backend(forProfileID: $0.profile.id) }
    }

    func refreshAttachments() {
        UploadLauncher.begin(attachments, on: composerBackend)
        attachmentStrip.update(
            attachments, carry: composeCarry, pastes: composePastes, gathering: gathering.chip)
        composerBar.carriesAttachments = !attachments.isEmpty || !composePastes.isEmpty
        setAccessory(
            attachmentStrip,
            visible: !attachments.isEmpty || composeCarry != nil || !composePastes.isEmpty
                || gathering.chip != nil)
        updateSuggestions()
    }

    func attach(_ attachment: PendingAttachment) {
        guard abilities.accepts(mime: attachment.mime) else {
            toast(String(localized: "This model can't read \(attachment.name)."))
            UploadLauncher.drop(attachment, on: composerBackend)
            return
        }
        attachments.append(attachment)
        Theme.Haptics.success()
        refreshAttachments()
    }

    /// A picker an action opened has handed over all it will: an action that sends at once goes
    /// now, and one whose picker was called off keeps its words in the box unsent.
    func finishActionPick(picked: Bool) {
        guard sendsAfterAttach else { return }
        guard picked else {
            sendsAfterAttach = false
            return
        }
        sendHeldAction()
    }

    func attach(data: Data, name: String, mime: String) {
        guard data.count <= AttachmentIntake.byteCap else {
            toast(
                String(
                    localized:
                        "\(name) is \(AttachmentIntake.sizeText(data.count)) — the cap is 8 MB."))
            return
        }
        attach(PendingAttachment(name: name, mime: mime, data: data))
    }

    func presentPhotoPicker() {
        Theme.Haptics.tap()
        let picker = PHPickerViewController(configuration: VideoPicking.photos(abilities, limit: 5))
        picker.delegate = self
        present(picker, animated: true)
    }

    func presentCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return }
        Theme.Haptics.tap()
        let picker = VideoPicking.camera(abilities)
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

    /// The pasteboard, taken for what it is holding: pictures and files become attachments, words
    /// go into the box where the caret is.
    func pasteFromClipboard() {
        let pasteboard = UIPasteboard.general
        let providers = pasteboard.itemProviders
        let things = providers.filter { PhoneClipboard.shape(of: $0) != .words }
        if things.count < providers.count, let text = pasteboard.string, !text.isEmpty {
            composerBar.insertText(text)
        }
        guard !providers.isEmpty else {
            toast(String(localized: "The clipboard holds nothing to send."))
            return
        }
        take(things)
    }

    func take(_ providers: [NSItemProvider], then: (() -> Void)? = nil) {
        guard !providers.isEmpty else { return }
        gathering.onChange = { [weak self] in self?.refreshAttachments() }
        gathering.gather(providers, carrying: abilities.uploads) { [weak self] holding in
            self?.take(holding)
            then?()
        }
    }

    /// What was pasted, dropped or brought in from another app, planned by the intake every
    /// client uses and said once rather than a toast per file.
    func take(_ holding: PhoneClipboard.Holding) {
        defer { holding.release() }
        let plan = PasteIntake.plan(
            for: holding.offer, abilities: abilities, alreadyNamed: pastedImageCount)
        pastedImageCount = plan.named
        let notices = holding.notices + plan.notices
        if !plan.attachments.isEmpty {
            attachments.append(contentsOf: plan.attachments)
            Theme.Haptics.success()
            refreshAttachments()
        }
        if let notice = notices.first { toast(notice) }
    }

    func toast(_ message: String, offer: StudioOffer? = nil) {
        ToastView(message: message, offer: offer).flash(in: view, above: composerBar.topAnchor)
    }

    /// The picture lane says what became of a picture handed to it, and what the machine said, while the
    /// Studio's own screen is not up to say it.
    func hearStudio() {
        guard composerBar.lane == .image, presentedViewController?.isBeingDismissed != false else { return }
        ImageStudio.shared.noticeHandler = { [weak self] line, offer in self?.toast(line, offer: offer) }
    }

    func showFailure(_ failure: NewChatFailure) {
        lastFailure = failure
        failureCard.show(failure)
        setAccessory(failureCard, visible: true)
        UIAccessibility.post(notification: .announcement, argument: failure.spoken)
    }

    func dismissFailure() {
        guard lastFailure != nil else { return }
        lastFailure = nil
        setAccessory(failureCard, visible: false)
    }

    /// The remedy, applied and the send retried on the spot — somebody who tapped "Use :4098"
    /// asked for an answer, not for a settings screen.
    func applyFix() {
        guard let failure = lastFailure else { return }
        Theme.Haptics.tap()
        dismissFailure()
        switch failure.fix {
        case .none:
            break
        case .retry:
            guard let attempt = lastAttempt else { return }
            mint(aim: attempt.aim, send: attempt.send)
        case .editServer(let profileID):
            guard let profile = viewModel.servers.first(where: { $0.id == profileID }) else {
                return
            }
            let editor = ServerEditViewController(profile: profile)
            editor.onSaved = { [weak self] _ in
                guard let self else { return }
                self.viewModel.refreshSources()
                self.dismiss(animated: true) { self.retryLastAttempt() }
            }
            present(UINavigationController(rootViewController: editor), animated: true)
        case .repoint(let profileID, let url, _):
            guard var profile = viewModel.servers.first(where: { $0.id == profileID }) else {
                return
            }
            let password = ConnectionController.shared.password(for: profile.id)
            profile.baseURL = url
            do {
                try ConnectionController.shared.save(profile, password: password)
                viewModel.refreshSources()
                retryLastAttempt()
            } catch {
                showFailure(
                    NewChatDiagnosis.failure(
                        server: NewChatServer(
                            profileID: profile.id, name: profile.name, backend: profile.backend,
                            address: ServerLabel.address(profile)),
                        directory: nil, error: AgentErrorText.readable(error), witness: .unknown))
            }
        }
    }

    /// The aim is re-read rather than replayed: a fix that changed the server changed the profile
    /// the attempt was holding, and minting against the stale one would fail the same way twice.
    private func retryLastAttempt() {
        guard let attempt = lastAttempt, let aim = composerAim else { return }
        mint(aim: aim, send: attempt.send)
    }

    func presentEnhanceOverlay(original: String) {
        enhanceOverlay?.removeFromSuperview()
        let overlay = PromptEnhanceOverlay()
        overlay.delegate = self
        overlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: composerBar.topAnchor),
        ])
        enhanceOverlay = overlay
        overlay.render(enhancement.status, original: original)
        view.layoutIfNeeded()
        let anchor = composerBar.sendControlAnchor
        let origin = anchor.convert(
            CGPoint(x: anchor.bounds.midX, y: anchor.bounds.midY), to: overlay)
        overlay.animateIn(fromButtonCenter: origin)
    }

    func handleEnhancementStatus(_ status: PromptEnhancementController.Status) {
        composerBar.setEnhanceHint(enhancement.hasFreshSuggestions)
        enhanceOverlay?.render(status, original: enhancement.latestInput)
    }
}

extension HomeViewController: PromptEnhanceOverlayDelegate {
    func enhanceOverlay(_ overlay: PromptEnhanceOverlay, didChoose prompt: EnhancedPrompt) {
        Theme.Haptics.success()
        composerBar.setDraft(prompt.text, focus: true)
        if enhancement.mode == .image { ImageStudio.shared.followWriter(aspect: prompt.aspect) }
        overlay.requestDismiss()
    }

    func enhanceOverlay(_ overlay: PromptEnhanceOverlay, didCopy prompt: EnhancedPrompt) {
        UIPasteboard.general.string = prompt.text
        Theme.Haptics.success()
        toast(String(localized: "Enhanced prompt copied."))
    }

    func enhanceOverlayDidRequestRetry(_ overlay: PromptEnhanceOverlay) {
        Theme.Haptics.tap()
        enhancement.retry()
    }

    func enhanceOverlayDidDismiss(_ overlay: PromptEnhanceOverlay) {
        if enhanceOverlay === overlay { enhanceOverlay = nil }
        composerBar.setEnhanceHint(enhancement.hasFreshSuggestions)
    }
}

extension HomeViewController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard !results.isEmpty else { return finishActionPick(picked: false) }
        take(results.map(\.itemProvider)) { [weak self] in self?.finishActionPick(picked: true) }
    }
}

extension HomeViewController: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        picker.dismiss(animated: true)
        if let video = VideoPicking.recorded(info, number: pastedImageCount + 1) {
            switch video {
            case .success(let video):
                pastedImageCount += 1
                attach(video)
            case .failure(let refusal): toast(refusal.message)
            }
            return finishActionPick(picked: true)
        }
        guard let image = info[.originalImage] as? UIImage,
            let data = image.jpegData(compressionQuality: 0.9)
        else { return finishActionPick(picked: false) }
        pastedImageCount += 1
        attach(data: data, name: "photo-\(pastedImageCount).jpg", mime: "image/jpeg")
        finishActionPick(picked: true)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        finishActionPick(picked: false)
    }
}

extension HomeViewController: UIDocumentPickerDelegate {
    func documentPicker(
        _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
    ) {
        for url in urls {
            switch AttachmentIntake.read(path: url.path, carrying: abilities.uploads, moving: true) {
            case .success(let attachment): attach(attachment)
            case .failure(let refusal): toast(refusal.message)
            }
        }
        finishActionPick(picked: !urls.isEmpty)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finishActionPick(picked: false)
    }
}

/// A picture dragged onto the front door is a question about that picture: the drop is taken where
/// it lands, on any part of the screen, because aiming at a 32-point paperclip with something held
/// in the other hand is not a gesture anybody should have to make.
extension HomeViewController: UIDropInteractionDelegate {
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool
    {
        abilities.attachments && !composerBar.isHidden
    }

    func dropInteraction(
        _ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession
    ) -> UIDropProposal {
        UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        let providers = session.items.map(\.itemProvider)
        take(providers.filter { PhoneClipboard.shape(of: $0) != .words })
        for provider in providers where PhoneClipboard.shape(of: provider) == .words {
            _ = provider.loadObject(ofClass: String.self) { [weak self] words, _ in
                guard let words, !words.isEmpty else { return }
                Task { @MainActor in self?.composerBar.insertText(words) }
            }
        }
    }
}

