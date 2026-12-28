import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The window: the chat list, the tiling tree of conversations, and the project they work in.
///
/// State lives here on the GLib main context; everything that talks to a server happens in a
/// detached `Task` and comes back through ``Gtk/onMain(_:)``. There is no `@MainActor` anywhere in
/// this app — `g_application_run` never drains libdispatch's main queue, so awaiting into a
/// main-actor type from a signal handler would suspend forever with no crash and no log line.
///
/// A conversation itself lives in a ``ChatPane``; this class owns only what is genuinely the
/// window's — the sidebar, the file tree and terminal beside the tree, the shortcut dispatcher,
/// and the dialogs — and reaches the conversation through ``SplitHost``'s focused pane.
final class MainWindow: @unchecked Sendable {
    var window: UnsafeMutablePointer<GtkWidget>?
    var contentHeader: UnsafeMutablePointer<GtkWidget>?
    var sidebarHeader: UnsafeMutablePointer<GtkWidget>?
    var contentPane: UnsafeMutablePointer<GtkWidget>?
    var studioSheet: StudioSheet?
    let sidebarList = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    let sidebarBanner = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    let titleLabel = Gtk.label("", css: "mono", selectable: false)
    /// The focused chat's agent leading the header bar's title, alive with what its turn is doing.
    let headerFace = AgentsFace(size: .header)
    var headerFaceState = ChatHeaderFace()
    var headerFaceChat: String?
    let terminal = TerminalPane()

    let searchEntry = gtk_search_entry_new()!

    var sidebarLimit = 60
    /// Draws of the chat list are spaced by this, so a burst of presence changes, list pushes and
    /// refreshes is one draw and the one that closes it. The row models of the last draw are kept
    /// beside it, and the keys whose model moved since the widgets were last made wait in
    /// `sidebarDirtyKeys` for a draw that can be seen.
    var sidebarCoalescer = RenderCoalescer()
    var sidebarHoldUntil: TimeInterval = 0
    var sidebarRowCache = SessionRowModelCache()
    /// Counts every list draw begun, so a walk that went to a worker patches the rows only if no
    /// draw was made while it was away.
    var sidebarGeneration = 0
    var iconChanges = 0
    /// A walk is out on a worker and holds the row cache; another request waits for it to land.
    var sidebarWalking = false
    var sidebarWalkAgain = false
    /// What the last draw cost: the fleet walk wherever it ran, and the GTK thread's own share.
    var sidebarCost: (walk: Double, gtk: Double) = (0, 0)
    var sidebarDirtyKeys: Set<String> = []
    var sidebarTornDown = false
    var pendingListChanges: [(change: SessionListChange, profile: ConnectionProfile)] = []
    var listGatherQueued = false
    /// The way in to the Studio, kept so its promise and its mark can be rewritten whenever a machine is
    /// chosen or a render starts.
    var studioButton: UnsafeMutablePointer<GtkWidget>?
    var studioRing: ForgeButtonRing?
    var deviceDoor: UnsafeMutablePointer<GtkWidget>?
    var sidebarGear: UnsafeMutablePointer<GtkWidget>?
    /// The one press that reads everything, offered in the sidebar's header while there is a chat
    /// or a notice for it to read.
    var readAllButton: UnsafeMutablePointer<GtkWidget>?
    var offersReadAll = false
    /// The standing mark. One line in the sidebar's foot, rendered from what this device already
    /// knew before any check of this launch has come back — and hidden outright when there is
    /// nothing standing, because a mark that is always lit stops being read.
    let updateBox = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
    let updateGlyph = Gtk.label("·", css: nil, selectable: false)
    let updateHeadline = Gtk.label("", css: "sidebar-detail", selectable: false)
    let usageBox = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
    /// The world clock, leading the Update chip in the foot's one row. It is always there: unlike
    /// the Update chip it has nothing that could be settled and so nothing to hide.
    lazy var clockChip = ClockChip { [weak self] in
        Gtk.onMain { [weak self] in self?.presentClock() }
    }
    let orb = OrbPainter()
    var agentsEntry: AgentsSidebarEntry?
    var agentsShimmer = AgentsShimmerMemory.settings
    var agentsFace: AgentsReading?
    var agentsListReading = AgentsReading.quiet
    var orbTarget: SessionEntry?
    var orbKinds: [ActivityKind?] = []
    var usageTask: Task<Void, Never>?

    var splitWidget: UnsafeMutablePointer<GtkWidget>?
    var terminalPaned: UnsafeMutablePointer<GtkWidget>?
    var terminalStandsDown = false
    var sidebarPane: UnsafeMutablePointer<GtkWidget>?
    var sidebarEdge: SidebarEdge?
    var sidebarHandleWidth: Int32 = 1
    /// The newest change of Ironwit's setup that is waiting to be drawn.
    var ironwitPanelsTicket = 0
    var sidebarTitle: UnsafeMutablePointer<GtkWidget>?
    /// The name's own width, remembered rather than re-measured: GTK measures a hidden widget as
    /// nothing, so a title taken off for being too wide would measure zero, look like it fits, and
    /// come straight back — the flicker of a header arguing with itself once per frame.
    var sidebarTitleWidth: Int32 = 0
    var lastSidebar: (Int, [String], String, String)?
    /// What the stores that decide a row said the last time the list read them: decoded once and
    /// dropped by each store's own notification, because a list redrawn by a push, a presence
    /// change and a filter keystroke was copying a thousand read marks out of the defaults on
    /// every draw. The archive is held as identities, so asking whether a row is filed away does
    /// not build a "profile/session" line for each of two thousand rows first.
    struct SidebarReadings {
        let savedChats: [SavedChat]
        let saved: Set<String>
        let pins: Set<String>
        let archived: Set<ArchivedChatStore.ChatKey>
        let unread: @Sendable (String, Date) -> Bool
    }
    var sidebarReadings: SidebarReadings?
    /// How many times the readings have been made, so a walk can tell the stores it read moved.
    var sidebarReadingsMade = 0
    /// The last walk and what its fleet part was read from: a press that moves only the place,
    /// the facets or the words narrows these rows again instead of walking the fleet.
    var sidebarFleet: (walk: SidebarWalk, key: SidebarWalk.FleetKey)?
    /// A listing change arrived: what speaks for the whole fleet — observations, the inbox, a
    /// banner for a chat read elsewhere — is due once, not on every draw in between.
    var sidebarListingVersion = 0
    var sidebarObservedListing = -1
    var sidebarObservationDirty = true
    var sidebarReadMarksMoved = true
    var sidebarStoreWatches: [NSObjectProtocol] = []
    /// The rows as last drawn, so a change to one of them redraws that row alone. The sidebar used
    /// to be torn down and rebuilt whenever any row's text moved — an age crossing a minute, a
    /// tool step changing, the row just clicked losing its unread mark — and a click landing on a
    /// list that is being rebuilt under it is a click that never happens.
    var lastVisible: [ChatListItem] = []
    /// A click is a press and a release, and a row rebuilt between the two never becomes one. The
    /// list is held for the length of the press and redrawn on the release, the way the transcript
    /// already is.
    var sidebarPointerHeld = false
    var sidebarRenderHeld = false
    static let sidebarHoldCeiling: UInt32 = 1200

    /// The last full row list per session, shared across every pane so a chat reopened anywhere —
    /// same pane, another pane, a second pane on the same session — paints in the first frame.
    var sessionRows: [LiveKey: [TranscriptRow]] = [:]
    var sessionRowOrder: [LiveKey] = []

    var entries: [SessionEntry] = []
    /// The configured servers, kept on the main context so an empty pane can ask its question in
    /// the same frame the split happens rather than after a hop through the directory actor.
    var knownProfiles: [ConnectionProfile] = [] {
        didSet {
            phoneCard.refresh()
            phoneCard.lookForPhones()
        }
    }
    /// The sidebar's card for the phone app, asked again whenever the machines or the sidebar's
    /// height change.
    let phoneCard = PhoneOfferCard()
    var sidebarTall: Int32 = 0
    /// What the last listing read about this computer's own chats (`LinuxLocalChats`): whether they are
    /// one press away, and whether the folder on show cannot be read any more.
    var offersLocalChats = false
    var hasLostLocalChats = false
    /// How many chats Claude Code keeps here, for the welcome that offers them.
    var localChatsCount: Int?
    var hasCountedLocalChats = false
    var welcomeTailscale: TailscaleReading?
    var welcomeFixture: FirstRunState?
    var readingTailscaleForWelcome = false
    var mintingPanes: Set<PaneID> = []
    /// Sessions whose delete is confirmed but not yet acknowledged by the server. Every listing
    /// keeps reporting the session until the delete lands, and each report would resurrect the
    /// row; the tombstone outlives them all. Keyed on `(profileID, sessionID)` like every store
    /// here, because a bulk delete spanning two servers meets the same session id twice and a bare
    /// id would take the wrong row off the wrong machine.
    var pendingDeletes: Set<String> = []
    /// The chats marked for a verb, an ephemeral gesture rather than a preference — pruned to what
    /// the list is actually drawing every time it re-renders.
    var marks = ChatSelection()
    var showingArchive = false
    /// The calendar the list is filed by, nil while it is filed by when. Never remembered across
    /// launches: the list opens on itself.
    var calendarFocus: ChatCalendarFocus?
    /// The harness's seeded chats, listed in place of the fleet's until the window closes, so a
    /// listing that finds no servers cannot sweep them away (`calendar=fixture`).
    var calendarFixture: [SessionEntry]?
    var calendarTally: ChatCalendarTally?
    var calendarRows: [SessionRowModel] = []
    let calendarToggle = SidebarArrangementToggle()
    var calendarPanel: SidebarCalendarPanel?
    /// Which pane had the keyboard when a key opened the calendar.
    var calendarCameFrom: Pane = .transcript
    let calendarSlot = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    var sidebarListOverlay: UnsafeMutablePointer<GtkWidget>?
    var sidebarScroller: UnsafeMutablePointer<GtkWidget>?
    let rowVerbs = ChatRowVerbStrip()
    var sidebarOverlay: UnsafeMutablePointer<GtkWidget>?
    var sidebarPointer: (x: Double, y: Double)?
    var sidebarVerbRefreshQueued = false
    var sidebarScrollToken: UInt = 0
    var sidebarScrolling = false
    var warmIntentKey: LiveKey?
    var warmIntentToken: UInt = 0
    var sidebarColumn: UnsafeMutablePointer<GtkWidget>?
    var sidebarScrollTarget: Double?
    var sidebarScrollRestore: Double?
    /// The row widgets on screen, in the order they were appended, so the accent can move between
    /// two of them without rebuilding the list around them. Each is held weakly and the array is
    /// emptied before every teardown and when the window is destroyed: a pointer here must never
    /// outlive the row it names.
    var sidebarRows: [SidebarRowWidget] = []
    /// The rows the last full redraw took off the screen, kept for the next one to put back.
    var sidebarShelf = SidebarRowPool()
    /// One of every row, drawn in place of the listing while it is set (the `chatlist` drive verb).
    var sidebarFixture: [ChatListFixture.Section]?
    /// The label beside each standing heading that says how many rows under it are new, by the
    /// section's key.
    var sidebarHeadings: [String: Gtk.WeakWidget] = [:]
    /// What the last pass decided for each row and a row built later still needs: the heading it
    /// sits under, why it was missed, and what it stopped to ask.
    var sidebarBoardOfKey: [String: SessionSection] = [:]
    var sidebarMissedReasons: [String: MissedActivity.Reason] = [:]
    var sidebarAsks: [String: ApprovalAsk] = [:]
    var sidebarReveal: String?
    /// The peer chats the last pass nested under their leads, and the line each peer chat with no
    /// lead in the list wears (``PeerNesting``).
    var sidebarPeers: [String: [SessionRowModel]] = [:]
    var sidebarPeerOrphans: [String: String] = [:]
    /// Which leads show their peers' chats under them.
    var peerFolds = PeerFolds()
    /// The nested peer rows the last full pass built, kept apart from ``sidebarRows`` so those
    /// stay one for one with ``visible``.
    var sidebarPeerRows: [SidebarRowWidget] = []
    var visible: [ChatListItem] = []
    var unreachable: [String] = []
    /// Which side the silent machines point at, read once per listing that finds any.
    var reachHint: String?
    /// When each server was last heard from, keyed as `unreachable` is. A frozen row's age is read
    /// from here, so a machine that stopped answering stops its clocks instead of ageing a turn.
    var lastHeard: [String: Date] = [:]
    var watchSummary: WatchSummary?
    var watchCheckedAt: Date?
    var watchCheck: Task<Void, Never>?
    /// The questions for later being asked right now, so a slow mint is never asked twice.
    var laterInFlight: Set<String> = []
    var laterWatch: NSObjectProtocol?
    /// The sidebar's line for what the machines ask next, and the board it was read from.
    let scheduleBox = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
    let scheduleLabel = Gtk.label("", css: "row-detail", selectable: false)
    var scheduleBoard: ScheduleBoard?
    var scheduleGeneration = 0
    /// The sidebar's shelf of masters, and the board it last drew, so an unchanged read draws nothing.
    let masterShelf = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
    var masterShelfDrawn: [MasterShelfLine] = []
    var masterWatch: NSObjectProtocol?
    /// Machines that said this run that they keep no schedules, so a question for later stays on
    /// this computer without the machine being asked again every beat.
    var laterStaysHere: Set<String> = []
    var lastQuotas: [(String, UsageQuota)] = []
    /// The last good reading each machine gave for each account, served as cached while a poll
    /// fails and for no longer than ``QuotaFreshness/keptFor``.
    var heldQuotas: [HeldReading] = []
    /// When the last poll actually answered. Nil is a state rather than a missing value: nobody
    /// has come back yet, and the strip says so instead of showing a quiet account.
    var quotasAnsweredAt: Date?
    /// Whether the sidebar is currently wide enough for the strip's bars.
    var usageBarsFit = true
    /// The state the driver pinned the strip to, so every state can be looked at headlessly
    /// without an account that happens to be in it.
    var usageDemo: QuotaGlance?

    /// Quotas the panes read for used-up surfaces — same numbers the sidebar footer shows.
    func quotasForStatus() -> [UsageQuota] { lastQuotas.map(\.1) }
    var cursor = 0
    var filter = ""
    var projectScope: ProjectScope?
    /// The facets the filter button narrows the list by, and the machine it holds the list to.
    var listFilter = ChatListFilter.none
    var machineScope: String?
    var sidebarNarrowing = SidebarNarrowing()
    var filterButton: UnsafeMutablePointer<GtkWidget>?
    var actionsHold: Gtk.WeakWidget?
    var filterPanel: UnsafeMutablePointer<GtkWidget>?
    var sidebarListed: [SessionRowModel] = []
    var drawnFilterPanel: FilterPanelReading?
    let sidebarStatus = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    var drawnFilterStatus: ChatListStatus?
    /// Set when the person moved the filter, and spent by the next draw, which says the new line
    /// aloud with the counts it was drawn with.
    var announcesFilter = false
    /// What the chat list takes off its pane's width before a row's words start: learned from a
    /// list that has been laid out, so a drag of the divider can fit the rows before GTK lays them
    /// out again.
    var sidebarRowInset: Double?
    var sidebarFittedWidth: Int32 = 0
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
    let shippedPeek = ShippedPeek()
    var pendingChords: [KeyChord] = [] {
        didSet { if pendingChords != oldValue { pendingChordsMoved() } }
    }
    let keyCard = KeyContinuationCard()
    let keySheet = KeySheetPanel()
    let keyLegends = KeyLegends()
    /// Counts each reading of the person's keys, so nothing worked out from an older one is kept.
    var shortcutsRead = 0
    /// Whether the action running now came from a key that was a command, with vim on: whatever it
    /// opens or moves to then takes the keyboard in its conversation rather than in its box.
    var isCommanding = false
    /// The key the last press was, so an action that has to watch for the same key rising (hold to
    /// talk) knows which one to watch.
    var lastKeyval: UInt32 = 0
    var shortcuts = ShortcutSet.load() {
        didSet {
            shortcutsRead += 1
            KeyLayer.shared.shortcuts = shortcuts
            KeyLayer.shared.refresh()
        }
    }
    var focused: Pane = .chats
    /// The chat the person just started from the + button: known-empty, kept in the list by hand
    /// until the server's own listing carries it.
    var freshlyCreated: SessionEntry?
    var refreshTask: Task<Void, Never>?
    var toastOverlay: UnsafeMutablePointer<GtkWidget>?
    var moveNews = MoveNewsLine()
    var lastFlash: OpaquePointer?
    var demoDial: ModelDialPopover?
    var demoParty: PartyPopover?
    var listStreamTasks: [String: Task<Void, Never>] = [:]
    var catalogFollows: [String: Task<Void, Never>] = [:]
    var lastCatalogWarm: [String: Date] = [:]
    var usageStripSignature = ""

    var splitHost: PaneTiling!
    /// What each restored pane was showing, until the listing carries the session and the pane
    /// can open it for real.
    var pendingBindings: [PaneID: SplitPaneSession] = [:]
    var listedFromNetwork = false
    /// The servers the list still waits to hear from for the first time, nil until it is asked.
    var awaited: [String]?
    /// The servers that have answered, or failed to, since the window opened.
    var machinesHeard: Set<String> = []
    /// Chats a safe restore left paused after an unclean exit: shown, named, and not streaming
    /// until the person resumes them from the banner or by pressing into the pane.
    var parkedBindings: [PaneID: SplitPaneSession] = [:]
    /// Restored chats whose listing has arrived, waiting their turn in the staggered wake.
    var readyToWake: [PaneID: SessionEntry] = [:]
    var restoreWake = RestoreWake(order: [])
    var wakeScheduled = false
    var restoreBanner: RestoreBanner?
    var liveChipHold: Gtk.WeakWidget?
    var titleRowHold: Gtk.WeakWidget?
    var tornDown = false

    /// The live chip, or nil once the toolkit has disposed it: timers and hops read it long after
    /// the window it hangs in may have gone.
    var liveChip: UnsafeMutablePointer<GtkWidget>? { liveChipHold?.widget }

    /// Whether the window is still standing, for the window's own periodic work.
    var isStanding: Bool { !tornDown && !Gtk.isQuitting }
    var liveChipText = ""

    var windowWidget: UnsafeMutablePointer<GtkWidget>? { window }

    var activePane: ChatPane { splitHost.activePane }

    /// The process's live runtime: the window's drain, the one conversation hub and the edge
    /// services every pane and background watch share.
    let live = LiveRuntime()

    /// Conversations a pane moved on from, watched so a turn still in flight keeps its LIVE NOW seat
    /// until it settles and a held queue still drains. Each is a `watching` lease on the hub, keyed
    /// as the sidebar keys a chat.
    var watchLeases: [String: LiveLease] = [:]
    var backgroundPresence: [String: SessionPresence] = [:]
    /// What each conversation's last settled witness said, carried across the moment one watcher
    /// hands a chat to another. Without it, opening a live chat on a server whose listing cannot
    /// report a turn dropped the row to RECENT for one round trip and then took it back.
    var presenceLedger = PresenceLedger()
}

/// A chat row that is on screen: the widget, and the two identities the window needs to find it
/// again — the pin key a reveal names it by, and the bare session id the accent is decided on.
struct SidebarRowWidget {
    let key: String
    /// Every conversation the row stands for: a remembered split wears the accent when any of the
    /// chats inside it is the one on screen.
    let sessionIDs: [String]
    /// What a chat row draws besides its moving words, so a reading that changes only those words
    /// sets them where they stand. Nil for a remembered split, which is always built again.
    let face: SidebarRow.Face?
    private let holder: Gtk.WeakWidget

    init(
        key: String, sessionIDs: [String], widget: UnsafeMutablePointer<GtkWidget>,
        face: SidebarRow.Face? = nil
    ) {
        self.key = key
        self.sessionIDs = sessionIDs
        self.face = face
        holder = Gtk.WeakWidget(widget)
    }

    /// The row's widget, or nil once GTK has disposed of it.
    var widget: UnsafeMutablePointer<GtkWidget>? { holder.widget }
}

