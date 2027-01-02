import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

extension SidebarViewController {
    /// What the stores decide a row from, read once and dropped when their own notification says
    /// they moved. The archive is held as identities because building a "profile/session" line per
    /// row to ask a set whether it holds it was most of a refresh's CPU.
    struct StoreReadings {
        let savedChats: [SavedChat]
        let saved: Set<String>
        let pins: Set<String>
        let archived: Set<ArchivedChatStore.ChatKey>
        let unread: @Sendable (String, Date) -> Bool
    }

    /// A conversation as it was last worded, and the facts that wording was made from.
    struct RowMemo {
        let session: AgentSession
        let unreachable: Bool
        let unread: Bool
        let saved: Bool
        let pinned: Bool
        let presence: SessionPresence
        let observedAt: Date?
        let bucket: Int
        /// How long ago a machine gone quiet was last heard, bucketed like the age, so "Last heard"
        /// moves on while nothing else about the row does.
        let heard: Int?
        let model: SessionRowModel

        func matches(
            session: AgentSession, unreachable: Bool, unread: Bool, saved: Bool, pinned: Bool,
            presence: SessionPresence, observedAt: Date?, bucket: Int, heard: Int?
        ) -> Bool {
            self.session == session && self.unreachable == unreachable && self.unread == unread
                && self.saved == saved && self.pinned == pinned && self.presence == presence
                && self.observedAt == observedAt && self.bucket == bucket && self.heard == heard
        }
    }


    func readings() -> StoreReadings {
        if let storeReadings { return storeReadings }
        let savedChats = SavedChatStore.all()
        let readings = StoreReadings(
            savedChats: savedChats,
            saved: Set(savedChats.map(\.sessionID)),
            pins: Set(SessionPinStore.all()),
            archived: ArchivedChatStore.keys(),
            unread: SessionSeenStore.unreadEvaluator())
        storeReadings = readings
        return readings
    }

    /// A listing assigned its chats: what the whole fleet says can have moved, so the work that
    /// speaks for it is due, and one draw is booked rather than one per pushed change.
    func noteListingMoved(renderNow: Bool = false) {
        listingVersion += 1
        observationDirty = true
        if renderNow {
            render()
        } else {
            scheduleListingRender()
        }
    }

    func scheduleListingRender() {
        guard !listingRenderArmed else { return }
        listingRenderArmed = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self else { return }
            self.listingRenderArmed = false
            self.renderAway()
        }
    }

    /// A draw deferred because the window could not be seen, or because a pointer was holding a
    /// row under itself, is made the moment it can be.
    func flushPendingRender() {
        guard renderPending || renderHeld else { return }
        renderPending = false
        if !renderHeld { render() }
    }

    func startRefreshing() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                if self?.isOnScreen ?? false { await self?.refresh() }
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    /// Whether anybody can see the list. A window that is hidden, minimised or covered keeps its
    /// streams, which cost nothing while nothing changes, and skips the poll, which asks every
    /// server every ten seconds whether it is still there.
    var isOnScreen: Bool {
        guard let window = view.window else { return false }
        return window.isVisible && window.occlusionState.contains(.visible)
    }

    /// A proto-2 bridge pushes list changes the moment they happen; the 10-second poll survives
    /// only as reachability detection and as the whole story for older servers.
    ///
    /// The streams follow the profiles rather than the launch. Opened once, a stream outlived its
    /// server's removal: a machine removed and added again kept speaking under the old profile's
    /// id, so every turn it ran upserted a second copy of the conversation into the list.
    func syncListStreams() {
        let profiles = ServerDirectory.shared.profiles
        for (id, stream) in listStreams where !profiles.contains(stream.profile) { stopListening(to: id) }
        for profile in profiles where listStreams[profile.id] == nil {
            guard let backend = ServerDirectory.shared.backend(for: profile) else { continue }
            if catalogFollows[profile.id] == nil {
                catalogFollows[profile.id] = MachineFollow.listen(profileID: profile.id, backend: backend)
            }
            guard let streaming = backend as? SessionListStreaming else { continue }
            let task = Task { [weak self] in
                guard let changes = await streaming.sessionListChanges() else { return }
                for await change in changes {
                    guard let self, !Task.isCancelled else { return }
                    self.applyListChange(change, profile: profile)
                }
            }
            listStreams[profile.id] = (profile, task)
        }
    }

    /// The next refresh listens to the machine again, through whatever answers for it by then.
    func stopListening(to profileID: String) {
        listStreams.removeValue(forKey: profileID)?.task.cancel()
        catalogFollows.removeValue(forKey: profileID)?.cancel()
    }

    private func applyListChange(_ change: SessionListChange, profile: ConnectionProfile) {
        guard listStreams[profile.id]?.profile == profile else { return }
        switch change {
        case .upsert(let session):
            let entry = SessionEntry(
                profileID: profile.id, profileName: profile.name,
                host: profile.baseURL.host ?? profile.name,
                backendType: profile.backend, session: session)
            let retitled = entries.contains {
                $0.profileID == profile.id && $0.session.id == session.id
                    && $0.session.title != session.title
            }
            if let index = entries.firstIndex(where: {
                $0.profileID == profile.id && $0.session.id == session.id
            }) {
                entries.remove(at: index)
            }
            let at =
                entries.firstIndex { $0.session.updatedAt < session.updatedAt } ?? entries.endIndex
            entries.insert(entry, at: at)
            if !entries.isEmpty { SessionListCache.scheduleSave(witnessedEntries) }
            SessionMarks.reconcile(with: [entry])
            noteListingMoved()
            if retitled { onTitleChanged?() }
        case .remove(let id):
            entries.removeAll { $0.profileID == profile.id && $0.session.id == id }
            noteListingMoved(renderNow: true)
        case .invalidated:
            Task { [weak self] in await self?.refresh() }
        }
    }

    /// One machine's answer goes on screen as it lands. A machine that says what the list already
    /// shows moves nothing; one that is silent keeps the chats it last listed, as offline, and one
    /// that is only busy keeps them as they are.
    func take(_ heard: ServerDirectory.Heard) {
        let id = heard.profile.id
        let wasSilent = silentMachines[id] != nil
        var next = entries
        switch heard.answer {
        case .chats:
            heardMachines.insert(id)
            silentMachines[id] = nil
            next = FleetListing.folding(heard.entries, from: id, into: entries, keeping: freshlyCreated)
            if let fresh = freshlyCreated, FleetListing.carries(heard.entries, fresh) { freshlyCreated = nil }
        case .busy:
            silentMachines[id] = nil
        case .silent where heard.profile.isLocalChats:
            next.removeAll { $0.profileID == id }
        case .silent:
            silentMachines[id] = ServerLabel.display(heard.profile)
        }
        guard next != entries || wasSilent != (silentMachines[id] != nil) || !listedFromNetwork else { return }
        applyEntries(next, unreachable: silentLabels, settled: false)
    }

    private var silentLabels: [String] { silentMachines.values.sorted() }

    /// The list for whoever asks who is at work, on this device or at the next launch: a machine
    /// that stopped answering vouches for nobody.
    var witnessedEntries: [SessionEntry] {
        guard !silentMachines.isEmpty else { return entries }
        return entries.map { entry in
            guard silentMachines[entry.profileID] != nil else { return entry }
            return SessionEntry(
                profileID: entry.profileID, profileName: entry.profileName, host: entry.host,
                backendType: entry.backendType, session: entry.session.remembered)
        }
    }

    /// The chats of a machine that is no longer among the servers go before the others are asked, so
    /// that the first answer cannot open one of them again, and once more when the pass is over.
    func forgetMachinesThatLeft() {
        let machines = Set(ServerDirectory.shared.profiles.map(\.id))
        heardMachines.formIntersection(machines)
        silentMachines = silentMachines.filter { machines.contains($0.key) }
        unreachable = silentLabels
        guard entries.contains(where: { !machines.contains($0.profileID) }) else { return }
        entries.removeAll { !machines.contains($0.profileID) }
    }

    /// A machine that has said nothing a moment after the list opened is named over it, because the
    /// chats under its name are still the last launch's.
    func armAwaitedLine() {
        guard awaitedTask == nil, !saysWhoIsAwaited else { return }
        awaitedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, !Task.isCancelled else { return }
            self.saysWhoIsAwaited = true
            if !self.awaitedMachines.isEmpty { self.noteListingMoved() }
        }
    }

    /// The servers the list is still waiting to hear from for the first time.
    var awaitedMachines: [String] {
        saysWhoIsAwaited ? unheardMachines.map { ServerLabel.display($0) } : []
    }

    private var unheardMachines: [ConnectionProfile] {
        ServerDirectory.shared.servers.filter { !heardMachines.contains($0.id) && silentMachines[$0.id] == nil }
    }

    /// The first listing draws in the same turn, because the chat it opens reads it; every one after
    /// walks away.
    func applyEntries(
        _ entries: [SessionEntry], unreachable: [String], fromNetwork: Bool = true, settled: Bool = true
    ) {
        self.entries = SidebarBench.padded(entries)
        self.unreachable = unreachable
        listedFromNetwork = listedFromNetwork || fromNetwork
        listingVersion += 1
        observationDirty = true
        if selectedID == nil { render() } else { renderAway() }
        onEntriesChanged?()
        openWhatWasOpen(settled: settled)
    }

    /// Opens the conversation that was open last, not merely the newest one: reopening where you
    /// were is the difference between a window that restores and a window that resets.
    ///
    /// - Parameter settled: every machine has had its say. Until then a chat that is not listed may
    ///   be on one still to answer, so only the remembered one is opened and never a stand-in.
    func openWhatWasOpen(settled: Bool) {
        guard selectedID == nil, !entries.isEmpty else { return }
        let remembered = UserDefaults.standard.string(forKey: "tailscode.lastSession")
            .flatMap { id in entries.first { $0.session.id == id } }
        guard let opening = remembered ?? (settled ? entries.first : nil) else { return }
        open(opening, reveal: false)
    }

    /// Rebuilding the whole table is what the 10-second refresh would do whether or not anything
    /// changed — so nothing is touched unless what the list would say actually differs from what
    /// it says now. This draws in the same turn, which is what a press, a key, a filter typed or a
    /// fresh listing needs; a server's push draws through ``renderAway()``.
    func render() {
        if let fixture {
            renderFixture(fixture)
            return
        }
        let trace = Pace.traceStart()
        defer { Pace.traceEnd("sidebar.render", trace) }
        drawGeneration += 1
        guard let plan = beginDraw() else { return }
        let interval = Pace.signposter.beginInterval("list")
        defer { Pace.signposter.endInterval("list", interval) }
        let drawBegan = SidebarBench.isRunning ? SidebarBench.clock() : 0
        defer { if SidebarBench.isRunning { SidebarBench.note(draw: SidebarBench.clock() - drawBegan) } }
        SidebarBench.beginStages()
        let walk = SidebarWalk.make(plan.input)
        SidebarBench.stage("walk")
        finishDraw(walk, plan: plan)
    }

    /// A draw a server's push asked for: the fleet is walked off the main thread (``SidebarWalk``)
    /// and only the table comes back to it. A draw begun after this one, by a push or a press, makes
    /// it stale and it is dropped; one that lands under a held pointer or in a window nobody can see
    /// waits as a draw always has.
    func renderAway() {
        guard fixture == nil else { return render() }
        drawGeneration += 1
        let generation = drawGeneration
        guard let plan = beginDraw() else { return }
        Task { @MainActor [weak self] in
            let (walk, spent) = await SidebarWalk.away(plan.input)
            guard let self, self.drawGeneration == generation else { return }
            if NSEvent.pressedMouseButtons != 0, self.view.window?.isKeyWindow == true {
                self.holdRender()
                return
            }
            guard self.isOnScreen || DisplayGate.assumesVisible else {
                self.renderPending = true
                return
            }
            let trace = Pace.traceStart()
            defer { Pace.traceEnd("sidebar.render", trace) }
            let drawBegan = SidebarBench.isRunning ? SidebarBench.clock() : 0
            defer {
                if SidebarBench.isRunning {
                    SidebarBench.note(draw: SidebarBench.clock() - drawBegan + plan.cost, away: spent)
                }
            }
            SidebarBench.beginStages()
            self.finishDraw(walk, plan: plan)
        }
    }

    /// What a draw reads on the main thread before the fleet is walked, or nil when it cannot draw
    /// now: a pointer is holding a row, or nobody can see the list.
    struct DrawPlan {
        let input: SidebarWalk.Input
        let listingVersion: Int
        let observationStamp: Int
        /// What reading it cost the main thread, for the bench.
        let cost: Double
    }

    private func beginDraw() -> DrawPlan? {
        if NSEvent.pressedMouseButtons != 0, view.window?.isKeyWindow == true {
            holdRender()
            return nil
        }
        guard isOnScreen || DisplayGate.assumesVisible else {
            renderPending = true
            return nil
        }
        let began = SidebarBench.isRunning ? SidebarBench.clock() : 0
        lastRenderAt = CACurrentMediaTime()
        let readings = readings()
        let presence = presenceSource?() ?? [:]
        lastPresence = presence
        let input = SidebarWalk.Input(
            entries: calendarFixture ?? entries, pendingDeletes: pendingDeletes, unreachable: unreachable,
            savedChats: readings.savedChats, saved: readings.saved, pins: readings.pins,
            archived: readings.archived, unread: readings.unread, presence: presence,
            lastHeard: ServerDirectory.shared.lastHeard, memo: rowMemo, scope: listScope,
            filter: listFilter.with(text: filter),
            held: heldChats(), showingArchive: showingArchive, splitTab: splitTabSource?(),
            grouping: ChatListSettingsStore.current.grouping,
            observes: listingVersion != observedListingVersion || observationDirty, now: Date(),
            calendar: calendarFocus)
        return DrawPlan(
            input: input, listingVersion: listingVersion, observationStamp: observationStamp,
            cost: SidebarBench.isRunning ? SidebarBench.clock() - began : 0)
    }

    /// Lays out what a walk found: the orb, the notices the fleet owes, the rows that are drawn and
    /// only the rows whose words moved reloaded.
    private func finishDraw(_ walk: SidebarWalk, plan: DrawPlan) {
        rowMemo = walk.memo
        takeCalendar(walk)
        narrowing = SidebarNarrowing(
            candidates: walk.candidates, matched: walk.matched, outsideNeedsYou: walk.outsideNeedsYou,
            counts: walk.counts)
        listedRows = walk.listed
        refreshFilterStatus()
        let models = walk.models
        known = models
        refreshOrb()
        refreshAgentsEntry()
        if !selection.isEmpty { selection.prune(to: models.map(\.entry)) }
        SidebarBench.stage("orb")
        if let observations = walk.observations {
            observedListingVersion = plan.listingVersion
            if observationStamp == plan.observationStamp { observationDirty = false }
            MacNotifier.shared.observeListing(observations)
            ActivityInbox.reconcile(
                observations,
                authoritativeProfileIDs: heardMachines.subtracting(silentMachines.keys))
        }
        if readMarksMoved {
            readMarksMoved = false
            MacNotifier.withdrawRead()
        }
        SidebarBench.stage("observe")
        let nesting = PeerNesting.nest(walk.sections)
        nestedPeers = nesting.peers
        let sections = nesting.sections
        let archivedTotal = walk.archivedTotal
        visible = (searchRunning || searchBoard != nil) ? [] : sections.flatMap(\.1)
        syncCursorToSelection()
        SidebarBench.stage("sections")
        let missed = ActivityInbox.unsaid(by: Self.drawnRows(sections, limit: sidebarLimit), limit: 5)
        listedMissed = missed.all
        let vocabulary = walk.vocabulary
        SidebarBench.stage("vocab")
        let forced = listNeedsRebuild
        listNeedsRebuild = false
        renderBulkBar()

        var next: [SidebarRow] = []
        if searchRunning || searchBoard != nil {
            rows = searchRows()
            tableView.reloadData()
            tableView.deselectAll(nil)
            return
        }
        if let scope = projectScope {
            let serverName =
                entries.first { $0.profileID == scope.profileID }?.profileName ?? scope.profileID
            next.append(.scopeLink(scope.banner(serverName: serverName)))
            next.append(.scopeNew(scope.name))
        }
        if !showingArchive, calendarFocus == nil, !missed.shown.isEmpty {
            next.append(.missedHeader(missed.total))
            next.append(contentsOf: missed.shown.map(SidebarRow.missed))
            if missed.total > missed.shown.count {
                next.append(
                    .empty(Localized.text("… %@ more", "\(missed.total - missed.shown.count)")))
            }
        }
        if !unreachable.isEmpty {
            let line = Localized.text(
                "%@ unreachable — showing what was last seen", unreachable.joined(separator: ", "))
            next.append(.banner(reachHint.map { "\(line)\n\($0)" } ?? line))
        }
        let awaited = awaitedMachines
        if !awaited.isEmpty {
            next.append(.awaited(Localized.text("Checking %@…", awaited.joined(separator: ", "))))
        }
        if ServerDirectory.shared.hasLostLocalChats {
            next.append(.banner(MacLocalChats.reading.goneDetail))
            next.append(.localChats(MacLocalChats.reading.chooseFolder))
        }
        if showingArchive { next.append(.backLink) }
        if visible.isEmpty {
            let reading = calendarFocus.map { ChatCalendarWords.empty($0) } ?? emptyReading()
            if !reading.isEmpty { next.append(.empty(reading)) }
            if ServerDirectory.shared.profiles.isEmpty, !ServerDirectory.shared.waitsForTheMove {
                if MacLocalChats.isOffered { next.append(.localChats(MacLocalChats.reading.sidebarShow)) }
                next.append(.addMachine(EmptyWelcome.setUpTitle))
            }
        } else {
            var built = 0
            let reasons = Dictionary(
                ActivityInbox.all().map { ($0.sessionID, $0.reason) },
                uniquingKeysWith: { first, _ in first })
            let asks = askSource?() ?? [:]
            let preset = ChatListSettingsStore.current.preset
            for (section, members) in sections {
                guard built < sidebarLimit else { break }
                next.append(.header(SectionHeading(section: section, items: members)))
                for item in members {
                    guard built < sidebarLimit else { break }
                    switch item {
                    case .chat(let model):
                        let news = ChatRowNews.reading(
                            for: model, ask: asks[ChatSelection.key(model.entry)],
                            missed: reasons[model.entry.session.id])
                        next.append(
                            .session(
                                model, marked: selection.contains(model.entry),
                                dress: SidebarRowDress(
                                    vocabulary: vocabulary, section: section.board, news: news,
                                    preset: preset, peerLine: nesting.orphanLines[model.entry.session.id])))
                        let lead = model.entry.session.id
                        if let peers = nesting.peers[lead],
                            let fold = peerFolds.fold(lead, peers: peers, narrowed: effectiveFilter.isActive)
                        {
                            next.append(.peerFold(lead, fold.count, fold.open))
                            for peer in fold.shown {
                                next.append(
                                    .session(
                                        peer, marked: selection.contains(peer.entry),
                                        dress: SidebarRowDress(
                                            vocabulary: vocabulary, section: section.board, news: nil,
                                            preset: preset, nested: true)))
                            }
                        }
                    case .tab(let model):
                        next.append(
                            .tab(
                                model,
                                marked: model.members.allSatisfy {
                                    selection.contains($0.entry)
                                }))
                    }
                    built += 1
                }
            }
            let remaining = visible.count - built
            if remaining > 0 { next.append(.more(remaining)) }
        }
        if !showingArchive, calendarFocus == nil, archivedTotal > 0 { next.append(.archived(archivedTotal)) }
        SidebarBench.stage("rows")
        if forced {
            rows = next
            tableView.reloadData()
        } else {
            applyRows(next)
        }
        SidebarBench.stage("reload")
        reselect()
        refreshHover()
        SidebarBench.stage("rest")
    }

    /// The chat rows the list is about to draw: the first `limit` items in the order the sections
    /// run, a split counted as the chats it stands for. What MISSED leaves out is judged against
    /// exactly these, because a row below the limit says nothing to anybody.
    static func drawnRows(_ sections: [(ChatListSection, [ChatListItem])], limit: Int)
        -> [SessionRowModel]
    {
        sections.flatMap(\.1).prefix(limit).flatMap { item -> [SessionRowModel] in
            switch item {
            case .chat(let row): return [row]
            case .tab(let tab): return tab.members
            }
        }
    }

    /// One of every row the list can draw, in place of the listing: a picture of the grammar that
    /// no real listing ever holds all at once.
    private func renderFixture(_ sections: [ChatListFixture.Section]) {
        var next: [SidebarRow] = []
        for section in sections {
            next.append(.header(section.heading))
            for row in section.rows {
                next.append(
                    .session(
                        row.model, marked: false,
                        dress: SidebarRowDress(
                            vocabulary: ChatListFixture.vocabulary(), section: row.section,
                            news: row.news, preset: fixtureLook ?? ChatListSettingsStore.current.preset)))
            }
        }
        rows = next
        tableView.reloadData()
        suppressSelectionSync = true
        defer { suppressSelectionSync = false }
        if let open = rowIndex(of: ChatListFixture.openSessionID) {
            tableView.selectRowIndexes(IndexSet(integer: open), byExtendingSelection: false)
        }
    }

    /// Draws a search's results again and nothing else. A result list changes while the chat
    /// list behind it does not (rows arrive, a model reorders them), and walking the whole fleet
    /// to say so is a frame a person feels on a machine with thousands of chats. Only the rows
    /// that differ are touched: what is already drawn above and below them stays as it is, so
    /// the conversations a search finds seconds later do not rebuild the commits over them.
    func renderSearchRows() {
        guard fixture == nil, searchRunning || searchBoard != nil else { return }
        let trace = Pace.traceStart()
        defer { Pace.traceEnd("sidebar.results", trace) }
        applyRows(searchRows())
        reselect()
        refreshHover()
    }

    /// Moves the table from the rows it draws to `next` touching only what differs: the rows both
    /// share at either end stay as they are, the rows between them are inserted or removed by the
    /// difference in their count, and the rest of the middle is dressed again where it stands.
    /// A whole reload threw every cell away and made new ones — twelve cells, a quarter of a
    /// frame, each time a chat moved from one heading to another — so only a draw that was told
    /// the list must be rebuilt (``listNeedsRebuild``, say for a new type size) does one.
    func applyRows(_ next: [SidebarRow]) {
        let old = rows
        var head = 0
        while head < old.count, head < next.count, old[head] == next[head] { head += 1 }
        var tail = 0
        while tail < old.count - head, tail < next.count - head,
            old[old.count - 1 - tail] == next[next.count - 1 - tail]
        {
            tail += 1
        }
        let leaving = old.count - head - tail
        let arriving = next.count - head - tail
        let shared = min(leaving, arriving)
        guard leaving != arriving else {
            reloadChangedRows(next)
            return
        }
        letGoOfHover()
        tableView.beginUpdates()
        rows = next
        if leaving > arriving {
            tableView.removeRows(
                at: IndexSet(integersIn: (head + shared)..<(head + leaving)), withAnimation: [])
        } else {
            tableView.insertRows(
                at: IndexSet(integersIn: (head + shared)..<(head + arriving)), withAnimation: [])
        }
        tableView.endUpdates()
        redraw(IndexSet((head..<(head + shared)).filter { old[$0] != next[$0] }))
    }

    /// Rows inserted or removed above the pointer slide the row it rested on away, carrying its
    /// ground and its verbs; they are taken off before the rows move and the hover is read again
    /// once the draw is done.
    private func letGoOfHover() {
        guard hoveredRow >= 0, hoveredRow < tableView.numberOfRows else { return }
        (tableView.rowView(atRow: hoveredRow, makeIfNecessary: false) as? SidebarRowView)?.isHovered = false
        (tableView.view(atColumn: 0, row: hoveredRow, makeIfNecessary: false) as? SidebarSessionCell)?
            .setHovered(nil)
        hoveredRow = -1
    }

    /// The same rows in the same places, some of them saying something new: an age that crossed a
    /// minute, a tool step that changed, the row just opened losing its unread mark. Only those
    /// rows are touched, so the rest of the list — and whatever the reader is about to click —
    /// stays exactly where it is. A chat row on screen is dressed again where it stands
    /// (``redressInPlace(_:to:)``), whatever its news did, because a new cell is made and placed
    /// for nothing; only the rows whose height moved are measured again.
    private func reloadChangedRows(_ next: [SidebarRow]) {
        let changed = IndexSet(rows.indices.filter { rows[$0] != next[$0] })
        rows = next
        redraw(changed)
    }

    /// Says these rows again from `rows`: a chat row's cell is dressed where it stands, any other
    /// row is reloaded, and only the rows whose height moved are measured again.
    private func redraw(_ changed: IndexSet) {
        guard !changed.isEmpty else { return }
        let resized = IndexSet(changed.filter { index in
            let drawn = tableView.rect(ofRow: index).height - tableView.intercellSpacing.height
            return abs(drawn - rowHeights.height(of: rows[index], at: index, in: tableView)) > 0.25
        })
        let reload = IndexSet(changed.filter { !redressInPlace($0, to: rows[$0]) })
        if !reload.isEmpty {
            tableView.reloadData(forRowIndexes: reload, columnIndexes: IndexSet(integer: 0))
        }
        noteHeights(resized)
    }

    /// Dresses a chat row's cell again in place, and says whether it could: the row is a chat and
    /// its cell is made. Its words are placed by frame, so a cell that grows or loses a line of
    /// news is placed again when the table hands it its new height.
    private func redressInPlace(_ index: Int, to new: SidebarRow) -> Bool {
        guard case .session(let model, let marked, let dress) = new,
            let cell = tableView.view(atColumn: 0, row: index, makeIfNecessary: false)
                as? SidebarSessionCell
        else { return false }
        cell.configure(with: model, marked: marked, dress: dress)
        let entry = model.entry
        cell.onQuickAction = { [weak self] action, sender in
            self?.performQuickAction(action, on: entry, from: sender)
        }
        cell.verbState = { [weak self] in
            self?.verbState(of: entry) ?? SidebarQuickState(pinned: false, saved: false, archived: false)
        }
        cell.setHovered(index == hoveredRow ? quickState(for: index) : nil)
        return true
    }

    /// Asks the table for these rows' heights again, at once and without the slide AppKit would
    /// otherwise give a row that changed height under a reader.
    func noteHeights(_ indexes: IndexSet) {
        guard !indexes.isEmpty else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            tableView.noteHeightOfRows(withIndexesChanged: indexes)
        }
    }

    /// The table changed width, which changes how many lines a quoted answer or a banner wraps
    /// to: every row is measured again before the table lays them out at the new width.
    @objc func tableResized() {
        let width = tableView.bounds.width
        guard abs(width - heightsWidth) > 0.25 else { return }
        heightsWidth = width
        guard !rows.isEmpty else { return }
        noteHeights(IndexSet(integersIn: 0..<rows.count))
    }

    /// A chat cell was laid out at a width the heights were not measured for, which happens once:
    /// the table's style sets its cells in by an amount the list learns from the first one.
    func cellPlaced(width: CGFloat) {
        guard rowHeights.adopt(cellWidth: width, in: tableView) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.rows.isEmpty else { return }
            self.noteHeights(IndexSet(integersIn: 0..<self.rows.count))
        }
    }

    private func holdRender() {
        renderHeld = true
        guard holdMonitor == nil else { return }
        holdMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseUp, .rightMouseUp, .otherMouseUp]
        ) { [weak self] event in
            DispatchQueue.main.async { [weak self] in self?.releaseRender() }
            return event
        }
        holdGeneration += 1
        let generation = holdGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pointerHoldCeiling) { [weak self] in
            guard let self, self.holdGeneration == generation else { return }
            self.releaseRender()
        }
    }

    /// One runloop hop after the mouse-up, so the row's own action has read `clickedRow` against
    /// the table it was pressed on before anything about that table changes.
    private func releaseRender() {
        if let holdMonitor { NSEvent.removeMonitor(holdMonitor) }
        holdMonitor = nil
        holdGeneration += 1
        guard renderHeld else { return }
        renderHeld = false
        render()
    }

    /// Which absence the list is actually looking at. A machine with no servers configured has no
    /// chats *because* it has no servers, and "No conversations yet" blames the wrong thing on the
    /// one morning the sentence is the only thing in the window.
    private func emptyReading() -> String {
        if ServerDirectory.shared.waitsForTheMove,
            let line = EmptyWelcome.sidebarLine(moving: BridgeMoveDesk.shared.board)
        {
            return line
        }
        if ServerDirectory.shared.profiles.isEmpty {
            return MacLocalChats.isOffered ? MacLocalChats.reading.sidebarLine : EmptyWelcome.sidebarLine
        }
        if showingArchive { return Localized.text("Nothing archived") }
        if !filter.isEmpty, shippedPeek.isShown { return "" }
        if let filtered = filteredEmptyReading() { return filtered }
        if !filter.isEmpty { return Localized.text("Nothing matches “%@”", filter) }
        if let scope = projectScope { return Localized.text("Nothing in %@ yet", scope.name) }
        if ServerDirectory.shared.hasLostLocalChats { return "" }
        if ServerDirectory.shared.servers.isEmpty { return MacLocalChats.reading.emptyDetail }
        return unheardMachines.isEmpty ? Localized.text("No conversations yet") : ""
    }

    /// The highlight follows the conversation that is open, never a position: the list re-sorts
    /// on every refresh — a chat going live jumps to the top — so a row index means something
    /// different a second later. The keyboard cursor is re-derived from the open chat here so J/K
    /// continues from where the eye is, in the order the list is actually drawn — unless chats are
    /// held, when it stays on the row the last mark landed on so the next ⇧↓ or Space goes on
    /// from there.
    func syncCursorToSelection() {
        guard !visible.isEmpty else {
            cursor = 0
            return
        }
        if !selection.isEmpty, let markHead,
            let index = visible.firstIndex(where: { $0.key == markHead })
        {
            cursor = index
        } else if let row = standingRow, let index = listedIndex(ofRow: row) {
            cursor = index
        } else if let selectedID,
            let index = visible.firstIndex(where: { item in
                item.entries.contains { $0.session.id == selectedID }
            })
        {
            cursor = index
        } else {
            cursor = min(cursor, visible.count - 1)
        }
    }

    func reselect() {
        suppressSelectionSync = true
        defer { suppressSelectionSync = false }
        guard let row = standingRow ?? selectedID.flatMap(rowIndex) else {
            tableView.deselectAll(nil)
            return
        }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }

    func scrollSelectionIntoView() {
        guard let selectedID, let row = rowIndex(of: selectedID) else { return }
        tableView.scrollRowToVisible(row)
    }

    func rowIndex(of sessionID: String) -> Int? {
        rows.firstIndex {
            switch $0 {
            case .session(let model, _, _): return model.entry.session.id == sessionID
            case .tab(let model, _):
                return model.members.contains { $0.entry.session.id == sessionID }
            default: return false
            }
        }
    }
}
