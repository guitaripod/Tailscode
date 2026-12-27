import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore
import TailscodeMetal

/// The Journal on the Mac: a page for a day or a week of everything the person's agents did, in a
/// window of its own. The lake over it is drawn from the page's own hours, the model in the Mac
/// writes its sentences while they are looked at, and everything counted is there from the first
/// moment and stays there where nobody writes. Words and order are Core's (`JournalBoard`); this
/// window decides only how they look.
@MainActor
final class JournalWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    private enum Item {
        static let span = NSToolbarItem.Identifier("tailscode.journal.span")
        static let share = NSToolbarItem.Identifier("tailscode.journal.share")
    }

    /// What a press asks of the window it was opened from.
    struct Doors {
        var openChat: (JournalBoard.Row) -> Void = { _ in }
        var addServer: () -> Void = {}
    }

    private let desk: JournalDesk
    private var demo: JournalDemo.State?
    private let doors: Doors
    private var span: JournalSpan
    private var reading: JournalReading?
    private var board: JournalBoard?
    private var openChapters: Set<String> = []
    private var openRows: Set<String> = []
    private var reader: Task<Void, Never>?
    private var isShown = false
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []

    private let scroll = NSScrollView()
    private let page = JournalPageView()
    private let stage = JournalStageView()
    private let story = JournalStoryView()
    private let blocks = FillingStack(topDown: true)
    private let rewrite: RowKit.ActionButton
    private var views: [String: any JournalBlockView] = [:]
    private var stageHeight: NSLayoutConstraint?
    private lazy var picker: NSSegmentedControl = {
        let picker = NSSegmentedControl(
            labels: [JournalWords.day, JournalWords.week], trackingMode: .selectOne, target: self, action: #selector(turned))
        picker.setAccessibilityLabel(JournalWords.title)
        return picker
    }()
    private weak var sharing: NSSharingServicePickerToolbarItem?
    private var calendar: NSPopover?

    init(span: JournalSpan = .today(), desk: JournalDesk = .shared, doors: Doors = Doors()) {
        self.span = span
        self.desk = desk
        self.doors = doors
        rewrite = RowKit.ActionButton(title: JournalWords.rewrite) {}
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 860),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = JournalWords.title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 520, height: 420)
        window.collectionBehavior.insert(.fullScreenPrimary)
        MacTheme.Chrome.adopt(window)
        super.init(window: window)
        window.delegate = self
        window.contentView = makeContent()
        let toolbar = NSToolbar(identifier: "TailscodeJournal")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.centeredItemIdentifiers = [Item.span]
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        MacGuide.install(in: window) { .journal }
        window.center()
        window.rememberFrame(as: "TailscodeJournal2")
        wire()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        reader?.cancel()
        for observer in observers { observer.center.removeObserver(observer.token) }
    }

    /// Shows the page, on the day it was left at unless that was another day's today.
    func present(_ state: JournalDemo.State? = nil) {
        if let state {
            demo = state
            span = JournalDemo.reading(state).span
        } else if !isShown, reading?.page?.isLive != true, demo == nil {
            span = span.isWeek ? JournalSpan.today().turned() : .today()
        } else if demo == nil {
            span = span.renewed()
        }
        isShown = true
        picker.selectedSegment = span.isWeek ? 1 : 0
        show(demo.map { JournalDemo.reading($0) } ?? desk.held(span) ?? JournalReading(span: span, phase: .gathering))
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        fit()
        look()
        read()
    }

    func windowWillClose(_ notification: Notification) {
        isShown = false
        reader?.cancel()
        reader = nil
        look()
    }

    func windowDidResize(_ notification: Notification) { fit() }

    private func wire() {
        observe(.default, NSWindow.didChangeOcclusionStateNotification, window) { $0.look() }
        observe(.default, NSView.boundsDidChangeNotification, scroll.contentView) { $0.scrolled() }
        observe(.default, MacTheme.Chrome.didRepaint, nil) { $0.dress() }
        observe(.default, JournalDesk.didChange, nil) { $0.writerChanged() }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, nil) { $0.dress() }
    }

    private func observe(
        _ center: NotificationCenter, _ name: Notification.Name, _ object: Any?, _ body: @escaping @MainActor (JournalWindowController) -> Void
    ) {
        let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainThread.call { if let self { body(self) } }
        }
        observers.append((center, token))
    }

    private func makeContent() -> NSView {
        let clip = RowKit.FlippedClip()
        clip.drawsBackground = false
        scroll.contentView = clip
        scroll.documentView = page
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        clip.postsBoundsChangedNotifications = true
        rewrite.image = JournalLook.symbol("apple.intelligence", size: 12)
        rewrite.imagePosition = .imageLeading
        rewrite.controlSize = .large
        rewrite.isHidden = true
        rewrite.setAction { [weak self] in self?.writeAgain() }
        blocks.spacing = 24
        for part in [stage, story, blocks, rewrite] {
            part.translatesAutoresizingMaskIntoConstraints = false
            page.addSubview(part)
        }
        let column = NSLayoutGuide()
        page.addLayoutGuide(column)
        page.translatesAutoresizingMaskIntoConstraints = false
        let wide = column.widthAnchor.constraint(equalTo: page.widthAnchor, constant: -56)
        wide.priority = .init(490)
        let tall = stage.heightAnchor.constraint(equalToConstant: 400)
        stageHeight = tall
        NSLayoutConstraint.activate([
            page.leadingAnchor.constraint(equalTo: clip.leadingAnchor), page.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            page.topAnchor.constraint(equalTo: clip.topAnchor), page.widthAnchor.constraint(equalTo: clip.widthAnchor),
            stage.topAnchor.constraint(equalTo: page.topAnchor), stage.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: page.trailingAnchor), tall,
            column.centerXAnchor.constraint(equalTo: page.centerXAnchor), wide,
            column.leadingAnchor.constraint(greaterThanOrEqualTo: page.leadingAnchor, constant: 20),
            column.widthAnchor.constraint(lessThanOrEqualToConstant: JournalLook.columnWidth),
            story.topAnchor.constraint(equalTo: stage.bottomAnchor, constant: -30),
            story.leadingAnchor.constraint(equalTo: column.leadingAnchor), story.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            blocks.topAnchor.constraint(equalTo: story.bottomAnchor, constant: 20),
            blocks.leadingAnchor.constraint(equalTo: column.leadingAnchor), blocks.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            rewrite.topAnchor.constraint(equalTo: blocks.bottomAnchor, constant: 16), rewrite.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            rewrite.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -32),
        ])
        story.onStep = { [weak self] step in
            guard let self else { return }
            turn(to: span.stepped(by: step), towards: step)
        }
        story.onPick = { [weak self] source in self?.pickDay(from: source) }
        let ground = RowKit.Ground(frame: .zero)
        ground.fill = MacTheme.Color.windowGround
        scroll.pinned(in: ground)
        return ground
    }

    private func fit() {
        guard let window, let content = window.contentView else { return }
        let bar = max(content.bounds.height - window.contentLayoutRect.maxY, 0)
        let tall = min(max(content.bounds.height * 0.5, 280), 520).rounded()
        if stageHeight?.constant != tall { stageHeight?.constant = tall }
        if stage.barHeight != bar { stage.barHeight = bar }
        scroll.scrollerInsets = NSEdgeInsets(top: bar, left: 0, bottom: 0, right: 0)
    }

    /// The lake draws while somebody can see it, and not a moment longer.
    private func look() {
        guard let window else { return }
        let isSeen = isShown && window.occlusionState.contains(.visible) && !window.isMiniaturized
        stage.isUnseen = !isSeen || scroll.contentView.bounds.minY > stage.bounds.height
        guard isSeen, reader == nil, demo == nil else { return }
        let next = span.renewed()
        if next != span {
            span = next
            open(next)
        } else if needsReading {
            read()
        }
    }

    private func scrolled() {
        stage.follow(offset: scroll.contentView.bounds.minY)
        let isGone = scroll.contentView.bounds.minY > stage.bounds.height
        if isGone != stage.isUnseen { look() }
    }

    private func dress() {
        (window?.contentView as? RowKit.Ground)?.fill = MacTheme.Color.windowGround
        stage.dress()
        story.dress()
        views.values.forEach { $0.dress() }
    }
}

extension JournalWindowController {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Item.span, .flexibleSpace, Item.share]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case Item.span:
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            item.label = JournalWords.title
            picker.selectedSegment = span.isWeek ? 1 : 0
            item.view = picker
            return item
        case Item.share:
            let item = NSSharingServicePickerToolbarItem(itemIdentifier: itemIdentifier)
            item.delegate = self
            item.label = JournalWords.share
            item.toolTip = JournalWords.share
            sharing = item
            return item
        default: return nil
        }
    }

    @objc private func turned(_ sender: Any?) {
        guard (picker.selectedSegment == 1) != span.isWeek else { return }
        turn(to: span.turned(), towards: 0)
    }
}

extension JournalWindowController: NSSharingServicePickerToolbarItemDelegate {
    func items(for pickerToolbarItem: NSSharingServicePickerToolbarItem) -> [Any] {
        reading.map { [JournalWords.plain($0)] } ?? []
    }
}

extension JournalWindowController {
    /// Whether the page would gain by being read again: it is not whole, or the day goes on.
    private var needsReading: Bool {
        guard let reading else { return true }
        return reading.phase != .written || reading.page?.isLive == true
    }

    private func read(anew: Bool = false) {
        if let demo {
            guard demo == .writing else { return }
            return follow(JournalDemo.desk(), sources: [])
        }
        follow(desk, sources: ShippedSearch.Source.fleet(), anew: anew)
    }

    private func follow(_ desk: JournalDesk, sources: [ShippedSearch.Source], anew: Bool = false) {
        reader?.cancel()
        let span = span
        reader = Task { [weak self] in
            for await next in desk.read(span, sources: sources, anew: anew) {
                guard let self, !Task.isCancelled else { return }
                await take(next)
            }
            guard let self, !Task.isCancelled else { return }
            reader = nil
        }
    }

    /// Lays a reading out, and draws its land, away from the interface's thread. A model hands over a word at a time,
    /// and a page is drawn no more often than an eye can tell: what comes between is let go of.
    private func take(_ next: JournalReading) async {
        let open = openChapters, device = NeuralGistDeviceWords.thisMac
        let page = stage.holds(next) ? nil : next.page
        let (board, land) = await Task.detached(priority: .userInitiated) {
            (JournalBoard(next, open: open, device: device), page.map(JournalLake.init))
        }.value
        guard !Task.isCancelled, next.span == span else { return }
        show(next, board, land)
        try? await Task.sleep(for: .milliseconds(40))
    }

    private func show(_ next: JournalReading) { show(next, JournalBoard(next, open: openChapters, device: NeuralGistDeviceWords.thisMac)) }

    private func show(_ next: JournalReading, _ board: JournalBoard, _ land: JournalLake? = nil) {
        let was = reading
        reading = next
        stage.show(next, drawn: land)
        if let was, was.span == next.span, was.telling != next.telling, next.phase == .writing { stage.stroke() }
        guard board != self.board else { return }
        self.board = board
        story.show(board)
        lay(board.blocks)
        rewrite.isHidden = !board.canRewrite
        sharing?.isEnabled = board.canShare
        if was?.phase == .writing, next.phase == .written, let words = next.telling?.headline, let window {
            NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: words])
        }
    }

    private func lay(_ next: [JournalBoard.Block]) {
        let ids = Set(next.map(\.id))
        for (id, view) in views where !ids.contains(id) {
            view.removeFromSuperview()
            views[id] = nil
        }
        for (index, block) in next.enumerated() {
            let isNew = views[block.id] == nil
            let view = views[block.id] ?? make(block)
            view.show(block)
            views[block.id] = view
            let stands = blocks.arrangedSubviews.indices.contains(index) ? blocks.arrangedSubviews[index] : nil
            if stands !== view { blocks.insertArrangedSubview(view, at: index) }
            if isNew { enter(view) }
        }
    }

    private func enter(_ view: NSView) {
        guard isShown, board != nil, window?.isVisible == true, !JournalLook.isStill else { return }
        view.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.5
            view.animator().alphaValue = 1
        }
    }

    private func make(_ block: JournalBoard.Block) -> any JournalBlockView {
        switch block {
        case .names:
            let view = JournalNamesView()
            view.onPick = { [weak self] in self?.reveal($0) }
            return view
        case .notice:
            let view = JournalNoticeView()
            view.onAct = { [weak self] in self?.act($0) }
            return view
        case .figures: return JournalFiguresView()
        case .days:
            let view = JournalDaysView()
            view.onOpen = { [weak self] in self?.turn(to: $0, towards: 1) }
            return view
        case .projects:
            let view = JournalProjectsView()
            view.onOpen = { [weak self] in self?.openProject($0) }
            view.onMore = { [weak self] in self?.toggleChapter($0) }
            return view
        case .waiting, .chapter, .talks:
            let view = JournalChapterView()
            view.isRowOpen = { [weak self] in self?.openRows.contains($0) == true }
            view.onOpen = { [weak self] row in
                guard let self, demo == nil else { return }
                doors.openChat(row)
            }
            view.onToggle = { [weak self] in self?.toggle($0) }
            view.onMore = { [weak self] in self?.toggleChapter($0) }
            return view
        case .foot: return JournalFootView()
        case .awaited: return JournalAwaitedView()
        }
    }
}

extension JournalWindowController {
    /// Goes to another page: the words leave, and the land under the sky becomes the other day's.
    private func turn(to next: JournalSpan, towards step: Int) {
        guard next != span, next.isWithinReach() else { return }
        reader?.cancel()
        reader = nil
        span = next
        openChapters = []
        openRows = []
        picker.selectedSegment = next.isWeek ? 1 : 0
        let parts = [story, blocks, rewrite]
        guard !JournalLook.isStill else { return open(next) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            for part in parts { part.animator().alphaValue = 0 }
        } completionHandler: { [weak self] in
            MainThread.call {
                guard let self, self.span == next else { return }
                self.open(next)
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.32
                    for part in parts { part.animator().alphaValue = 1 }
                }
            }
        }
    }

    private func open(_ next: JournalSpan) {
        blocks.arrangedSubviews.forEach { $0.removeFromSuperview() }
        views = [:]
        board = nil
        if demo != nil { demo = next.isWeek ? .week : .written }
        show(demo.map { JournalDemo.reading($0) } ?? desk.held(next) ?? JournalReading(span: next, phase: .gathering))
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        read()
    }

    private func pickDay(from source: NSView) {
        let picker = NSDatePicker()
        picker.datePickerStyle = .clockAndCalendar
        picker.datePickerElements = .yearMonthDay
        picker.calendar = .journal
        picker.maxDate = Date()
        picker.minDate = Calendar.journal.date(byAdding: .day, value: -JournalSpan.reach, to: Date())
        picker.dateValue = span.first.start(in: .journal)
        picker.target = self
        picker.action = #selector(picked)
        let host = NSViewController()
        host.view = NSView()
        picker.pinned(in: host.view, inset: 14)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = host
        popover.show(relativeTo: source.bounds, of: source, preferredEdge: .maxY)
        calendar = popover
    }

    @objc private func picked(_ sender: NSDatePicker) {
        let day = ChatDay(sender.dateValue, calendar: .journal)
        calendar?.close()
        calendar = nil
        let next: JournalSpan = span.isWeek ? .week(of: day) : .day(day)
        turn(to: next, towards: next.first < span.first ? -1 : 1)
    }

    private func toggle(_ row: JournalBoard.Row) {
        if openRows.remove(row.id) == nil { openRows.insert(row.id) }
        redraw()
    }

    private func toggleChapter(_ id: String) {
        if openChapters.remove(id) == nil { openChapters.insert(id) }
        redraw()
    }

    /// A project out of the card of the small ones becomes a chapter over it, and comes to where
    /// it is read.
    private func openProject(_ id: String) {
        toggleChapter(id)
        page.layoutSubtreeIfNeeded()
        if let chapter = views["chapter/" + id] { scroll(to: chapter) }
    }

    private func scroll(to part: NSView) {
        let place = part.convert(part.bounds, to: page)
        let most = max(page.bounds.height - scroll.contentView.bounds.height, 0)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = JournalLook.isStill ? 0 : 0.45
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            scroll.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: min(max(place.minY - 90, 0), most)))
        }
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func redraw() {
        guard let reading else { return }
        board = nil
        show(reading)
    }

    /// Goes to the first chat a name is about.
    private func reveal(_ name: String) {
        let words = name.lowercased()
        let rows = blocks.arrangedSubviews.compactMap { $0 as? JournalChapterView }.flatMap(\.rows)
        guard
            let found = rows.first(where: { $0.row?.title.lowercased().contains(words) == true })
                ?? rows.first(where: { $0.row?.words.text.lowercased().contains(words) == true })
        else { return }
        scroll(to: found)
        found.beckon()
    }

    private func writeAgain() {
        read(anew: true)
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func act(_ act: JournalBoard.Notice.Act) {
        switch act {
        case .retry: read()
        case .turn(let there): turn(to: there, towards: -1)
        case .addServer: doors.addServer()
        case .openSettings:
            if let url = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") { NSWorkspace.shared.open(url) }
        }
    }

    /// The model may write after it might not: a page that was left without its words goes on.
    private func writerChanged() {
        guard isShown, demo == nil, case .plain = reading?.phase, desk.silence == nil else { return }
        read()
    }

    /// Everything a graphics card draws, drawn once more where a photograph of the window finds it.
    func sitForPicture(scale: CGFloat) {
        window?.layoutIfNeeded()
        fit()
        stage.sitForPicture(scale: scale)
    }
}

/// The page itself, from the top down.
private final class JournalPageView: NSView {
    override var isFlipped: Bool { true }
}
