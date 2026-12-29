import AppKit
import CodingAgentKit
import TailscodeCore

extension ComposerView {
    /// The chips in the box, in the order they stand.
    var editorChips: [PeerChip] { editor.chipAttachments.map(\.chip) }

    /// The box's words with every chip as the `@handle` the lead reads.
    var peerWords: String { editor.text(handles: PeerChip.handles(editorChips)) }

    /// This chat's own server can start peers (tailscode-server 1.72).
    var leadTakesCalls: Bool { backend?.capabilities.supportsPeers == true }

    /// This chat's own server lets a model brought in answer in it (tailscode-server 1.103).
    var leadTakesGuests: Bool { backend?.capabilities.supportsGuests == true }

    /// This chat's own server can let it read and ask another chat (tailscode-server 1.96).
    var leadLinksChats: Bool { backend?.capabilities.supportsChatLinks == true }

    /// The lead's model word, "Opus", for the lines and the placeholder.
    var peerLeadWord: String {
        guard let selection = activeSelection else { return entry?.session.model ?? Localized.text("the lead") }
        return ModelBadge.word(for: selection, in: catalog)
    }

    /// Every server this Mac holds as the `@` list reads it: the chat's own with no address, the
    /// others at their base URL, each taking calls when its bridge says it speaks peers.
    func peerCatalogs() -> [PeerServerCatalog] {
        let profiles = ServerDirectory.shared.profiles
        return modelSources().map { source in
            let own = source.profileID == entry?.profileID
            let profile = profiles.first { $0.id == source.profileID }
            let able = own ? backend?.capabilities : ServerDirectory.shared.backend(forProfileID: source.profileID)?.capabilities
            let name = profile?.name ?? (source.name.isEmpty ? entry?.profileName ?? "" : source.name)
            return PeerServerCatalog(
                server: PeerServerRef(id: source.profileID, name: name, address: own ? nil : profile?.baseURL.absoluteString),
                models: source.models, takesCalls: able?.supportsPeers == true, reachable: source.isReachable != false,
                takesChats: able?.supportsChatLinks == true)
        }
    }

    func peerCandidates(_ catalogs: [PeerServerCatalog]) -> [PeerCandidate] {
        PeerCandidates.list(party: ModelParty.slots(), servers: catalogs, lead: activeSelection)
    }

    /// The list a keystroke reads: the one made last, or made here when none was yet.
    var currentPeerCandidates: [PeerCandidate] {
        if let heldPeerCandidates { return heldPeerCandidates }
        let found = peerCandidates(peerCatalogs())
        heldPeerCandidates = found
        return found
    }

    /// Makes the list again away from the main thread and redraws an `@` still open, the one that had
    /// nothing to offer until now among them.
    func warmPeerCandidates() {
        let catalogs = peerCatalogs()
        let lead = activeSelection
        let listed = leadLinksChats ? listedChats : nil
        let session = entry?.session.id
        Task { [weak self] in
            let (found, chats) = await Task.detached(priority: .userInitiated) {
                (
                    PeerCandidates.list(party: ModelParty.slots(), servers: catalogs, lead: lead),
                    listed.map { PeerCandidates.chats($0(), servers: catalogs, asking: session) } ?? []
                )
            }.value
            guard let self else { return }
            let changed = self.heldPeerCandidates != found || self.heldLinkableChats != chats
            self.heldPeerCandidates = found
            self.heldLinkableChats = chats
            if changed, self.peerMentionStart != nil { self.updateMention() }
        }
    }

    /// An `@` just opened: the list is made again, and servers not asked in the last minute are
    /// asked for their catalogs, so a refusal heard since shows before a pick.
    private func peerMentionOpened() {
        warmPeerCandidates()
        let own = entry?.profileID
        let others = ServerDirectory.shared.servers.compactMap { profile -> (profileID: String, backend: any CodingAgentBackend)? in
            guard profile.id != own, let backend = ServerDirectory.shared.backend(forProfileID: profile.id) else { return nil }
            return (profile.id, backend)
        }
        guard !others.isEmpty else { return }
        Task { [weak self] in
            guard await PeerCatalogRefresh.shared.refresh(others) else { return }
            self?.warmPeerCandidates()
        }
    }

    /// The `@` list follows the word at the caret: `@` alone is the party and the chats at work or
    /// moved last, letters the models and the chats they find.
    func updateMention() {
        let typing = !vimEnabled || vim.mode.types
        guard typing, !completion.isShowing, let token = editor.mentionToken else {
            dismissMention()
            return
        }
        if peerMentionStart != token.range.location {
            peerMentionStart = token.range.location
            peerMentionOpened()
        }
        let answer = PeerMention.answer(
            token.query, in: currentPeerCandidates, chats: heldLinkableChats, leadTakesCalls: leadTakesCalls)
        mention.onPick = { [weak self] candidate in self?.takeMention(candidate) }
        mention.show(answer)
        mentionRange = mention.isShowing ? token.range : nil
    }

    var mentionVisible: Bool { mention.isShowing }

    /// The highlight stands in the party's row of creatures, walked left and right as well as up and
    /// down.
    var mentionIsParty: Bool { mention.isInParty }

    /// The chip the selection is exactly, for Return to open its menu.
    var selectedChipLocation: Int? { editor.selectedChipLocation }

    func dismissMention() {
        mentionRange = nil
        peerMentionStart = nil
        mention.hide()
    }

    func moveMention(by delta: Int) { mention.move(by: delta) }

    /// ↑ and ↓: out of the party's row in one press, and a row at a time everywhere else.
    func moveMentionRow(by delta: Int) { mention.moveRow(by: delta) }

    /// Takes the highlighted row; a dimmed one is refused with a beep and the list stays.
    func acceptMention() {
        guard let candidate = mention.selected else {
            NSSound.beep()
            return
        }
        takeMention(candidate)
    }

    private func takeMention(_ candidate: PeerCandidate) {
        guard let range = mentionRange else { return }
        dismissMention()
        place(candidate.chip, replacing: range)
    }

    /// Puts `chip` where `range` stands, or adds a copy to the chip of the same model already in
    /// the box and flashes it, so a second pick never makes a second chip.
    ///
    /// - Parameter spaced: a space goes in after it, which words that bring their own do not need.
    func place(_ chip: PeerChip, replacing range: NSRange, spaced: Bool = true) {
        let placed = editor.placedChips
        let result = PeerChip.adding(chip, to: placed.map(\.attachment.chip))
        if let merged = result.merged {
            editor.deleteRange(range)
            let now = editor.placedChips
            guard now.indices.contains(merged) else { return }
            now[merged].attachment.chip = result.chips[merged]
            editor.flashChip(at: now[merged].location)
            editorContentChanged()
        } else {
            editor.insertChip(chip, replacing: range, spaced: spaced)
        }
        takeFocus()
    }

    /// ⌃⌥⇧1…6: the party's slot `slot` as a chip at the caret.
    func insertPartySlot(_ slot: Int) {
        guard leadTakesCalls else {
            onToast?(PeerReading.cannotLead)
            return
        }
        guard let candidate = peerCandidates(peerCatalogs()).first(where: { $0.slot == slot }) else {
            onToast?(Localized.text("Party slot %d is empty", slot))
            return
        }
        guard candidate.takesCalls else {
            onToast?(PeerReading.cannotTakeCalls(machine: candidate.chip.server.name))
            return
        }
        dismissMention()
        place(candidate.chip, replacing: editor.chipTextView.selectedRange())
    }

    /// What the lines above the box need to know about the chips' servers.
    func peerFacts(_ chips: [PeerChip], catalogs: [PeerServerCatalog]) -> PeerLineFacts {
        PeerLineFacts(
            lead: peerLeadWord, uncommitted: peerUncommitted?() ?? 0, chips: chips, catalogs: catalogs,
            working: chips.contains { $0.chat != nil } ? PeerCandidates.working(listedChats()) : [],
            speaking: leadTakesGuests ? PeerChip.speaking(chips, in: peerWords) : [])
    }

    /// Puts the next words to a guest: its chip opens the box, before whatever is written there.
    func speak(to guest: ChatSpeaker) {
        let chip = PeerChip(guest: guest, servers: peerCatalogs())
        guard !editorChips.contains(where: { $0.isSameModel(as: chip) }) else { return takeFocus() }
        place(chip, replacing: NSRange(location: 0, length: 0))
    }

    /// The lines above the box and the placeholder after the chips, drawn again on every change.
    func refreshPeers() {
        let chips = editorChips
        guard !chips.isEmpty else {
            peerLines.show([])
            editor.chipPlaceholder = nil
            return
        }
        let facts = peerFacts(chips, catalogs: peerCatalogs())
        editor.showWorking(facts.working)
        peerLines.show(PeerLine.lines(chips, facts: facts))
        editor.chipPlaceholder = PeerReading.message(lead: facts.lead)
    }

    /// Whether Send goes: refused, with the line that says why, while a chip cannot run where it
    /// names or this chat's server cannot lead. A refusal keeps every word in the box.
    func peersAllowSend() -> Bool {
        let chips = editorChips
        guard !chips.isEmpty else { return true }
        guard leadTakesCalls else {
            NSSound.beep()
            onToast?(PeerReading.cannotLead)
            return false
        }
        let facts = peerFacts(chips, catalogs: peerCatalogs())
        guard PeerLine.blocksSend(facts) else {
            outgoingPeers = PeerLine.sent(chips, facts: facts)
            PeerRecents.record(chips)
            warmPeerCandidates()
            return true
        }
        NSSound.beep()
        let line = PeerLine.lines(chips, facts: facts).first { $0.kind == .unready }
        onToast?(line?.text ?? Localized.text("A model in the box can't run where it says"))
        return false
    }

    /// The chips the last send carried, handed out once.
    func takeOutgoingPeers() -> [PeerChip] {
        defer { outgoingPeers = [] }
        return outgoingPeers
    }

    /// A kept box opened into the editor: the words, each chip back over its `@handle`.
    func openKept(_ text: String) {
        let kept = PeerMark.open(text)
        pastes = kept.pastes
        syncChips()
        setEditorText(kept.words, caretAtEnd: true)
        editor.placeChips(kept.chips)
    }

    /// The chip's menu: Role with what each means, Level, Copies, the machine it runs on, Remove.
    func openChipMenu(at location: Int) {
        guard let attachment = editor.chipTextView.chip(at: location) else { return }
        dismissMention()
        let chip = attachment.chip
        if let chat = chip.chat { return popUp(chatChipMenu(chip, chat: chat, at: location), at: location) }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let title = NSMenuItem(title: chip.label, action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        for role in PeerRole.allCases {
            let item = ChipMenuItem(title: PeerReading.role(role)) { [weak self] in
                self?.changeChip(at: location) { $0.role = role }
            }
            item.subtitle = PeerReading.roleMeaning(role)
            item.state = chip.role == role ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let levels = chipLevels(chip)
        if !levels.isEmpty {
            let level = NSMenuItem(title: Localized.text("Level"), action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            for word in levels {
                let item = ChipMenuItem(title: word) { [weak self] in
                    self?.changeChip(at: location) { $0.level = word }
                }
                item.state = chip.level == word ? .on : .off
                submenu.addItem(item)
            }
            level.submenu = submenu
            menu.addItem(level)
        }
        let copies = NSMenuItem(title: Localized.text("Copies"), action: nil, keyEquivalent: "")
        let copiesMenu = NSMenu()
        for count in 1...PeerChip.copyLimit {
            let item = ChipMenuItem(title: "\(count)") { [weak self] in
                self?.changeChip(at: location) { $0.copies = count }
            }
            item.state = chip.copies == count ? .on : .off
            copiesMenu.addItem(item)
        }
        copies.submenu = copiesMenu
        menu.addItem(copies)
        let servers = chipServers(chip)
        if servers.count > 1 {
            let runsOn = NSMenuItem(title: Localized.text("Runs on"), action: nil, keyEquivalent: "")
            let serversMenu = NSMenu()
            for server in servers {
                let item = ChipMenuItem(title: server.name) { [weak self] in
                    self?.changeChip(at: location) { $0.server = server }
                }
                item.state = chip.server.id == server.id ? .on : .off
                serversMenu.addItem(item)
            }
            runsOn.submenu = serversMenu
            menu.addItem(runsOn)
        }
        menu.addItem(.separator())
        let remove = ChipMenuItem(title: Localized.text("Remove")) { [weak self] in
            self?.editor.removeChip(at: location)
        }
        remove.attributedTitle = NSAttributedString(
            string: Localized.text("Remove"), attributes: [.foregroundColor: MacTheme.Color.danger])
        menu.addItem(remove)
        popUp(menu, at: location)
    }

    /// Opens `menu` under the chip at `location`.
    private func popUp(_ menu: NSMenu, at location: Int) {
        let view = editor.chipTextView
        guard let window = view.window else { return }
        let screen = view.firstRect(forCharacterRange: NSRange(location: location, length: 1), actualRange: nil)
        let inWindow = window.convertFromScreen(screen)
        let point = view.convert(NSPoint(x: inWindow.minX, y: inWindow.minY), from: nil)
        menu.popUp(positioning: nil, at: NSPoint(x: point.x, y: point.y + (view.isFlipped ? 4 : -4)), in: view)
    }

    private func changeChip(at location: Int, _ change: (inout PeerChip) -> Void) {
        guard let attachment = editor.chipTextView.chip(at: location) else { return }
        var chip = attachment.chip
        change(&chip)
        attachment.chip = chip
        editor.refreshChip(at: location)
        editorContentChanged()
    }

    /// The levels the chip's model takes on its server, without Ultracode, which is a machine's
    /// power rather than a peer's level.
    private func chipLevels(_ chip: PeerChip) -> [String] {
        guard let catalog = peerCatalogs().first(where: { $0.server.id == chip.server.id }),
            let model = catalog.models.first(where: { PeerCandidates.wire($0.selection, in: catalog.models) == chip.model })
        else { return [] }
        let backend = catalog.server.address == nil ? self.backend : ServerDirectory.shared.backend(forProfileID: chip.server.id)
        return ModelEffort.ladder(
            models: catalog.models, selection: model.selection, agent: backend?.agentType,
            agentOptions: backend?.reasoningEffortOptions ?? []
        ).filter { $0 != Ultracode.effortLevel }
    }

    /// The servers that list the chip's model and take calls, the chat's own first.
    private func chipServers(_ chip: PeerChip) -> [PeerServerRef] {
        peerCatalogs().filter { catalog in
            catalog.takesCalls && catalog.models.contains { PeerCandidates.wire($0.selection, in: catalog.models) == chip.model }
        }.map(\.server)
    }
}

/// A menu row that runs its closure.
@MainActor
final class ChipMenuItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { run() }
}
