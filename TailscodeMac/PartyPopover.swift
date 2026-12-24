import AppKit
import CodingAgentKit
import TailscodeCore

/// What the party's panel reads each time it draws: the place it was opened from, as Core reads
/// it, and whether a turn is running there. The owner answers from the chat or the aim it stands
/// in, so the panel never knows which server or conversation that is.
@MainActor
struct PartyPanelModel {
    var inputs: () -> PartyInputs
    var isRunning: () -> Bool = { false }
    /// Whether there is a conversation to bring along when a pick lands on another server.
    var carriesChat = true
}

/// What a press on the panel asks of its owner. The panel has closed itself before any of them
/// is called, except the level, which is set with the party still open.
@MainActor
struct PartyPanelActions {
    var take: (PartyCard) -> Void
    var pick: (ModelPick) -> Void
    /// A new chat on the pick's server, running it, with nothing carried. Nil where the surface
    /// has no chats to open.
    var fresh: ((ModelPick) -> Void)?
    /// The level of the place in hand, set from the bar's ladder. Nil is the server deciding.
    var setEffort: (String?) -> Void
    /// The full list: aimed at one slot when a slot is being filled, at the place in hand
    /// otherwise.
    var browse: (Int?) -> Void
    /// Which full list Browse all models would open now, said when that changes, so the owner has
    /// it ready before it is asked for.
    var foresee: (Int?) -> Void = { _ in }
}

final class PartyFlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// What the model pill opens, and the whole of choosing a model for most days.
///
/// One field over everything: typing finds any model on any server, listed once, on the route
/// this person actually uses. Under it, what the chat runs now with its levels as a ladder; the
/// six they carry; and what they reached for lately. A card is taken with a press and changed
/// from its own menu, with no mode between the two. Everything it says is Core's reading
/// (`PartyInputs`, `PartySwitcher`); this places it by frame from the measures of the words in
/// it, because a card is as tall as the longest name needs and no label may be cut to keep the
/// grid tidy. A change to the party made anywhere redraws it.
@MainActor
final class PartyPanelView: NSView {
    /// What the six cards are for at this moment.
    enum Mode: Equatable {
        case party
        /// A model is being chosen for one slot, from the list.
        case fill(Int)
        /// Six are held and one more was offered: a press on a card says which makes room.
        case room(ModelPreset, home: String?, title: String)
    }

    private(set) var mode: Mode
    let model: PartyPanelModel
    let actions: PartyPanelActions
    var onClose: (() -> Void)?
    var onResize: ((NSSize) -> Void)?

    let search = NSSearchField()
    let nowBar = PartyNowBar()
    let banner = PartyBannerView()
    let news = PartyNewsView()
    private var newsObserver: NSObjectProtocol?
    private var looksObserver: NSObjectProtocol?
    let grid = PartyFlippedView()
    private let recentHead = NSTextField(labelWithString: "")
    private(set) var recentRows: [PartyRowView] = []
    private let scroll = NSScrollView()
    private let list = PartyFlippedView()
    private enum ListItem {
        case head(NSTextField)
        case row(PartyRowView)
    }
    private var listItems: [ListItem] = []
    private(set) var rowViews: [PartyRowView] = []
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private let rule = NSView()
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let browseButton = NSButton()
    private let browseKey = KeycapView([.cap("⌘K", .plain)])
    private(set) var cardViews: [PartyCardView] = []
    private(set) var cards: [PartyCard] = []
    private(set) var inputs: PartyInputs
    private var built: PartySwitcher?
    /// What was typed, kept apart from the search it feeds so a reading of the six never has to
    /// build one to know that nobody is searching.
    private var query = ""
    /// Counts the readings, so a search built off the main thread for an old one is dropped.
    private var reading = 0
    private var recents: [PartyRecent] = []
    private var rowHeight: CGFloat = PartyMetrics.baseHeight
    private var note: String?
    private var noteGeneration = 0
    private(set) var settingSearch = false
    var dragged: PartyCardView?
    var dragGrab = NSPoint.zero
    var dropTarget: PartyCardView?
    private var observer: NSObjectProtocol?

    /// What the panel was last drawn from. A refresh that would draw the same party is dropped
    /// before any word is measured: a streaming turn asks for one per token.
    private struct Drawn: Equatable {
        var cards: [PartyCard]
        var sources: [String]
        var model: ModelSelection?
        var effort: String?
        var running: Bool
        var mode: Mode
    }
    private var drawn: Drawn?
    private var reportedSize = NSSize.zero

    init(mode: Mode = .party, model: PartyPanelModel, actions: PartyPanelActions) {
        self.mode = mode
        self.model = model
        self.actions = actions
        inputs = model.inputs()
        super.init(frame: .zero)
        keepsTab()
        build()
        observer = NotificationCenter.default.addObserver(
            forName: ModelParty.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.partyChanged() }
        }
        looksObserver = NotificationCenter.default.addObserver(
            forName: MarkLookStore.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        newsObserver = NotificationCenter.default.addObserver(
            forName: ModelNews.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.newsChanged() }
        }
        reload()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let newsObserver { NotificationCenter.default.removeObserver(newsObserver) }
        if let looksObserver { NotificationCenter.default.removeObserver(looksObserver) }
    }

    override var isFlipped: Bool { true }

    /// The panel is on screen: its news has been seen, and the catalogs it reads are brought up to
    /// date behind it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !isResting else { return }
        ModelNews.markSeen()
        let servers = ServerDirectory.shared.servers.compactMap { profile in
            ServerDirectory.shared.backend(for: profile).map { (profileID: profile.id, backend: $0) }
        }
        Task { await ModelCatalogFollow.catchUp(servers) }
    }

    /// Kept for its next opening, a panel reads nothing until it is made ready or opened again.
    var isResting = false

    private func partyChanged() {
        guard !isResting else { return }
        reload()
    }

    private func newsChanged() {
        guard !isResting else { return }
        showNews()
    }

    /// Puts the panel back to how a party opens: the six, nothing typed, nothing said, the list at
    /// its top. What it was built from stays, so the next opening draws only what has changed.
    func rest() {
        isResting = true
        note = nil
        noteGeneration += 1
        dropTarget = nil
        guard mode != .party || !query.isEmpty else { return }
        leaveMode()
    }

    /// Reads everything again and lays it out at its own size, on screen or off it.
    func standBy() {
        refresh()
        setFrameSize(preferredSize)
        layoutSubtreeIfNeeded()
    }

    private var purpose: PartySwitcher.Purpose {
        if case .fill(let slot) = mode { return .fill(slot) }
        return .take
    }

    /// The search over every model on every server. Indexing them is most of what a reading of the
    /// party costs and the six cards need none of it, so it is built off the main thread while
    /// they are up (`warmSwitcher`), and here only for a letter that was faster.
    var switcher: PartySwitcher {
        get {
            if let built { return built }
            var made = inputs.switcher(purpose, carriesChat: model.carriesChat)
            made.search(query)
            built = made
            return made
        }
        set { built = newValue }
    }

    /// The search again, from the reading just taken: now where its list is on screen, with the
    /// cursor where it was, and off the main thread where it is not.
    private func renewSwitcher() {
        let cursor = built?.cursor
        built = nil
        reading += 1
        guard showsResults else { return warmSwitcher() }
        if let cursor { switcher.focus(cursor) }
    }

    private func warmSwitcher() {
        let inputs = inputs
        let purpose = purpose
        let carriesChat = model.carriesChat
        let reading = reading
        Task { [weak self] in
            let made = await Task.detached(priority: .userInitiated) {
                inputs.switcher(purpose, carriesChat: carriesChat)
            }.value
            guard let self, self.reading == reading, self.built == nil else { return }
            var ready = made
            ready.aim(at: self.purpose)
            ready.search(self.query)
            self.built = ready
        }
    }

    private func build() {
        search.font = .systemFont(ofSize: 14 * PartyMetrics.scale)
        search.controlSize = .large
        search.placeholderString = Localized.text("Search every model on every server")
        search.sendsSearchStringImmediately = true
        search.sendsWholeSearchString = false
        search.focusRingType = .none
        search.delegate = self
        search.setAccessibilityLabel(Localized.text("Search models"))
        nowBar.onLevel = { [weak self] level in
            guard let self else { return }
            self.actions.setEffort(level)
            self.refresh()
        }
        banner.onCancel = { [weak self] in self?.leaveMode() }
        news.onPress = { [weak self] line, action in self?.pressNews(line, action) }
        recentHead.font = PartyMetrics.headFont
        recentHead.textColor = MacTheme.Color.tertiaryLabel
        recentHead.stringValue = Localized.text("Recent").uppercased()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = list
        emptyLabel.isSelectable = false
        emptyLabel.font = .systemFont(ofSize: 13 * PartyMetrics.scale)
        emptyLabel.textColor = MacTheme.Color.secondaryLabel
        list.addSubview(emptyLabel)
        rule.wantsLayer = true
        hint.isSelectable = false
        hint.font = hintFont
        hint.textColor = MacTheme.Color.secondaryLabel
        hint.maximumNumberOfLines = 3
        browseButton.isBordered = false
        browseButton.target = self
        browseButton.action = #selector(browseAll)
        browseButton.keyEquivalent = "k"
        browseButton.keyEquivalentModifierMask = .command
        browseButton.writesItsKey()
        browseButton.attributedTitle = NSAttributedString(
            string: Localized.text("Browse all models"),
            attributes: [
                .font: NSFont.systemFont(ofSize: 12.5 * PartyMetrics.scale, weight: .medium),
                .foregroundColor: MacTheme.Color.accent,
            ])
        for view in [
            search, nowBar, banner, news, grid, recentHead, scroll, rule, hint, browseButton, browseKey,
        ] as [NSView] {
            addSubview(view)
        }
        for slot in 0..<ModelParty.size {
            let view = PartyCardView(card: .hollow(slot))
            view.onPress = { [weak self] card in self?.press(card.card.slot) }
            view.onRename = { [weak self] card, name in self?.rename(card, to: name) }
            view.onDrag = { [weak self] card, step in self?.drag(card, step) }
            view.onKey = { [weak self] card, event in self?.key(card, event) ?? false }
            view.onMenu = { [weak self] card in self?.menu(for: card.card) }
            grid.addSubview(view)
            cardViews.append(view)
        }
    }

    private static var searchHeight: CGFloat { 30 * PartyMetrics.scale }
    private static var headGap: CGFloat { 10 * PartyMetrics.scale }
    private static var sectionHeight: CGFloat {
        PartyMetrics.lineHeight(PartyMetrics.headFont) + 4 * PartyMetrics.scale
    }
    private var contentWidth: CGFloat { PartyMetrics.width - 2 * PartyMetrics.inset }

    private var headHeight: CGFloat {
        max(nowBar.height(at: contentWidth), banner.height(at: contentWidth))
    }

    private func gridHeight() -> CGFloat { 2 * rowHeight + PartyMetrics.gap }

    /// The news strip and the gap under it, or nothing when there is no news.
    private var newsBlock: CGFloat {
        news.lines.isEmpty ? 0 : news.height(at: contentWidth) + Self.headGap
    }

    private func recentsHeight() -> CGFloat {
        guard !recentRows.isEmpty else { return 0 }
        let rows = recentRows.reduce(CGFloat(0)) { $0 + $1.height(at: contentWidth) + 1 }
        return Self.headGap + Self.sectionHeight + rows
    }

    private var hintFont: NSFont { .systemFont(ofSize: 11.5 * PartyMetrics.scale) }

    /// The foot is two lines tall whatever it says, so the surface keeps its size while the hint
    /// changes under a search, and a third line is given only to a sentence that needs one.
    private func hintHeight() -> CGFloat {
        let width = contentWidth - browseWidth() - 16 * PartyMetrics.scale
        return max(
            2 * PartyMetrics.lineHeight(hintFont),
            PartyMetrics.height(of: hint.stringValue, font: hintFont, width: width, maxLines: 3))
    }

    private func browseWidth() -> CGFloat {
        ceil(browseButton.intrinsicContentSize.width) + 6 * PartyMetrics.scale
            + browseKey.intrinsicContentSize.width
    }

    /// The panel's size for what it holds now. The list a search fills takes the place of the
    /// six and the recents and no more, so typing never changes the size of the surface.
    var preferredSize: NSSize {
        let inset = PartyMetrics.inset
        let total =
            inset + Self.searchHeight + Self.headGap + headHeight + Self.headGap + newsBlock + gridHeight()
            + recentsHeight() + Self.headGap + 1 + 8 * PartyMetrics.scale + hintHeight()
            + 10 * PartyMetrics.scale
        return NSSize(width: PartyMetrics.width, height: ceil(total))
    }

    var showsResults: Bool {
        if case .fill = mode { return true }
        return !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var isAsking: Bool {
        if case .room = mode { return true }
        return false
    }

    /// Reads the place again and redraws what changed.
    func reload() {
        let fresh = model.inputs()
        let freshCards = fresh.cards
        let signature = Drawn(
            cards: freshCards,
            sources: fresh.sources.map {
                "\($0.profileID)|\($0.models.count)|\($0.isCurrent)|\(String(describing: $0.isReachable))"
            },
            model: fresh.model, effort: fresh.effort, running: model.isRunning(), mode: mode)
        guard signature != drawn else { return }
        drawn = signature
        let latest = fresh.recents
        let searchHolds =
            built != nil && cards == freshCards && recents == latest && inputs.reads(as: fresh)
        inputs = fresh
        cards = freshCards
        rowHeight = max(
            PartyMetrics.baseHeight, cards.map { PartyMetrics.measure($0).height }.max() ?? 0)
        for (view, card) in zip(cardViews, cards) {
            view.apply(card, asking: isAsking)
            view.setBreathing(signature.running)
        }
        nowBar.show(fresh.now)
        news.show(fresh.news())
        showRecents(latest)
        if !searchHolds { renewSwitcher() }
        showBanner()
        showResults()
        showHint()
        needsLayout = true
        report()
    }

    /// Redraws even where the reading is the one already drawn, after a change the reading does
    /// not carry.
    func refresh() {
        drawn = nil
        reload()
    }

    private func report() {
        let size = preferredSize
        guard size != reportedSize else { return }
        reportedSize = size
        onResize?(size)
    }

    private func showBanner() {
        switch mode {
        case .party:
            banner.isHidden = true
            nowBar.isHidden = nowBar.now == nil
        case .fill(let slot):
            banner.show(Localized.text("Pick a model for slot %d", slot + 1))
            banner.isHidden = false
            nowBar.isHidden = true
        case .room(_, _, let title):
            banner.show(Localized.text("Which slot makes room for %@?", title))
            banner.isHidden = false
            nowBar.isHidden = true
        }
        standRecentsBack()
    }

    /// While the six are being asked which of them makes room, the models under them are not an
    /// answer: they dim and stop taking presses, so a stray click cannot switch the chat instead.
    private func standRecentsBack() {
        let dimmed = isAsking
        recentHead.alphaValue = dimmed ? 0.4 : 1
        recentRows.forEach { $0.alphaValue = dimmed ? 0.4 : 1 }
    }

    private static func content(of recent: PartyRecent) -> PartyRowView.Content {
        PartyRowView.Content(
            badge: nil, chip: recent.chip, title: recent.title, place: recent.place, others: nil,
            level: recent.level,
            spoken: recent.title + ", " + Localized.text("on %@", recent.server))
    }

    /// The models used lately that the party does not hold, each a row: what, where, how hard.
    private func showRecents(_ fresh: [PartyRecent]) {
        guard fresh != recents || recentRows.count != fresh.count else { return }
        recents = fresh
        recentRows.forEach { $0.removeFromSuperview() }
        recentRows = fresh.map { recent in
            let row = PartyRowView(content: Self.content(of: recent))
            row.onPress = { [weak self] in
                guard let self, !self.isAsking else { return }
                self.onClose?()
                self.actions.pick(recent.pick)
            }
            row.onMenu = { [weak self] in self?.menu(for: recent) }
            addSubview(row)
            return row
        }
        standRecentsBack()
    }

    private static func sectionLabel(_ words: String) -> NSTextField {
        let label = NSTextField(labelWithString: words.uppercased())
        label.font = PartyMetrics.headFont
        label.textColor = MacTheme.Color.tertiaryLabel
        return label
    }

    /// The answers to the search, drawn again when they change; a move of the cursor only moves
    /// its mark.
    private func showResults() {
        for item in listItems {
            switch item {
            case .head(let label): label.removeFromSuperview()
            case .row(let row): row.removeFromSuperview()
            }
        }
        listItems = []
        rowViews = []
        guard showsResults else {
            emptyLabel.isHidden = true
            return
        }
        let switcher = switcher
        emptyLabel.stringValue = switcher.emptyLine ?? ""
        emptyLabel.isHidden = switcher.emptyLine == nil
        var index = 0
        for section in switcher.sections {
            if !section.title.isEmpty {
                let head = Self.sectionLabel(section.title)
                list.addSubview(head)
                listItems.append(.head(head))
            }
            for row in section.rows {
                let at = index
                let view = PartyRowView(
                    content: PartyRowView.Content(
                        badge: row.slot, chip: row.chip, title: row.title, place: row.place,
                        others: row.others, level: row.level, spoken: row.spoken,
                        isRunning: row.isRunning))
                view.onPress = { [weak self] in
                    self?.switcher.focus(at)
                    self?.activateRow()
                }
                list.addSubview(view)
                listItems.append(.row(view))
                rowViews.append(view)
                index += 1
            }
        }
        layoutList()
        markCursor()
    }

    private func layoutList() {
        let width = max(0, scroll.contentSize.width)
        guard width > 0 else { return }
        var y: CGFloat = 0
        for (index, item) in listItems.enumerated() {
            switch item {
            case .head(let label):
                if index > 0 { y += 8 * PartyMetrics.scale }
                label.frame = NSRect(
                    x: 2, y: y, width: width - 4, height: PartyMetrics.lineHeight(PartyMetrics.headFont))
                y += Self.sectionHeight
            case .row(let row):
                let height = row.height(at: width)
                row.frame = NSRect(x: 0, y: y, width: width, height: height)
                y += height + 1
            }
        }
        if !emptyLabel.isHidden {
            let tall = PartyMetrics.height(
                of: emptyLabel.stringValue, font: emptyLabel.font ?? .systemFont(ofSize: 13),
                width: width - 8, maxLines: 3)
            emptyLabel.frame = NSRect(x: 4, y: 18 * PartyMetrics.scale, width: width - 8, height: tall)
            y = emptyLabel.frame.maxY
        }
        list.frame = NSRect(x: 0, y: 0, width: width, height: max(y, scroll.contentSize.height))
    }

    private func markCursor() {
        for (index, row) in rowViews.enumerated() { row.isOn = index == switcher.cursor }
        guard rowViews.indices.contains(switcher.cursor) else { return }
        let row = rowViews[switcher.cursor]
        row.scrollToVisible(row.bounds)
    }

    private var restingHint: String {
        Localized.text(
            "Type to search. Right-click a card for its level, server and name. Drag to reorder.")
    }

    /// What the foot of the party says: what just happened, what Return would do to the row in
    /// focus, or how the six are used.
    private func showHint() {
        let words: String
        if let note {
            words = note
        } else if showsResults {
            words = listHint()
        } else if isAsking {
            words = Localized.text("Press the card to replace. Escape keeps your six.")
        } else {
            words = restingHint
        }
        hint.stringValue = words
        hint.textColor = note == nil ? MacTheme.Color.secondaryLabel : MacTheme.Color.accent
        needsLayout = true
        report()
    }

    /// What the keys do to the row in focus, said before they are pressed: Return's consequence
    /// first, then the keys that exist for this row and no others.
    private func listHint() -> String {
        guard let row = switcher.focused, let consequence = switcher.consequence else { return "" }
        var parts = [Localized.text("Return: %@", consequence)]
        if row.routes.count > 1 { parts.append(Localized.text("Tab: its next route")) }
        if mode == .party, row.slot == nil {
            parts.append(Localized.text("Shift-Return: add to party"))
        }
        return parts.joined(separator: " · ")
    }

    /// The words at the foot right now, for a check that reads them as a person would.
    var hintWords: String { hint.stringValue }

    /// Says what just happened where the hint is, for a couple of seconds.
    func announce(_ words: String) {
        note = words
        noteGeneration += 1
        let generation = noteGeneration
        showHint()
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            guard let self, self.noteGeneration == generation else { return }
            self.note = nil
            self.showHint()
        }
    }

    override func layout() {
        super.layout()
        let inset = PartyMetrics.inset
        let width = bounds.width
        let content = width - 2 * inset
        search.frame = NSRect(x: inset, y: inset, width: content, height: Self.searchHeight)
        let head = NSRect(
            x: inset, y: search.frame.maxY + Self.headGap, width: content, height: headHeight)
        nowBar.frame = head
        banner.frame = head
        news.frame = NSRect(
            x: inset, y: head.maxY + Self.headGap, width: content, height: news.height(at: content))
        let bodyTop = head.maxY + Self.headGap + newsBlock
        let bodyHeight = gridHeight() + recentsHeight()
        let listing = showsResults
        grid.isHidden = listing
        scroll.isHidden = !listing
        recentHead.isHidden = listing || recentRows.isEmpty
        recentRows.forEach { $0.isHidden = listing }
        grid.frame = NSRect(x: inset, y: bodyTop, width: content, height: gridHeight())
        for (index, view) in cardViews.enumerated() where view !== dragged {
            view.frame = slotFrame(index)
        }
        var y = grid.frame.maxY + Self.headGap
        recentHead.frame = NSRect(
            x: inset + 2, y: y, width: content - 4,
            height: PartyMetrics.lineHeight(PartyMetrics.headFont))
        y += Self.sectionHeight
        for row in recentRows {
            let height = row.height(at: content)
            row.frame = NSRect(x: inset, y: y, width: content, height: height)
            y += height + 1
        }
        scroll.frame = NSRect(x: inset, y: bodyTop, width: content, height: bodyHeight)
        layoutList()
        let ruleY = bodyTop + bodyHeight + Self.headGap
        rule.frame = NSRect(x: inset, y: ruleY, width: content, height: 1)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            rule.layer?.backgroundColor = MacTheme.Color.separator.cgColor
        }
        let footTop = ruleY + 1 + 8 * PartyMetrics.scale
        let footHeight = max(0, bounds.height - footTop - 10 * PartyMetrics.scale)
        let mid = footTop + footHeight / 2
        browseButton.sizeToFit()
        let key = browseKey.intrinsicContentSize
        browseKey.frame = NSRect(
            x: width - inset - key.width, y: mid - key.height / 2, width: key.width,
            height: key.height)
        browseButton.setFrameOrigin(
            NSPoint(
                x: browseKey.frame.minX - 6 * PartyMetrics.scale - browseButton.frame.width,
                y: mid - browseButton.frame.height / 2))
        let hintWidth = max(60, content - browseWidth() - 16 * PartyMetrics.scale)
        let tall = PartyMetrics.height(
            of: hint.stringValue, font: hintFont, width: hintWidth, maxLines: 3)
        hint.frame = NSRect(x: inset + 2, y: mid - tall / 2, width: hintWidth, height: tall)
    }

    /// Where slot `index` stands in the grid: three columns, two rows, filled in reading order.
    func slotFrame(_ index: Int) -> NSRect {
        let column = CGFloat(index % 3)
        let row = CGFloat(index / 3)
        return NSRect(
            x: column * (PartyMetrics.cardWidth + PartyMetrics.gap),
            y: row * (rowHeight + PartyMetrics.gap), width: PartyMetrics.cardWidth,
            height: rowHeight)
    }

    /// The card frames as the popover shows them, in the panel's own coordinates.
    func cardFrames() -> [NSRect] {
        cardViews.map { grid.convert($0.frame, to: self) }
    }

    var recentFrames: [NSRect] { recentRows.map(\.frame) }
    var headFrame: NSRect { nowBar.frame }
    var footFrames: [NSRect] { [hint.frame, browseButton.frame, browseKey.frame] }
    var listFrame: NSRect { scroll.frame }

    /// The field has the keyboard when the party opens: a letter searches, Down walks into the
    /// six, and nothing has to be clicked first.
    func focusInitial() {
        window?.makeFirstResponder(search)
    }

    func focusCards() {
        let target =
            cards.firstIndex(where: \.isInUse) ?? cards.firstIndex(where: { !$0.isHollow }) ?? 0
        window?.makeFirstResponder(cardViews[target])
    }

    /// Sets the field without the field asking for a search of its own.
    func setQuery(_ text: String) {
        settingSearch = true
        search.stringValue = text
        settingSearch = false
        searchChanged()
    }

    func searchChanged() {
        query = search.stringValue
        if showsResults || built != nil { switcher.search(query) }
        showResults()
        showHint()
        needsLayout = true
    }

    /// Empties the field and the search behind it.
    private func clearSearch() {
        settingSearch = true
        search.stringValue = ""
        settingSearch = false
        query = ""
        built?.search("")
    }

    /// A question the party starts asking is the only thing its foot says: what the last action
    /// did stops being news the moment the six are asked something else.
    private func dropNote() {
        note = nil
        noteGeneration += 1
    }

    /// Opens the list for one slot: whatever is picked from it goes there.
    func beginFill(_ slot: Int) {
        dropNote()
        mode = .fill(slot)
        built?.aim(at: .fill(slot))
        clearSearch()
        refresh()
        actions.foresee(slot)
        window?.makeFirstResponder(search)
    }

    func leaveMode() {
        let filled = mode
        mode = .party
        built?.aim(at: .take)
        clearSearch()
        guard !isResting else { return }
        refresh()
        if case .fill = filled { actions.foresee(nil) }
    }

    /// Offers a model to the party: the first hollow slot takes it, and with six held the six
    /// become the question of which one makes room.
    func add(_ preset: ModelPreset, home: String?, title: String) {
        switch ModelParty.place(preset, home: home) {
        case .placed(let slot):
            refresh()
            announce(Localized.text("Added to slot %d", slot + 1))
        case .full:
            dropNote()
            mode = .room(preset, home: home, title: title)
            clearSearch()
            refresh()
        }
    }

    /// A press on one of the six: it answers the question when one is being asked, opens the
    /// list for a hollow slot, and otherwise takes the card.
    func press(_ slot: Int) {
        guard let card = cards.first(where: { $0.slot == slot }) else { return }
        if case .room(let preset, let home, _) = mode {
            ModelParty.replace(slot: slot, with: preset, home: home)
            mode = .party
            refresh()
            announce(Localized.text("Added to slot %d", slot + 1))
            return
        }
        if card.isHollow {
            beginFill(slot)
            return
        }
        onClose?()
        actions.take(card)
    }

    /// Return on the row in focus: files it in the slot being filled, or takes it. A row the
    /// party holds is taken as its card is, level and all, unless it was turned to another route.
    func activateRow() {
        guard let row = switcher.focused else { return }
        if case .fill(let slot) = mode {
            ModelParty.replace(slot: slot, with: row.preset, home: row.route.profileID)
            mode = .party
            built?.aim(at: .take)
            clearSearch()
            refresh()
            announce(Localized.text("Added to slot %d", slot + 1))
            return
        }
        onClose?()
        if let slot = row.slot, let card = cards.first(where: { $0.slot == slot }),
            card.profileID == row.route.profileID, card.resolved?.selection == row.route.selection
        {
            actions.take(card)
        } else {
            actions.pick(row.pick)
        }
    }

    /// Shift-Return on the row in focus: the model goes into the party, on the route the row
    /// points at.
    func addFocusedToParty() {
        guard mode == .party, let row = switcher.focused else { return }
        add(row.preset, home: row.route.profileID, title: row.title)
    }

    func moveCursor(by delta: Int) {
        switcher.move(by: delta)
        markCursor()
        showHint()
    }

    /// Tab on the row in focus: its next way of running.
    func turnRoute(by delta: Int) {
        guard switcher.turn(by: delta) else { return }
        showResults()
        showHint()
    }

    @objc func browseAll() {
        let filling: Int?
        if case .fill(let slot) = mode { filling = slot } else { filling = nil }
        onClose?()
        actions.browse(filling)
    }

    /// Escape backs out one step at a time: out of a question, then out of a search, then out of
    /// the party.
    func escape() {
        if mode != .party {
            leaveMode()
        } else if showsResults {
            setQuery("")
        } else {
            onClose?()
        }
    }

    /// Command with a digit, or the slot's own chord, takes that slot from anywhere in the party.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if flags == .command || flags == [.control, .option],
            let digit = event.charactersIgnoringModifiers.flatMap({ Int($0) }),
            (1...ModelParty.size).contains(digit)
        {
            press(digit - 1)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        escape()
    }

    func rename(_ view: PartyCardView, to name: String) {
        let typed = ModelParty.normalized(name)
        ModelParty.rename(slot: view.card.slot, to: typed == view.card.modelWord ? nil : typed)
        reload()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }
}

/// The party opened from the model pill: a transient popover over `PartyPanelView`. It is the pill's
/// click, and the whole quick answer to which model, where and how hard.
@MainActor
final class PartyPopover: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    let panel: PartyPanelView
    let look = PickerLook.current
    private let host = NSViewController()
    private var onClosed: @MainActor () -> Void = {}
    private var heightLimit = CGFloat.greatestFiniteMagnitude

    /// Opens a party of its own, for the question of which slot makes room and for a check.
    ///
    /// `side` is the side of the anchor the party would like; it stands on the other when the
    /// cards do not fit there, so an anchor near an edge of the display never has it cut off.
    @discardableResult
    static func present(
        from anchor: NSView, mode: PartyPanelView.Mode = .party,
        prefers side: PartyPopoverSide = .above, model: PartyPanelModel,
        actions: PartyPanelActions, onClosed: @escaping @MainActor () -> Void
    ) -> PartyPopover {
        let controller = PartyPopover(mode: mode, model: model, actions: actions)
        controller.onClosed = onClosed
        controller.show(from: anchor, prefers: side)
        return controller
    }

    init(mode: PartyPanelView.Mode = .party, model: PartyPanelModel, actions: PartyPanelActions) {
        panel = PartyPanelView(mode: mode, model: model, actions: actions)
        super.init()
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        panel.onResize = { [weak self] size in self?.resize(to: size) }
        panel.onClose = { [weak self] in self?.close() }
        host.view = panel
    }

    /// Has the party say what is true now and stand laid out at its size, before a press.
    func standBy() {
        guard !popover.isShown else { return }
        panel.isResting = true
        panel.standBy()
        ground()
    }

    /// Opens the party on its pill, in the frame that follows the press.
    func open(
        from anchor: NSView, prefers side: PartyPopoverSide = .above,
        onClosed: @escaping @MainActor () -> Void
    ) {
        self.onClosed = onClosed
        panel.isResting = false
        panel.refresh()
        show(from: anchor, prefers: side)
    }

    var isShown: Bool { popover.isShown }

    func close() {
        guard popover.isShown else { return }
        popover.performClose(nil)
    }

    private func show(from anchor: NSView, prefers side: PartyPopoverSide) {
        let natural = panel.preferredSize
        var edge = NSRectEdge.maxY
        heightLimit = .greatestFiniteMagnitude
        if let room = PartyPopoverPlacement.surroundings(of: anchor) {
            let placement = PartyPopoverPlacement.decide(
                anchor: room.anchor, content: natural, visible: room.visible, prefers: side)
            heightLimit = placement.maxHeight
            edge = placement.edge(for: anchor)
        }
        let size = NSSize(width: natural.width, height: min(natural.height, heightLimit))
        if panel.frame.size != size { panel.setFrameSize(size) }
        host.preferredContentSize = size
        ground()
        if popover.contentSize != size { popover.contentSize = size }
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: edge)
        panel.layoutSubtreeIfNeeded()
        panel.focusInitial()
    }

    /// The panel on the popover's ground, once: the popover keeps its content between openings.
    private func ground() {
        guard popover.contentViewController == nil else { return }
        popover.ground(host)
    }

    private func resize(to size: NSSize) {
        let limited = NSSize(width: size.width, height: min(size.height, heightLimit))
        guard popover.isShown, popover.contentSize != limited else { return }
        popover.contentSize = limited
    }

    /// Where the popover's window stands on the display, for the check that it is inside it.
    var windowFrame: NSRect? { panel.window?.frame }

    func popoverDidClose(_ notification: Notification) {
        panel.rest()
        let closed = onClosed
        onClosed = {}
        closed()
    }
}
