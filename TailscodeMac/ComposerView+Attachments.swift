import AppKit
import CodingAgentKit
import TailscodeCore

extension ComposerView {
    var attachmentsSupported: Bool {
        backend?.capabilities.supportsAttachments != false
    }

    func attachMenuRows() -> [PillsRow.MenuRow] {
        let able = abilities
        if let reason = able.unavailableReason(supportsAttachments: attachmentsSupported) {
            return [PillsRow.MenuRow(reason)]
        }
        var rows = [
            PillsRow.MenuRow(
                able.videos ? Localized.text("Attach files or videos…") : Localized.text("Attach files…"),
                subtitle: able.attachLimit
            ) { [weak self] in
                self?.pickAttachments()
            }
        ]
        guard able.vision else { return rows }
        rows.append(
            PillsRow.MenuRow(
                Localized.text("Paste image"),
                subtitle: Localized.text("From the clipboard, as PNG")
            ) { [weak self] in
                self?.pasteImageAttachment()
            })
        return rows
    }

    private func pickAttachments() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            self?.attach(paths: panel.urls.map(\.path))
        }
    }

    /// Read fully at pick time, so a file edited or deleted between picking and sending still
    /// sends the bytes that were chosen; a refusal names its reason instead of shrinking a file.
    func attach(paths: [String]) {
        let able = abilities
        for path in paths {
            switch AttachmentIntake.read(path: path, carrying: able.uploads) {
            case .success(let attachment) where !able.accepts(mime: attachment.mime):
                UploadLauncher.drop(attachment, on: backend)
                onToast?(Localized.text("This model can't read %@", attachment.name))
            case .success(let attachment):
                attachments.append(attachment)
            case .failure(let refusal):
                onToast?(refusal.message)
            }
        }
        syncChips()
    }

    /// Large files start for the chat's server the moment they are in the box.
    func syncChips() {
        UploadLauncher.begin(attachments, on: backend)
        chips.set(attachments, carry: carry, pastes: pastes)
        onAttachmentsChanged?()
    }

    /// A long paste waits beside the box as a chip rather than in it, and is part of the draft
    /// from the moment it lands.
    func addPaste(_ paste: FoldedPaste) {
        pastes.append(paste)
        syncChips()
        recordDraftNow()
    }

    func removePaste(_ id: String) {
        pastes.removeAll { $0.id == id }
        syncChips()
        recordDraftNow()
    }

    /// A fold someone wants to change goes back into the box as the words it is, where the caret
    /// is, and stops being a chip.
    func unfoldPaste(_ id: String) {
        guard let paste = pastes.first(where: { $0.id == id }) else { return }
        pastes.removeAll { $0.id == id }
        syncChips()
        editor.insertAtCaret(paste.text)
        recordDraftNow()
        takeFocus()
    }

    /// A change to the folds is a change to the draft that no keystroke announced.
    private func recordDraftNow() {
        guard let draftScope else { return }
        let text = draftText
        DraftStore.record(text, for: draftScope)
        lastRecordedDraft = text
    }

    private func pasteImageAttachment() {
        guard PasteboardPicture.read(from: .general, { [weak self] in self?.takePicture($0) })
        else {
            onToast?(Localized.text("The clipboard holds no picture."))
            return
        }
    }

    /// ⌘V is an attach as much as a paste. What the clipboard is holding is read into the shape
    /// Core decides against, and only a paste that is words is handed back to the text view — so
    /// the ordinary case keeps AppKit's own undo, selection and smart-quote behaviour, and a
    /// screenshot or a file copied in the Finder becomes a chip instead of nothing at all. A
    /// picture the source wrote only as TIFF lands once it is encoded, without holding the window.
    func takeClipboard() -> Bool {
        let pasteboard = NSPasteboard.general
        var offer = ClipboardOffer()
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], !urls.isEmpty {
            offer.paths = urls.filter(\.isFileURL).map(\.path)
        }
        if offer.paths.isEmpty {
            if PasteboardPicture.read(from: pasteboard, { [weak self] in self?.takePicture($0) }) {
                return true
            }
            offer.text = pasteboard.string(forType: .string)
        }
        return take(offer)
    }

    /// A picture read off a pasteboard, decided like any paste; nil is one that did not decode.
    func takePicture(_ image: ClipboardImage?) {
        guard let image else {
            onToast?(Localized.text("The clipboard holds no picture."))
            return
        }
        _ = take(ClipboardOffer(images: [image]))
    }

    private func take(_ offer: ClipboardOffer) -> Bool {
        let plan = PasteIntake.plan(
            for: offer, abilities: abilities, alreadyNamed: pastedImageCount, folding: true)
        pastedImageCount = plan.named
        if let notice = plan.notices.first { onToast?(notice) }
        if let text = plan.text { return pasteLinksChat(text) }
        if let fold = plan.fold {
            addPaste(fold)
            return true
        }
        guard !plan.attachments.isEmpty else { return !plan.notices.isEmpty }
        attachments.append(contentsOf: plan.attachments)
        syncChips()
        return true
    }
}
