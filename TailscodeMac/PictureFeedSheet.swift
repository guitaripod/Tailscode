import AppKit
import CodingAgentKit
import TailscodeCore

/// What the model saw: every picture of one turn, the newest work first, under the words the agent said
/// on the way, on a sheet over the conversation. A press on a tile opens the viewer out of it, standing
/// on the feed, over the turn's pictures in the order they were made.
///
/// It opens on the story of them (`PictureStoryPageView`), where the turn has enough for one, and `s` turns
/// between it and the plain squares of everything.
///
/// One at a time, on the host the viewer and the Studio stand in. A turn that is still running adds to
/// the feed as it works, and what the reader is looking at stays put.
@MainActor
final class PictureFeedSheet {
    static let shared = PictureFeedSheet()

    let presenter: SheetPresenter
    let view = PictureFeedView()
    let story = PictureStoryPageView()
    private let pages = PictureFeedPages()
    private(set) var feed: PictureFeed?
    private(set) var filter = PictureFeed.Filter.all
    private weak var owner: AnyObject?
    private let viewer: () -> MediaViewer
    private let toolbar = SheetToolbarView()
    private let title = ViewerTitle()
    private var filters: [(filter: PictureFeed.Filter, button: NSButton)] = []
    private var storyButton: NSButton?
    /// The page is on its story rather than its squares.
    private(set) var isStory = true
    private var prompt: String?
    private lazy var beta = BetaBadge(feature: .pictureStory) { [weak self] in
        guard let self else { return [] }
        return self.story.story?.reportLines(pictures: self.feed?.count ?? 0) ?? []
    }
    private var stories: (any NSObjectProtocol)?
    private var fetch: (FileReference, String) -> Void = { _, _ in }
    private var ask: (FileReference, Bool) -> Void = { _, _ in }
    private var toast: ((String) -> Void)?
    private var keyMonitor: Any?

    init(stack: SheetStack = .shared, viewer: @escaping () -> MediaViewer = { .shared }) {
        self.viewer = viewer
        let sheet = SheetView(
            content: pages, toolbar: toolbar, dialogName: PictureFeedWords.dialogName,
            closeLabel: PictureFeedWords.closeLabel, lightsDown: true)
        presenter = SheetPresenter(sheet: sheet, stack: stack)
        presenter.onClosed = { [weak self] in self?.closed() }
        buildToolbar()
        view.onPress = { [weak self] picture in self?.open(picture) }
        view.onWant = { [weak self] file in self?.ask(file, false) }
        story.onPress = { [weak self] picture in self?.open(picture) }
        story.onWant = { [weak self] file, leads in self?.ask(file, leads) }
        pages.stand([view, story])
        stories = NotificationCenter.default.addObserver(forName: PictureDirector.didChange, object: nil, queue: .main) {
            [weak self] note in
            nonisolated(unsafe) let note = note
            MainThread.call {
                guard let self, let feed = self.feed, PictureDirector.isAbout(feed.turn, note) else { return }
                self.tell()
            }
        }
    }

    var isUp: Bool { presenter.state.capturesKeys }

    func isUp(for owner: AnyObject) -> Bool { isUp && self.owner === owner }

    /// Raises the feed over the conversation, in place of a viewer that is up.
    ///
    /// - Parameter prompt: what the person asked for, which the model that names the story's scenes reads.
    func present(
        _ feed: PictureFeed, owner: AnyObject?, host: NSWindow?,
        fetch: @escaping (FileReference, String) -> Void, ask: @escaping (FileReference, Bool) -> Void,
        prompt: String? = nil, toast: ((String) -> Void)?
    ) {
        guard feed.count > 0 else { return }
        let viewer = self.viewer()
        let window = viewer.standing?.window ?? host
        if viewer.state != .closed { viewer.presenter.teardown() }
        guard let window else { return }
        self.owner = owner
        self.fetch = fetch
        self.ask = ask
        self.toast = toast
        self.feed = feed
        self.prompt = prompt
        filter = .all
        isStory = true
        fill()
        view.scrollToTop()
        story.scrollToTop()
        presenter.sheet.arrival = .rise
        let effect = presenter.show(in: window) { [pages] in _ = window.makeFirstResponder(pages.front) }
        if case .animateIn = effect { listen() }
        view.reveal()
    }

    /// The turn worked on. Newer stretches arrive above, so a reader who has scrolled away from the top
    /// is moved down by exactly what was added and sees nothing move.
    func update(_ next: PictureFeed) {
        guard next != feed else { return }
        feed = next
        view.keepingPlace { fill() }
    }

    private func buildToolbar() {
        filters = PictureFeed.Filter.allCases.map { filter in
            let button = RowKit.ActionButton(title: filter.title) { [weak self] in self?.choose(filter) }
            button.bezelStyle = .rounded
            button.font = MacTheme.Ramp.font(.control)
            button.answers(to: "\(filter.rawValue + 1)")
            return (filter, button)
        }
        let done = RowKit.ActionButton(title: ImageGenSurface.dismissTitle) { [weak self] in
            self?.presenter.dismiss()
        }
        done.setAccessibilityLabel(PictureFeedWords.closeLabel)
        done.answers(to: "escape", .always)
        let story = RowKit.ActionButton(title: PictureStoryWords.story) { [weak self] in self?.chooseStory() }
        story.bezelStyle = .rounded
        story.font = MacTheme.Ramp.font(.control)
        story.answers(to: "s")
        storyButton = story
        toolbar.leading = [story] + filters.map(\.button) + [beta]
        toolbar.title = title
        toolbar.trailing = [done]
    }

    func choose(_ next: PictureFeed.Filter) {
        guard isStory || next != filter, filters.first(where: { $0.filter == next })?.button.isHidden == false
        else { return }
        isStory = false
        filter = next
        fill()
        view.scrollToTop()
    }

    func chooseStory() {
        guard !isStory, storyButton?.isHidden == false else { return }
        isStory = true
        filter = .all
        fill()
        story.scrollToTop()
    }

    private func tell() {
        guard isStory, let feed,
            let told = PictureDirector.shared.show(feed, prompt: prompt)
        else { return }
        story.show(told, of: feed)
    }

    private func fill() {
        guard let feed else { return }
        title.name.stringValue = feed.title
        title.detail.stringValue = feed.subtitle
        title.invalidateIntrinsicContentSize()
        let isMixed = PictureFeed.Filter.allCases.dropFirst().allSatisfy { !feed.newestFirst($0).isEmpty }
        let hasStory = PictureStory.isWorthTelling(feed)
        if !hasStory { isStory = false }
        storyButton?.isHidden = !hasStory
        storyButton?.wearChosen(isStory)
        beta.isHidden = !isStory
        for (kind, button) in filters {
            button.isHidden = kind == .all ? !isMixed && !hasStory : !isMixed
            button.wearChosen(!isStory && kind == filter)
        }
        pages.front = isStory ? story : view
        tell()
        toolbar.needsLayout = true
        view.show(feed.newestFirst(filter))
    }

    private func open(_ picture: SeenPicture) {
        guard let feed else { return }
        var companion = ViewerCompanion(stands: { [weak pages] key in pages?.front.pictureStand(under: key) })
        companion.album = PictureAlbum(feed: feed)
        companion.small = { PictureSmall.shared.picture($0.reference, rows: [$0.key]) }
        companion.askSmall = { [ask] in ask($0.reference, false) }
        viewer().showPictures(
            items: feed.newestFirst(filter).reversed().flatMap(\.pictures).map(PictureAlbum.item),
            startKey: PictureAlbum.key(of: picture), host: presenter.sheet.host, fetch: fetch,
            companion: companion, toast: toast)
    }

    private func listen() {
        guard keyMonitor == nil else { return }
        keyMonitor = EventLine.add(.keyDown) { [weak self] event in
            guard let self else { return event }
            nonisolated(unsafe) let pressed = event
            return MainThread.call { self.consumes(pressed) } ? nil : event
        }
    }

    private func consumes(_ event: NSEvent) -> Bool {
        guard presenter.ownsKeys, event.window === presenter.sheet.host,
            event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty
        else { return false }
        return press(keyCode: event.keyCode, character: event.charactersIgnoringModifiers?.lowercased() ?? "")
    }

    /// Esc closes, Home and g go to the newest work, s is the story and 1 2 3 the squares by kind, j and k
    /// move the page.
    @discardableResult
    func press(keyCode: UInt16, character: String) -> Bool {
        guard isUp else { return false }
        switch (keyCode, character) {
        case (53, _): presenter.dismiss()
        case (115, _), (_, "g"): isStory ? story.scrollToTop() : view.scrollToTop()
        case (_, "s"): chooseStory()
        case (_, "1"): choose(.all)
        case (_, "2"): choose(.made)
        case (_, "3"): choose(.lookedAt)
        case (_, "j"): scroll(by: 160)
        case (_, "k"): scroll(by: -160)
        default: return false
        }
        return true
    }

    private func scroll(by distance: CGFloat) {
        isStory ? story.scroll(by: distance) : view.scroll(by: distance)
    }

    private func closed() {
        if let feed { PictureDirector.shared.putAway(feed.turn) }
        EventLine.remove(keyMonitor)
        keyMonitor = nil
        feed = nil
        owner = nil
        fetch = { _, _ in }
        ask = { _, _ in }
        toast = nil
        view.show([])
        story.clear()
    }
}

/// The feed's two pages in one place, one of them shown.
@MainActor
private final class PictureFeedPages: NSView {
    var front: NSView = NSView() {
        didSet { for page in subviews { page.isHidden = page !== front } }
    }

    func stand(_ pages: [NSView]) {
        for page in pages { addSubview(page) }
        front = pages[0]
    }

    override func layout() {
        super.layout()
        for page in subviews { page.frame = bounds }
    }
}

enum PictureFeedWords {
    static var dialogName: String { Localized.text("What the model saw") }
    static var closeLabel: String { Localized.text("Close") }
}

/// The feed's page: stretches of work under what the agent said before them, their squares built near
/// what is on screen and taken away when they leave it (`PictureFeedFlow`), so a turn of a thousand
/// pictures is as light as the page in sight.
@MainActor
final class PictureFeedView: NSView {
    /// The room the feed keeps from its sheet's edges, above each row of stretches, and between what was
    /// said and the pictures under it.
    private static let margin: CGFloat = 16
    private static let rowTop: CGFloat = 14
    private static let wordsGap: CGFloat = 8
    private static let mostLines = 3

    private final class Page: NSView {
        override var isFlipped: Bool { true }
    }

    /// One stretch where it stands: its words, and the corner its squares are laid out from.
    private struct Stand {
        let section: PictureFeed.Section
        let layout: PictureFeedLayout
        let origin: NSPoint
    }

    var onPress: ((SeenPicture) -> Void)?
    var onWant: ((FileReference) -> Void)?

    private let scrollView = NSScrollView()
    private let page = Page()
    private var sections: [PictureFeed.Section] = []
    private var stands: [Stand] = []
    private var words: [String: NSTextField] = [:]
    private(set) var tiles: [String: PictureFeedTile] = [:]
    private var laidWidth: CGFloat = 0
    private var observers: [NSObjectProtocol] = []

    init() {
        super.init(frame: .zero)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.contentView = RowKit.FlippedClip()
        scrollView.contentView.drawsBackground = false
        scrollView.documentView = page
        scrollView.contentView.postsBoundsChangedNotifications = true
        addSubview(scrollView)
        observers = [
            NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main
            ) { [weak self] _ in MainThread.call { self?.reveal() } },
            NotificationCenter.default.addObserver(forName: PictureSmall.landed, object: nil, queue: .main) {
                [weak self] note in
                let key = note.userInfo?[PictureSmall.keyInfo] as? String
                MainThread.call { key.map { self?.landed($0) } }
            },
        ]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    var sectionCount: Int { sections.count }

    func show(_ next: [PictureFeed.Section]) {
        sections = next
        place()
    }

    /// Runs a change that may add stretches above, and keeps what is on screen where it is.
    func keepingPlace(_ change: () -> Void) {
        let top = scrollView.contentView.bounds.minY
        let before = page.frame.height
        change()
        guard top > 40 else { return }
        scroll(to: top + max(0, page.frame.height - before))
    }

    func scrollToTop() { scroll(to: 0) }

    func scroll(by distance: CGFloat) { scroll(to: scrollView.contentView.bounds.minY + distance) }

    private func scroll(to y: CGFloat) {
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: min(max(0, y), max(0, page.frame.height - clip.bounds.height))))
        scrollView.reflectScrolledClipView(clip)
        reveal()
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        guard scrollView.contentSize.width != laidWidth else { return reveal() }
        place()
    }

    private func label(for section: PictureFeed.Section) -> NSTextField? {
        guard let said = section.words else { return nil }
        let label = words[section.id] ?? {
            let made = RowKit.label(said, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.secondaryLabel)
            made.isSelectable = false
            made.maximumNumberOfLines = Self.mostLines
            made.cell?.truncatesLastVisibleLine = true
            made.lineBreakMode = .byWordWrapping
            page.addSubview(made)
            words[section.id] = made
            return made
        }()
        if label.stringValue != said { label.stringValue = said }
        return label
    }

    /// Stands every stretch where the width gives it room, the squares of one row on one line.
    private func place() {
        let width = scrollView.contentSize.width
        laidWidth = width
        let room = Double(width - 2 * Self.margin)
        guard room > 40 else { return }
        let flow = PictureFeedFlow(counts: sections.map(\.pictures.count), width: room)
        var next: [Stand] = []
        var top: CGFloat = 0
        for blocks in flow.rows {
            let measured = blocks.map { block -> (label: NSTextField?, height: CGFloat) in
                guard let label = label(for: sections[block.section]) else { return (nil, 0) }
                let fits = label.sizeThatFits(NSSize(width: block.width, height: .greatestFiniteMagnitude))
                return (label, ceil(fits.height))
            }
            let above = measured.map { $0.label == nil ? 0 : $0.height + Self.wordsGap }.max() ?? 0
            let grid = top + Self.rowTop + above
            var left = Self.margin
            for (block, said) in zip(blocks, measured) {
                said.label?.frame = NSRect(
                    x: left, y: grid - Self.wordsGap - said.height, width: block.width, height: said.height)
                next.append(
                    Stand(section: sections[block.section], layout: block.layout, origin: NSPoint(x: left, y: grid)))
                left += block.width + PictureFeedFlow.gutter
            }
            top = grid + CGFloat(blocks.map(\.layout.height).max() ?? 0)
        }
        stands = next
        let kept = Set(sections.map(\.id))
        for (id, label) in words where !kept.contains(id) {
            label.removeFromSuperview()
            words[id] = nil
        }
        page.frame = NSRect(x: 0, y: 0, width: width, height: max(top + Self.margin, scrollView.contentSize.height))
        reveal()
    }

    /// Builds the squares near what is on screen, and takes away the ones that are not.
    func reveal() {
        let clip = scrollView.contentView.bounds
        let reach = max(clip.height, 400) * 0.5
        var near: Set<String> = []
        for stand in stands {
            let top = Double(clip.minY - reach - stand.origin.y)
            let bottom = Double(clip.maxY + reach - stand.origin.y)
            for index in stand.layout.tiles(from: top, to: bottom) {
                let picture = stand.section.pictures[index]
                let corner = stand.layout.origin(of: index)
                near.insert(picture.id)
                let tile = tiles[picture.id] ?? make(picture)
                tile.picture = picture
                tile.frame = NSRect(
                    x: stand.origin.x + corner.x, y: stand.origin.y + corner.y, width: stand.layout.side,
                    height: stand.layout.side)
            }
        }
        for (id, tile) in tiles where !near.contains(id) {
            tile.removeFromSuperview()
            tiles[id] = nil
        }
    }

    private func make(_ picture: SeenPicture) -> PictureFeedTile {
        let tile = PictureFeedTile(picture)
        tile.onPress = { [weak self] in self?.onPress?($0) }
        tile.onWant = { [weak self] in self?.onWant?($0) }
        page.addSubview(tile)
        tiles[picture.id] = tile
        return tile
    }

    private func landed(_ key: String) {
        for tile in tiles.values where PictureSmall.key(tile.picture.file) == key { tile.needsDisplay = true }
    }

    /// The first tiles in reading order, for a check that presses one.
    var pictures: [SeenPicture] { sections.flatMap(\.pictures) }
}

/// One picture's square: the picture filling it, which version it is, and a frame of the accent round the
/// ones the chat itself shows.
@MainActor
final class PictureFeedTile: NSView, KeyboardPressable, PictureStanding {
    var picture: SeenPicture {
        didSet {
            guard picture != oldValue else { return }
            describe()
            needsDisplay = true
        }
    }
    var onPress: ((SeenPicture) -> Void)?
    var onWant: ((FileReference) -> Void)?
    private var isOut = false

    init(_ picture: SeenPicture) {
        self.picture = picture
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        describe()
        HoverPlate.attach(to: self, placement: .over, radius: PictureFeedLayout.radius)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func describe() {
        toolTip = "\(picture.name)\n\(picture.story)"
        setAccessibilityLabel("\(picture.name), \(picture.story)")
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape(inset: 0).fill() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress?(picture) }
    }

    override func keyDown(with event: NSEvent) {
        guard [49, 36, 76].contains(event.keyCode) else { return super.keyDown(with: event) }
        onPress?(picture)
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?(picture)
        return true
    }

    private var held: NSImage? { PictureSmall.shared.picture(picture.file, rows: picture.rows) }

    func pictureStand(for key: String) -> PictureStand? {
        guard key == PictureAlbum.key(of: picture), let held else { return nil }
        return PictureStand(
            view: self, rect: bounds, radius: PictureFeedLayout.radius, picture: held,
            setOut: { [weak self] out in
                self?.isOut = out
                self?.needsDisplay = true
            })
    }

    private func shape(inset: CGFloat) -> NSBezierPath {
        let radius = PictureFeedLayout.radius - inset
        return NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: radius, yRadius: radius)
    }

    override func draw(_ dirtyRect: NSRect) {
        let held = self.held
        PictureTilePaint.draw(
            isOut ? nil : held, in: bounds, radius: PictureFeedLayout.radius, ground: NSColor.white.withAlphaComponent(0.07))
        if held == nil {
            if PictureSmall.shared.isGone(picture.file) { drawMissing() } else { onWant?(picture.file) }
        }
        guard !isOut else { return }
        if picture.isShown {
            let ring = shape(inset: 1)
            ring.lineWidth = 2
            MacTheme.Color.accent.withAlphaComponent(0.75).setStroke()
            ring.stroke()
        }
        if picture.versions > 1 { drawVersion() }
    }

    private func drawMissing() {
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        let words = NSAttributedString(
            string: ViewerWords.missing,
            attributes: [
                .font: MacTheme.Ramp.font(.panelFootnote), .foregroundColor: MacTheme.Color.secondaryLabel,
                .paragraphStyle: centred,
            ])
        let room = bounds.insetBy(dx: 14, dy: 14)
        let needed = words.boundingRect(with: room.size, options: [.usesLineFragmentOrigin])
        words.draw(
            with: NSRect(x: room.minX, y: bounds.midY - needed.height / 2, width: room.width, height: needed.height),
            options: [.usesLineFragmentOrigin])
    }

    private func drawVersion() {
        let words = NSAttributedString(
            string: "\(picture.version)/\(picture.versions)",
            attributes: [.font: MacTheme.Ramp.font(.panelFootnote), .foregroundColor: NSColor.white])
        let size = words.size()
        let chip = NSRect(x: 6, y: bounds.maxY - 6 - size.height - 4, width: size.width + 12, height: size.height + 4)
        NSColor.black.withAlphaComponent(0.62).setFill()
        NSBezierPath(roundedRect: chip, xRadius: chip.height / 2, yRadius: chip.height / 2).fill()
        words.draw(at: NSPoint(x: chip.minX + 6, y: chip.minY + 2))
    }
}
