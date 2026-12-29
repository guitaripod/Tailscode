import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// One server's catalog as the `@` list read it, with what its levels are read from.
struct PeerCatalogEntry: Sendable {
    var catalog: PeerServerCatalog
    var agent: AgentType
    var agentOptions: [String]
}

extension ChatPane {
    func wirePeerComposer() {
        peerBox.onOpen = { [weak self] mark in self?.openPeerChipMenu(mark) }
        peerBox.onChange = { [weak self] in self?.peerChipsChanged() }
        peerList.onPick = { [weak self] row in self?.choosePeer(row) }
        peerList.onPickFile = { [weak self] entry in self?.chooseFile(entry) }
        Gtk.addClass(peerLineBox, "peer-lines")
        Gtk.margins(peerLineBox, top: 2, bottom: 0, leading: 12, trailing: 12)
        gtk_widget_set_visible(peerLineBox, 0)
    }

    /// After every change to the box: the chips are put back in step with the text, and the `@`
    /// list follows the letters under the caret.
    func peerBoxEdited() {
        peerBox.mend()
        updatePeerMention()
    }

    /// The `@letters` just before the caret, where the `@` begins a word: the span they cover and
    /// the letters. Nil when the caret is not in one.
    static func mentionQuery(text: String, caret: Int) -> (range: Range<Int>, query: String)? {
        let characters = Array(text)
        guard caret <= characters.count else { return nil }
        var index = caret
        while index > 0, characters[index - 1] != "@" {
            let character = characters[index - 1]
            if character.isWhitespace || PeerBox.isMark(character) { return nil }
            index -= 1
        }
        guard index > 0 else { return nil }
        let at = index - 1
        if at > 0, !(characters[at - 1].isWhitespace || characters[at - 1] == "(" || PeerBox.isMark(characters[at - 1])) {
            return nil
        }
        return (at..<caret, String(characters[index..<caret]))
    }

    func updatePeerMention() {
        let typing = !Preferences.vimComposer || vim.mode.types
        guard typing, !completionShown, !editor.dictating,
            let found = Self.mentionQuery(text: composerText(), caret: editor.caret)
        else {
            endMention()
            return
        }
        let fresh = peerMention?.lowerBound != found.range.lowerBound
        peerMention = found.range
        if fresh { askOtherCatalogs() }
        if fresh || peerCandidates.isEmpty, peerCatalogTask == nil { refreshPeerCatalogs() }
        if fresh { chatCandidates = linkableChats() }
        let models = PeerMention.answer(
            found.query, in: peerCandidates, chats: chatCandidates, leadTakesCalls: peerLeadTakesCalls)
        guard let finder = fileFinder() else {
            peerList.show(models)
            return
        }
        finder.watching = true
        let files = finder.shelf.answer(found.query)
        if let wanted = files.wanted { finder.want(wanted) }
        let looking = files.isEmpty && (files.wanted != nil || (finder.isLooking && finder.shelf.listedFolders == 0))
        peerList.show(
            models, files: files, note: looking ? MentionWords.looking : nil, walking: found.query.contains("/"),
            filesLead: !models.chatsLead(over: files, query: found.query))
    }

    /// The person's other chats as the `@` list and a paste take them, none while this chat's own
    /// server cannot link one.
    func linkableChats() -> [PeerCandidate] {
        guard peerLeadLinksChats else { return [] }
        return PeerCandidates.chats(
            host?.entries ?? [], servers: peerCatalogs.map(\.catalog), asking: sessionID)
    }

    /// A paste that names one of the person's chats by its session ID, put in as the chat's chip
    /// with the words round it kept. False for any other paste, which goes in as it is. The servers
    /// are asked first what they can do when no `@` in this chat has asked them yet.
    func pasteLinksChat(_ text: String) -> Bool {
        guard peerCatalogs.isEmpty else { return linkPasted(text) }
        guard ChatLinkPaste.mayName(text, among: host?.entries ?? []) else { return false }
        refreshPeerCatalogs { [weak self] in
            guard let self, !self.linkPasted(text) else { return }
            self.insertAtCaret(text)
        }
        return true
    }

    /// Whether a chat with a chip in this box started or stopped working since the lines over it were
    /// drawn, asked whenever the listing moves.
    func linkedChatsMoved() {
        guard peerBox.chips.values.contains(where: { $0.chat != nil }) else { return }
        refreshPeerLines()
    }

    private func linkPasted(_ text: String) -> Bool {
        guard let pieces = ChatLinkPaste.read(text, chats: linkableChats()) else { return false }
        endMention()
        for (index, piece) in pieces.enumerated() {
            switch piece {
            case .words(let words): insertAtCaret(words)
            case .chat(let chat): peerBox.insert(chat.chip, replacing: nil, spaced: index == pieces.count - 1)
            }
        }
        focusComposer()
        return true
    }

    /// Asks the other servers for their catalogs when they were not asked in the last minute, and
    /// builds the list again when any came back different, so a refusal heard since shows.
    private func askOtherCatalogs() {
        let own = entry?.profileID
        let others = (host?.fleetProfiles() ?? []).filter { !$0.isLocalChats && $0.id != own }.map(\.id)
        guard !others.isEmpty else { return }
        Task { [weak self] in
            var servers: [(profileID: String, backend: any CodingAgentBackend)] = []
            for id in others {
                if let backend = await ServerDirectory.shared.backend(forProfileID: id) { servers.append((id, backend)) }
            }
            guard await PeerCatalogRefresh.shared.refresh(servers) else { return }
            Gtk.onMain { [weak self] in self?.refreshPeerCatalogs() }
        }
    }

    /// The `@` list goes away, and the file walk with it.
    func endMention() {
        peerMention = nil
        fileMentions?.watching = false
        peerList.dismiss()
    }

    /// The project's files, for a chat that has a project on a server that can list a folder. A
    /// finder made for another chat or folder is let go.
    private func fileFinder() -> FileMentionFinder? {
        guard let root = entry?.session.directory, !root.isEmpty,
            let browsing = backend as? any FileBrowsingBackend
        else { return nil }
        if let fileMentions, fileMentions.root == root { return fileMentions }
        let finder = FileMentionFinder(root: root, backend: browsing)
        finder.onChange = { [weak self] in
            guard let self, self.peerMention != nil else { return }
            self.updatePeerMention()
        }
        fileMentions = finder
        return finder
    }

    /// A file picked from the list: its `@path` written over the letters. A folder leaves the
    /// caret after its slash and the list open on what is inside it.
    func chooseFile(_ entry: MentionEntry) {
        guard let range = peerMention else { return }
        peerMention = nil
        peerBox.write(MentionToken.completion(for: entry), replacing: range)
        focusComposer()
        if entry.isDirectory { updatePeerMention() } else { endMention() }
    }

    /// The keys the chips and the `@` list take before anything else in the box. Nil lets the key
    /// go on to the box's own handling.
    func handlePeerKey(keyval: UInt32, state: UInt32) -> Bool? {
        let control = state & Keymap.control != 0
        let shift = state & Keymap.shift != 0
        let alt = state & KeyChord.altMask != 0
        if control, alt, shift, let slot = Self.slotDigit(keyval) {
            insertPartySlot(slot)
            return true
        }
        if peerList.isShown {
            switch keyval {
            case Keymap.down: peerList.move(by: 1); return true
            case Keymap.up: peerList.move(by: -1); return true
            case Keymap.shiftTab: peerList.move(by: -1); return true
            case Keymap.tab, Keymap.enter, Keymap.keypadEnter:
                switch peerList.selectedPick {
                case .peer(let row): choosePeer(row)
                case .file(let entry): chooseFile(entry)
                case nil: break
                }
                return true
            case Keymap.escape:
                endMention()
                return editor.hasVim ? nil : true
            default:
                if control, Keymap.scalar(keyval) == "n" { peerList.move(by: 1); return true }
                if control, Keymap.scalar(keyval) == "p" { peerList.move(by: -1); return true }
            }
        }
        let typing = !Preferences.vimComposer || vim.mode.types
        guard typing, !peerBox.isEmpty else { return nil }
        if keyval == Keymap.backspace, !control, !alt, editor.selection() == nil {
            return peerBox.backspace() ? true : nil
        }
        if keyval == Keymap.enter || keyval == Keymap.keypadEnter, !control, !shift, !alt,
            let mark = peerBox.selected
        {
            openPeerChipMenu(mark)
            return true
        }
        peerBox.select(nil)
        return nil
    }

    /// The digit of ⌃⌥⇧1 to ⌃⌥⇧6, whether the layout hands over the digit or the symbol Shift puts
    /// on it.
    static func slotDigit(_ keyval: UInt32) -> Int? {
        let shifted: [UInt32: Int] = [0x21: 1, 0x40: 2, 0x23: 3, 0x24: 4, 0x25: 5, 0x5E: 6, 0x22: 2, 0xA7: 3, 0x26: 6]
        if (0x31...0x36).contains(keyval) { return Int(keyval - 0x30) }
        if (0xFFB1...0xFFB6).contains(keyval) { return Int(keyval - 0xFFB0) }
        return shifted[keyval]
    }

    func insertPartySlot(_ number: Int) {
        guard !peerCandidates.isEmpty else {
            refreshPeerCatalogs { [weak self] in self?.insertPartySlot(number, retried: true) }
            return
        }
        insertPartySlot(number, retried: true)
    }

    private func insertPartySlot(_ number: Int, retried: Bool) {
        guard let candidate = peerCandidates.first(where: { $0.slot == number }) else {
            host?.flash(Localized.text("Slot %@ of the party is empty", "\(number)"))
            return
        }
        choosePeer(candidate, replacing: nil)
    }

    func choosePeer(_ row: PeerMentionRow) {
        choosePeer(row.candidate, replacing: peerMention)
    }

    private func choosePeer(_ candidate: PeerCandidate, replacing range: Range<Int>?) {
        guard candidate.pickable, peerLeadTakesCalls else {
            peerList.shake()
            host?.flash(peerLeadTakesCalls ? candidate.note() : PeerReading.cannotLead)
            return
        }
        endMention()
        peerBox.insert(candidate.chip, replacing: range)
        focusComposer()
    }

    /// Reads every server's catalog the way the chooser folds it, asks each whether its bridge
    /// takes calls, and builds the `@` candidates: the party first, then every model.
    func refreshPeerCatalogs(then done: (@Sendable () -> Void)? = nil) {
        let sources = modelSources()
        let profiles = host?.fleetProfiles() ?? []
        let ownID = entry?.profileID
        let own = backend
        let lead = chosenModel ?? activeSelection
        peerCatalogTask?.cancel()
        peerCatalogTask = Task { [weak self] in
            var entries: [PeerCatalogEntry] = []
            for source in sources {
                let isOwn = source.isCurrent || source.profileID == ownID
                let server: (any CodingAgentBackend)? =
                    isOwn ? own : await ServerDirectory.shared.backend(forProfileID: source.profileID)
                let profile = profiles.first { $0.id == source.profileID }
                let name = source.name.isEmpty ? (profile?.name ?? source.profileID) : source.name
                let ref = PeerServerRef(
                    id: source.profileID, name: name, address: isOwn ? nil : profile?.baseURL.absoluteString)
                let catalog = PeerServerCatalog(
                    server: ref, models: source.models, takesCalls: server?.capabilities.supportsPeers == true,
                    reachable: source.isReachable != false,
                    takesChats: server?.capabilities.supportsChatLinks == true)
                entries.append(
                    PeerCatalogEntry(
                        catalog: catalog, agent: source.backend, agentOptions: server?.reasoningEffortOptions ?? []))
            }
            let found = PeerCandidates.list(party: ModelParty.slots(), servers: entries.map(\.catalog), lead: lead)
            let leads = own?.capabilities.supportsPeers == true
            let links = own?.capabilities.supportsChatLinks == true
            let collected = entries
            guard !Task.isCancelled else { return }
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.peerCatalogs = collected
                self.peerCandidates = found
                self.peerLeadTakesCalls = leads
                self.peerLeadLinksChats = links
                self.chatCandidates = self.linkableChats()
                self.peerCatalogTask = nil
                if self.peerMention != nil { self.updatePeerMention() }
                self.refreshPeerLines()
                done?()
            }
        }
    }

    func openPeerChipMenu(_ mark: Character) {
        guard let widget = peerBox.widget(for: mark), let chip = peerBox.chips[mark] else { return }
        peerBox.select(mark)
        if let chat = chip.chat {
            PeerChipMenu.present(
                over: composerScroller, at: widget, chat: chip,
                onOpen: { [weak self] in self?.host?.openSession(withID: chat.sessionID) },
                onRemove: { [weak self] in
                    self?.peerBox.remove(mark)
                    self?.focusComposer()
                })
            return
        }
        PeerChipMenu.present(
            over: composerScroller, at: widget, chip: chip, offer: peerOffer(for: chip),
            onChange: { [weak self] changed in self?.peerBox.update(mark) { $0 = changed } },
            onRemove: { [weak self] in
                self?.peerBox.remove(mark)
                self?.focusComposer()
            })
    }

    /// The levels a chip's model takes on its server, and the servers that run the same model
    /// through the same door.
    func peerOffer(for chip: PeerChip) -> PeerChipMenu.Offer {
        let home = peerCatalogs.first { $0.catalog.server.id == chip.server.id }
        let model = home?.catalog.models.first {
            PeerCandidates.wire($0.selection, in: home?.catalog.models ?? []) == chip.model
        }
        let levels = home.map {
            ModelEffort.ladder(
                models: $0.catalog.models, selection: model?.selection, agent: $0.agent, agentOptions: $0.agentOptions)
        } ?? []
        let servers = peerCatalogs.filter { entry in
            entry.catalog.takesCalls && entry.catalog.models.contains { $0.id == model?.id && $0.providerID == model?.providerID }
        }.map(\.catalog.server)
        return PeerChipMenu.Offer(levels: levels, servers: servers)
    }

    func peerChipsChanged() {
        refreshPeerLines()
        refreshPeerPlaceholder()
        recordDraft()
        if let subject = PeerChipMenu.subject, !peerBox.chips.values.contains(where: { $0.isSameModel(as: subject) }) {
            PeerChipMenu.dismiss()
        }
    }

    func peerLineFacts() -> PeerLineFacts {
        PeerLineFacts(
            lead: peerLeadWord, uncommitted: git?.changedCount ?? 0,
            chips: peerBox.ordered(in: composerText()).map(\.chip), catalogs: peerCatalogs.map(\.catalog),
            working: PeerCandidates.working(host?.entries ?? []),
            speaking: spokenTo(peerBox.ordered(in: composerText()).map(\.chip), in: peerBox.outgoing(composerText()).text))
    }

    /// At most three lines above the field while the box holds a chip, each a consequence that is
    /// true right now.
    func refreshPeerLines() {
        Gtk.removeChildren(of: peerLineBox)
        let chips = peerBox.ordered(in: composerText()).map(\.chip)
        guard !chips.isEmpty else {
            gtk_widget_set_visible(peerLineBox, 0)
            return
        }
        let facts = peerLineFacts()
        peerBox.showWorking(facts.working)
        let lines = PeerLine.lines(chips, facts: facts)
        peerLinesShown = lines.map(\.text)
        for (index, line) in lines.enumerated() {
            let markup = PangoMarkdown.escape(line.symbol) + " " + line.pieces.map { piece in
                let text = PangoMarkdown.escape(piece.text)
                return piece.strong ? "<b>\(text)</b>" : text
            }.joined()
            let label = Gtk.markupLabel(markup, css: "peer-chip-line", wrap: false)
            if line.kind == .refused || line.kind == .unready { Gtk.addClass(label, "peer-chip-line-refused") }
            gtk_widget_set_halign(label, GTK_ALIGN_START)
            gtk_box_append(ptr(peerLineBox), index == 0 && line.kind != .asks ? markedPeerLine(label) : label)
        }
        gtk_widget_set_visible(peerLineBox, 1)
    }

    /// The line that says who a model works for, with the beta mark at its end, since this is where a
    /// person meets peers.
    private func markedPeerLine(_ label: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(row), label)
        gtk_box_append(ptr(row), peerBeta.widget)
        return row
    }

    /// A badge whose widget outlives the rows it is put in: the lines above the box are rebuilt on
    /// every change, and a removed row would otherwise take the mark with it.
    static func keptBadge(_ badge: BetaBadge) -> BetaBadge {
        g_object_ref(UnsafeMutableRawPointer(badge.widget))
        return badge
    }

    /// Who reads the next message: the lead's name while the box holds chips or the chat leads
    /// peers, the lead's in a peer's own chat, and the box's usual words otherwise.
    func refreshPeerPlaceholder() {
        if let asked = entry?.session.askedBy {
            editor.setRestingPlaceholder(PeerReading.seenBy(asked))
        } else if !peerBox.isEmpty || !peerRuns.isEmpty {
            editor.setRestingPlaceholder(PeerReading.message(lead: peerLeadWord))
        } else {
            editor.setRestingPlaceholder(nil)
        }
    }

    /// A send that names peers is refused while a chip names a model that cannot run, and while a
    /// waiting message is open for rewriting, whose rewrite keeps words and not chips.
    func refusesPeerSend(_ chips: [PeerChip]) -> Bool {
        guard !chips.isEmpty else { return false }
        if PeerLine.blocksSend(peerLineFacts()) {
            setNotice(Localized.text("Remove the chip whose model cannot run before sending."))
            return true
        }
        if editingQueued != nil {
            setNotice(Localized.text("A waiting message is rewritten as words; send the chips as a message of their own."))
            return true
        }
        return false
    }

    /// The courier for a send that carries a roster: just before it goes, each other server named
    /// in it is asked for this chat's grant, so the roster the lead's bridge reads can start runs
    /// there. A grant older than the send would be one the queue kept past its day.
    func peerCourier(for send: PendingSend, through conversation: AgentConversation) -> SendCourier? {
        guard let roster = send.peers, !roster.isEmpty, let sessionID else { return nil }
        let machine = peerCatalogs.first { $0.catalog.server.address == nil }?.catalog.server.name
        let text = send.text
        let model = send.model
        let effort = send.effort
        let attachments = send.attachments
        return SendCourier(
            bound: SendBound.seconds(for: attachments),
            prepare: UploadLauncher.waiting(for: attachments, on: conversation.backend),
            post: {
                let granted = await Self.granted(roster, leadSession: sessionID, leadMachine: machine)
                try await conversation.send(
                    text, model: model, reasoningEffort: effort, attachments: attachments, peers: granted)
                UploadLauncher.sent(attachments)
            },
            reread: {
                try await conversation.refresh()
                return SendAccount(await conversation.state)
            })
    }

    /// The roster with a fresh grant on every entry that runs on another server, which opens the
    /// chats named there and no others; an entry whose server gives none goes without, and that
    /// server refuses the run in words the lead reads.
    static func granted(
        _ roster: [PeerRosterEntry], leadSession: String, leadMachine: String?
    ) async -> [PeerRosterEntry] {
        var grants: [String: String] = [:]
        for (server, chats) in PeerChip.chatsByServer(roster) {
            guard let peer = await ServerDirectory.shared.backend(forProfileID: server.id) as? PeerHostingBackend,
                let grant = try? await peer.peerGrant(leadSession: leadSession, leadMachine: leadMachine, chats: chats)
            else { continue }
            grants[server.id] = grant.grant
        }
        return roster.map { entry in
            var entry = entry
            if entry.server.address != nil, let grant = grants[entry.server.id] { entry.grant = grant }
            return entry
        }
    }
}
