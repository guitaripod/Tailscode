import AppKit
import CodingAgentKit
import TailscodeCore

extension ComposerView {
    func configureEditor() {
        editor.onPaste = { [weak self] in self?.takeClipboard() ?? false }
        // AppKit enables Paste only for a pasteboard a plain text view can take, and a screenshot or a copied
        // picture is none: without this answer ⌘V is dead on a clipboard that holds only a picture, while
        // `takeClipboard` (the paste itself) already turns it into an attachment chip.
        editor.onCanPaste = { PasteboardPicture.holds(.general) }
        editor.onChanged = { [weak self] in self?.editorContentChanged() }
        wireVim()
        editor.onChipPressed = { [weak self] location in self?.openChipMenu(at: location) }

        sendButton.title = Localized.text("Send")
        sendButton.bezelStyle = .rounded
        sendButton.keyEquivalent = "\r"
        sendButton.keyEquivalentModifierMask = [.command]
        sendButton.target = self
        sendButton.action = #selector(sendTapped)
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        sendButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        editor.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    func configureLayout() {
        let editorRow = NSStackView(views: [editor, dictation.button, sendButton])
        editorRow.orientation = .horizontal
        editorRow.alignment = .bottom
        editorRow.spacing = MacTheme.Spacing.s
        editorRow.translatesAutoresizingMaskIntoConstraints = false

        let column = FillingStack(views: [chips, peerLines, editorRow, pills])
        column.spacing = MacTheme.Spacing.s
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)

        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        chips.onRemove = { [weak self] id in
            guard let self else { return }
            for gone in self.attachments where gone.id == id { UploadLauncher.drop(gone, on: self.backend) }
            self.attachments.removeAll { $0.id == id }
            self.syncChips()
        }
        chips.onStudio = { [weak self] attachment, errand in
            StudioCourier.carry(attached: attachment, for: errand, in: self?.window) { [weak self] in
                self?.onToast?($0)
            }
        }
        chips.onClearCarry = { [weak self] in self?.carry = nil }
        chips.onOpenPaste = { [weak self] id in
            guard let self, let paste = self.pastes.first(where: { $0.id == id }) else { return }
            self.onReadPaste?(paste)
        }
        chips.onRemovePaste = { [weak self] id in self?.removePaste(id) }
        completion.onPick = { [weak self] command in
            self?.accept(command)
        }
        completion.onBrowse = { [weak self] in self?.onBrowseCommands?() }
    }

    func wirePills() {
        pills.onDial = { [weak self] in self?.pressModelPill() }
        pills.onDialNear = { [weak self] in self?.readyPickers(after: .zero) }
        pills.onDialStep = { [weak self] delta in self?.stepEffort(by: delta) }
        pills.onDialRestate = { [weak self] in self?.refreshPills() }
        pills.onCommands = { [weak self] in self?.openCommandPalette() }
        pills.attachRows = { [weak self] in self?.attachMenuRows() ?? [] }
        pills.onStop = { [weak self] in self?.onStop?() }
        pills.onCall = { [weak self] in self?.onCall?() }
        pills.onLane = { [weak self] lane in self?.onLane?(lane) }
    }

    /// Everything worth knowing about the session besides its transcript, fetched once per open
    /// and remembered: the models the server offers and the commands it resolves. The catalog is
    /// watched rather than asked once — a server asked while it restarts must not be remembered as
    /// having no models, so the ask retries and every answer re-paints the pills and an open sheet.
    func loadSessionExtras(entry: SessionEntry, backend: any CodingAgentBackend) {
        let sessionID = entry.session.id
        let profileID = entry.profileID
        let directory = entry.session.directory
        catalogWatch?.cancel()
        catalogWatch = Task { [weak self] in
            for await reading in ModelCatalogWatch.readings(
                profileID: profileID, backend: backend)
            {
                guard let self, self.entry?.session.id == sessionID else { return }
                self.modelsByProfile[profileID] = reading.models
                self.reachableByProfile[profileID] = reading.reachable
                self.models = reading.models
                self.modelSheet?.update(sources: self.modelSources(), quotas: self.quotasForModels?())
                self.refreshPills()
                if self.keepsPickersReady { self.readyPickers() }
            }
        }
        Task { [weak self] in
            let commands = (try? await backend.availableCommands(directory: directory)) ?? []
            guard let self else { return }
            self.commandsBySession[sessionID] = commands
            guard self.entry?.session.id == sessionID else { return }
            self.commands = commands
            self.refreshPills()
        }
    }

    static func preferenceKey(_ entry: SessionEntry) -> String {
        "\(entry.profileID)/\(entry.session.id)"
    }

    func setEditorText(_ text: String, caretAtEnd: Bool) {
        editor.setText(text, caretAtEnd: caretAtEnd)
    }

    func restoreDraft(for entry: SessionEntry) {
        let draft = DraftStore.text(
            for: .chat(profileID: entry.profileID, sessionID: entry.session.id))
        openKept(draft)
        lastRecordedDraft = draft
        editor.restartVim()
        updateVimUI()
    }

    @objc private func sendTapped() {
        if dictation.stopAndSend() { return }
        sendNow()
    }
}
