import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension ChatPane {
    /// On the server first — what this machine will actually resolve — then what the app itself
    /// can do. Picking one drops it into the composer so arguments can follow.
    func commandRows() -> [(String, String?, @Sendable () -> Void)] {
        var rows: [(String, String?, @Sendable () -> Void)] = []
        if MachineFeatures.mayKeepSchedules(backend) {
            rows.append(
                (ScheduleWords.askLaterMenu, Localized.text("Have this machine ask it at a time, or every day  ·  alt+⏎"),
                 { [weak self] in Gtk.onMain { [weak self] in
                     guard let self else { return }
                     self.host?.askLater(from: self)
                 } }))
        }
        if !watchesOnly {
            rows.append(
                ("/compact", Localized.text("Trade the transcript for a summary — with a preflight"),
                 { [weak self] in Gtk.onMain { [weak self] in
                     guard let self else { return }
                     self.host?.presentCompactPreflight(for: self)
                 } }))
        }
        rows.append(
            ("/goal", Localized.text("Set a standing goal the agent pursues"),
             { [weak self] in Gtk.onMain { [weak self] in self?.insertIntoComposer("/goal ") } }))
        if supportsDesign {
            rows.append(
                ("/design", CommandCatalogStore.designCommand.details,
                 { [weak self] in Gtk.onMain { [weak self] in
                     guard let self else { return }
                     self.host?.presentDesignPreflight(for: self, request: "")
                 } }))
        }
        if supportsDelegate {
            rows.append(
                ("/delegate", CommandCatalogStore.delegateCommand.details,
                 { [weak self] in Gtk.onMain { [weak self] in self?.handOff(goal: "") } }))
        }
        for command in commands
        where command.name != "compact" && command.name != "goal"
            && !(supportsDesign && command.name == SlashDispatch.designWord)
            && !(supportsDelegate && command.name == SlashDispatch.delegateWord)
        {
            let insertion = command.takesArguments ? "/\(command.name) " : "/\(command.name)"
            rows.append(
                ("/\(command.name)", command.details.isEmpty ? command.source.rawValue : command.details,
                 { [weak self] in Gtk.onMain { [weak self] in self?.insertIntoComposer(insertion) } }))
        }
        return rows
    }

    func actionRows() -> [(String, String?, @Sendable () -> Void)] {
        guard let entry else { return [] }
        let capabilities = backend?.capabilities
        var rows: [(String, String?, @Sendable () -> Void)] = nudgeRows()

        let saved = SavedChatStore.contains(entry)
        rows.append(
            (saved ? Localized.text("Unsave") : Localized.text("Save"),
             watchesOnly ? nil : Localized.text("A saved chat lists itself even when its server is unreachable"),
             { [weak self] in Gtk.onMain { [weak self] in self?.host?.toggleSaved(entry) } }))
        rows += masterActionRows()

        if let chapters = lastState?.chapters, chapters.count >= 2 {
            rows.append(
                (Localized.text("Chapters…"), Localized.text("%d chapters", chapters.count),
                 { [weak self] in Gtk.onMain { [weak self] in self?.openChapters(at: nil) } }))
        }
        if capabilities?.supportsRenaming == true, let backend {
            rows.append(
                (Localized.text("Rename…"), nil,
                 { [weak self] in Gtk.onMain { [weak self] in
                     self?.host?.presentRename(entry: entry, backend: backend)
                 } }))
        }
        if capabilities?.supportsForking == true, let backend {
            rows.append(
                (Localized.text("Fork"),
                 Localized.text("A new session with this history, for a different direction"),
                 { [weak self] in Gtk.onMain { [weak self] in
                     self?.host?.fork(entry: entry, backend: backend)
                 } }))
        }
        if capabilities?.supportsCompaction == true {
            rows.append(
                (Localized.text("Compact…"),
                 Localized.text("Irreversible, takes minutes"),
                 { [weak self] in Gtk.onMain { [weak self] in
                     guard let self else { return }
                     self.host?.presentCompactPreflight(for: self)
                 } }))
        }
        if supportsDelegate {
            rows.append(
                (DelegateHandoff.menuTitle, DelegateHandoff.details,
                 { [weak self] in Gtk.onMain { [weak self] in self?.handOff(goal: "") } }))
        }
        if !commands.isEmpty {
            rows.append(
                (Localized.text("All commands…"),
                 Localized.text("Browse every command this server offers"),
                 { [weak self] in Gtk.onMain { [weak self] in self?.presentCommandCatalog() } }))
        }
        if capabilities?.supportsClearing == true, let backend {
            rows.append(
                (Localized.text("Clear…"), Localized.text("Empty the conversation in place"),
                 { [weak self] in Gtk.onMain { [weak self] in
                     self?.host?.presentClear(entry: entry, backend: backend)
                 } }))
        }
        if let backend, !watchesOnly {
            rows.append(
                (Localized.text("Delete…"), Localized.text("Remove the session from its server"),
                 { [weak self] in Gtk.onMain { [weak self] in
                     self?.host?.presentDelete(entry: entry, backend: backend)
                 } }))
        }
        return rows
    }

    func composerHasFocus() -> Bool {
        guard let window = host?.windowWidget, let focused = tailscode_focused_widget(window)
        else { return false }
        return focused == entryView
    }

    /// The prompt box's own keys: the lists it has open, a paste, vim when it is on, then
    /// Return-to-send. `nil` means this pane's composer does not have focus, or has no meaning for
    /// the key, and the window should keep looking.
    func handleComposerKey(keyval: UInt32, state: UInt32) -> Bool? {
        guard composerHasFocus() else { return nil }
        refreshPrediction()
        let control = state & Keymap.control != 0
        let shift = state & Keymap.shift != 0
        let isReturn = keyval == Keymap.enter || keyval == Keymap.keypadEnter

        if let taken = handleCompletionKey(keyval: keyval, control: control) { return taken }
        if let taken = handlePeerKey(keyval: keyval, state: state) { return taken }

        if keyval == Keymap.tab, !control, !shift, acceptPrediction() {
            return true
        }

        if isReturn, state & KeyChord.altMask != 0 {
            host?.askLater(from: self)
            return true
        }
        if control, !shift, Keymap.scalar(keyval) == "v", host?.pendingChords.isEmpty != false {
            pasteIntoComposer()
            return true
        }
        if editor.hasVim, let taken = handleVimKey(keyval: keyval, state: state) { return taken }

        if keyval == Keymap.up || keyval == 0xFF97, !control, !shift, takeBackLastQueued() {
            return true
        }

        if isReturn, !shift, Preferences.sendOnReturn || control {
            sendFromComposer()
            return true
        }
        if isReturn, shift || !Preferences.sendOnReturn { return false }
        return nil
    }

    /// The keys of the command list over the box. While it only shows what a command takes there is
    /// nothing to choose, and the arrows and Tab stay the draft's. Esc closes either, and with vim on
    /// it leaves INSERT in the same press, the way vim closes a menu of its own.
    private func handleCompletionKey(keyval: UInt32, control: Bool) -> Bool? {
        guard completionShown else { return nil }
        if keyval == Keymap.escape {
            completion.dismiss()
            return editor.hasVim ? nil : true
        }
        guard let command = completion.selected else { return nil }
        let letter = control ? Keymap.scalar(keyval) : nil
        if keyval == Keymap.tab {
            acceptSlashCommand(command)
        } else if keyval == Keymap.down || letter == "n" {
            completion.move(by: 1)
        } else if keyval == Keymap.up || keyval == Keymap.shiftTab || letter == "p" {
            completion.move(by: -1)
        } else {
            return nil
        }
        return true
    }

    /// What the transcript is actually made of, for the driver: a message's role, the head of its
    /// id and how many characters it is carrying. A count alone says the transcript grew and never
    /// says whether the same answer arrived twice under two names, which is exactly the question a
    /// duplicate asks.
    static func driverCensus(of messages: [ChatMessage]) -> String {
        let census = messages.map { message -> String in
            let text = message.parts.reduce(into: 0) { total, part in
                if case .text(let value) = part.kind { total += value.count }
            }
            return "\(message.role.rawValue.prefix(1)):\(message.id.prefix(8))/\(text)"
        }
        return "[" + census.joined(separator: " ") + "]"
    }

    /// Typing `/word` offers what it could become, right above the prompt box, through the same
    /// popover the quick ask paints — one list, so neither composer can learn something the other
    /// does not.
    var completionShown: Bool { completion.isShown }

    func updateSlashCompletion() {
        let typing = !Preferences.vimComposer || vim.mode.types
        guard typing else {
            completion.dismiss()
            return
        }
        completion.hasProject = entry?.session.directory?.isEmpty == false
        let offered = composerCommands
        completion.catalogSize = offered.count
        completion.renderCompletion(
            SlashPresentation.of(
                text: composerText(), commands: offered,
                recents: SlashRecents.surviving(in: offered)),
            cursor: completion.cursor)
    }

    func acceptSlashCommand(_ command: AgentCommand) {
        SlashRecents.record(command.name)
        let text = command.takesArguments ? "/\(command.name) " : "/\(command.name)"
        let buffer = gtk_text_view_get_buffer(ptr(entryView))
        gtk_text_buffer_set_text(buffer, text, -1)
        var end = GtkTextIter()
        gtk_text_buffer_get_end_iter(buffer, &end)
        gtk_text_buffer_place_cursor(buffer, &end)
        vim.reset(to: text, cursor: text.count, mode: .insert)
        updateVimBadge()
        gtk_widget_grab_focus(entryView)
        if !command.takesArguments { updateSlashCompletion() }
    }

    func dismissCompletion() {
        completion.dismiss()
    }

    /// The greppable catalog surface for Linux — every command this server offers.
    func presentCommandCatalog() {
        dismissCompletion()
        CommandCatalog.present(parent: root, commands: composerCommands) { [weak self] command in
            Gtk.onMain { [weak self] in self?.acceptSlashCommand(command) }
        }
    }

    /// A paste is an attach as much as a paste, so the composer takes the clipboard rather than
    /// letting the text widget take it: files and pictures become chips where they would otherwise
    /// have to be saved to disk and picked back up, and only words go in as words. What this model
    /// cannot be handed is refused by name in the notice line rather than dropped.
    func pasteIntoComposer() {
        let able = abilities
        let named = pastedImageCount
        Gtk.readClipboard { offer in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                let plan = PasteIntake.plan(
                    for: offer, abilities: able, alreadyNamed: named, folding: true)
                self.pastedImageCount = plan.named
                if let text = plan.text, !text.isEmpty, !self.pasteLinksChat(text) { self.insertAtCaret(text) }
                if !plan.attachments.isEmpty {
                    self.attachments.append(contentsOf: plan.attachments)
                    self.renderAttachments()
                }
                if let fold = plan.fold { self.addPaste(fold) }
                if let notice = plan.notices.first { self.setNotice(notice) }
            }
        }
    }

    /// A long paste waits beside the box as a chip rather than in it, and is part of the draft
    /// from the moment it lands. Anything that rewrites the buffer sets the folds first: the
    /// buffer's own change records the draft, and it must record the folds that go with it.
    func addPaste(_ paste: FoldedPaste) {
        pastes.append(paste)
        renderAttachments()
        recordDraft()
        focusComposer()
    }

    func removePaste(_ id: String) {
        pastes.removeAll { $0.id == id }
        renderAttachments()
        recordDraft()
    }

    /// A fold someone wants to change goes back into the box as the words it is, where the caret
    /// is, and stops being a chip.
    func unfoldPaste(_ id: String) {
        guard let paste = pastes.first(where: { $0.id == id }) else { return }
        pastes.removeAll { $0.id == id }
        renderAttachments()
        insertAtCaret(paste.text)
        recordDraft()
        focusComposer()
    }

    /// What the box holds as it would be kept: the keystrokes, then each fold as its block.
    func draftText() -> String {
        let words = peerBox.outgoing(composerText())
        return PeerMark.keep(words.text, pastes: pastes, chips: words.chips)
    }

    /// What the box would send: the words, then each fold as its block.
    func composedText() -> String {
        PasteFold.wrap(
            peerBox.outgoing(composerText()).text.trimmingCharacters(in: .whitespacesAndNewlines),
            pastes: pastes)
    }

    /// What the box would send, where that is words and nothing else.
    func plainMessage() -> String? {
        let isPlain = attachments.isEmpty && carry == nil && peerBox.outgoing(composerText()).chips.isEmpty
        return isPlain ? composedText() : nil
    }

    /// Whether anything is waiting to be sent: typed words or a fold beside them.
    var composerHoldsWords: Bool {
        !pastes.isEmpty || !composerText().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Where a paste actually lands, which is at the caret and never at the end: the composer is a
    /// document a person moves around in, and vim's shadow of it has to be told what was written
    /// or the next normal-mode key would edit a string that no longer exists.
    func insertAtCaret(_ text: String) {
        editor.insertAtCaret(text)
    }

    func insertIntoComposer(_ text: String) {
        editor.insertAtEnd(text)
    }

    func composerText() -> String { editor.text }

    /// Empties the prompt box and the vim document that shadows it, without touching any stored
    /// draft: called where the pane has already let go of the conversation the text belonged to.
    func clearComposer() {
        resetPrediction()
        if !pastes.isEmpty {
            pastes = []
            renderAttachments()
        }
        editor.clear()
        peerBox.clear()
        peerChipsChanged()
        lastRecordedDraft = ""
        updateVimBadge()
    }

    /// What is in the composer right now, recorded as it is typed. The store is built to be told
    /// on every keystroke, so nothing here throttles it a second time.
    func recordDraft() {
        guard let draftScope else { return }
        let text = draftText()
        lastRecordedDraft = text
        DraftStore.record(text, for: draftScope)
    }

    /// Half-typed prompts follow their conversation, not the pane: switching chats stashes what
    /// was in the composer and restores whatever was stashed for the chat being opened. Called
    /// where the pane is about to stop being asked, so the write happens now rather than on the
    /// next quiet moment that may never come.
    ///
    /// Two panes can hold the same chat, and a scope is the conversation's rather than the pane's,
    /// so a pane that has not been typed into since it last recorded has nothing to say about that
    /// draft: it writes only when its own buffer has moved, and the pane still being typed into
    /// keeps the text. The flush is unconditional — someone else's newer edit is still owed a disk.
    func stashDraft() {
        if draftText() != lastRecordedDraft { recordDraft() }
        DraftStore.flush()
    }

    func restoreDraft(for entry: SessionEntry) {
        let draft = DraftStore.text(
            for: .chat(profileID: entry.profileID, sessionID: entry.session.id))
        let kept = PeerMark.open(draft)
        pastes = kept.pastes
        renderAttachments()
        peerBox.clear()
        let words = peerBox.restore(kept.words, chips: kept.chips)
        gtk_text_buffer_set_text(gtk_text_view_get_buffer(ptr(entryView)), words, -1)
        peerBox.mend()
        lastRecordedDraft = draft
        vim.reset(to: composerText(), cursor: composerText().count, mode: .insert)
        updateVimBadge()
        peerChipsChanged()
    }

    /// The prompt is on screen before the server has heard of it: a busy bridge can take seconds
    /// to answer, and a composer that empties into silence reads as a hang. Emptying the box is how
    /// a message being rewritten is taken back, so a send with nothing in it is a real action while
    /// one is open, and nothing at all otherwise.
    func sendFromComposer() {
        if dictation.stopAndSend() { return }
        let text = composedText()
        let commandText = PasteFold.inline(peerBox.outgoing(composerText()).text, pastes: pastes)
        let outgoing = attachments
        let holdsNothing = text.isEmpty && outgoing.isEmpty
        guard
            holdsNothing
                || maySteer(sending: draftText(), message: plainMessage(), { [weak self] in self?.sendFromComposer() })
        else { return }
        let chips = peerBox.outgoing(composerText()).chips
        if refusesPeerSend(chips) { return }
        let roster = PeerChip.roster(
            PeerLine.sent(chips, facts: peerLineFacts()), speaking: spokenTo(chips, in: text))
        guard !text.isEmpty || !outgoing.isEmpty || editingQueued != nil, let conversation
        else { return }
        if !chips.isEmpty {
            PeerRecents.record(chips)
            refreshPeerCatalogs()
        }
        clearPredictionForSend()
        if !pastes.isEmpty {
            pastes = []
            renderAttachments()
        }
        let buffer = gtk_text_view_get_buffer(ptr(entryView))
        gtk_text_buffer_set_text(buffer, "", 0)
        editor.settleEmptied()
        peerBox.clear()
        peerChipsChanged()
        if let draftScope { DraftStore.clear(draftScope) }
        vim.reset(to: "", cursor: 0, mode: .insert)
        updateVimBadge()
        if let id = editingQueued {
            editingQueued = nil
            if let draftScope { DraftStore.clear(draftScope) }
            attachments = []
            renderAttachments()
            if let queue, let row = queueDisplay.row(id: id) {
                queue.edit(
                    row, text: text, attachments: outgoing.map(\.prompt), through: conversation
                ) { [weak self] outcome in
                    Gtk.onMain { [weak self] in
                        if outcome == .alreadyStarted { self?.addWordsToComposer(text, announcing: false) }
                        self?.report(outcome)
                    }
                }
            } else {
                addWordsToComposer(text, announcing: false)
                setNotice(QueueReading.alreadySent)
            }
            if let state = lastState { apply(state: state, rows: lastFullRows) }
            return
        }
        if handleSlashCommand(commandText) { return }
        attachments = []
        let sentText = UltracodeSwitch.prompt(
            carry?.wrapped(with: text) ?? text, effort: chosenEffort)
        carry = nil
        renderAttachments()
        let send = QueuedSend(
            text: sentText, model: chosenModel,
            effort: UltracodeSwitch.sending(
                    ModelEffort.surviving(chosenEffort, options: effortOptions()),
                    options: effortOptions()),
            attachments: outgoing.map(\.prompt), peers: roster.isEmpty ? nil : roster)
        enqueueOrRun(send, through: conversation)
        refreshUltracodeAura()
    }

    /// The words of a turn that said nothing, asked again. They go through the composer rather
    /// than straight to the backend so the retry is the same send as any other — echoed, drafted,
    /// and refused for the same reasons — and anything half-typed is kept rather than replaced.
    func askAgain(_ words: String) {
        guard !words.isEmpty else { return }
        guard !composerHoldsWords else {
            addWordsToComposer(words)
            return
        }
        let guests = lastState?.messages.last { $0.role == .user }?.addressed ?? []
        if guests.isEmpty {
            fillComposer(with: words)
        } else {
            let servers = peerCatalogs.map(\.catalog)
            addWordsToComposer(
                PeerMark.draft(words, chips: guests.map { PeerChip(guest: $0, servers: servers) }), announcing: false)
        }
        sendFromComposer()
    }

    /// Words offered to a composer that is already being written in go after what is there, a
    /// blank line between, and nothing is sent: half a message is the person's, and a retry must
    /// never replace it or ride out with it.
    func addWordsToComposer(_ words: String, announcing: Bool = true) {
        let held = composerHoldsWords
        let opened = PeerMark.open(words)
        let offered = (words: peerBox.restore(opened.words, chips: opened.chips), pastes: opened.pastes)
        let existing = composerText()
        let kept = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        let joined: String
        if kept.isEmpty {
            joined = offered.words
        } else if offered.words.isEmpty {
            joined = ""
        } else {
            let tail = existing.reversed().prefix { $0 == "\n" }.count
            joined = String(repeating: "\n", count: max(0, 2 - tail)) + offered.words
        }
        if !joined.isEmpty { editor.insertAtEnd(joined) }
        if !offered.pastes.isEmpty {
            pastes.append(contentsOf: offered.pastes)
            renderAttachments()
        }
        vim.reset(to: editor.text, cursor: editor.text.count, mode: .insert)
        updateVimBadge()
        recordDraft()
        focusComposer()
        if announcing && held { setNotice(Localized.text("Added to the composer.")) }
    }

    /// A prompt the app composed rather than the person typed — a design brief, a follow-up on an
    /// artboard — sent through the same composer for the same reasons: it is echoed, drafted and
    /// refused exactly like the words somebody types, and nothing half-written is thrown away.
    func sendComposed(_ words: String) {
        guard !words.isEmpty else { return }
        guard !composerHoldsWords else {
            setNotice(Localized.text("Send or clear what is in the composer first."))
            return
        }
        gtk_text_buffer_set_text(gtk_text_view_get_buffer(ptr(entryView)), words, -1)
        sendFromComposer()
    }

    /// A typed slash command goes where the completion list would send it. The decision is the
    /// shared one so all three clients answer a typed command the same way; false means the words
    /// go out as an ordinary prompt.
    func handleSlashCommand(_ text: String) -> Bool {
        switch SlashDispatch.decide(
            text: text, commands: composerCommands,
            supportsCompaction: backend?.capabilities.supportsCompaction != false,
            resolvesFromPromptText: backend?.resolvesCommandsFromPromptText == true,
            supportsDesign: supportsDesign, supportsDelegate: supportsDelegate)
        {
        case .compactPreflight(let instruction):
            host?.presentCompactPreflight(for: self, initialInstruction: instruction)
            return true
        case .designPreflight(let request):
            host?.presentDesignPreflight(for: self, request: request)
            return true
        case .delegatePreflight(let goal):
            handOff(goal: goal)
            return true
        case .run(let command, let arguments):
            guard let conversation else { return false }
            enqueueOrRun(
                QueuedSend(
                    text: arguments ?? "", model: chosenModel,
                    effort: UltracodeSwitch.sending(
                    ModelEffort.surviving(chosenEffort, options: effortOptions()),
                    options: effortOptions()),
                    kind: .command(name: command.name, arguments: arguments ?? "")),
                through: conversation)
            return true
        case .plainText:
            return false
        }
    }
}
