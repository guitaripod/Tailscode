import AppKit
import CodingAgentKit
import CodingAgentKitApple
import MidgarCore
import TailscodeCore
import UserNotifications

/// The settings window: every knob the Mac app has, live — nothing here needs an OK, because the
/// only honest way to pick a behavior is to watch it change. The keys are the same
/// `tailscode.*` defaults the Linux desktop and the phone read, so a preference is a fact about
/// the person, not about the toolkit. The theme is the one preference whose result is the window
/// you are picking it in; type size is the other, so it is shown with a preview of the lines it
/// moves, and ⌘± zooms the whole window on top of it.
@MainActor
final class PreferencesWindow: NSWindowController, NSWindowDelegate {
    let onComposerChanged: @MainActor () -> Void
    let onTranscriptChanged: @MainActor () -> Void
    let onReloadShortcuts: @MainActor () -> Void
    let linesLabel = NSTextField(labelWithString: "")
    let windowLabel = NSTextField(labelWithString: "")
    let hapticLabel = NSTextField(labelWithString: "")
    let summonButton = NSButton(title: "", target: nil, action: nil)
    let summonState = NSTextField(wrappingLabelWithString: "")
    weak var loginItemSwitch: NSSwitch?
    weak var loginItemButton: NSButton?
    let agentState = NSTextField(wrappingLabelWithString: "")
    var summonRecorder: Any?
    let shortcutNote = NSTextField(wrappingLabelWithString: "")
    let shortcutResetDetail = NSTextField(wrappingLabelWithString: "")
    let shortcutResetButton = NSButton(title: "", target: nil, action: nil)
    weak var shortcutList: ShortcutListView?
    weak var capsSwitch: NSSwitch?
    var captureSheet: ShortcutCaptureSheet?
    var hapticStop = -1
    /// What Settings asks the window it belongs to, because the servers, the updates, the pro
    /// unlock, the cheatsheet and the panes are the window's own and Settings only points at them.
    struct Actions {
        var serversPane: @MainActor () -> NSView? = { nil }
        var openUpdates: @MainActor () -> Void = {}
        var openPro: @MainActor () -> Void = {}
        var showCheatsheet: @MainActor () -> Void = {}
        var isSidebarShown: @MainActor () -> Bool = { true }
        var setSidebarShown: @MainActor (Bool) -> Void = { _ in }
        var isTerminalShown: @MainActor () -> Bool = { false }
        var setTerminalShown: @MainActor (Bool) -> Void = { _ in }
        var manageViews: @MainActor () -> Void = {}
    }

    var actions = Actions()
    let permissionState = NSTextField(wrappingLabelWithString: "")
    let noticeSummary = NSTextField(wrappingLabelWithString: "")
    let deskState = NSTextField(wrappingLabelWithString: "")
    let mutedChats = NSStackView()
    let permissionButton = NSButton(title: "", target: nil, action: nil)
    let cacheState = NSTextField(wrappingLabelWithString: "")
    let cacheButton = NSButton(title: "", target: nil, action: nil)
    weak var typeSection: TypeSettingsView?
    weak var chatListSection: NSStackView?
    private var shell: SettingsShell?
    /// The row or section a picture is of, by the words on it, so a page taller than the screen can
    /// be photographed anywhere: `--open "preferences:conversation:Transcript"`.
    var picturedRow: String?
    /// The page being drawn, so its sections are remembered folded under its own name.
    var buildingPane: String?
    let watchAccounts = NSStackView()
    let deepseekRow = NSStackView()
    let ollamaRow = NSStackView()
    /// The block the accounts notification calls. A block observer is held by the notification
    /// centre rather than by this window, so it outlives the window unless it is handed back —
    /// `nonisolated(unsafe)` because `deinit` is the one place that must reach it and `deinit` is
    /// not on the main actor.
    private nonisolated(unsafe) var accountsWatch: (any NSObjectProtocol)?
    private nonisolated(unsafe) var summonWatch: (any NSObjectProtocol)?
    private nonisolated(unsafe) var agentWatch: (any NSObjectProtocol)?
    private nonisolated(unsafe) var noticeWatch: (any NSObjectProtocol)?
    private nonisolated(unsafe) var deskWatch: (any NSObjectProtocol)?
    private nonisolated(unsafe) var chatListWatch: (any NSObjectProtocol)?

    init(
        onComposerChanged: @escaping @MainActor () -> Void,
        onTranscriptChanged: @escaping @MainActor () -> Void,
        onReloadShortcuts: @escaping @MainActor () -> Void
    ) {
        self.onComposerChanged = onComposerChanged
        self.onTranscriptChanged = onTranscriptChanged
        self.onReloadShortcuts = onReloadShortcuts
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.openSize.width, height: Self.openSize.height),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = Localized.text("Settings")
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.toolbar = SettingsShell.makeToolbar()
        window.contentMinSize = NSSize(width: 700, height: 440)
        super.init(window: window)
        window.delegate = self
        window.center()
        window.setFrameAutosaveName(Self.frameName)
        MacGuide.install(in: window) { [weak self] in
            self.flatMap { Pane.allCases.indices.contains($0.shownPage) ? Pane.allCases[$0.shownPage].area : nil }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(repaint), name: MacTheme.Chrome.didRepaint, object: nil)
        #if !TAILSCODE_MAS
            accountsWatch = NotificationCenter.default.addObserver(
                forName: MediaAccounts.didChange, object: nil, queue: .main
            ) { [weak self] _ in
                MainThread.call { self?.renderWatchAccounts() }
            }
        #endif
        summonWatch = NotificationCenter.default.addObserver(
            forName: MacSummon.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainThread.call { self?.renderSummon() }
        }
        agentWatch = NotificationCenter.default.addObserver(
            forName: MacAgent.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainThread.call { self?.renderSummon() }
        }
        noticeWatch = NotificationCenter.default.addObserver(
            forName: NoticeRulesKeys.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainThread.call { self?.renderNotices() }
        }
        deskWatch = NotificationCenter.default.addObserver(
            forName: DeskBeat.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainThread.call { self?.renderDeskState() }
        }
        chatListWatch = NotificationCenter.default.addObserver(
            forName: ChatListSettingsStore.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainThread.call {
                guard let self, let section = self.chatListSection else { return }
                self.fillChatList(section)
            }
        }
    }

    deinit {
        if let accountsWatch { NotificationCenter.default.removeObserver(accountsWatch) }
        if let summonWatch { NotificationCenter.default.removeObserver(summonWatch) }
        if let agentWatch { NotificationCenter.default.removeObserver(agentWatch) }
        if let noticeWatch { NotificationCenter.default.removeObserver(noticeWatch) }
        if let deskWatch { NotificationCenter.default.removeObserver(deskWatch) }
        if let chatListWatch { NotificationCenter.default.removeObserver(chatListWatch) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        MidgarSignals.noteScreen("settings")
    }

    /// The size the window opens at the first time: the list of pages, a page at the width a line reads
    /// well at, and tall enough that every page is in the list and most are read without scrolling.
    static let openSize = NSSize(width: 900, height: 680)

    private static let frameName = "TailscodeSettingsList1"

    /// Every row reads its value from a store as it is built, and this window is kept for the life
    /// of the app — so the pages are made at each presentation rather than once. A demo world
    /// left, a type scale stepped, a default written from somewhere else: all of it is true again
    /// the next time the window is opened. The page that was open stays open.
    func present(selecting pane: Int? = nil) {
        install(selecting: pane)
        window?.makeKeyAndOrderFront(nil)
    }

    /// The page a name stands for — `servers`, `appearance`, `icons`, `power`, `conversation`, `ironwit`,
    /// `notifications`, `accounts`, `keyboard`, `clean`, `yourModel` or `advanced` — for a launch argument that wants to look at one,
    /// `sounds` still opening the page those moved to.
    static func page(named name: String) -> Int? {
        let name = name == "sounds" ? "power" : name
        return Pane.allCases.firstIndex { String(describing: $0) == name }
    }

    /// Switches the open window to a page the way a click in the list does, for a check that
    /// wants to see what a person sees after the first click rather than at presentation.
    func select(pageNamed name: String) {
        guard let index = Self.page(named: name) else { return }
        shell?.select(index)
    }

    /// Which page is open.
    var shownPage: Int { shell?.selected ?? 0 }

    /// Goes to the page beside the open one. False at either end.
    func step(by step: Int) -> Bool {
        let next = shownPage + step
        guard let shell, Pane.allCases.indices.contains(next) else { return false }
        shell.select(next)
        return true
    }

    /// Opens on the type controls, for a menu item that is about nothing else: they are a section
    /// of the Appearance page, below the theme, and the one thing wanted would otherwise be a
    /// page and a scroll away.
    func presentTypeSize() {
        present(selecting: Pane.allCases.firstIndex(of: .appearance))
        window?.contentView?.layoutSubtreeIfNeeded()
        guard let typeSection else { return }
        typeSection.scrollToVisible(typeSection.bounds)
    }

    /// Puts ``picturedRow`` at the top of the open page once the window has its final size, since
    /// a page flows its sections again at each width.
    func sitForPicture() {
        if let picturedRow { bring(rowSaying: picturedRow) }
    }

    /// Scrolls the open page until the row with these words is at its top.
    func bring(rowSaying words: String) {
        guard let content = window?.contentView else { return }
        content.layoutSubtreeIfNeeded()
        guard let label = Self.label(saying: words, in: content),
            let page = label.enclosingScrollView?.documentView
        else { return }
        let row = label.convert(label.bounds, to: page)
        page.scroll(NSPoint(x: 0, y: page.isFlipped ? row.minY : row.maxY))
        content.layoutSubtreeIfNeeded()
    }

    private static func label(saying words: String, in view: NSView) -> NSTextField? {
        if let label = view as? NSTextField, label.stringValue == words { return label }
        return view.subviews.lazy.compactMap { Self.label(saying: words, in: $0) }.first
    }

    /// Puts freshly made pages in the window without moving the window: replacing a window's
    /// content controller resizes it to the controller's own size, which would undo whatever
    /// shape the person gave Settings.
    func install(selecting pane: Int?) {
        guard let window else { return }
        let frame = window.frame
        let wasShown = window.isVisible
        let controller = makeShell(selecting: pane ?? shell?.selected ?? 0)
        shell = controller
        window.contentViewController = controller
        controller.nameWindow()
        if wasShown {
            window.setFrame(frame, display: true)
        } else if !window.setFrameUsingName(Self.frameName) {
            window.setContentSize(Self.openSize)
            window.center()
        }
    }

    /// The theme is the second axis, and it is the one AppKit has no trait for: a colour already
    /// handed out keeps answering for the theme it was made under, so the window the theme is
    /// picked in has to redraw itself along with the rest of the app. The rebuild waits a turn
    /// because the control that asked for it is inside what is being replaced.
    @objc private func repaint() {
        DispatchQueue.main.async { [weak self] in
            MainThread.call {
                guard let self, let window = self.window, window.isVisible else { return }
                self.install(selecting: nil)
            }
        }
    }

    /// A recorder left running would keep swallowing every keystroke in the app after the window
    /// that started it is gone.
    func windowWillClose(_ notification: Notification) {
        stopRecordingSummon()
        captureSheet?.stopHearing()
    }

    /// The monitor is application-wide and answers every press with nothing, so a recorder still
    /// armed when the keyboard moves on would eat what is typed into the composer next door.
    /// Recording is a state of this window, and it ends with the window's turn at the keyboard.
    func windowDidResignKey(_ notification: Notification) {
        stopRecordingSummon()
    }

    var defaults: UserDefaults { .standard }

    var sendOnReturn: Bool {
        defaults.object(forKey: "tailscode.sendOnReturn") as? Bool ?? true
    }

    var vimComposer: Bool {
        defaults.bool(forKey: "tailscode.vimComposer")
    }

    var composerLines: Int {
        let stored = defaults.integer(forKey: "tailscode.composerLines")
        return stored == 0 ? 12 : min(20, max(1, stored))
    }

    var compactTools: Bool {
        if defaults.object(forKey: "tailscode.compactTools") == nil { return true }
        return defaults.bool(forKey: "tailscode.compactTools")
    }

    var transcriptWindow: Int {
        let stored = defaults.integer(forKey: "tailscode.transcriptWindow")
        return stored == 0 ? 400 : min(5000, max(50, stored))
    }

    /// The pop-up's own order: the two places first, then the platform's own answer at the head of
    /// the rest. "System" is not a theme, it is the choice to have none, and on a Mac whose
    /// materials Apple drew that is a real answer.
    static var themeIDs: [String] {
        ThemeShelf.places.themes.map(\.id) + [ThemeSelection.systemID]
            + ThemeShelf.palettes.themes.map(\.id)
    }
}
