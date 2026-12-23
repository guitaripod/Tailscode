import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore
import TailscodeMetal

/// The Colosseum on the Mac: every agent at war with the others, each blow the work it is doing, in a
/// window of its own that is nothing but the world. There is one per app. The window is kept and what
/// is in it is made anew each time, so a closed one holds no tower, no thread and nothing on the GPU.
@MainActor
final class ColosseumWindowController: NSWindowController, NSWindowDelegate {
    let feed: ColosseumFeed
    let actions: AgentsActions
    let context: AgentsContext
    let look: ColosseumCloserLook
    /// What is in the window while there is anything.
    var stage: ColosseumStageView?
    var door = ColosseumDoor(nil)
    /// The window it was opened from, where its chats open.
    weak var front: NSWindow?
    var passage = Passage()
    var style = ColosseumStyleStore.current
    let awake = ColosseumAwake()
    private let speaker = RaidSpeaker(log: { MidgarLog.info($0, category: .performance) })
    var stylePane: NSPopover?
    /// Opens a chat; false when it is no longer there to open.
    var onOpenChat: ((String) -> Bool)?
    /// Says whether it is seen, for a check whose window is never put on a screen.
    var visibilityOverride: Bool?
    var confirmStopOverride: ((String, @escaping () -> Void) -> Void)?
    private(set) var isWatching = false
    private var following: Task<Void, Never>?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var hasPlace = false
    /// When somebody was last there, and how bright the window's own buttons are for it.
    private var stirredAt = Date()
    private var lights: CGFloat = 0

    /// Where it is on its way in and out.
    struct Passage {
        enum Standing { case away, coming, open, leaving }

        var standing = Standing.away
        /// Whether two fingers have the globe.
        var isHeld = false
        /// Whether the mark it stands for is out of sight for it.
        var isOut = false
        /// The window is on its way into full screen or out of it.
        var isTurning = false
        /// Leaving waits for the window to come out of full screen.
        var leavesFullScreen = false
        /// When it began to come in.
        var began = Date.distantPast
        var whenGone: [() -> Void] = []
        var watch: Task<Void, Never>?

        /// Whether it is on its way, when a window is not known to be seen yet and has to be drawn all
        /// the same; one whose app was hidden meanwhile is not drawn for long.
        func isSettingOut(at now: Date) -> Bool { standing == .leaving || (standing == .coming && now.timeIntervalSince(began) < 2) }
    }

    /// How far the window's own buttons reach into the corner.
    private static let corner = 78.0
    /// How long after the last sign of anybody the window's own buttons fade, with the world's.
    private static let idle: TimeInterval = 6

    init(feed source: any AgentsFeed) {
        feed = ColosseumFeed(source: source)
        actions = AgentsActions(feed: source)
        context = AgentsContext(actions: actions)
        look = ColosseumCloserLook(context: context)
        let window = ColosseumWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Colosseum"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 420, height: 360)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.animationBehavior = .none
        window.appearance = NSAppearance(named: .darkAqua)
        window.autorecalculatesKeyViewLoop = false
        super.init(window: window)
        window.delegate = self
        window.onStop = { [weak self] in self?.stopLookedAt() }
        dress(isAll: false)
        wire()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        for observer in observers { observer.center.removeObserver(observer.token) }
        passage.watch?.cancel()
        following?.cancel()
        stage?.world.stop()
    }

    private func wire() {
        actions.openChat = { [weak self] key in self?.openChat(key) }
        actions.confirmStop = { [weak self] title, proceed in self?.confirmStop(title, proceed: proceed) }
        actions.observe { [weak self] key in self?.answered(key) }
        feed.onNews = { [weak self] in self?.read() }
        look.onClose = { [weak self] in self?.lookedAway() }
        look.peek.onOpenChat = { [weak self] key in self?.openChat(key) }
        look.peek.onWatch = { [weak self] key in self?.feed.source.watch(key) }
        observe(.default, RaidSoundSetting.changed, nil) { $0.equip() }
        observe(.default, NSWindow.didChangeOcclusionStateNotification, window) { $0.reconcile() }
        observe(.default, NSWindow.didResignKeyNotification, window) { $0.stage?.buttons.letGo() }
        for name in [NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
            observe(.default, name, nil) { $0.reconcile() }
        }
        for name in [ThemeSelection.didChange, ColosseumStyleStore.didChange] { observe(.default, name, nil) { $0.restyle() } }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, nil) { $0.restyle() }
    }

    private func observe(
        _ center: NotificationCenter, _ name: Notification.Name, _ object: Any?, _ body: @escaping @MainActor (ColosseumWindowController) -> Void
    ) {
        let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainThread.call { if let self { body(self) } }
        }
        observers.append((center, token))
    }

    /// Whether motion has to be kept to a minimum.
    var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var isFullScreen: Bool { window?.styleMask.contains(.fullScreen) == true }

    /// Puts a fresh world in the window, which stands where it was left or, the first time, over the
    /// window it was opened from.
    func furnish() -> ColosseumStageView {
        if !hasPlace, let window {
            hasPlace = true
            if !window.rememberFrame(as: "TailscodeColosseum") {
                if let front, front.isVisible { window.setFrame(front.frame, display: false) } else { window.center() }
            }
        }
        let stage = ColosseumStageView(
            frame: window?.contentView?.bounds ?? .zero, mixer: speaker.mixer, ledger: feed.source is DemoFeed ? RaidLedger() : .device)
        stage.world.corner = isFullScreen ? 0 : Self.corner
        stage.world.onStall = { MidgarLog.notice("colosseum frames stalled", category: .performance) }
        stage.world.onStanding = { [weak self] in self?.stand($0) }
        stage.buttons.handlers = ColosseumButtons.Handlers(
            press: { [weak self] in self?.press($0) },
            hint: { [weak self] in self?.answer(.hint, for: $0.agent, ask: $0.ask) },
            touch: { [weak stage] in stage?.world.press($0, holds: $1) },
            hover: { [weak stage] in stage?.world.hover($0) })
        stage.hand = ColosseumStageView.Hand(
            key: { [weak self] in self?.handleKey($0) ?? false },
            pinch: { [weak self] in self?.pinched($0) },
            stir: { [weak self] in self?.stir() },
            takesClicks: { [weak self] in self?.style.room == .raid },
            click: { [weak self] in self?.rally() })
        window?.contentView = stage
        window?.makeFirstResponder(stage)
        self.stage = stage
        restyle()
        #if DEBUG
            ColosseumBench.startIfAsked(
                on: stage.world, home: { [weak self, weak stage] in stage.flatMap { self?.door.place(in: $0) } },
                say: { MidgarLog.notice($0, category: .performance) })
        #endif
        return stage
    }

    /// Lets go of everything in the window.
    func clear() {
        look.close()
        stylePane?.close()
        suspend()
        stage?.world.stop()
        stage = nil
        window?.contentView = NSView()
    }

    /// Reads and draws for exactly as long as somebody can see it: the app may be behind another, but
    /// its window has to be on a screen.
    func reconcile() {
        guard let stage else { return }
        let isSeen = visibilityOverride ?? (passage.isSettingOut(at: Date()) || DisplayGate.allowsColosseum(stage))
        if isSeen { resume() } else { suspend() }
    }

    private func resume() {
        guard !isWatching, let stage else { return }
        isWatching = true
        MidgarLog.info("colosseum shown", category: .ui)
        stage.world.isUnseen = false
        feed.resume()
        awake.hold(ColosseumAwake.allows(style))
        if let key = look.key { follow(key) }
        listen()
    }

    private func suspend() {
        guard isWatching else { return }
        isWatching = false
        MidgarLog.info("colosseum hidden", category: .ui)
        feed.suspend()
        stage?.buttons.letGo()
        awake.hold(false)
        following?.cancel()
        following = nil
        speaker.close()
        stage?.world.isInHand = false
        stage?.world.isUnseen = true
        AgentsCenter.shared.note(board: nil)
    }

    /// Something was heard, or a second went by.
    private func read() {
        reconcile()
        guard isWatching else { return }
        for tile in feed.news.read(now: Date()) where passage.standing == .open {
            announce(Localized.text("%@ needs you", tile.title))
        }
        show()
        let board = feed.news.board
        AgentsCenter.shared.note(board: board)
        actions.forget(keepingOnly: Set((board.needsYou.map(\.id) + board.working.map(\.id) + board.background.map(\.id))))
        awake.hold(ColosseumAwake.allows(style))
        fadeLights()
        guard let key = look.key else { return }
        let now = Date()
        if look.expire(at: now) { return }
        if let subject = AgentsSubject.resolve(key: key, in: feed.news.board) { look.peek.show(subject) } else { return look.close() }
        look.peek.tick(now: now)
    }

    private func announce(_ words: String) {
        NSAccessibility.post(
            element: NSApp as Any, notification: .announcementRequested,
            userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Hands the world what is known now.
    func show() {
        guard let stage else { return }
        let news = feed.news
        var shown = style
        if isStill { shown.fight = .still }
        stage.world.show(wall: news.wall, hour: news.hour, theme: ThemeSelection.theme, style: shown, answers: news.answers)
        stage.buttons.headline = [news.wall.headline, news.wall.watchLine].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The raid is heard, and has a controller's stick, for as long as somebody looks into it.
    private func listen() {
        let isIn = isWatching && style.room == .raid
        stage?.world.isInHand = isIn
        if isIn { speaker.open(RaidSoundRows.setting) } else { speaker.close() }
    }

    /// What stands in the corner of the room that is looked into.
    private func equip() { stage?.world.tools = ColosseumControl.Kind.corner(of: style.room, sound: RaidSoundRows.setting, own: [.more]) }

    private func restyle() {
        let was = style.room
        style = ColosseumStyleStore.current
        equip()
        if style.room != was { listen() }
        stage?.leans = !isStill && style.fight != .still
        if isWatching { awake.hold(ColosseumAwake.allows(style)) }
        show()
    }

    /// Hears what is known of one agent for as long as it is looked at.
    func follow(_ key: String) {
        following?.cancel()
        following = feed.source.follow(key) { [weak self] facts in self?.look.peek.apply(facts: facts) }
    }

    private func lookedAway() {
        following?.cancel()
        following = nil
    }

    /// The window lets the desk show through while the globe is on its way, and is solid once the world
    /// is all there is, so whatever it covers can rest.
    func dress(isAll: Bool) {
        guard let window else { return }
        window.isOpaque = isAll
        window.backgroundColor = isAll ? .black : .clear
        window.hasShadow = isAll
        light(isAll ? 1 : 0)
    }

    /// Somebody is there, which brings the light back.
    func stir() {
        stirredAt = Date()
        stage?.world.stir()
        fadeLights()
    }

    private func fadeLights() {
        guard passage.standing == .open, !passage.isHeld else { return }
        let isIdle = Date().timeIntervalSince(stirredAt) >= Self.idle
        light(isIdle ? 0.38 : 1)
        if isIdle, isFullScreen, window?.isKeyWindow == true, !look.isShown, stylePane?.isShown != true { NSCursor.setHiddenUntilMouseMoves(true) }
    }

    private func light(_ alpha: CGFloat) {
        guard alpha != lights else { return }
        let isUp = alpha > lights
        lights = alpha
        let bar = window?.standardWindowButton(.closeButton)?.superview
        guard alpha > 0 else { bar?.alphaValue = 0; return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = isUp ? 0.2 : 0.8
            bar?.animator().alphaValue = alpha
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        leave()
        return false
    }

    /// Closed by the app itself, with no way out to be seen.
    func windowWillClose(_ notification: Notification) { closeNow() }

    func windowWillEnterFullScreen(_ notification: Notification) {
        passage.isTurning = true
        stage?.world.corner = 0
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        passage.isTurning = false
        if passage.leavesFullScreen { window?.toggleFullScreen(nil) }
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) { left() }

    func windowWillExitFullScreen(_ notification: Notification) { passage.isTurning = true }

    func windowDidExitFullScreen(_ notification: Notification) { left() }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        passage.isTurning = false
        passage.leavesFullScreen = false
    }

    /// Back in a window of its own, where whoever asked it to leave meanwhile is answered.
    private func left() {
        passage.isTurning = false
        stage?.world.corner = Self.corner
        guard passage.leavesFullScreen else { return }
        passage.leavesFullScreen = false
        leave()
    }
}

/// Where ⌘. goes: stopping the agent that is being looked at, which the Chat menu's own Stop Turn must
/// never do from here, since that one answers for a different chat.
@MainActor
final class ColosseumWindow: NSWindow {
    var onStop: (() -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, event.charactersIgnoringModifiers == "." {
            onStop?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
