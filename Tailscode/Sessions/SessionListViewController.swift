import MidgarCore
import TailscodeCore
import UIKit

/// Every conversation across every server in one list, grouped into the shared sections —
/// NEEDS YOU, WORKING, PINNED, SAVED, RECENT — held to one place by the title's menu and narrowed by
/// the funnel, so finding a chat is scroll-or-search instead of expand-and-hunt.
@MainActor
final class SessionListViewController: UIViewController {
    let viewModel: SessionListViewModel
    var collectionView: UICollectionView!
    var dataSource: UICollectionViewDiffableDataSource<ChatListSection, String>!
    let refreshControl = UIRefreshControl()
    let searchController = UISearchController(searchResultsController: nil)
    let statusView = ChatListStatusView()
    var statusHeight: NSLayoutConstraint!
    let unreachableLabel = UILabel()
    let selectionBar = Theme.Glass.view()
    let selectionStack = UIStackView()
    var bulkButtons: [BulkChatAction: UIButton] = [:]
    /// Where the list is: every chat, one machine, or one project on it.
    var listScope: ChatListScope
    /// What the funnel narrows the list by. The words are the search field's.
    var listFilter = ChatListFilter.none
    var listCounts = ChatListFacetCounts()
    var listedRows: [SessionRowModel] = []
    /// What the status line said after the last draw, nil while nothing narrows the list.
    var listStatus: ChatListStatus?
    /// Set when the person moved the filter, and spent by the next draw, which says the new line
    /// aloud with the counts it was drawn with.
    var announcesFilter = false
    /// The row preset the rows on screen were dressed under.
    var drawnPreset: ChatRowPreset?
    var listEdges: [NSLayoutConstraint] = []
    var columnEdges: [NSLayoutConstraint] = []
    var openKey: String?

    /// Told whenever the listing this screen draws moves, so the side of an iPad's window can say
    /// what the list knows without asking any server itself.
    var onListingChange: (() -> Void)?

    /// Whether this list is the column beside an open conversation rather than a screen of its
    /// own. A column's rows open beside it, so they drop the push chevron and keep the open chat
    /// marked; its scope is chosen by the sidebar, so the chips that would repeat it step aside.
    var showsAsColumn = false {
        didSet {
            guard showsAsColumn != oldValue, isViewLoaded else { return }
            applyColumnMode()
        }
    }

    /// Whether search and New chat sit at the foot of the column right now.
    var footed = false

    /// The project the list is held to, when it is held to one.
    var scope: ProjectScope? { listScope.project }

    var isUnscopedList: Bool { scope == nil }

    /// The list every stack already reaches from Home: no place, no filter.
    var isPlainListing: Bool { listScope == .all && !listFilter.narrows }
    var hasAppeared = false
    var hasLoadedOnce = false
    var searchQuery = ""
    var keyCursor: Int?

    /// The rows the list is drawing, flattened across every section in the order the eye reads
    /// them. The keyboard cursor, select-all and the pruning of a held selection all address this
    /// one list, because an `IndexPath` into a sectioned snapshot is not a position a person has.
    var visibleEntries: [SessionEntry] = []

    /// Each visible row's derived state, keyed the way every store here is keyed, so a cell reads
    /// what `SessionRowModel` already decided instead of re-deciding it per configure.
    var rowModels: [String: SessionRowModel] = [:]
    /// What each heading says beside its name, and the heading each row sits under, decided with
    /// the snapshot so a header and a cell never read a different pass.
    var headings: [ChatListSection: SectionHeading] = [:]
    var rowBoards: [String: SessionSection] = [:]
    /// Why each chat was missed, read once per snapshot, so an unread row says a failure or a
    /// question rather than quoting an answer.
    var missedReasons: [String: MissedActivity.Reason] = [:]
    /// What the whole listing already says, so no row repeats it: one server's name written on
    /// every row of a one-server fleet is the word a reader's eye lands on and learns nothing from.
    var vocabulary: ChatListVocabulary = .full

    /// The row models of the last render, so a render rebuilds only the chats whose inputs moved
    /// and redraws only the rows whose model was rebuilt.
    var rowCache = SessionRowModelCache()
    /// Spaces the renders that listings, activity and read marks ask for, so a burst of them
    /// draws the list once at its start and once at its end.
    var renderPacing = RenderCoalescer()
    /// A draw put off until a motion the reader is watching beside this list has finished.
    var waitsOutMotion = false
    /// What the bar buttons were last built from, so a listing that changed none of it rebuilds
    /// none of it.
    var drawnChrome: ChromeSpec?
    /// What each waiting turn was asking when its row was drawn, the one thing a row shows that
    /// can change while its model stays the same.
    var drawnAsks: [String: ApprovalAsk] = [:]
    /// Which leads show their peers' chats under them, and what the last draw put under each.
    var peerFolds = PeerFolds()
    var drawnPeerFolds: [String: ChatListWalk.PeerFoldRow] = [:]
    var nestedPeers: [String: [SessionRowModel]] = [:]
    var peerLines: [String: String] = [:]
    /// What this device was watching when the list was last drawn, so an activity tick that
    /// changed nothing the rows show draws nothing.
    var renderedActivity: ActivityReading?

    var selection = ChatSelection()
    var isSelecting = false
    /// Whether the column is offering to read everything, which it does only while there is news.
    var offersReadAll = false
    /// Counts every draw begun, so a walk that went off the main thread draws only if nothing newer
    /// has been asked for or drawn while it was away.
    var renderGeneration = 0
    /// The sections and the rows under each that the list's snapshot holds, in order: a draw that
    /// finds the same applies no snapshot.
    var appliedSections: [ChatListSection] = []
    var appliedKeys: [[String]] = []
    /// Rows whose words moved while the list held them made but off screen.
    var redrawWhenShown: Set<String> = []
    /// A draw that landed under a finger and waits for the scroll to end.
    var owesRenderAfterScroll = false
    /// The sidebar's digest as the last draw walked it.
    var latestDigest: ChatListDigest?
    var readingsCache: ListReadings?

    /// The calendar this list is filed by, nil for the list filed by when. A list is one or the
    /// other for its whole life: the calendar is pushed over the list it came from.
    var calendarFocus: ChatCalendarFocus?
    /// The last walk's reading of the narrowed rows by day, and the rows themselves, which the
    /// verbs of a held day or month act on without walking the fleet again.
    var calendarTally: ChatCalendarTally?
    var calendarRows: [SessionRowModel] = []
    var calendarCounts = (candidates: 0, outsideNeedsYou: 0)
    var calendarPanel: ChatCalendarPanel?
    var calendarArrangement: [NSLayoutConstraint] = []
    var calendarLayout: ChatCalendarArrangement?
    /// A row the calendar was opened to show, marked once the first walk puts it on screen.
    var revealKey: String?
    var listTop: NSLayoutConstraint!
    /// The card of what shipped that says the typed words, and what feeds it while the field is
    /// in use.
    let shippedPeek = ShippedPeekView()
    var shippedLive: ShippedLive?

    init(filterProfileID: String? = nil, scope: ProjectScope? = nil) {
        let sources = ConnectionController.shared.allMachines().map {
            SessionListViewModel.Source(profile: $0.profile, backend: $0.backend)
        }
        self.viewModel = SessionListViewModel(sources: sources)
        self.listScope = scope.map { .project($0) } ?? filterProfileID.map { .machine(profileID: $0) } ?? .all
        super.init(nibName: nil, bundle: nil)
    }

    /// The calendar over a list, holding the list's place and facets.
    convenience init(calendar: ChatCalendarFocus, scope: ChatListScope, filter: ChatListFilter) {
        self.init()
        calendarFocus = calendar
        listScope = scope
        listFilter = filter
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        updateTitle()
        view.backgroundColor = Theme.Color.groupedBackground
        configureSearch()
        configureStatusView()
        configureCollectionView()
        configureSelectionBar()
        configureEdges()
        configureCalendar()
        configureDataSource()
        bind()
        applyColumnMode()
        collectionView.showsWork(true)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(handReachDidChange), name: HandReach.didChange, object: nil)
        Task {
            await viewModel.load()
            hasLoadedOnce = true
            applySnapshot()
        }
    }

    /// Coming back to the app with this list on screen must not show the world as it was when
    /// the app was put away — `viewWillAppear` never fires for that path, only this does.
    @objc private func appDidBecomeActive() {
        guard hasAppeared, viewIfLoaded?.window != nil else { return }
        Task { await viewModel.load() }
    }

    @objc private func handReachDidChange() {
        viewIfLoaded?.setNeedsLayout()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if hasAppeared { Task { await viewModel.load() } }
        if !showsAsColumn || visibleEntries.isEmpty { takeDeferredRender() }
        hasAppeared = true
        startClockRefresh()
        if footed != wantsFoot { updateComposeButton() }
        syncFootToolbar(animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard let navigationController, navigationController.topViewController !== self,
            !navigationController.isToolbarHidden
        else { return }
        navigationController.setToolbarHidden(true, animated: animated)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if footed != wantsFoot, !isSelecting { updateComposeButton() }
        arrangeCalendar()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fitSearchField()
        fitSearchPlaceholder()
        refreshFootInsets()
        keepRowsUnderTheirEdge()
        if view.window != nil { takeDeferredRender() }
    }

    /// A list never scrolls sideways, yet one whose column is moved in from the screen's edge while
    /// it already holds rows keeps the distance it was moved by as a scroll, and every row stands
    /// that far off to the left with its start cut away.
    private func keepRowsUnderTheirEdge() {
        let edge = -collectionView.adjustedContentInset.left
        guard abs(collectionView.contentOffset.x - edge) > 0.5 else { return }
        collectionView.contentOffset.x = edge
    }

    /// A list nobody can see is not drawn. On a phone this controller outlives its visit — Home
    /// sits in front of it, or a conversation does — and every listing, activity tick and read mark
    /// that arrived meanwhile used to rebuild a row model and a snapshot for each chat the servers
    /// hold, for a screen no one was looking at. The reading is kept as a debt and paid when the
    /// list is about to appear, from the state it holds by then rather than from each step on the
    /// way.
    private var owesRender = false

    /// Whether this list may draw itself now; when it may not, the draw is remembered.
    func mayRender() -> Bool {
        guard viewIfLoaded?.window != nil || isAppearing else {
            owesRender = true
            return false
        }
        return true
    }

    private var isAppearing = false

    /// Whether what this list missed can be walked away from the main thread: a column in its window
    /// that comes back with its rows has something to show until then, a list without any has not.
    private var drawsFromRows: Bool {
        showsAsColumn && !visibleEntries.isEmpty && viewIfLoaded?.window != nil
    }

    private func takeDeferredRender() {
        guard owesRender else { return }
        owesRender = false
        guard !drawsFromRows else { return applySnapshotAway() }
        isAppearing = true
        defer { isAppearing = false }
        applySnapshot()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if calendarFocus != nil {
            MidgarSignals.noteScreen("calendar")
        } else {
            MidgarSignals.noteScreen("sessions")
        }
        takeKeys()
        refreshFootInsets()
        #if DEBUG
            ScrollBench.startIfAsked(.list, on: collectionView)
            openCalendarFixtureIfAsked()
        #endif
    }

    override var canBecomeFirstResponder: Bool { mayTakeKeys }

    override var inputView: UIView? { HardwareKeys.shared.blank(for: self) }

    override var keyCommands: [UIKeyCommand]? {
        guard keyContext == .insert else { return nil }
        return KeyBridge.shared.insertKeyCommands(action: #selector(handleInsertKeyCommand(_:)))
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if keyContext == .normal, handleKeyPresses(presses) { return }
        super.pressesBegan(presses, with: event)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        clockRefreshTask?.cancel()
        clockRefreshTask = nil
    }

    var clockRefreshTask: Task<Void, Never>?
}
