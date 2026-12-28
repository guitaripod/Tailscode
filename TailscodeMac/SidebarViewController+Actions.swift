import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

/// What the chat list draws from the window's arrangement — the conversations a split holds as one
/// row, the shape it is worn in and the slots open beside them — and whether it has been told at
/// all. A focus move leaves every one of them where it was.
struct SidebarLayoutNote: Equatable {
    private(set) var known = false
    private(set) var identity = ""
    private(set) var worthShowing = false
    private(set) var shape: SplitArrangement?
    private(set) var slots = 0

    init() {}

    init(_ tab: SplitTab?) {
        known = true
        identity = tab?.identity ?? ""
        worthShowing = tab?.isWorthShowing ?? false
        shape = tab?.shape
        slots = tab?.slotCount ?? 0
    }
}

extension SidebarViewController {
    /// A chat created a heartbeat ago: seeded into the list by hand and opened on the spot,
    /// because a bridge that answers `GET /sessions` from a sweep a second old would otherwise
    /// blink the row away while the person is already typing into it.
    func noteCreated(_ entry: SessionEntry) {
        if !entries.contains(where: {
            $0.profileID == entry.profileID && $0.session.id == entry.session.id
        }) {
            entries.insert(entry, at: 0)
        }
        listNeedsRebuild = true
        listingVersion += 1
        observationDirty = true
        render()
        open(entry, freshlyCreated: true)
    }

    /// The chats of a machine this Mac no longer shows leave the list, and what the next launch opens on.
    func forgetMachine(_ profileID: String) {
        entries.removeAll { $0.profileID == profileID }
        SessionListCache.scheduleSave(witnessedEntries)
        listNeedsRebuild = true
        noteListingMoved(renderNow: true)
    }

    /// A notification tap arrives here with only an id — refreshing first when the listing does
    /// not carry it yet.
    func open(withID id: String) {
        if let entry = entries.first(where: { $0.session.id == id }) {
            open(entry)
            return
        }
        Task { [weak self] in
            await self?.refresh()
            guard let self, let entry = self.entries.first(where: { $0.session.id == id })
            else { return }
            self.open(entry)
        }
    }

    /// A row clicked while its chat is already on screen is still somebody saying they have seen
    /// it, so what this list holds about the conversation is written whether or not a pane has to
    /// change — an unread mark that clears only by opening something else and coming back reads
    /// as broken. `alreadyShowing` spares the pane's half of the work, and nothing else.
    /// `reveal` scrolls the list to the row. A person who asked for a chat — a click, a key, a
    /// notification — wants to see where it is; a window that is merely coming back to the chat it
    /// had is not asking, and a list that opens already scrolled past its pins, its missed news
    /// and its live chats reads as broken before anything has been touched.
    func open(_ entry: SessionEntry, freshlyCreated: Bool = false, reveal: Bool = true) {
        let trace = Pace.traceStart()
        defer { Pace.traceEnd("sidebar.open", trace) }
        let alreadyShowing =
            focusedSessionID.map { $0() == entry.session.id } ?? (selectedID == entry.session.id)
        selectedID = entry.session.id
        leaveStandingPlaces()
        SessionSeenStore.markSeen(entry.session.id)
        MacNotifier.clearNotices(sessionID: entry.session.id)
        if reveal, !ChatListSettingsStore.current.keepFilterWhileReading, listFilter.narrows {
            listFilter = .none
            onFilterChange?()
        }
        render()
        if reveal { scrollSelectionIntoView() }
        guard !alreadyShowing else { return }
        self.freshlyCreated = freshlyCreated ? entry : nil
        guard
            let profile = ServerDirectory.shared.profiles.first(where: {
                $0.id == entry.profileID
            }), let backend = ServerDirectory.shared.backend(for: profile)
        else {
            onNotice?(Localized.text("That server is not configured."))
            return
        }
        onOpen?(entry, backend)
    }

    func move(by delta: Int) {
        guard !visible.isEmpty else { return }
        cursor = max(0, min(visible.count - 1, cursor + delta))
        if cursor >= sidebarLimit {
            sidebarLimit = cursor + 60
            listNeedsRebuild = true
        }
        openCursor()
    }

    func selectFirst() {
        cursor = 0
        openCursor()
    }

    func selectLast() {
        cursor = max(0, visible.count - 1)
        openCursor()
    }

    /// The nth chat of the list as it is drawn, counting from one: the numbers a person reads off
    /// the rows, so a filtered or scoped list numbers what is on screen and nothing else. A number
    /// past the end opens nothing and says so, which lets the key fall through to whatever else
    /// might want it.
    @discardableResult
    func open(number: Int) -> Bool {
        guard number >= 1, number <= visible.count else { return false }
        cursor = number - 1
        openCursor()
        return true
    }

    func openCursor() {
        guard cursor < visible.count else { return }
        openItem(visible[cursor])
    }

    /// Opening what a row stands for: a conversation is opened, a remembered split is put back in
    /// the window whole.
    func openItem(_ item: ChatListItem) {
        switch item {
        case .chat(let row): open(row.entry)
        case .tab(let row): onOpenSplitTab?(row.tab)
        }
    }

    /// Every conversation the list is drawing, whatever it is grouped into — what a mark and a
    /// bulk verb are spent on.
    private var visibleEntries: [SessionEntry] {
        visible.flatMap(\.entries)
    }

    /// Marking a remembered split holds every chat in it: the row is one row, so the mark it wears
    /// has to mean the same thing the row does. Core's item toggle owns the rule — and the anchor,
    /// so the next shift-click measures from whichever row this press landed on.
    func toggleMark(_ item: ChatListItem) {
        selection.toggle(item)
    }

    func focusFilter() {
        view.window?.makeFirstResponder(searchField)
    }

    func takeFocus() {
        if !hasTheKeyboard { standing = nil }
        view.window?.makeFirstResponder(tableView)
    }

    func toggleSaved(_ entry: SessionEntry) {
        SavedChatStore.toggle(entry)
        render()
    }

    func toggleArchived(_ entry: SessionEntry) {
        let filed = ArchivedChatStore.toggle(
            profileID: entry.profileID, sessionID: entry.session.id)
        render()
        let row = SessionRowModel(
            entry: entry, unreachable: false, unread: false, saved: false,
            presence: (presenceSource?() ?? lastPresence)[ChatSelection.key(entry)] ?? .unobserved)
        let word = ChatArchiveRule.word(
            filed: filed, title: row.title, unfinished: row.isUnfinished)
        announce?([word, deviceOnlyNotice(for: entry)].compactMap { $0 }.joined(separator: "\n"))
    }

    func togglePinned(_ entry: SessionEntry) {
        SessionPinStore.toggle(profileID: entry.profileID, sessionID: entry.session.id)
        render()
        if let notice = deviceOnlyNotice(for: entry) { announce?(notice) }
    }

    /// Said once per server per launch: a person pinning a dozen chats on a machine that keeps no
    /// marks needs to hear it the first time, not at every press.
    private func deviceOnlyNotice(for entry: SessionEntry) -> String? {
        guard let notice = SessionMarks.deviceOnlyNotice(for: entry),
            toldDeviceOnly.insert(entry.profileID).inserted
        else { return nil }
        return notice
    }

    func toggleUnread(_ entry: SessionEntry) {
        let unread = SessionSeenStore.unreadEvaluator()(entry.session.id, entry.session.updatedAt)
        if unread {
            SessionSeenStore.markSeen(entry.session.id)
        } else {
            SessionSeenStore.markUnread(entry.session.id, updatedAt: entry.session.updatedAt)
        }
        render()
    }

    /// Space: the row under the keyboard cursor joins the set, or leaves it.
    func toggleMarkUnderCursor() {
        guard cursor < visible.count else { return }
        toggleMark(visible[cursor])
        markHead = visible[cursor].key
        listNeedsRebuild = true
        render()
    }

    /// ⌃a: everything the list is showing, or — pressed again with all of it already held —
    /// nothing. The archive view and the filter decide what "shown" means, so select-all never
    /// reaches a row the eye cannot see.
    func toggleMarkAllShown() {
        selection.toggleAll(in: visibleEntries)
        listNeedsRebuild = true
        render()
    }

    /// Escape clears the marks before it means anything else, so the way out of a gesture is the
    /// same key everywhere in the app. Answers whether there was anything to clear.
    @discardableResult
    func clearMarks() -> Bool {
        guard !selection.isEmpty else { return false }
        selection.clear()
        listNeedsRebuild = true
        render()
        return true
    }

    /// `x`, and the menu bar's Delete: every marked chat, or the one under the cursor when
    /// nothing is marked — the single-row delete is the same gesture with a set of one.
    func presentDeleteFromKeyboard() {
        let marked = markedModels
        if !marked.isEmpty {
            presentBulkDelete(marked)
            return
        }
        guard cursor < visible.count, let entry = visible[cursor].lead?.entry else { return }
        guard let backend = backend(for: entry) else {
            onNotice?(Localized.text("That server is not configured."))
            return
        }
        presentDelete(entry: entry, backend: backend)
    }

    /// The window's arrangement changed — a split, an unsplit, a pane rebound. A focus move is a
    /// layout note too and changes nothing the list draws, so the note is compared before anything
    /// is booked, and a burst of notes lands as the one rebuild once the hand stops.
    func noteLayoutChanged() {
        let note = SidebarLayoutNote(splitTabSource?())
        guard note != lastLayoutNote else { return }
        lastLayoutNote = note
        layoutRenderWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.layoutRenderWork = nil
            self.render()
        }
        layoutRenderWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.layoutSettle, execute: work)
    }

    private static let layoutSettle: TimeInterval = 0.12

    /// A pane's stream said something new. The list only rebuilds when what it would say about a
    /// conversation actually changed, because a running turn reports on every chunk and rebuilding
    /// the whole table per chunk is the one thing this list must never do.
    func notePresenceChanged() {
        guard !presenceRenderPending else { return }
        presenceRenderPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.presenceSettle) { [weak self] in
            guard let self else { return }
            self.presenceRenderPending = false
            let presence = self.presenceSource?() ?? [:]
            guard presence != self.lastPresence else { return }
            self.render()
        }
    }

    private static let presenceSettle: TimeInterval = 0.25

    func setArchiveShown(_ shown: Bool) {
        guard showingArchive != shown else { return }
        showingArchive = shown
        cursor = 0
        listNeedsRebuild = true
        render()
        if tableView.numberOfRows > 0 { tableView.scrollRowToVisible(0) }
    }

    /// One key walks in and out of a project: scoped, `p` restores the whole list; unscoped, it
    /// reads the project off the row under the cursor — or the conversation on screen when the
    /// cursor has nothing — and the sidebar becomes that project's own board.
    func toggleProjectScope(fallback: SessionEntry?) {
        guard projectScope == nil else { return setProjectScope(nil) }
        let row = tableView.selectedRow
        var cursorEntry: SessionEntry?
        if row >= 0, row < rows.count, case .session(let model, _, _) = rows[row] {
            cursorEntry = model.entry
        }
        guard let entry = cursorEntry ?? fallback else { return }
        setProjectScope(ProjectScope(of: entry))
    }

    func setProjectScope(_ scope: ProjectScope?) {
        setLens(listLens.placed(scope.map { .project($0) } ?? .all))
    }

    /// Moves the project the list is held to, the one thing about the scope that makes every row
    /// again, since a project's list is a board of its own.
    func placeProject(_ scope: ProjectScope?) {
        guard projectScope != scope else { return }
        projectScope = scope
        listNeedsRebuild = true
    }

    func presentRename(entry: SessionEntry, backend: any CodingAgentBackend) {
        let sessionID = entry.session.id
        MacDialogs.prompt(
            on: view.window,
            title: Localized.text("Rename this conversation"),
            placeholder: Localized.text("Title"),
            initial: entry.session.hasPlaceholderTitle ? "" : entry.session.title,
            confirmLabel: Localized.text("Rename")
        ) { [weak self] title in
            guard !title.isEmpty else { return }
            Task { [weak self] in
                do {
                    try await backend.renameSession(sessionID, title: title)
                } catch {
                    self?.onNotice?(Localized.text("Couldn't rename this conversation."))
                }
                await self?.refresh()
            }
        }
    }

    /// Optimistic on confirm: the row disappears and the next chat opens before the server has
    /// answered — the person already decided, and the round trip is not theirs to wait for. The
    /// refresh behind the request reconciles either way, so a delete the server refused simply
    /// puts the row back, with a notice saying why.
    func presentDelete(entry: SessionEntry, backend: any CodingAgentBackend) {
        guard !backend.capabilities.watchesOnly else {
            onToast?(MacLocalChats.reading.deleteThere)
            return
        }
        let peers = peerChats(of: entry)
        guard peers.isEmpty else {
            presentLeadDelete(entry: entry, backend: backend, peers: peers)
            return
        }
        MacDialogs.confirm(
            on: view.window,
            title: Localized.text("Delete this conversation?"),
            body: entry.profileID == DeviceChat.profileID
                ? DeviceChatWords.deletes(ChatTitleWords.shown(entry.session.title))
                : Localized.text(
                    "It is removed from %@ for every device. A saved copy on this machine survives.",
                    entry.profileName),
            confirmLabel: Localized.text("Delete")
        ) { [weak self] in
            self?.deleteOptimistically(entry, backend: backend)
        }
    }

    /// The chats this one's peers worked in, as the list holds them.
    func peerChats(of lead: SessionEntry) -> [SessionEntry] {
        entries.filter { $0.session.askedBy?.sessionID == lead.session.id }
    }

    /// Deleting a lead asks what becomes of its peers' chats: all of them go with it, or they stay.
    private func presentLeadDelete(entry: SessionEntry, backend: any CodingAgentBackend, peers: [SessionEntry]) {
        let title = entry.session.hasPlaceholderTitle ? Localized.text("New conversation") : entry.session.title
        let words = PeerReading.deleteQuestion(title: title, peerChats: peers.count)
        let alert = NSAlert()
        alert.messageText = words.question
        alert.informativeText = Localized.text(
            "It is removed from %@ for every device. A saved copy on this machine survives.", entry.profileName)
        alert.addButton(withTitle: words.all).hasDestructiveAction = true
        alert.addButton(withTitle: words.keep)
        alert.addButton(withTitle: Localized.text("Cancel"))
        let answer: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self, response != .alertThirdButtonReturn else { return }
            self.deleteOptimistically(entry, backend: backend)
            guard response == .alertFirstButtonReturn else { return }
            for peer in peers {
                let home = peer.profileID == entry.profileID ? backend : self.backend(for: peer)
                if let home { self.deleteOptimistically(peer, backend: home) }
            }
        }
        if let window = view.window {
            alert.beginSheetModal(for: window, completionHandler: answer)
        } else {
            answer(alert.runModal())
        }
    }

    func fork(entry: SessionEntry, backend: any CodingAgentBackend) {
        Task { [weak self] in
            guard let session = try? await backend.forkSession(entry.session.id) else {
                self?.onNotice?(Localized.text("Couldn't fork this conversation."))
                return
            }
            let forked = SessionEntry(
                profileID: entry.profileID, profileName: entry.profileName, host: entry.host,
                backendType: entry.backendType, session: session)
            await self?.refresh()
            self?.open(forked)
        }
    }
}
