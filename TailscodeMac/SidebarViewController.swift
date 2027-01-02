import AppKit
import CodingAgentKit
import CodingAgentKitApple
import MidgarBoardUI
import TailscodeCore

/// One chat and the machine that can remove it, paired before the fan-out so the concurrent half
/// never has to reach back into the directory from off the main actor.
struct DeleteTarget: Sendable {
    let entry: SessionEntry
    let backend: any CodingAgentBackend
}

/// The chat list: every conversation on every configured server, grouped NEEDS YOU / WORKING / SAVED /
/// RECENT, filterable, archivable — the Linux sidebar's semantics spoken through an NSTableView
/// kept transparent over the system sidebar glass.
///
/// The table is a pure function of `rows`, and every store is consulted exactly once per
/// `render()` pass, so a row can never disagree with the stores it summarises. Data arrives three
/// ways, fastest first: the disk cache paints before the first byte crosses the tailnet, the
/// 10-second poll keeps reachability honest, and a proto-2 bridge pushes changes the moment they
/// happen.
@MainActor
final class SidebarViewController: NSViewController {
    var onOpen: ((SessionEntry, any CodingAgentBackend) -> Void)?
    var onOpenInSplit: ((SessionEntry) -> Void)?
    var onNewChatInScope: ((ProjectScope) -> Void)?
    var onAddMachine: (() -> Void)?
    var onShowLocalChats: (() -> Void)?
    var onDeleted: ((SessionEntry) -> Void)?
    var onNotice: ((String) -> Void)?
    /// Resume or Status? spent on one chat or a marked set; the window decides which chats go
    /// through a pane showing them and which go straight to their servers.
    var onNudge: ((ChatNudge, [SessionEntry]) -> Void)?
    var onOpenSplit: (([SessionEntry], SplitArrangement) -> Void)?
    /// The split's own row pressed: the arrangement is already on screen, so the window goes to
    /// it rather than rebuilding it.
    var onOpenSplitTab: ((SplitTab) -> Void)?
    /// A member of the split pressed: jump to the pane that is showing it.
    var onGoToMember: ((SessionEntry) -> Void)?
    /// The unsplit gesture: back to one pane, keeping the given chat when one is named.
    var onUnsplit: ((SessionEntry?) -> Void)?
    /// The window's current arrangement, read live at every render — the merged row exists
    /// exactly as long as the split does.
    var splitTabSource: (() -> SplitTab?)?
    var onToast: ((String) -> Void)?
    /// The standing mark was touched: the Update Center is the whole of what it leads to.
    var onOpenUpdates: (() -> Void)?
    /// The invitation card's button, for a copy whose Pro week is spent: the Pro window is the whole of what it leads to.
    var onOpenPro: (() -> Void)?
    /// Which session the focused pane is actually showing. With a tiling tree, "already open"
    /// is a fact about the focused pane, not about this list's last click — an empty pane must
    /// be able to receive the row the previous pane still shows.
    var focusedSessionID: (() -> String?)?
    /// What the open panes know first-hand about the conversations they are streaming, keyed on
    /// `(profileID, sessionID)`. A listing reports `active` for the seconds a turn is literally
    /// open on the server and never reports a turn that stopped to ask something, so the chat a
    /// person is talking in right now leads WORKING from here rather than from the next sweep.
    /// Every notice the list above the chats is holding, shown or folded under "more": what its
    /// own clear acts on.
    var listedMissed: [MissedActivity] = []
    /// The look the fixture is drawn in, when a picture asks for one (`--open chat-list:roomy`).
    var fixtureLook: ChatRowPreset?
    /// One of every row, drawn in place of the listing while it is set (`--open chat-list`).
    var fixture: [ChatListFixture.Section]? {
        didSet { render() }
    }
    var presenceSource: (() -> [String: SessionPresence])?
    /// What each chat stopped to ask, for the ones a pane here is holding the question for. A
    /// listing says a turn is waiting and never on what, so only a watcher can fill this in.
    var askSource: (() -> [String: ApprovalAsk])?
    /// Says one line in the window's own toast. Filing a chat away is one keystroke, so the list
    /// tells the person what it just did rather than letting a row leave without a word.
    var announce: ((String) -> Void)?

    var showingArchive = false

    let searchField = HeardSearchField()
    let tableView = SidebarTableView()
    /// What each row measures, said to the table before it lays a row out (``SidebarRowHeights``).
    let rowHeights = SidebarRowHeights()
    var heightsWidth: CGFloat = 0
    let scrollView = NSScrollView()
    private let rowMenu = NSMenu()
    private let usageFooter = UsageFooterView()
    /// The standing mark: what every machine's software adds up to, rendered from the ledger and
    /// therefore on screen before this launch has asked anybody anything. It watches the ledger
    /// itself, so nothing above it has to remember to tell it.
    private let updateFooter = UpdateFooterView()
    /// The world clock, leading the Update mark in the foot's one row: it is always there, and the
    /// Update mark beside it hides itself when there is nothing to say.
    let clockChip = ClockChipView()
    private let proInvitationCard = ProInvitationCardView()
    let phoneCard = PhoneOfferCard()
    private var phoneCardMeasure: CGFloat = 0
    let bulkBar = SidebarBulkBar()
    let orb = PresenceOrbView()
    let agentsEntry = AgentsSidebarEntry()
    var onOpenAgents: (() -> Void)?
    let scheduledEntry = ScheduledSidebarEntry()
    let journalEntry = SidebarPlaceTile(symbol: JournalWords.symbol, caption: JournalWords.title)
    var onOpenScheduled: (() -> Void)?
    var onOpenJournal: (() -> Void)?
    let mastersEntry = MastersSidebarEntry()
    var onOpenMasters: ((MasterRow?) -> Void)?
    var onNewMasterTask: ((MasterRow) -> Void)?
    let machineNews = MachineNewsView()
    /// Whether any open pane's composer is burning the ultracode aura, answered by the hub — the
    /// orb wears the same rainbow the moment the word is typed anywhere.
    var ultracodeSource: (() -> Bool)?

    var entries: [SessionEntry] = []
    var unreachable: [String] = []
    /// The machines that have listed their chats since the app opened. A chat missing from the list
    /// is evidence that it is gone only for these.
    var heardMachines: Set<String> = []
    /// The machines that did not answer when they were last asked, with the name the list gives each.
    var silentMachines: [String: String] = [:]
    /// Whether the machines not heard yet have had long enough that the list says it waits for them.
    var saysWhoIsAwaited = false
    var awaitedTask: Task<Void, Never>?
    /// When every machine was last asked, for a window that comes back after a while.
    var lastAsked: CFTimeInterval = 0
    /// Which side the silent machines point at, read once per listing that finds any.
    var reachHint: String?
    /// Whether any listing on screen has come from a server rather than from the disk cache. The
    /// cache is what was last seen, which is no evidence that a chat missing from it was deleted.
    var listedFromNetwork = false
    /// The rows the keyboard cursor acts on, which is exactly the conversations on screen. While
    /// search results have replaced the list it holds nothing: j/k opening a chat that is nowhere
    /// in the window, and Space marking one, are worse than a cursor that does nothing at all.
    var visible: [ChatListItem] = []
    /// Every row the list knows about, before the filter and the archive view narrow it — what a
    /// bulk verb acts on, so a mark survives a keystroke in the filter field.
    var known: [SessionRowModel] = []
    var rows: [SidebarRow] = []
    /// The chats a verb is about to act on. Ephemeral by design: a gesture in progress, cleared
    /// by escape, by the verb that consumed it, and by any row that leaves the listing.
    var selection = ChatSelection()
    /// The listed row the last mark landed on, by key, so the keyboard cursor stays on it while
    /// chats are held even as the list re-sorts under them. Gone once the keyboard has walked on.
    var markHead: String?
    var lastPresence: [String: SessionPresence] = [:]
    /// Sessions whose delete is confirmed but not yet acknowledged by the server. Every listing —
    /// the 10-second refresh, the session-list stream, a stale request already in flight — keeps
    /// reporting the session until the delete lands, and each report would resurrect the row; the
    /// tombstone outlives them all and is lifted only once the post-delete refresh has
    /// reconciled, or the delete failed and the row should genuinely return. Keyed on
    /// `(profileID, sessionID)` like every other store here, because a selection spanning two
    /// servers can hold the same session id twice and a tombstone on the bare id would take the
    /// other machine's row out of the list with it.
    var pendingDeletes: Set<String> = []
    /// A chat created a heartbeat ago is kept in the list by hand until the server's own listing
    /// carries it — a bridge that answers from a sweep a second old would otherwise blink the
    /// row away.
    var freshlyCreated: SessionEntry?
    var sidebarLimit = 60
    /// Which leads show their peers' chats under them.
    var peerFolds = PeerFolds()
    /// The peer chats under each lead as the last draw nested them, for a fold the person toggles.
    var nestedPeers: [String: [SessionRowModel]] = [:]
    var filter = ""
    var projectScope: ProjectScope?
    /// What the funnel narrows the list by: the states and whether only unread. The typed words
    /// are `filter`, and the place is the scope.
    var listFilter = ChatListFilter.none
    /// The calendar the list is filed by, nil for the list filed by when. Nothing restores it at
    /// launch: the list is where a window opens.
    var calendarFocus: ChatCalendarFocus?
    var calendarTally: ChatCalendarTally?
    var calendarRows: [SessionRowModel] = []
    /// A seeded year and a half of chats listed in place of the fleet, for the store's pictures.
    var calendarFixture: [SessionEntry]?
    let calendarBar = SidebarCalendarBar()
    let filterButton = SidebarFilterButton()
    let filterPanel = SidebarFilterPanel()
    var filterPopover: NSPopover?
    var filterWindow: NSWindow?
    var calendarPanel: SidebarCalendarPanel?
    var listTop: NSLayoutConstraint?
    var calendarEdges: [NSLayoutConstraint] = []
    var sidebarFooter: NSView?
    /// The bug board's card, of glass, which leads the foot in a copy that has a board. The list goes on behind it and
    /// rests above it at its end.
    private(set) var boardCard: NSView?
    /// Set when the person moved the filter, and spent by the next draw, which says the new line
    /// aloud with the counts it was drawn with.
    var announcesFilter = false
    /// The machine the list is held to, when it is held to one and not to a project on it.
    var machineScope: String?
    /// What the last walk counted for the status line.
    var narrowing = SidebarNarrowing()
    var listedRows: [SessionRowModel] = []
    /// The line a filtered list wears between the search field and the rows.
    let filterStatus = SidebarFilterStatusView()
    var filterStatusHeight: NSLayoutConstraint?
    /// Told when the filter or the place changes, so the window's funnel can say so.
    var onFilterChange: (() -> Void)?
    /// The results of the last submitted search, and whether one is in flight. A list that is
    /// looking must say so: silence while a fleet answers is indistinguishable from nothing found.
    var searchBoard: TranscriptSearch.Board?
    var searchRunning = false
    var searchTask: Task<Void, Never>?
    /// What shipped that says the searched words, the model offered to read it, and who is
    /// reading it now.
    var shippedBoard: ShippedDesk.Board?
    var shippedOffer: YourModelCandidate?
    var shippedReading: String?
    var shippedInvites = false
    /// The Shipped section of the search box, following the typing and the submitted search alike.
    lazy var shippedLive: ShippedLive = makeShippedLive()
    let shippedPeek = ShippedPeekView()
    /// Opens the setup that finds, tries and files a model of the person's own.
    var onSetUpModel: (() -> Void)?
    var cursor = 0
    var selectedID: String? {
        didSet { if selectedID != oldValue { leaveStandingPlaces() } }
    }
    /// The row the arrows stand on while that is not the open chat's, by what it is: the list is drawn
    /// again under a hand that is still walking it.
    var standing: String?
    /// Set where something the rows do not carry has changed — a step of the type size, a
    /// settings change the cells read when they are made — so the next draw makes every cell
    /// again instead of moving the table from the rows it shows to the new ones.
    var listNeedsRebuild = true
    /// The arrangement the list was last told about, and the rebuild booked for the newest note: a
    /// focus move is a layout note too, and changes nothing the list draws.
    var lastLayoutNote = SidebarLayoutNote()
    var layoutRenderWork: DispatchWorkItem?
    /// A click is a press and a release, and a row reloaded between the two never becomes one:
    /// the action reads `clickedRow` on the release, and a table rebuilt under the press re-sorts
    /// what that index means. The list is held for the length of the press and redrawn on the
    /// release, the way the transcript already is. The ceiling covers a press this window never
    /// sees the end of.
    var renderHeld = false
    var holdMonitor: Any?
    var holdGeneration = 0
    static let pointerHoldCeiling: TimeInterval = 1.2
    /// What the stores that decide a row said the last time the list read them. Decoded once and
    /// dropped by each store's own notification, because a list redrawn by a push, a presence
    /// settle and a keystroke was copying a thousand read marks out of UserDefaults per draw.
    var storeReadings: StoreReadings?
    /// The row each conversation was last worded as, reused while the facts it says are the same.
    /// A fleet of thousands is re-worded on every push, and a title, a folder, a machine and an
    /// age are the same strings until something about them moves.
    var rowMemo: [String: RowMemo] = [:]
    /// A listing change arrived and the list has not drawn it yet: one draw per settle rather than
    /// one per pushed state, because a bridge streams a change whenever any chat moves.
    var listingRenderArmed = false
    /// Bumped by every change to `entries` that came from a listing. The work that speaks for the
    /// whole fleet — observations, the inbox, a notice withdrawal — runs only when it moved.
    var listingVersion = 0
    var observedListingVersion = -1
    var observationDirty = true {
        didSet { if observationDirty { observationStamp &+= 1 } }
    }
    /// Counts every time the notices were told the fleet needs saying again, so a draw that walked
    /// away and came back clears the flag only when nothing set it again meanwhile.
    var observationStamp = 0
    /// Counts every draw begun, so a walk that went off the main thread lays out only if nothing
    /// newer has been asked for or drawn while it was away.
    var drawGeneration = 0
    var readMarksMoved = true
    /// Set when the list drew nothing because its window cannot be seen; the next appearance draws.
    var renderPending = false
    var decisionRenderArmed = false
    var lastRenderAt: CFTimeInterval = 0
    var occlusionWatch: Any?
    var refreshTask: Task<Void, Never>?
    var toldDeviceOnly: Set<String> = []
    /// One live listing per server, keyed by the profile it was opened for, so a server removed,
    /// re-added or re-addressed gets its stream replaced rather than kept.
    var listStreams: [String: (profile: ConnectionProfile, task: Task<Void, Never>)] = [:]
    var catalogFollows: [String: Task<Void, Never>] = [:]
    var suppressSelectionSync = false
    /// The row the pointer is resting on, which wears a ground and — for a chat — its verbs. The
    /// list is watched through one tracking area for the whole table rather than one per row, and
    /// the row is read again whenever the list scrolls or redraws under a pointer standing still.
    var hoveredRow = -1
    lazy var hoverWatch = SidebarHoverWatch { [weak self] in self?.refreshHover() }
    /// A pointer that stops on a chat for this long is most of the way to a click, which is when
    /// its conversation is started, so the pane that opens it finds its words already there.
    static let hoverIntent: TimeInterval = 0.065
    var warmWork: DispatchWorkItem?
    var pressWatch: Any?
    var menuModel: SessionRowModel?
    /// The remembered split a context menu was opened on, held for the same reason `menuModel` is.
    var menuTab: SplitTabRow?
    var menuBackend: (any CodingAgentBackend)?

    override func loadView() {
        let container = NSView()

        searchField.placeholderString = Localized.text("Filter chats  ⏎ to search inside")
        searchField.onWords = { [weak self] in self?.filterChanged() }
        searchField.delegate = self
        searchField.wears("chat.filter")
        filterButton.wears("chat.filterMenu")
        agentsEntry.wears("view.agents")
        journalEntry.answers(toCommand: "⇧⌘J")
        scheduledEntry.wears("app.schedules")
        mastersEntry.wears("app.masters")
        updateFooter.wears("app.updates")
        searchField.translatesAutoresizingMaskIntoConstraints = false

        tableView.headerView = nil
        tableView.style = .sourceList
        tableView.backgroundColor = .clear
        tableView.usesAutomaticRowHeights = false
        tableView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(tableResized), name: NSView.frameDidChangeNotification,
            object: tableView)
        tableView.allowsMultipleSelection = false
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked)
        tableView.onExtendMarks = { [weak self] step in self?.extendMarks(by: step) }
        tableView.onLeave = { [weak self] in self?.leaveRows() }
        hoverWatch.watch(tableView, scrolling: scrollView)
        watchPresses()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        rowMenu.delegate = self
        tableView.menu = rowMenu

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        bulkBar.isHidden = true
        bulkBar.onAction = { [weak self] action in self?.applyBulk(action) }
        bulkBar.onClear = { [weak self] in self?.clearMarks() }
        bulkBar.onSplit = { [weak self] arrangement in self?.applyMarkedSplit(arrangement) }

        orb.setEnabled(PresenceOrbSetting.isEnabled)
        orb.heightAnchor.constraint(equalToConstant: 76).isActive = true
        orb.onOpen = { [weak self] in self?.openOrbTarget() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(orbSettingChanged), name: PresenceOrbSetting.didChange,
            object: nil)
        observeDecisions()
        observeAgents()

        updateFooter.onOpen = { [weak self] in self?.onOpenUpdates?() }
        proInvitationCard.onUnlock = { [weak self] in self?.onOpenPro?() }
        phoneCard.otherCardShown = { [weak self] in self.map { !$0.proInvitationCard.isHidden } ?? false }
        phoneCard.sidebarHeight = { [weak self] in self?.view.bounds.height ?? 0 }

        MeridianFeed.shared.start()
        let clockRow = NSStackView(views: [clockChip, updateFooter])
        clockRow.orientation = .horizontal
        clockRow.alignment = .centerY
        clockRow.spacing = MacTheme.Spacing.s
        clockRow.translatesAutoresizingMaskIntoConstraints = false
        boardCard = MidgarBugBoard.model == nil ? nil : MidgarBugBoardEntryView(style: .compact)
        let footer = FillingStack(views: [boardCard].compactMap(\.self) + [bulkBar, proInvitationCard, phoneCard, clockRow, usageFooter, orb])
        sidebarFooter = footer
        footer.spacing = MacTheme.Spacing.xs
        footer.translatesAutoresizingMaskIntoConstraints = false

        scheduledEntry.onOpen = { [weak self] in self?.onOpenScheduled?() }
        mastersEntry.onOpen = { [weak self] row in self?.onOpenMasters?(row) }
        mastersEntry.onNewTask = { [weak self] row in self?.onNewMasterTask?(row) }
        machineNews.onAdded = { [weak self] _ in
            self?.announce?(Localized.text("Adding to the model pill…"))
        }
        machineNews.onCopied = { [weak self] in
            self?.announce?(Localized.text("Command copied"))
        }
        journalEntry.onPress = { [weak self] in self?.onOpenJournal?() }
        journalEntry.toolTip = JournalWords.summary
        journalEntry.setAccessibilityLabel(JournalWords.title)
        let tiles = SidebarPlaceRow([agentsEntry, journalEntry, scheduledEntry, mastersEntry])
        let places = NSStackView(views: [tiles, machineNews])
        places.orientation = .vertical
        places.alignment = .leading
        places.spacing = MacTheme.Spacing.xs
        places.detachesHiddenViews = true
        places.translatesAutoresizingMaskIntoConstraints = false
        for place in [tiles, machineNews] {
            place.widthAnchor.constraint(equalTo: places.widthAnchor).isActive = true
        }

        container.addSubview(searchField)
        calendarBar.translatesAutoresizingMaskIntoConstraints = false
        calendarBar.onCalendar = { [weak self] shows in self?.setCalendar(shows) }
        calendarBar.onMode = { [weak self] mode in self?.chooseCalendarMode(mode) }
        container.addSubview(calendarBar)
        filterButton.translatesAutoresizingMaskIntoConstraints = false
        filterButton.onPress = { [weak self] in self?.toggleFilterPanel() }
        filterPanel.sidebar = self
        container.addSubview(filterButton)
        container.addSubview(calendarBar.arrangement)
        container.addSubview(places)
        filterStatus.translatesAutoresizingMaskIntoConstraints = false
        filterStatus.onClear = { [weak self] in self?.clearListFilter() }
        filterStatus.onInclude = { [weak self] in self?.includeOutside() }
        filterStatus.onOpen = { [weak self] in self?.presentFilterSheet() }
        container.addSubview(filterStatus)
        let statusHeight = filterStatus.heightAnchor.constraint(equalToConstant: 0)
        statusHeight.isActive = true
        filterStatusHeight = statusHeight
        container.addSubview(shippedPeek)
        container.addSubview(scrollView)
        container.addSubview(footer)
        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(
                equalTo: container.safeAreaLayoutGuide.topAnchor, constant: MacTheme.Spacing.s),
            searchField.leadingAnchor.constraint(
                equalTo: container.leadingAnchor, constant: MacTheme.Spacing.s),
            searchField.trailingAnchor.constraint(
                equalTo: filterButton.leadingAnchor, constant: -MacTheme.Spacing.s),
            filterButton.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            filterButton.trailingAnchor.constraint(
                equalTo: calendarBar.arrangement.leadingAnchor, constant: -MacTheme.Spacing.s),
            calendarBar.arrangement.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            calendarBar.arrangement.trailingAnchor.constraint(
                equalTo: container.trailingAnchor, constant: -MacTheme.Spacing.s),
            calendarBar.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: MacTheme.Spacing.xs),
            calendarBar.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: MacTheme.Spacing.s),
            calendarBar.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -MacTheme.Spacing.s),
            places.topAnchor.constraint(
                equalTo: calendarBar.bottomAnchor, constant: MacTheme.Spacing.xs),
            places.leadingAnchor.constraint(
                equalTo: container.leadingAnchor, constant: MacTheme.Spacing.s),
            places.trailingAnchor.constraint(
                equalTo: container.trailingAnchor, constant: -MacTheme.Spacing.s),
            filterStatus.topAnchor.constraint(equalTo: places.bottomAnchor, constant: MacTheme.Spacing.xs),
            filterStatus.leadingAnchor.constraint(
                equalTo: container.leadingAnchor, constant: MacTheme.Spacing.s + 4),
            filterStatus.trailingAnchor.constraint(
                equalTo: container.trailingAnchor, constant: -MacTheme.Spacing.s),
            shippedPeek.topAnchor.constraint(equalTo: filterStatus.bottomAnchor),
            shippedPeek.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            shippedPeek.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            boardCard.map { scrollView.bottomAnchor.constraint(equalTo: $0.bottomAnchor) }
                ?? scrollView.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -MacTheme.Spacing.xs),
            footer.leadingAnchor.constraint(
                equalTo: container.leadingAnchor, constant: MacTheme.Spacing.m),
            footer.trailingAnchor.constraint(
                equalTo: container.trailingAnchor, constant: -MacTheme.Spacing.m),
            footer.bottomAnchor.constraint(
                equalTo: container.bottomAnchor, constant: -MacTheme.Spacing.s),
        ])
        wireShippedPeek()
        let top = scrollView.topAnchor.constraint(equalTo: shippedPeek.bottomAnchor)
        top.isActive = true
        listTop = top
        view = container
    }

    /// The quota picture at a glance, fed by the hub's slow poll — account state under the chat
    /// list, the way the phone keeps it on the Home board. `answeredAt` is when the numbers last
    /// arrived: a reading nobody could refresh has to say so before it says anything else.
    func renderUsage(_ quotas: [(String, UsageQuota)], answeredAt: Date?) {
        usageFooter.render(quotas, answeredAt: answeredAt)
        MeridianFeed.shared.update(quotas: quotas)
    }

    /// Rows pick their fonts up at configure time, so a reload is the whole zoom.
    func applyUIScale() {
        listNeedsRebuild = true
        render()
    }

    /// The chats you had are on screen before the first byte crosses the tailnet — a server that
    /// takes fifteen seconds to list its sessions must not mean fifteen seconds of empty window.
    /// Everything that says a chat is at work is stripped from the cache, so nothing here can claim
    /// to be running until its own machine has said so.
    override func viewDidLoad() {
        super.viewDidLoad()
        let cached = SessionListCache.load()
        if !cached.isEmpty { applyEntries(cached, unreachable: [], fromNetwork: false) }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        startRefreshing()
        syncListStreams()
        armAwaitedLine()
        watchOcclusion()
        flushPendingRender()
        #if DEBUG
            openCalendarIfAsked()
        #endif
    }

    /// The window was covered, minimised or hidden and is back: a draw deferred while it could not
    /// be seen is made now rather than waiting for the next listing push.
    private func watchOcclusion() {
        guard occlusionWatch == nil, let window = view.window else { return }
        occlusionWatch = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainThread.call {
                self?.flushPendingRender()
                self?.refreshIfStale()
            }
        }
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        refreshTask?.cancel()
        refreshTask = nil
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        remeasurePhoneCard()
        clearFoot()
    }

    /// Leaves the list room to rest above the bug board's card.
    private func clearFoot() {
        guard let boardCard else { return }
        let room = boardCard.frame.height + MacTheme.Spacing.xs
        guard scrollView.contentInsets.bottom != room else { return }
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets.bottom = room
        scrollView.scrollerInsets.bottom = room
    }

    /// The phone card stands only in a sidebar tall enough to keep the chat list in view, so a
    /// sidebar that grows or shrinks past that height asks it again. Its own height changes
    /// nothing the question reads, so asking cannot loop.
    private func remeasurePhoneCard() {
        let height = view.bounds.height
        guard abs(height - phoneCardMeasure) >= 1 else { return }
        phoneCardMeasure = height
        phoneCard.refresh()
    }

    /// Asks every machine at once and takes each answer as it comes, so what is on screen of a
    /// machine that answers is never older than its answer, whatever another one is doing.
    func refresh() async {
        lastAsked = CACurrentMediaTime()
        ServerDirectory.shared.reload()
        forgetMachinesThatLeft()
        syncListStreams()
        var answered: [SessionEntry] = []
        await ServerDirectory.shared.ask(knownDirectories: recentDirectories) { heard in
            answered += heard.entries
            take(heard)
        }
        forgetMachinesThatLeft()
        openWhatWasOpen(settled: true)
        if !entries.isEmpty { SessionListCache.scheduleSave(witnessedEntries, listed: !heardMachines.isEmpty) }
        await SessionMarkSync.drain { await ServerDirectory.shared.backend(forProfileID: $0) }
        SessionMarks.reconcile(with: answered)
        reachHint = await Self.reachHint(silent: unreachable)
        applyEntries(entries, unreachable: unreachable)
    }

    /// Asks again at once when the window comes back after longer than a poll, rather than showing
    /// for up to ten seconds what was true when it was covered.
    private func refreshIfStale() {
        guard refreshTask != nil, isOnScreen, CACurrentMediaTime() - lastAsked > 10 else { return }
        Task { [weak self] in await self?.refresh() }
    }

    /// Asks Tailscale only when a machine elsewhere is silent: the CLI is a process launch, and a
    /// listing where everything answered has nothing for it to explain.
    private static func reachHint(silent: [String]) async -> String? {
        await ReachReading.deskHint(silent: silent, of: ServerDirectory.shared.servers, device: .mac) {
            await Task.detached(priority: .utility) { TailnetStatusMac.read().reading.isUp }.value
        }
    }

    /// Every chat the list knows about, and the servers that stopped answering — read by the
    /// hub so an empty pane's chooser offers the same truth the list is showing.
    var allEntries: [SessionEntry] { entries }
    var unreachableServers: [String] { unreachable }

    /// A fresh listing landed: the hub restates any chooser standing on the old one.
    var onEntriesChanged: (() -> Void)?
    /// A streamed push changed a chat's title and nothing else the window must take in: the panes
    /// showing it, the window and the strip are redrawn without the full listing's work.
    var onTitleChanged: (() -> Void)?

    /// The directories chats already work in, newest first — the seed for the per-project walk a
    /// listing needs, and the same places the new-chat chooser ranks.
    var recentDirectories: [String] {
        var seen = Set<String>()
        return entries.compactMap(\.session.directory).filter { seen.insert($0).inserted }
    }

    /// How many chats a verb would act on right now — read by the menu bar so Delete says what it
    /// would delete before it is opened.
    var markedCount: Int { selection.count }

    /// A pane reports its state on every token it streams, and each report used to redraw every
    /// row in the list — a thousand of them across five machines — whenever the step it was on
    /// moved. The badge is read at a glance rather than watched, so reports landing close together
    /// are answered once.
    var presenceRenderPending = false
}

/// Enter in the filter field is the search, taken from the text view's insert-newline command because
/// the field itself says every change of its words and never which of them were submitted.
extension SidebarViewController: NSSearchFieldDelegate {
    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy selector: Selector
    ) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            filter = searchField.stringValue
            runTranscriptSearch()
            return true
        case #selector(NSResponder.moveDown(_:)): return enterFromFilter()
        default: return false
        }
    }
}

extension SidebarViewController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int)
        -> (any NSPasteboardWriting)?
    {
        guard case .session(let model, _, _) = rows[row] else { return nil }
        let payload = PaneDragPayload(
            profileID: model.entry.profileID, sessionID: model.entry.session.id)
        let item = NSPasteboardItem()
        item.setString(payload.encoded, forType: .tailscodeChat)
        return item
    }
}

extension SidebarViewController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
        -> NSView?
    {
        let view = SidebarCellFactory.view(
            for: rows[row], in: tableView,
            onClearMissed: { [weak self] in self?.clearMissed() },
            onOpenMember: { [weak self] tab, index in
                guard let self,
                    let binding = tab.members.indices.contains(index) ? tab.members[index] : nil,
                    let entry = self.known.first(where: {
                        $0.entry.profileID == binding.profileID
                            && $0.entry.session.id == binding.sessionID
                    })
                else { return }
                SessionSeenStore.markSeen(entry.entry.session.id)
                self.onGoToMember?(entry.entry)
            },
            onShippedOffer: { [weak self] accepted in
                if accepted { self?.acceptShippedOffer() } else { self?.declineShippedOffer() }
            },
            onShippedInvite: { [weak self] yes in self?.answerShippedInvite(yes) })
        if let cell = view as? SidebarSessionCell, case .session(let model, _, _) = rows[row] {
            let entry = model.entry
            cell.onQuickAction = { [weak self] action, sender in
                self?.performQuickAction(action, on: entry, from: sender)
            }
            cell.verbState = { [weak self] in
                self?.verbState(of: entry) ?? SidebarQuickState(pinned: false, saved: false, archived: false)
            }
            cell.setHovered(row == hoveredRow ? quickState(for: row) : nil)
            cell.onPlaced = { [weak self] width in self?.cellPlaced(width: width) }
        }
        return view
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard row >= 0, row < rows.count else { return 1 }
        return rowHeights.height(of: rows[row], at: row, in: tableView)
    }

    /// Row views are recycled like the cells inside them: a reload made one for every row on
    /// screen, and preparing a new one is most of what showing a row costs.
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let identifier = NSUserInterfaceItemIdentifier("sidebarRow")
        let view =
            tableView.makeView(withIdentifier: identifier, owner: nil) as? SidebarRowView
            ?? SidebarRowView()
        view.identifier = identifier
        view.isHovered = row == hoveredRow
        return view
    }

    /// The arrows stop at everything a press does something on. A pointer chooses only chats, because a
    /// click on anything else acts at once.
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        rows[row].isChat || rows[row].isPressable && NSApp.currentEvent?.type == .keyDown
    }

    /// Typing a chat's first letters walks to it, the way every list on the Mac answers a name.
    /// The rows are drawn by hand rather than through a cell's text field, so the table is told
    /// which words each row stands for; the headings and links between them stand for nothing.
    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int)
        -> String?
    {
        guard row >= 0, row < rows.count else { return nil }
        switch rows[row] {
        case .session(let model, _, _): return model.title
        case .tab(let model, _): return model.title
        default: return nil
        }
    }

    /// Native arrow keys move the highlight without opening; the cursor follows so Enter opens
    /// what the highlight is actually on.
    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !suppressSelectionSync else { return }
        let row = tableView.selectedRow
        markHead = nil
        standing = rows.indices.contains(row) && !Self.isPointing ? rows[row].standing : nil
        if let index = listedIndex(ofRow: row) { cursor = index }
    }
}
