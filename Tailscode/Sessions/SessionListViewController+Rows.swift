import CodingAgentKitApple
import TailscodeCore
import UIKit

extension SessionListViewController {
    func bind() {
        viewModel.onChange = { [weak self] in
            self?.updateComposeButton()
            self?.updateUnreachableNotice()
            self?.requestRender()
        }
        viewModel.onError = { [weak self] message in self?.present(error: message) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(activityDidChange),
            name: SessionActivity.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(archiveDidChange),
            name: ArchivedChatStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(pinDidChange),
            name: SessionPinStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(savedDidChange),
            name: SavedChatStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(chatListSettingsDidChange),
            name: ChatListSettingsStore.didChange, object: nil)
        for name in [
            ModelCatalogStore.didChange, ModelNaming.didChange, MarkLookStore.didChange, ProjectIconDesk.didChange,
        ] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.readingsDidChange() }
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(readingsDidChange),
            name: SessionSeenStore.didSync, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(readingsDidChange),
            name: SessionSeenStore.didMark, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(connectionsDidChange),
            name: ConnectionController.didChange, object: nil)
    }

    /// Settings added, removed or renamed a server. A list that lives as long as its window —
    /// the iPad's column — has to follow that the way Home does, rebuilding its backends in
    /// place rather than showing the servers it was made with.
    @objc private func connectionsDidChange() {
        viewModel.refreshSources()
        if case .machine(let id) = listScope, !viewModel.servers.contains(where: { $0.id == id }) {
            listScope = .all
        }
        updateTitle()
        updateComposeButton()
        applySnapshot()
        Task { await viewModel.load() }
    }

    @objc private func pinDidChange() {
        forgetListReadings()
        requestRender()
    }

    @objc private func archiveDidChange() {
        forgetListReadings()
        updateComposeButton()
        requestRender()
    }

    @objc private func savedDidChange() {
        forgetListReadings()
        requestRender()
    }

    /// The row preset, the order of RECENT or its landmarks changed: every row is dressed again
    /// and the sections filed again, now, because the person is watching the setting take.
    @objc private func chatListSettingsDidChange() {
        drawnChrome = nil
        updateComposeButton()
        applySnapshot()
    }

    @objc private func readingsDidChange() {
        forgetListReadings()
        reconfigureActivity()
    }

    /// What this device is watching first-hand, as far as a row can show it: each conversation's
    /// status, the step a running turn is on and the call a waiting one is asking about.
    struct ActivityReading: Equatable {
        var statuses: [String: SessionActivity.Status]
        var steps: [String: String]
        var asks: [String: ApprovalAsk]

        @MainActor static func now() -> ActivityReading {
            let activity = SessionActivity.shared
            var steps: [String: String] = [:]
            var asks: [String: ApprovalAsk] = [:]
            for (id, status) in activity.statuses {
                switch status {
                case .running: steps[id] = activity.liveDetail(for: id)
                case .awaitingApproval: asks[id] = activity.approvalAsk(for: id)
                case .idle, .background, .stalled: break
                }
            }
            return ActivityReading(statuses: activity.statuses, steps: steps, asks: asks)
        }

        /// The conversations whose step or question differs between two readings.
        func moved(since other: ActivityReading) -> Set<String> {
            var ids: Set<String> = []
            for id in Set(steps.keys).union(other.steps.keys) where steps[id] != other.steps[id] {
                ids.insert(id)
            }
            for id in Set(asks.keys).union(other.asks.keys) where asks[id] != other.asks[id] {
                ids.insert(id)
            }
            return ids
        }
    }

    /// Activity is posted every time a turn starts or stops, and every two seconds while one
    /// runs, so that Home's cards look alive. Most of those ticks change nothing this list shows,
    /// and drawing the whole list for each one, beside the conversation that was running, was the
    /// stutter of a phone held sideways. A tick that changed nothing is dropped; one that only moved
    /// a running turn's step or a waiting turn's question redraws those rows; a turn starting or
    /// stopping moves rows between sections and draws the list.
    @objc private func activityDidChange() {
        guard dataSource != nil else { return }
        #if DEBUG
            let began = BoardBench.cpuTime()
            var moved = -1
            defer { BoardBench.note(listActivity: BoardBench.cpuTime() - began, moved: moved) }
        #endif
        let reading = ActivityReading.now()
        guard let rendered = renderedActivity, !renderPacing.isWaiting, mayRender() else {
            reconfigureActivity()
            return
        }
        guard reading != rendered else { return }
        guard reading.statuses == rendered.statuses else {
            reconfigureActivity()
            return
        }
        let movedRows = reading.moved(since: rendered)
        #if DEBUG
            moved = movedRows.count
        #endif
        refreshRows(of: movedRows)
        renderedActivity = reading
    }

    /// Redraws the rows of these conversations from their models, leaving every other row and
    /// the order of the list alone.
    private func refreshRows(of sessionIDs: Set<String>) {
        guard !sessionIDs.isEmpty else { return }
        let entries = visibleEntries.filter { sessionIDs.contains($0.session.id) }
        guard !entries.isEmpty else { return }
        let context = RowContext(listReadings(), unreachable: Set(viewModel.unreachable))
        let now = Date()
        var keys: Set<String> = []
        for entry in entries {
            let key = ChatSelection.key(entry)
            rowModels[key] = cachedRowModel(for: entry, in: context, now: now)
            drawnAsks[entry.session.id] = SessionActivity.shared.approvalAsk(for: entry.session.id)
            keys.insert(key)
        }
        _ = rowCache.takeRebuilt()
        redrawRowsInPlace(keys)
    }

    /// A turn starting or stopping moves the row between sections, not just its pill, so the whole
    /// snapshot is rebuilt rather than the visible cells reloaded — a chat that just went live must
    /// arrive in WORKING, never wear a spinner down in RECENT.
    func reconfigureActivity() {
        guard dataSource != nil else { return }
        requestRender()
    }

    /// Draws the list now if it has not drawn lately, and otherwise once when the interval is up.
    /// A turn starting is a status change, a listing push and a read mark arriving within a few
    /// frames of each other, and the column beside a conversation drew the whole list for each;
    /// paced, they cost one draw at the start of the burst and one at its end, and the last state
    /// asked for is always the one drawn.
    func requestRender() {
        guard mayRender() else { return }
        if let quiet = MotionQuiet.shared.remaining() {
            guard !waitsOutMotion else { return }
            waitsOutMotion = true
            DispatchQueue.main.asyncAfter(deadline: .now() + quiet + 0.02) { [weak self] in
                guard let self else { return }
                self.waitsOutMotion = false
                self.requestRender()
            }
            return
        }
        let interval = SidebarCadence.interval(at: .calm, visible: true)
        switch renderPacing.request(at: CACurrentMediaTime(), interval: interval) {
        case .runNow:
            applySnapshotAway()
        case .covered:
            break
        case .wait(let delay, let token):
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.renderPacing.fire(token: token, at: CACurrentMediaTime()) else {
                    return
                }
                self.applySnapshotAway()
            }
        }
    }

    private func updateUnreachableNotice() {
        guard let reach = unreachableReach else {
            unreachableLabel.isHidden = true
            unreachableLabel.text = nil
            return
        }
        unreachableLabel.text = reach.bannerLine
        unreachableLabel.isHidden = false
    }

    /// The machines this list last found silent, read for which side is the likelier cause.
    var unreachableReach: ReachReading? {
        let names = viewModel.unreachable.compactMap { id in
            viewModel.servers.first(where: { $0.id == id })?.name
        }
        return ReachReading.here(silent: names, answering: viewModel.realServers.count - names.count)
    }

    @objc func unreachableTapped() {
        guard let reach = unreachableReach else { return }
        Theme.Haptics.tap()
        ReachHelpViewController.present(from: self, reading: reach) { [weak self] in
            self?.refresh()
        }
    }

    /// Whether the row would land in WORKING, asked the same way `groupIntoSections` asks it, so
    /// the Live chip's count and the section's contents can never disagree. Never re-reads
    /// liveness off the listing alone once this device is watching the turn itself. It is the
    /// same reading the archive is held to (`ChatArchiveRule`), because a conversation that is
    /// still going may not be hidden by either one.
    func isLive(_ entry: SessionEntry) -> Bool {
        ChatArchiveRule.isUnfinished(presence: presence(for: entry), session: entry.session)
    }

    /// What this device is watching first-hand, so a row is live the moment a turn starts here
    /// rather than when the server's next sweep agrees, and a turn stopped for an approval says so.
    func presence(for entry: SessionEntry) -> SessionPresence {
        SessionActivity.shared.presence(for: entry.session.id)
    }

    /// What every row of one render is judged against, read from the stores once. The evaluator and
    /// the pin list each copy their whole backing store out of `UserDefaults`, so asking per row
    /// made one render cost the length of the list times the length of the store.
    private struct RowContext {
        let saved: Set<String>
        let unreachable: Set<String>
        let pins: Set<String>
        let isUnread: (String, Date) -> Bool

        init(_ readings: ListReadings, unreachable: Set<String>) {
            saved = readings.saved
            self.unreachable = unreachable
            pins = Set(readings.pins)
            isUnread = readings.unread
        }
    }

    /// The stores every draw reads — the archive, the bookmarks, the pins and the read marks — each
    /// decoded out of `UserDefaults` once and held until the store says it moved
    /// (``forgetListReadings()``), where every draw, every activity tick and the sidebar's digest
    /// used to decode all of them again.
    struct ListReadings {
        let archived: Set<String>
        let savedChats: [SavedChat]
        let saved: Set<String>
        let pins: [String]
        let unread: @Sendable (String, Date) -> Bool
    }

    func listReadings() -> ListReadings {
        if let readingsCache { return readingsCache }
        let savedChats = SavedChatStore.all()
        let made = ListReadings(
            archived: Set(ArchivedChatStore.all()), savedChats: savedChats,
            saved: Set(savedChats.map { SessionPinStore.key($0.profileID, $0.sessionID) }),
            pins: SessionPinStore.all(), unread: SessionSeenStore.unreadEvaluator())
        readingsCache = made
        return made
    }

    func forgetListReadings() {
        readingsCache = nil
    }

    private func rowModel(for entry: SessionEntry, in context: RowContext) -> SessionRowModel {
        let key = SessionPinStore.key(entry.profileID, entry.session.id)
        return SessionRowModel(
            entry: entry,
            unreachable: context.unreachable.contains(entry.profileID),
            unread: context.isUnread(entry.session.id, entry.session.updatedAt),
            saved: context.saved.contains(key),
            pinned: context.pins.contains(key),
            presence: presence(for: entry),
            observedAt: viewModel.observedAt[entry.profileID])
    }

    /// The same model, kept from the last render when nothing it is made from has moved.
    private func cachedRowModel(for entry: SessionEntry, in context: RowContext, now: Date)
        -> SessionRowModel
    {
        let key = SessionPinStore.key(entry.profileID, entry.session.id)
        return rowCache.model(
            for: entry, key: key,
            unreachable: context.unreachable.contains(entry.profileID),
            unread: context.isUnread(entry.session.id, entry.session.updatedAt),
            saved: context.saved.contains(key), pinned: context.pins.contains(key),
            presence: presence(for: entry), observedAt: viewModel.observedAt[entry.profileID],
            now: now)
    }

    /// The flattened order the sections draw becomes `visibleEntries` — the one list the keyboard
    /// cursor, select-all and the held selection all address, because an `IndexPath` into a
    /// sectioned snapshot is not a position a person has.
    ///
    /// Draws now, on the main thread, for what a person did to the list (a filter, a search, a
    /// mark); what the listing and the activity ask for is drawn by ``applySnapshotAway()``.
    func applySnapshot() {
        guard mayRender() else { return }
        renderGeneration += 1
        renderPacing.flush(at: CACurrentMediaTime())
        #if DEBUG
            let began = BoardBench.cpuTime()
        #endif
        let reading = ActivityReading.now()
        renderedActivity = reading
        let walk: ChatListWalk
        if let fixture = calendarFixtureWalk() {
            walk = fixture
        } else if let fixture = fixtureSections() {
            walk = ChatListWalk.laid(
                fixture, cache: rowCache, boards: rowBoards, digest: digestNow(),
                readAll: showsAsColumn && scope == nil
                    && !EverythingRead.sweep(entries: viewModel.entries, unreachable: viewModel.unreachable)
                        .isEmpty)
        } else {
            walk = ChatListWalk.make(walkInput(reading))
        }
        #if DEBUG
            var bench = BoardBench.Stages(spent: BoardBench.cpuTime() - began, as: "walk")
            present(walk, readAll: walk.readAll, bench: &bench, began: began)
        #else
            present(walk, readAll: walk.readAll)
        #endif
    }

    /// Draws for something the listing or the activity said, which nobody pressed: the fleet is
    /// walked off the main thread (``ChatListWalk``) and only the drawing comes back to it. A draw
    /// asked for after this one began, or one a person's press made meanwhile, makes this one stale
    /// and it is dropped; one that lands under a finger waits for the scroll to end.
    func applySnapshotAway() {
        guard mayRender() else { return }
        guard !showsFixture else { return applySnapshot() }
        renderGeneration += 1
        let generation = renderGeneration
        renderPacing.flush(at: CACurrentMediaTime())
        #if DEBUG
            let planBegan = BoardBench.cpuTime()
        #endif
        let reading = ActivityReading.now()
        renderedActivity = reading
        let input = walkInput(reading)
        #if DEBUG
            let planned = BoardBench.cpuTime() - planBegan
        #endif
        Task { @MainActor [weak self] in
            #if DEBUG
                let awayBegan = Date()
            #endif
            let walk = await ChatListWalk.away(input)
            guard let self, self.renderGeneration == generation, self.mayRender() else { return }
            guard !self.isUnderFinger else {
                self.owesRenderAfterScroll = true
                return
            }
            #if DEBUG
                let began = BoardBench.cpuTime() - planned
                var bench = BoardBench.Stages(spent: planned, as: "plan")
                bench.note(away: Date().timeIntervalSince(awayBegan))
                self.present(walk, readAll: walk.readAll, bench: &bench, began: began)
            #else
                self.present(walk, readAll: walk.readAll)
            #endif
            if ActivityReading.now() != reading { self.activityMovedDuringWalk() }
        }
    }

    /// Whether a hand is moving the list.
    var isUnderFinger: Bool {
        guard let collectionView else { return false }
        return collectionView.isTracking || collectionView.isDragging || collectionView.isDecelerating
    }

    /// What a draw reads on the main thread before the fleet is walked: the listing, the stores the
    /// list holds, and the activity this device witnesses with the step each running turn is on.
    private func walkInput(_ reading: ActivityReading) -> ChatListWalk.Input {
        let readings = listReadings()
        var presence: [String: SessionPresence] = [:]
        for (id, status) in reading.statuses {
            switch status {
            case .running: presence[id] = .running(reading.steps[id])
            case .awaitingApproval: presence[id] = .awaitingApproval
            case .background(let tasks): presence[id] = .background(tasks: tasks)
            case .stalled(let tasks): presence[id] = .stalled(tasks: tasks)
            case .idle: break
            }
        }
        return ChatListWalk.Input(
            entries: viewModel.entries, archived: readings.archived, scope: listScope,
            filter: effectiveFilter, held: heldChats(), grouping: ChatListSettingsStore.current.grouping,
            saved: readings.saved, savedChats: readings.savedChats,
            unreachable: Set(viewModel.unreachable), pins: readings.pins, unread: readings.unread,
            presence: presence, observedAt: viewModel.observedAt, cache: rowCache, boards: rowBoards,
            servers: viewModel.servers, notices: ActivityInbox.all().count,
            offersReadAll: showsAsColumn && scope == nil, now: Date(), calendar: calendarFocus, folds: peerFolds)
    }

    #if DEBUG
        private func present(
            _ walk: ChatListWalk, readAll: Bool, bench: inout BoardBench.Stages, began: TimeInterval
        ) {
            presentWalk(walk, readAll: readAll) { bench.mark($0) }
            bench.mark("rest")
            BoardBench.note(list: BoardBench.cpuTime() - began, stages: bench, rows: walk.visible.count)
        }
    #endif

    func present(_ walk: ChatListWalk, readAll: Bool) {
        presentWalk(walk, readAll: readAll) { _ in }
    }

    /// Draws what a walk found. Only what moved is drawn: a row is redrawn when its model was
    /// rebuilt or something else its cell reads changed (the listing's vocabulary, why it was
    /// missed, the heading it sits under, the call a waiting turn is asking about). When the rows
    /// and their order are what the list already holds, no snapshot is applied at all and the moved
    /// rows on screen are dressed where they stand (``redrawRowsInPlace(_:)``): applying a snapshot
    /// of two thousand rows to change the words of a few was a third of a draw on an iPad.
    private func presentWalk(_ walk: ChatListWalk, readAll: Bool, mark: (String) -> Void) {
        rowCache = walk.cache
        rowModels = walk.rowModels
        let foldsMoved = Set(walk.peerFolds.keys.filter { walk.peerFolds[$0] != drawnPeerFolds[$0] })
        drawnPeerFolds = walk.peerFolds
        nestedPeers = walk.nestedPeers
        let peerLinesMoved = walk.peerLines != peerLines
        peerLines = walk.peerLines
        takeCalendar(walk)
        let preset = ChatListSettingsStore.current.preset
        let vocabularyMoved = walk.vocabulary != vocabulary || preset != drawnPreset
        vocabulary = walk.vocabulary
        drawnPreset = preset
        visibleEntries = walk.visible
        selection.prune(to: visibleEntries)

        let headingsMoved = walk.headings != headings
        headings = walk.headings
        var missed = Dictionary(
            ActivityInbox.all().map { ($0.sessionID, $0.reason) },
            uniquingKeysWith: { first, _ in first })
        if showsFixture { missed = ChatListFixture.missed }
        var asks: [String: ApprovalAsk] = [:]
        for row in walk.sections.first(where: { $0.0 == .needsYou })?.1 ?? [] {
            let id = row.entry.session.id
            asks[id] = SessionActivity.shared.approvalAsk(for: id)
        }
        let sections = walk.sections.map(\.0)
        mark("tables")

        if sections == appliedSections, walk.keys == appliedKeys {
            var stale: Set<String>
            if vocabularyMoved || walk.rebuilt == nil || peerLinesMoved {
                stale = Set(walk.keys.joined())
            } else {
                stale = (walk.rebuilt ?? []).union(walk.boardsMoved).filter { rowModels[$0] != nil }
                var moved: Set<String> = []
                for id in Set(missed.keys).union(missedReasons.keys) where missed[id] != missedReasons[id] {
                    moved.insert(id)
                }
                for id in Set(asks.keys).union(drawnAsks.keys) where asks[id] != drawnAsks[id] {
                    moved.insert(id)
                }
                if !moved.isEmpty {
                    for entry in walk.visible where moved.contains(entry.session.id) {
                        stale.insert(ChatSelection.key(entry))
                    }
                }
            }
            rowBoards = walk.boards
            missedReasons = missed
            drawnAsks = asks
            redrawRowsInPlace(stale.union(foldsMoved))
            mark("redraw \(stale.count)")
        } else {
            var snapshot = NSDiffableDataSourceSnapshot<ChatListSection, String>()
            for (section, keys) in zip(sections, walk.keys) {
                snapshot.appendSections([section])
                snapshot.appendItems(keys, toSection: section)
            }
            let previous = dataSource.snapshot()
            let existing = Set(previous.itemIdentifiers)
            let retained = snapshot.itemIdentifiers.filter { existing.contains($0) }
            let stale =
                vocabularyMoved || walk.rebuilt == nil
                ? retained
                : retained.filter { key in
                    guard let id = rowModels[key]?.entry.session.id else { return true }
                    return walk.rebuilt?.contains(key) == true || walk.boards[key] != rowBoards[key]
                        || missed[id] != missedReasons[id] || asks[id] != drawnAsks[id]
                }
            rowBoards = walk.boards
            missedReasons = missed
            drawnAsks = asks
            if !stale.isEmpty { snapshot.reconfigureItems(stale) }
            let animated = shouldAnimate(from: previous, to: snapshot, retained: retained.count)
            dataSource.apply(snapshot, animatingDifferences: animated)
            appliedSections = sections
            appliedKeys = walk.keys
            redrawWhenShown.removeAll()
            mark("apply")
        }
        if headingsMoved { refreshVisibleHeaders() }
        refreshControl.endRefreshing()
        clampKeyCursor()
        if isSelecting || !selectionBar.isHidden { updateSelectionBar() }
        listCounts = walk.counts
        listedRows = walk.listed
        refreshStatus(
            matched: walk.tally == nil ? walk.rowModels.count : walk.calendarRows.count,
            candidates: walk.candidates, outsideNeedsYou: walk.outsideNeedsYou)
        updateEmptyState(itemCount: walk.visible.count)
        syncOpenMark()
        revealIfAsked()
        latestDigest = walk.digest
        refreshReadAll(offers: readAll)
        onListingChange?()
    }

    /// Dresses the rows among `keys` that are on screen from their newest models, measuring each on
    /// its own, without applying a snapshot. A row the list has made but not put on screen —
    /// prefetched ahead of the scroll — is dressed as it comes (``redrawIfStale(_:at:)``), and one
    /// it has not made is drawn from the models when it is.
    func redrawRowsInPlace(_ keys: Set<String>) {
        for key in keys {
            if let fold = drawnPeerFolds[key], let path = dataSource.indexPath(for: key),
                let cell = collectionView.cellForItem(at: path) as? UICollectionViewListCell
            {
                configure(cell, fold: fold)
                continue
            }
            guard let row = rowModels[key], let path = dataSource.indexPath(for: key) else { continue }
            guard let cell = collectionView.cellForItem(at: path) as? ChatRowCell else {
                redrawWhenShown.insert(key)
                continue
            }
            configure(cell, with: row)
            cell.invalidateIntrinsicContentSize()
        }
    }

    /// A row coming on screen whose words moved while it was made but not shown.
    func redrawIfStale(_ cell: UICollectionViewCell, at indexPath: IndexPath) {
        guard !redrawWhenShown.isEmpty, let key = dataSource.itemIdentifier(for: indexPath),
            redrawWhenShown.remove(key) != nil, let row = rowModels[key], let cell = cell as? ChatRowCell
        else { return }
        configure(cell, with: row)
    }

    /// The activity moved while a walk was away, so the rows the walk read before it moved are
    /// drawn again from what this device witnesses now.
    private func activityMovedDuringWalk() {
        guard let rendered = renderedActivity else { return }
        let reading = ActivityReading.now()
        guard reading.statuses == rendered.statuses else { return requestRender() }
        refreshRows(of: reading.moved(since: rendered))
        renderedActivity = reading
    }

    /// Only a list that gained or lost rows or headings animates, and only once it is on screen
    /// and not under a finger. A chat changing places — the newest moving up, a turn starting and
    /// taking its row into WORKING — is the same rows, and is drawn where it now belongs; a batch
    /// update landing mid-scroll fights the scroll it lands on.
    ///
    /// - Parameter retained: how many of the new rows the list already held; the rows are the
    ///   same set exactly when that is all of them on both sides.
    private func shouldAnimate(
        from previous: NSDiffableDataSourceSnapshot<ChatListSection, String>,
        to next: NSDiffableDataSourceSnapshot<ChatListSection, String>, retained: Int
    ) -> Bool {
        guard hasAppeared, view.window != nil, previous.numberOfItems > 0,
            !collectionView.isTracking, !collectionView.isDragging, !collectionView.isDecelerating
        else { return false }
        return previous.sectionIdentifiers != next.sectionIdentifiers
            || retained != previous.numberOfItems || retained != next.numberOfItems
    }

    #if DEBUG
        /// Read once: every cell asks, and the environment is copied out whole on each read.
        private static let fixtureMode = ProcessInfo.processInfo.environment["TAILSCODE_CHATLIST_FIXTURE"]
    #endif

    /// The conversation a row stands for. A row's identity in the snapshot is its key, the
    /// lightest thing a diffable list can copy, hash and bridge for every row of a long listing; a
    /// whole entry carried every field of its session through each diff. The entry is this
    /// render's, which is never older than the snapshot the row was drawn from.
    func entry(at indexPath: IndexPath) -> SessionEntry? {
        dataSource.itemIdentifier(for: indexPath).flatMap { rowModels[$0]?.entry }
    }

    /// Whether the list draws one of every row instead of the listing (`TAILSCODE_CHATLIST_FIXTURE`),
    /// for a picture of the grammar no real listing holds all at once.
    var showsFixture: Bool {
        #if DEBUG
            Self.fixtureMode != nil
        #else
            false
        #endif
    }

    private func fixtureSections() -> [(ChatListSection, [SessionRowModel])]? {
        guard showsFixture else { return nil }
        let all = groupIntoListSections(ChatListFixture.models())
        #if DEBUG
            if Self.fixtureMode == "tail" {
                return all.filter { $0.0 != .needsYou && $0.0 != .working && $0.0 != .pinned }
            }
        #endif
        return all
    }

    /// A cursor that outlived the row it pointed at must land somewhere real, not address a row a
    /// re-sort put somewhere else.
    private func clampKeyCursor() {
        guard let keyCursor else { return }
        guard !visibleEntries.isEmpty else {
            self.keyCursor = nil
            return
        }
        self.keyCursor = min(keyCursor, visibleEntries.count - 1)
    }

    /// The empty list said again once the Shipped card came or went: commits that say the words
    /// are results, so the list does not say there are none under them.
    func reconsiderEmptyState() {
        updateEmptyState(itemCount: dataSource.snapshot().numberOfItems)
    }

    private func updateEmptyState(itemCount: Int) {
        let working = itemCount == 0 && !hasLoadedOnce && searchQuery.isEmpty
        collectionView.showsWork(working)
        guard calendarFocus == nil else {
            contentUnavailableConfiguration = nil
            return updateCalendarEmptyState(itemCount: itemCount, working: working)
        }
        if itemCount > 0 {
            contentUnavailableConfiguration = nil
        } else if working {
            contentUnavailableConfiguration = nil
        } else if !searchQuery.isEmpty, shippedPeek.isShown {
            contentUnavailableConfiguration = nil
        } else if let listStatus, listFilter.narrows || listStatus.outsideNeedsYou > 0 {
            contentUnavailableConfiguration = filteredEmptyState(listStatus)
        } else if !searchQuery.isEmpty {
            contentUnavailableConfiguration = UIContentUnavailableConfiguration.search()
        } else if viewModel.isEmptyOfServers,
            let waiting = ConnectionController.shared.savedProfiles.first(where: \.isFormer)
        {
            contentUnavailableConfiguration = Self.waitingForTheMove(waiting)
        } else if viewModel.isEmptyOfServers {
            var config = UIContentUnavailableConfiguration.empty()
            config.image = UIImage(systemName: "server.rack")
            config.text = String(localized: "No servers connected")
            config.secondaryText = String(
                localized: "Add a connection in Settings to start chatting with your agents.")
            contentUnavailableConfiguration = config
        } else if viewModel.entries.isEmpty, !viewModel.unreachable.isEmpty {
            var config = UIContentUnavailableConfiguration.empty()
            config.image = UIImage(systemName: "wifi.exclamationmark")
            config.text = String(localized: "Server unreachable")
            config.secondaryText = String(localized: "Pull down to retry the connection.")
            contentUnavailableConfiguration = config
        } else {
            var config = UIContentUnavailableConfiguration.empty()
            config.image = UIImage(systemName: "bubble.left.and.bubble.right")
            config.text = String(localized: "No conversations here yet")
            config.secondaryText = String(localized: "Start one with the compose button.")
            contentUnavailableConfiguration = config
        }
    }
}

extension SessionListViewController {
    /// What a list with nothing but a former server says in place of "no servers": the machine
    /// by name, and that its chats show once it has moved to one server.
    static func waitingForTheMove(_ profile: ConnectionProfile) -> UIContentUnavailableConfiguration {
        var config = UIContentUnavailableConfiguration.empty()
        config.image = UIImage(systemName: "arrow.triangle.merge")
        config.text = profile.name
        config.secondaryText = BridgeMoveReading.formerLine
        return config
    }

    /// What the side of an iPad's window shows beside this list: each server with how many of its
    /// conversations are running and whether it answered, the pinned chats in pin order wearing
    /// their own faces, and how many chats are archived. Built from the listing already held and
    /// the same readings the rows use, so the sidebar and the list can never disagree.
    /// What the sidebar shows of the listing, as the last draw walked it.
    func digest() -> ChatListDigest {
        latestDigest ?? digestNow()
    }

    func digestNow() -> ChatListDigest {
        let readings = listReadings()
        let archived = readings.archived
        let unreachable = Set(viewModel.unreachable)
        let live = viewModel.entries.filter(isLive)
        let context = RowContext(
            ListReadings(
                archived: readings.archived, savedChats: [], saved: [], pins: readings.pins,
                unread: readings.unread),
            unreachable: unreachable)
        let pinRanks = Dictionary(
            readings.pins.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first })
        let pinned = viewModel.entries
            .compactMap { entry in
                pinRanks[SessionPinStore.key(entry.profileID, entry.session.id)]
                    .map { (rank: $0, entry: entry) }
            }
            .sorted { $0.rank < $1.rank }
            .map { pin in
                let row = rowModel(for: pin.entry, in: context)
                return ChatListDigest.Pinned(
                    key: ChatSelection.key(pin.entry), title: pin.entry.session.title,
                    backend: pin.entry.backendType, activity: row.state.activity,
                    unread: context.isUnread(pin.entry.session.id, pin.entry.session.updatedAt))
            }
        return ChatListDigest(
            servers: viewModel.servers.map { profile in
                ChatListDigest.Server(
                    id: profile.id, name: profile.name, backend: profile.backend,
                    live: live.count { $0.profileID == profile.id },
                    unreachable: unreachable.contains(profile.id))
            },
            live: live.count,
            archived: viewModel.entries.count {
                archived.contains(ArchivedChatStore.key($0.profileID, $0.session.id))
            },
            pinned: pinned,
            signal: PresenceSignal.aggregate(
                live.map { PresenceSignal.kind(presence: presence(for: $0), session: $0.session) } + unreachable.map { _ in .offline }))
    }
}
