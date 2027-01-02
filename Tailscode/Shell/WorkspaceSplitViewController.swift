import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The iPad's window: places, chat lists and servers down the side, the conversations that were
/// chosen there beside them, and the open conversation — or Home — filling the rest. A large
/// iPhone turned on its side is wide enough for the list beside the conversation, and gets it.
///
/// A window too narrow for columns is the phone's app exactly: one stack with Home at its root.
/// The same view controllers serve both arrangements, carried from one to the other whenever the
/// window changes width, so nothing that was open is closed by a resize — a conversation keeps
/// its stream, its scroll position and its half-written message through Stage Manager, Split View
/// and Slide Over alike.
@MainActor
final class WorkspaceSplitViewController: UISplitViewController {
    let home: HomeViewController
    private(set) var chatList: SessionListViewController
    private let sidebar = SidebarViewController()
    private let sidebarNav: UINavigationController
    private let listNav: UINavigationController
    private let detailNav: UINavigationController
    private let compactNav: UINavigationController
    private var arrangedCollapsed: Bool?
    /// The phone's way between places while the window holds one stack.
    private(set) lazy var phoneSidebar = PhoneSidebar(workspace: self)

    init(home: HomeViewController, startsCollapsed: Bool) {
        self.home = home
        self.chatList = SessionListViewController()
        sidebarNav = UINavigationController(rootViewController: sidebar)
        listNav = UINavigationController()
        detailNav = UINavigationController()
        compactNav = UINavigationController()
        super.init(style: .tripleColumn)
        sidebarNav.navigationBar.prefersLargeTitles = true
        detailNav.navigationBar.prefersLargeTitles = true
        compactNav.navigationBar.prefersLargeTitles = true
        listNav.delegate = self
        detailNav.delegate = self
        delegate = self
        preferredDisplayMode = .automatic
        preferredSplitBehavior = .automatic
        preferredPrimaryColumnWidth = 268
        minimumPrimaryColumnWidth = 232
        maximumPrimaryColumnWidth = 320
        preferredSupplementaryColumnWidth = 340
        minimumSupplementaryColumnWidth = Self.listWidths.minimum
        maximumSupplementaryColumnWidth = Self.listWidths.maximum
        showsSecondaryOnlyButton = true
        sidebar.owner = self
        adopt(chatList)
        arrange(collapsed: startsCollapsed)
        setViewController(sidebarNav, for: .primary)
        setViewController(listNav, for: .supplementary)
        setViewController(detailNav, for: .secondary)
        setViewController(compactNav, for: .compact)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        installPressRouting()
        phoneSidebar.install()
        #if DEBUG
            flipWidthForVerification()
            walkForVerification()
            turnForVerification()
        #endif
    }

    #if DEBUG
        /// A window turned a quarter by `TAILSCODE_WINDOW` would wear the portrait status bar
        /// down its side, so a photographed landscape workspace goes without one.
        override var prefersStatusBarHidden: Bool { isTurnedForVerification }

        override var childForStatusBarHidden: UIViewController? {
            isTurnedForVerification ? nil : super.childForStatusBarHidden
        }

        private var isTurnedForVerification: Bool {
            view.window.map { !$0.transform.isIdentity } ?? false
        }
    #endif

    /// The arrangement on first sight is the size class's, because `isCollapsed` is not settled
    /// until the split's first layout: read here it said columns for a phone held upright, and the
    /// window spread into columns and gathered back into its stack before anything was drawn.
    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        arrange(collapsed: traitCollection.horizontalSizeClass == .compact)
        refreshMarks()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        phoneSidebar.sidebar.warm()
        phoneSidebar.sidebar.peekWhenDue()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        fitColumns(to: view.bounds.size)
        fitFold()
    }

    /// The split puts the keyboard away as it folds or unfolds, before it says that it will, so whoever is writing
    /// has it kept from here on.
    override func willTransition(
        to newCollection: UITraitCollection, with coordinator: any UIViewControllerTransitionCoordinator
    ) {
        if newCollection.horizontalSizeClass != traitCollection.horizontalSizeClass { keepKeyboard() }
        super.willTransition(to: newCollection, with: coordinator)
    }

    override func viewWillTransition(
        to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator
    ) {
        isTurning = !coordinator.targetTransform.isIdentity
        super.viewWillTransition(to: size, with: coordinator)
        isTurning = false
        fitColumns(to: size)
        KeyboardPlace.turn(view, to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { _ in ModelPickerShelf.windowTurned() }
    }

    /// Whether the glass is being turned right now, which UIKit lays the whole window out for in one
    /// stretch before a frame of the turn can be drawn.
    private var isTurning = false

    /// How long after the window has been laid out for a turn its lists follow: two frames at the
    /// slowest rate, so the turn is handed to the render server before anything else is asked for.
    private static let columnFollowsTurn = DispatchTimeInterval.milliseconds(34)

    /// The lists a turn left out of the column, on their way into it.
    private var arrivingLists: [UIViewController]?

    /// Puts lists in the column beside the conversation. In the middle of a turn the column is laid
    /// out bare, and its lists come into it two frames later: the turn is on its way by then, played
    /// by the render server, so what a list costs is not waited for before the screen begins to move.
    private func fillColumn(with lists: [UIViewController]) {
        guard isTurning else {
            arrivingLists = nil
            listNav.setViewControllers(lists, animated: false)
            return
        }
        arrivingLists = lists
        listNav.setViewControllers([ColumnPlaceholderViewController()], animated: false)
        DispatchQueue.main.async { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.columnFollowsTurn) { self?.landLists() }
        }
    }

    /// Puts the lists a turn left out where they belong, for whoever needs the column whole now.
    private func landLists() {
        guard let lists = arrivingLists else { return }
        arrivingLists = nil
        listNav.setViewControllers(lists, animated: false)
        refreshMarks()
    }

    private var widthBand: WorkspaceColumns?

    /// How many columns a window's size can hold without starving the conversation
    /// (`WorkspaceColumns`): all three on a 13-inch held sideways, the list beside a whole
    /// conversation on an 11-inch or a mini held sideways, and the conversation alone on an
    /// upright 11-inch or two thirds of a split, with the columns that do not fit laid over it on
    /// demand. Decided only when the size crosses a line, so a column a person put away stays put
    /// until the window itself changes.
    ///
    /// Whether there are columns at all is the size class's to say, once: a large iPhone on its
    /// side is regular wide, 900-odd points across, and keeps the list beside the conversation
    /// however short it is. A height rule applied on top of the system's — the stack held whenever
    /// the window was short — reached the split one trait pass after it had already spread into
    /// columns, so every turn of the phone drew the list and took it away again.
    private func fitColumns(to size: CGSize) {
        guard size.width > 0 else { return }
        let band = WorkspaceColumns.fit(
            width: Double(size.width), height: Double(size.height), compact: false)
        let list = CGFloat(WorkspaceColumns.listColumnWidth(band, width: Double(size.width)))
        if bookPage == nil, abs(preferredSupplementaryColumnWidth - list) > 0.5 {
            preferredSupplementaryColumnWidth = list
        }
        guard band != widthBand else { return }
        widthBand = band
        switch band {
        case .all:
            preferredSplitBehavior = .tile
            preferredDisplayMode = .twoBesideSecondary
        case .listBeside:
            preferredSplitBehavior = .displace
            preferredDisplayMode = .oneBesideSecondary
        case .conversation, .stack:
            preferredSplitBehavior = .overlay
            preferredDisplayMode = .secondaryOnly
        }
        MidgarLog.info(
            "workspace size \(Int(size.width))x\(Int(size.height)) band=\(String(describing: band))",
            category: .ui)
    }

    private var bookPage: CGFloat?
    let inspector = ChatInspector()
    private var inspectedConversation: String?

    /// A window held open like a book shows two pages with a fold between them, and nothing may
    /// sit on the fold. A conversation takes the whole window and lays itself across both pages
    /// (transcript on one, inspector on the other), so the list steps back to an overlay; any
    /// other screen takes the page beside a list that is exactly one page wide.
    private func fitFold() {
        let book = isShowingColumns ? FoldReading.read(in: view).flatMap { $0.isBook ? $0 : nil } : nil
        guard let book else {
            releaseBook()
            return
        }
        let page = book.frame.minX
        let conversation = detailNav.topViewController is ChatViewController
        if bookPage != page {
            bookPage = page
            minimumSupplementaryColumnWidth = page
            maximumSupplementaryColumnWidth = page
            preferredSupplementaryColumnWidth = page
        }
        let mode: UISplitViewController.DisplayMode =
            conversation ? .secondaryOnly : .oneBesideSecondary
        if preferredDisplayMode != mode, !(conversation && displayMode == .oneOverSecondary) {
            preferredDisplayMode = mode
        }
        keepDetailOffFold(book, conversation: conversation)
        keepInspector(book, beside: detailNav.topViewController as? ChatViewController)
    }

    /// A conversation learns it works inside a repository a moment after it opens; the second page
    /// was waiting on a picture until then, and gives it up for the repository's state.
    func inspectorMayShowRepository(of chat: ChatViewController) {
        guard inspector.isInstalled, detailNav.topViewController === chat,
            inspector.navigation.viewControllers.count == 1,
            inspector.navigation.viewControllers.first is InspectorPlaceholderViewController
        else { return }
        inspector.show(chat.inspectorRoot())
    }

    /// The second page belongs to the conversation open beside it, and is rebuilt for each one.
    private func keepInspector(_ fold: FoldReading, beside chat: ChatViewController?) {
        guard let chat else {
            inspector.uninstall()
            inspectedConversation = nil
            return
        }
        if inspectedConversation != chat.sessionID {
            inspector.uninstall()
            inspectedConversation = chat.sessionID
        }
        inspector.install(
            in: self, leadingEdge: fold.frame.maxX,
            trailingInset: detailNav.view.safeAreaInsets.right, root: chat.inspectorRoot)
    }

    private func releaseBook() {
        guard bookPage != nil else { return }
        bookPage = nil
        minimumSupplementaryColumnWidth = Self.listWidths.minimum
        maximumSupplementaryColumnWidth = Self.listWidths.maximum
        preferredSupplementaryColumnWidth = CGFloat(
            WorkspaceColumns.listColumnWidth(widthBand ?? .listBeside, width: Double(view.bounds.width)))
        preferredDisplayMode = bandDisplayMode
        detailNav.additionalSafeAreaInsets.left = 0
        inspector.uninstall()
        inspectedConversation = nil
    }

    private static let listWidths = (minimum: CGFloat(300), maximum: CGFloat(420))

    /// The conversation lays out across the fold itself; anything else in the detail column is
    /// held clear of it by the safe area, which the column's own bar and large title already obey.
    private func keepDetailOffFold(_ fold: FoldReading, conversation: Bool) {
        guard !conversation else {
            detailNav.additionalSafeAreaInsets.left = 0
            return
        }
        let left = view.convert(detailNav.view.bounds, from: detailNav.view).minX
        let system = detailNav.view.safeAreaInsets.left - detailNav.additionalSafeAreaInsets.left
        let wanted = max(0, fold.frame.maxX - left - system)
        if abs(detailNav.additionalSafeAreaInsets.left - wanted) > 0.5 {
            detailNav.additionalSafeAreaInsets.left = wanted
        }
    }

    /// Whether the window is showing columns right now rather than the phone's single stack.
    var isShowingColumns: Bool { !isCollapsed && arrangedCollapsed == false }

    private func arrange(collapsed: Bool) {
        guard arrangedCollapsed != collapsed else { return }
        landLists()
        let first = arrangedCollapsed == nil
        arrangedCollapsed = collapsed
        if first {
            listNav.setViewControllers([chatList], animated: false)
            if collapsed {
                compactNav.setViewControllers([home], animated: false)
                detailNav.setViewControllers([ColumnPlaceholderViewController()], animated: false)
            } else {
                detailNav.setViewControllers([home], animated: false)
                compactNav.setViewControllers([ColumnPlaceholderViewController()], animated: false)
            }
        } else if collapsed {
            gatherIntoOneStack()
            phoneSidebar.returnToStack()
        } else {
            spreadIntoColumns()
            phoneSidebar.yieldToColumns()
        }
        MidgarLog.info("workspace arranged \(collapsed ? "one stack" : "columns")", category: .ui)
        for case let list as SessionListViewController in arrivingLists ?? listNav.viewControllers {
            list.showsAsColumn = true
        }
        for case let list as SessionListViewController in compactNav.viewControllers {
            list.showsAsColumn = false
        }
        if !carrying {
            home.workspaceDidRearrange()
            refreshMarks()
        }
        phoneSidebar.widthChanged()
    }

    /// Holds the keyboard for whoever was writing when the window crossed from one arrangement to the other.
    private var keyboard: KeyboardKeeper?

    private func keepKeyboard() {
        guard keyboard == nil, let keeper = KeyboardKeeper(in: view.window) else { return }
        keyboard = keeper
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.longestCarry) { [weak self] in
            if self?.keyboard === keeper { self?.keepWriting() }
        }
    }

    /// How long the keyboard is kept for a window that never comes to fold or unfold.
    private static let longestCarry = DispatchTimeInterval.milliseconds(600)

    /// Gives the keyboard back to the box that was carried, once its screen stands in the window again.
    private func keepWriting() {
        guard let keyboard else { return }
        self.keyboard = nil
        view.layoutIfNeeded()
        keyboard.giveBack()
    }

    /// Whether the split is between asking to collapse or expand and having done it; Home is asked
    /// again when it has, so it is not asked on the way.
    private var carrying = false

    /// Columns fold into the phone's stack in the order a person would have walked them: Home,
    /// then the list they chose — when it is anything but the plain list every stack already
    /// reaches from Home — then whatever the conversation column held.
    private func gatherIntoOneStack() {
        let listStack = listNav.viewControllers.filter { !($0 is ColumnPlaceholderViewController) }
        let detailStack = detailNav.viewControllers.filter {
            $0 !== home && !($0 is ColumnPlaceholderViewController)
        }
        let plainList = listStack.count == 1 && listStack.first === chatList && chatList.isPlainListing
        let carried = plainList ? [] : listStack
        announceMove(from: detailNav)
        if !carried.isEmpty {
            listNav.setViewControllers([ColumnPlaceholderViewController()], animated: false)
        }
        detailNav.setViewControllers([ColumnPlaceholderViewController()], animated: false)
        compactNav.setViewControllers([home] + carried + detailStack, animated: false)
    }

    /// The stack spreads back out by what each screen is: lists go beside the conversation, and
    /// everything else — the conversation, usage, a delegate board — goes where the conversation
    /// is shown. A plain chat list pushed on the phone's stack becomes the column's list, so the
    /// one that was on screen is the one that stays.
    private func spreadIntoColumns() {
        let stack = compactNav.viewControllers.filter {
            $0 !== home && !($0 is ColumnPlaceholderViewController)
        }
        let lists = stack.filter(Self.belongsBesideConversation)
        let rest = Self.oneConversation(in: stack.filter { !Self.belongsBesideConversation($0) })
        announceMove(from: compactNav)
        retire(stack.filter { item in !lists.contains(item) && !rest.contains(item) })
        compactNav.setViewControllers([ColumnPlaceholderViewController()], animated: false)
        if let adopted = lists.first as? SessionListViewController, adopted.isUnscopedList, !adopted.showsCalendar {
            if adopted !== chatList { adopt(adopted) }
            fillColumn(with: lists)
        } else if lists.first is SavedChatsViewController || lists.first is ArchivedChatsViewController {
            fillColumn(with: lists)
        } else {
            fillColumn(with: [chatList] + lists)
        }
        detailNav.setViewControllers([home] + rest, animated: false)
    }

    /// The conversation column holds one conversation. A phone stack can hold two — a fork pushed
    /// over the chat it came from — and spreading it keeps the one on top, so the back button
    /// beside the list leads Home rather than into another live chat.
    private static func oneConversation(in stack: [UIViewController]) -> [UIViewController] {
        guard let last = stack.last(where: { $0 is ChatViewController }) else { return stack }
        return stack.filter { !($0 is ChatViewController) || $0 === last }
    }

    /// Chats a stack lets go of while they are buried get no disappearance to end them, so they
    /// are ended here; the one on top is ended by its own, and ending it twice changes nothing.
    private func retire(_ dropped: [UIViewController]) {
        for case let chat as ChatViewController in dropped { chat.releaseConversation() }
    }

    private static func belongsBesideConversation(_ controller: UIViewController) -> Bool {
        controller is SessionListViewController || controller is SavedChatsViewController
            || controller is ArchivedChatsViewController
            || controller is TranscriptSearchViewController
    }

    /// Only the screen on top of a stack sees the move as a disappearance, so it is the one told
    /// that leaving this stack is not the reader leaving the conversation.
    private func announceMove(from stack: UINavigationController) {
        (stack.topViewController as? ChatViewController)?.isChangingColumns = true
    }

    private func adopt(_ list: SessionListViewController) {
        chatList = list
        list.onListingChange = { [weak self] in self?.refreshSidebar() }
    }

    /// Shows a conversation beside the list. A second chat replaces the first rather than stacking
    /// on it — the list is the way between conversations here, not a back button — and the chat
    /// already on screen is told it was asked for again rather than being rebuilt.
    func show(conversation chat: ChatViewController, animated: Bool) {
        let target = ChatTarget(contextID: chat.contextID, sessionID: chat.sessionID)
        switch ChatNavigator.shared.admit(
            target, on: detailNav,
            retry: { [weak self] in self?.show(conversation: chat, animated: animated) })
        {
        case .hold:
            return
        case .alreadyOnTop:
            Theme.Haptics.tap()
            (detailNav.topViewController as? ChatViewController)?.announceIdentity()
            return
        case .push:
            break
        }
        let fromHome = detailNav.topViewController === home
        if fromHome {
            detailNav.pushViewController(chat, animated: animated)
        } else {
            replaceDetail(with: [home, chat], animated: animated)
        }
        MidgarLog.info("workspace opened session=\(chat.sessionID)", category: .session)
    }

    /// A place that fills the conversation column — usage, a delegate board — replaces what is
    /// there, on top of Home so the back button always leads home.
    func show(place controller: UIViewController, animated: Bool = true) {
        if let top = detailNav.topViewController, type(of: top) == type(of: controller) {
            guard let shown = top as? MasterViewController, let next = controller as? MasterViewController,
                shown.row.id != next.row.id
            else { return }
        }
        replaceDetail(with: [home, controller], animated: animated)
    }

    func showHome(animated: Bool = true) {
        guard detailNav.topViewController !== home else { return }
        replaceDetail(with: [home], animated: animated)
    }

    private func replaceDetail(with stack: [UIViewController], animated: Bool) {
        if animated, !UIAccessibility.isReduceMotionEnabled, detailNav.viewIfLoaded?.window != nil {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.18
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            detailNav.view.layer.add(fade, forKey: "workspace.replace")
        }
        let kept = Set(stack.map(ObjectIdentifier.init))
        retire(detailNav.viewControllers.filter { !kept.contains(ObjectIdentifier($0)) })
        detailNav.setViewControllers(stack, animated: false)
    }

    /// Puts a chat list in the column beside the conversation, held to `scope` and narrowed by
    /// `filter`, and makes sure the column is out. The sidebar is where a column's place is chosen.
    ///
    /// - Parameter words: the words to narrow by too, nil to keep whatever the search field holds.
    func showChats(_ scope: ChatListScope, filter: ChatListFilter = .none, words: String? = nil) {
        landLists()
        if listNav.topViewController !== chatList || listNav.viewControllers.count > 1 {
            listNav.setViewControllers([chatList], animated: false)
        }
        chatList.show(scope: scope)
        if let words {
            var lens = chatList.listLens
            lens.filter = filter.with(text: words)
            chatList.show(lens: lens)
        } else {
            chatList.show(filter: filter)
        }
        revealList()
    }

    func showSaved() {
        landLists()
        guard !(listNav.topViewController is SavedChatsViewController) else { return revealList() }
        listNav.setViewControllers([SavedChatsViewController()], animated: false)
        revealList()
    }

    func showArchived() {
        landLists()
        guard !(listNav.topViewController is ArchivedChatsViewController) else { return revealList() }
        listNav.setViewControllers([ArchivedChatsViewController()], animated: false)
        revealList()
    }

    /// A list opened from somewhere else — a project's board, a search's results — is pushed in
    /// the list column, so leaving it is a back button to the list it was reached from.
    func push(list controller: UIViewController) {
        landLists()
        listNav.pushViewController(controller, animated: true)
        revealList()
    }

    func beginSearch() {
        showChats(chatList.listScope, filter: chatList.listFilter)
        chatList.beginSearch()
    }

    /// Hands the keyboard to the chat list and lets it take the verb that asked for it, so the
    /// cursor keys pressed on Home walk the list beside it instead of pushing another one.
    func focusList(then action: KeyAction) {
        landLists()
        if listNav.topViewController !== chatList { showChats(chatList.listScope, filter: chatList.listFilter) }
        revealList()
        chatList.becomeFirstResponder()
        _ = chatList.performKeyAction(action)
    }

    private func revealList() {
        guard !isCollapsed, displayMode == .secondaryOnly else { return }
        show(.supplementary)
    }

    /// A sidebar brought out over a window that has no room to keep it has done its job once a row
    /// in it is chosen, and steps back so the choice gets the room; one that tiles beside the list
    /// stays. Putting it away here also spares a thumb the reach to its button at the top.
    func sidebarDidChoose() {
        guard !isCollapsed, widthBand != .all else { return }
        let out: [UISplitViewController.DisplayMode] = [.twoOverSecondary, .twoDisplaceSecondary, .twoBesideSecondary]
        guard out.contains(displayMode) else { return }
        hide(.primary)
    }

    /// The chord that shows and hides the chat list on the desktops shows and hides the columns
    /// here, giving the conversation the whole window and handing it back.
    func toggleColumns() {
        guard !isCollapsed else { return }
        Theme.Haptics.tap()
        let putAway = displayMode != .secondaryOnly
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.3) {
            self.preferredDisplayMode = putAway ? .secondaryOnly : self.bandDisplayMode
        }
    }

    private var bandDisplayMode: UISplitViewController.DisplayMode {
        switch widthBand {
        case .all: return .twoBesideSecondary
        case .listBeside, nil:
            return bookPage != nil && detailNav.topViewController is ChatViewController
                ? .oneOverSecondary : .oneBesideSecondary
        case .conversation, .stack: return .oneOverSecondary
        }
    }

    /// The conversation this window is showing, in whichever arrangement it is showing it.
    var openConversationID: String? {
        let stack = isShowingColumns ? detailNav.viewControllers : compactNav.viewControllers
        return stack.compactMap { $0 as? ChatViewController }.last?.sessionID
    }

    func startNewChat() {
        showHome(animated: true)
        home.beginNewChat()
    }

    /// The next chat on the machine and folder of the one being read, from Home's composer in
    /// either arrangement: the conversation column turns to Home, or the stack goes back to it.
    func startNewChat(profileID: String, directory: String?) {
        if isShowingColumns {
            showHome(animated: true)
        } else {
            compactNav.popToRootViewController(animated: true)
        }
        home.beginNewChat(profileID: profileID, directory: directory)
    }

    func openSettings() {
        home.onOpenSettings?()
    }

    /// What the side of the window says is open, derived from what the columns actually hold
    /// every time either of them moves — never remembered alongside them, so it cannot drift.
    private func refreshMarks() {
        guard arrangedCollapsed == false, arrivingLists == nil else { return }
        let open = detailNav.topViewController as? ChatViewController
        chatList.markOpen(open.map { SessionPinStore.key($0.contextID, $0.sessionID) })
        refreshSidebar()
    }

    private func refreshSidebar() {
        guard arrangedCollapsed == false, arrivingLists == nil else { return }
        sidebar.render(
            SidebarReading(
                digest: chatList.digest(),
                scope: listScope(),
                place: detailPlace(),
                openChat: (detailNav.topViewController as? ChatViewController).map {
                    SessionPinStore.key($0.contextID, $0.sessionID)
                },
                openMaster: detailNav.viewControllers.compactMap { $0 as? MasterViewController }.last?.row.id))
    }

    private func listScope() -> SidebarScope? {
        switch listNav.topViewController {
        case let list as SessionListViewController:
            switch list.listScope {
            case .all: return list.listFilter == .live ? .live : .all
            case .machine(let id): return .server(id)
            case .project: return nil
            }
        case is SavedChatsViewController: return .saved
        case is ArchivedChatsViewController: return .archived
        default: return nil
        }
    }

    private func detailPlace() -> SidebarPlace? {
        switch detailNav.topViewController {
        case is HomeViewController: return .home
        case is UsageViewController, is AnalyticsViewController: return .usage
        case is SchedulesViewController, is ScheduleDetailViewController: return .schedules
        case is JournalViewController: return .journal
        case is MastersViewController: return .masters
        case is DownloadsViewController: return .downloads
        case is DelegateBoardViewController, is DelegateRunViewController: return .delegate
        default: return nil
        }
    }

    #if DEBUG
        var tourStack: UINavigationController { isShowingColumns ? detailNav : compactNav }

        /// `TAILSCODE_WORKSPACE_WALK=6:server=studio,10:saved,14:usage,18:hide` presses the
        /// sidebar's rows on a clock, through the same calls a finger makes, so every arrangement
        /// the side of the window can ask for is photographed without a hand on the simulator.
        private func walkForVerification() {
            guard let walk = ProcessInfo.processInfo.environment["TAILSCODE_WORKSPACE_WALK"] else {
                return
            }
            for step in walk.split(separator: ",") {
                let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
                guard parts.count == 2, let time = Double(parts[0]) else { continue }
                DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in
                    self?.walkStep(parts[1])
                }
            }
        }

        private func walkStep(_ step: String) {
            MidgarLog.info("workspace walk \(step)", category: .ui)
            let pieces = step.split(separator: "=", maxSplits: 1).map(String.init)
            let argument = pieces.count > 1 ? pieces[1] : ""
            switch pieces[0] {
            case "all": showChats(.all)
            case "live": showChats(.all, filter: .live)
            case "server":
                let id = ConnectionController.shared.profiles.first { $0.name == argument }?.id
                if let id { showChats(.machine(profileID: id)) }
            case "saved": showSaved()
            case "archived": showArchived()
            case "usage": show(place: UsageViewController())
            case "journal": show(place: JournalViewController())
            case "analytics": show(place: AnalyticsViewController(analytics: nil))
            case "delegate":
                let profile = ConnectionController.shared.profiles.first { $0.name == argument }
                guard let profile else { return }
                showHome(animated: false)
                DelegateGate.open(from: home, profile: profile)
            case "home": showHome()
            case "search": beginSearch()
            case "hide", "show": toggleColumns()
            case "sidebar": show(.primary)
            case "colosseum": AgentsPresenter.toggle(from: self)
            case "new": startNewChat()
            case "pin":
                let key = argument.split(separator: "/", maxSplits: 1).map(String.init)
                guard key.count == 2 else { return }
                _ = SessionPinStore.toggle(profileID: key[0], sessionID: key[1])
            case "open": chatList.open(key: argument)
            default: break
            }
        }

        /// `TAILSCODE_TURNS=4:landscape,9:portrait` turns the phone at each mark through the same
        /// geometry request a rotation makes, so a simulator that boots upright walks the real
        /// rotation path — the transition, the trait change and the split's collapse or expansion —
        /// and the log says how many times the window was arranged on the way.
        private func turnForVerification() {
            guard let marks = ProcessInfo.processInfo.environment["TAILSCODE_TURNS"] else { return }
            for mark in marks.split(separator: ",") {
                let parts = mark.split(separator: ":", maxSplits: 1).map(String.init)
                guard parts.count == 2, let time = Double(parts[0]) else { continue }
                let orientations: UIInterfaceOrientationMask = parts[1] == "portrait" ? .portrait : .landscapeRight
                DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in
                    guard let scene = self?.view.window?.windowScene else { return }
                    MidgarLog.info("workspace turn \(parts[1])", category: .ui)
                    TurnBench.start(parts[1])
                    scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientations)) { error in
                        MidgarLog.info("workspace turn refused: \(error.localizedDescription)", category: .ui)
                    }
                }
            }
        }

        /// `TAILSCODE_WIDTH_FLIPS=4,9` narrows the window to one column at the first mark and
        /// widens it back at the next, so a simulator — which cannot be resized from a script —
        /// walks every carry between the two arrangements with a conversation open.
        private func flipWidthForVerification() {
            guard let marks = ProcessInfo.processInfo.environment["TAILSCODE_WIDTH_FLIPS"] else {
                return
            }
            let times = marks.split(separator: ",").compactMap { Double($0) }
            for (index, time) in times.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in
                    guard let self else { return }
                    if index.isMultiple(of: 2) {
                        self.traitOverrides.horizontalSizeClass = .compact
                    } else {
                        self.traitOverrides.remove(UITraitHorizontalSizeClass.self)
                    }
                    MidgarLog.info(
                        "workspace width flip \(index) collapsed=\(self.isCollapsed)",
                        category: .ui
                    )
                }
            }
        }
    #endif
}

extension WorkspaceSplitViewController {
    /// Where a finger or the pointer goes down is the column the keyboard works in. The press is
    /// read from the window before the control under it acts and is never claimed, so it keeps its
    /// ordinary meaning; it only hands first responder to the screen on top of the column that was
    /// pressed, and only when the keyboard was working somewhere else — a tap in the transcript
    /// must not take the keyboard from the composer beside it.
    private func installPressRouting() {
        let press = ColumnPressRecognizer { [weak self] location in
            self?.columnPressed(at: location)
        }
        view.addGestureRecognizer(press)
    }

    private func columnPressed(at location: CGPoint) {
        guard isShowingColumns else { return }
        let columns = [sidebarNav, listNav, detailNav]
        guard
            let column = columns.first(where: { nav in
                guard let columnView = nav.viewIfLoaded, columnView.window != nil else { return false }
                return columnView.bounds.contains(view.convert(location, to: columnView))
            }),
            let target = column.topViewController, target.canBecomeFirstResponder
        else { return }
        if let focused = UIResponder.currentFirstResponder, Self.responder(focused, isInside: column) {
            return
        }
        target.becomeFirstResponder()
    }

    private static func responder(_ responder: UIResponder, isInside column: UIViewController) -> Bool {
        if let view = responder as? UIView { return view.isDescendant(of: column.view) }
        if let controller = responder as? UIViewController, let view = controller.viewIfLoaded {
            return view.isDescendant(of: column.view)
        }
        return false
    }
}

/// Reports where a touch begins and then steps aside: it never recognises, so every control,
/// scroll view and gesture under the press behaves exactly as if it were not there.
private final class ColumnPressRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let onPress: (CGPoint) -> Void

    init(onPress: @escaping (CGPoint) -> Void) {
        self.onPress = onPress
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first, let view { onPress(touch.location(in: view)) }
        state = .failed
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { true }
}

extension UIResponder {
    private static weak var captured: UIResponder?

    /// The responder the keyboard is talking to, found the only public way there is: an action
    /// sent to nobody lands on the first responder.
    static var currentFirstResponder: UIResponder? {
        captured = nil
        UIApplication.shared.sendAction(
            #selector(captureFirstResponder(_:)), to: nil, from: nil, for: nil)
        return captured
    }

    @objc private func captureFirstResponder(_ sender: Any?) {
        UIResponder.captured = self
    }
}

extension WorkspaceSplitViewController: UISplitViewControllerDelegate {
    func splitViewController(
        _ svc: UISplitViewController, willChangeTo displayMode: UISplitViewController.DisplayMode
    ) {
        chatList.viewIfLoaded?.setNeedsLayout()
    }

    func splitViewController(
        _ svc: UISplitViewController,
        topColumnForCollapsingToProposedTopColumn proposedTopColumn: UISplitViewController.Column
    ) -> UISplitViewController.Column {
        MidgarLog.info("workspace will collapse", category: .ui)
        carrying = true
        arrange(collapsed: true)
        return .compact
    }

    func splitViewController(
        _ svc: UISplitViewController,
        displayModeForExpandingToProposedDisplayMode proposedDisplayMode: UISplitViewController
            .DisplayMode
    ) -> UISplitViewController.DisplayMode {
        MidgarLog.info("workspace will expand", category: .ui)
        carrying = true
        arrange(collapsed: false)
        return proposedDisplayMode
    }

    /// The screens are carried while the split is still in the arrangement it is leaving, so Home
    /// is asked only once it has arrived: its bar and its board depend on whether it stands in a
    /// column, which reads the arrangement the split now shows. Asked during the move, a phone
    /// turned on its side kept the stack's gear and tools beside a list, and an iPad widened from
    /// Slide Over did the same; asked both times, every carry rebuilt Home's board twice inside
    /// the frame iPadOS holds a stretched picture of the window for.
    func splitViewControllerDidCollapse(_ svc: UISplitViewController) {
        arrange(collapsed: true)
        carrying = false
        home.workspaceDidRearrange()
        keepWriting()
    }

    func splitViewControllerDidExpand(_ svc: UISplitViewController) {
        arrange(collapsed: false)
        carrying = false
        home.workspaceDidRearrange()
        refreshMarks()
        keepWriting()
    }
}

extension WorkspaceSplitViewController: UINavigationControllerDelegate {
    func navigationController(
        _ navigationController: UINavigationController, didShow viewController: UIViewController,
        animated: Bool
    ) {
        refreshMarks()
        fitFold()
    }

}

/// What fills a column whose screens have been carried to the other arrangement. Nothing ever
/// looks at it; it exists so every column always holds a controller of its own.
final class ColumnPlaceholderViewController: UIViewController {
    init() {
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
    }
}

extension UIViewController {
    /// The workspace this screen lives in, when it lives in one that is showing columns.
    var workspace: WorkspaceSplitViewController? {
        guard let split = splitViewController as? WorkspaceSplitViewController,
            split.isShowingColumns
        else { return nil }
        return split
    }

    /// Opens a conversation wherever this window keeps conversations: in the column beside the
    /// list on a wide iPad, pushed onto this stack everywhere else.
    func showConversation(_ chat: ChatViewController, animated: Bool = true) {
        if let workspace {
            workspace.show(conversation: chat, animated: animated)
        } else if let navigationController {
            ChatNavigator.shared.push(chat, on: navigationController, animated: animated)
        }
    }
}

extension HomeViewController {
    /// The sidebar of the window Home lives in, which it has while the window holds one stack.
    var phoneSidebar: PhoneSidebar? {
        (splitViewController as? WorkspaceSplitViewController)?.phoneSidebar
    }
}
