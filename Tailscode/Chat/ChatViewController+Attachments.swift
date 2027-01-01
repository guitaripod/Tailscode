import MidgarCore
import TailscodeCore
import CodingAgentKit
import PhotosUI
import UIKit

extension ChatViewController {
    /// A model that takes no images can still take files — the agent opens those
    /// on the server — so the affordance survives a switch to a text-only model.
    var canAttachAnything: Bool {
        viewModel.canAttachImages || viewModel.canAttachFiles
    }

    /// Keeps the attach affordance in sync with what the selected model can
    /// actually see: hides the picker for text-only models and drops pending
    /// image attachments that a model switch made unsendable.
    func refreshAttachmentGating() {
        let able = viewModel.abilities
        let kept = pendingAttachments.filter { able.accepts(mime: $0.mime) }
        if kept.count != pendingAttachments.count {
            let dropped = pendingAttachments.count - kept.count
            UploadLauncher.drop(pendingAttachments.filter { !able.accepts(mime: $0.mime) }, on: viewModel.backend)
            pendingAttachments = kept
            updateAttachmentStrip()
            presentToast(ModelAbilities.dropped(dropped))
        }
        composer.showsAttach = canAttachAnything
    }
}

extension ChatViewController: UIDocumentPickerDelegate {
    func documentPicker(
        _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
    ) {
        let taken = urls.prefix(room(for: urls.count))
        let attached = taken.filter { attachFile(at: $0, quiet: true) }
        guard !attached.isEmpty else { return }
        Theme.Haptics.success()
        updateAttachmentStrip()
        UIAccessibility.post(
            notification: .announcement, argument: Self.attachedNote(names: attached.map(\.lastPathComponent)))
    }

    /// How many more this send can carry, said once rather than discovered one refusal at a time.
    func room(for asked: Int) -> Int {
        let free = max(0, Self.attachmentCountLimit - pendingAttachments.count)
        if asked > free {
            presentToast(
                String(
                    localized:
                        "A message carries \(Self.attachmentCountLimit) attachments — the rest were left out."
                ))
        }
        return free
    }

    private static func attachedNote(names: [String]) -> String {
        guard names.count > 1 else { return String(localized: "\(names[0]) attached.") }
        return String(localized: "\(names.count) attached.")
    }

    /// The whole payload rides base64-encoded inside the send, whose timeout
    /// scales with its size — so an oversized file is refused up front instead
    /// of failing halfway into a turn.
    static let attachmentSizeLimit = 8 * 1024 * 1024

    /// Answers whether the file made it, so a selection of several can say what happened once
    /// instead of stacking a toast per file over the composer.
    @discardableResult
    private func attachFile(at url: URL, quiet: Bool = false) -> Bool {
        let name = url.lastPathComponent
        let able = viewModel.abilities
        let file: PendingAttachment
        switch AttachmentIntake.read(path: url.path, carrying: able.uploads, moving: true) {
        case .success(let read): file = read
        case .failure(let refusal):
            presentToast(refusal.message)
            return false
        }
        let mime =
            file.carried?.mime ?? UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
            ?? "application/octet-stream"
        guard able.accepts(mime: mime) else {
            UploadLauncher.drop(file, on: viewModel.backend)
            presentToast(
                mime.hasPrefix("image/") || mime.hasPrefix("video/")
                    ? String(localized: "This model can't see images.")
                    : String(localized: "This model can't read \(name)."))
            return false
        }
        pendingAttachments.append(
            file.carried == nil ? PromptAttachment(mime: mime, filename: name, data: file.data) : file.prompt)
        guard !quiet else { return true }
        Theme.Haptics.success()
        updateAttachmentStrip()
        UIAccessibility.post(notification: .announcement, argument: Self.attachedNote(names: [name]))
        return true
    }
}

extension ChatViewController: PromptEnhanceOverlayDelegate {
    func enhanceOverlay(_ overlay: PromptEnhanceOverlay, didChoose prompt: EnhancedPrompt) {
        MidgarLog.info(
            "enhance: chose card \"\(prompt.label)\" (\(prompt.text.count) chars)", category: .ui)
        Theme.Haptics.success()
        isApplyingEnhancedPrompt = true
        composer.setDraft(ChipSeats.keeping(prompt.text, from: composer.rawText), focus: true)
        isApplyingEnhancedPrompt = false
        flushDraft()
        overlay.requestDismiss()
    }

    func enhanceOverlay(_ overlay: PromptEnhanceOverlay, didCopy prompt: EnhancedPrompt) {
        UIPasteboard.general.string = prompt.text
        Theme.Haptics.success()
        presentToast(String(localized: "Enhanced prompt copied."))
    }

    func enhanceOverlayDidRequestRetry(_ overlay: PromptEnhanceOverlay) {
        Theme.Haptics.tap()
        enhancement.retry()
    }

    func enhanceOverlayDidDismiss(_ overlay: PromptEnhanceOverlay) {
        if enhanceOverlay === overlay { enhanceOverlay = nil }
        composer.setEnhanceHint(enhancement.hasFreshSuggestions)
    }
}

extension ChatViewController: PHPickerViewControllerDelegate {
    /// A whole selection, kept in the order it was chosen and read by the intake a paste and a drop
    /// use. The strip only grows once they are all in: a row that reshuffles itself while somebody
    /// watches is a row they have to re-read.
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        take(results.map(\.itemProvider))
    }

    func updateAttachmentStrip() {
        predictionBoxChanged()
        let before = Set(stripKeys)
        attachmentStrip.clear()
        var keys: [String] = []
        var arrived: [UIView] = []
        func seat(_ chip: UIView, as key: String) {
            attachmentStrip.add(chip)
            keys.append(key)
            if !before.contains(key) { arrived.append(chip) }
        }
        for paste in pendingPastes {
            let id = paste.id
            seat(
                PasteChip(
                    paste: paste, onOpen: { [weak self] in self?.readPaste(id) },
                    onRemove: { [weak self] in self?.removePaste(id) }),
                as: "paste:\(id)")
        }
        for (index, attachment) in pendingAttachments.enumerated() {
            let remove: () -> Void = { [weak self] in
                guard let self, self.pendingAttachments.indices.contains(index) else { return }
                let gone = self.pendingAttachments.remove(at: index)
                UploadLauncher.drop([gone], on: self.viewModel.backend)
                self.updateAttachmentStrip()
                if self.pendingAttachments.isEmpty {
                    self.composer.showsAttach = self.canAttachAnything
                }
            }
            let studio: @MainActor (StudioErrand) -> Void = { [weak self] errand in
                guard let self else { return }
                StudioCourier.carry(attached: PendingAttachment(attachment), for: errand, over: self) {
                    [weak self] in self?.presentToast($0)
                }
            }
            guard attachment.carriedID == nil else {
                let chip = AttachmentChip(carrying: PendingAttachment(attachment), onRemove: remove)
                chip.offerStudio(StudioErrand.offered(mime: attachment.mime), act: studio)
                seat(chip, as: "carried:\(attachment.carriedID ?? "")")
                continue
            }
            let image = attachment.mime.hasPrefix("image/") && attachment.data != nil
                ? UIImage(data: attachment.data!) : nil
            let chip = AttachmentChip(
                label: attachment.filename ?? attachment.mime, image: image, onRemove: remove)
            if attachment.data != nil {
                chip.offerStudio(StudioErrand.offered(mime: attachment.mime), act: studio)
            }
            seat(chip, as: "file:\(attachment.filename ?? attachment.mime):\(attachment.data?.count ?? 0)")
        }
        if let chip = gathering.chip { seat(chip, as: "gathering") }
        stripKeys = keys
        attachmentStrip.isHidden = pendingAttachments.isEmpty && pendingPastes.isEmpty && gathering.chip == nil
        composer.carriesAttachments = !pendingAttachments.isEmpty || !pendingPastes.isEmpty
        view.setNeedsLayout()
        land(arrived, moved: Set(keys) != before)
    }

    /// What was just clipped to the message arrives with weight: it grows into its place on a
    /// spring, where it used to be there on the next frame as if it always had been. The strip
    /// is laid out first and only the chip moves, because a chip that has never been laid out
    /// has no place to grow from.
    private func land(_ arrived: [UIView], moved: Bool) {
        guard moved, !arrived.isEmpty, isViewLoaded, view.window != nil else { return }
        UIView.performWithoutAnimation {
            view.layoutIfNeeded()
            attachmentStrip.showEnd()
        }
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        for chip in arrived {
            chip.alpha = 0
            chip.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        }
        UIView.animate(
            withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.62, initialSpringVelocity: 0.4,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            for chip in arrived {
                chip.alpha = 1
                chip.transform = .identity
            }
        }
    }
}
