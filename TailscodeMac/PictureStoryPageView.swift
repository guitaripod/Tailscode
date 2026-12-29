import AppKit
import CodingAgentKit
import TailscodeCore

/// A turn's pictures as a story (`PictureStory`): the newest scene first, its words beside the picture that
/// shows where it ended up, the way there small around it. `PictureStoryLayout` says where everything
/// stands; only what is near the screen is built.
///
/// The words arrive while the page is being read. What is under the reader's eyes stays where it is.
@MainActor
final class PictureStoryPageView: NSView {
    private static let margin: CGFloat = 24
    private static let top: CGFloat = 16
    private static let bottom: CGFloat = 32

    private final class Page: NSView {
        override var isFlipped: Bool { true }
    }

    var onPress: ((SeenPicture) -> Void)?
    /// A picture is wanted, and whether it leads a scene and so is drawn large.
    var onWant: ((FileReference, Bool) -> Void)?

    private let scrollView = NSScrollView()
    private let page = Page()
    private var feed: PictureFeed?
    private(set) var pictures: [SeenPicture] = []
    private var dates: [Date] = []
    private(set) var story: PictureStory?
    private(set) var layoutPage = PictureStoryLayout(
        story: .empty, dates: [], width: 0, shape: { _ in nil }, measure: { _, _, _ in 0 })
    private var opened: Set<Int> = []
    private var built: [String: NSView] = [:]
    private var laidWidth: CGFloat = 0
    private var isRelayDue = false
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

    var tiles: [PictureStoryTile] { built.values.compactMap { $0 as? PictureStoryTile } }

    func show(_ next: PictureStory, of feed: PictureFeed) {
        guard self.feed != feed || story != next else { return }
        if self.feed?.turn != feed.turn { opened = [] }
        if self.feed != feed {
            self.feed = feed
            pictures = feed.pictures
            dates = feed.sections.flatMap { section in section.pictures.map { _ in section.at } }
        }
        let isRetold = story != nil && story?.scenes != next.scenes
        story = next
        place(fading: isRetold)
    }

    func clear() {
        feed = nil
        story = nil
        pictures = []
        opened = []
        for view in built.values { view.removeFromSuperview() }
        built = [:]
        layoutPage = PictureStoryLayout(
            story: .empty, dates: [], width: 0, shape: { _ in nil }, measure: { _, _, _ in 0 })
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        guard scrollView.contentSize.width != laidWidth else { return reveal() }
        place(fading: false)
    }

    func scrollToTop() { scroll(to: 0) }

    func scroll(by distance: CGFloat) { scroll(to: scrollView.contentView.bounds.minY + distance) }

    private func scroll(to y: CGFloat) {
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: min(max(0, y), max(0, page.frame.height - clip.bounds.height))))
        scrollView.reflectScrolledClipView(clip)
        reveal()
    }

    /// Lays the page out again, and holds the first picture on screen where it stands.
    private func place(fading: Bool) {
        guard let story else { return }
        let width = scrollView.contentSize.width
        laidWidth = width
        let room = min(width - 2 * Self.margin, 1_240)
        guard room > 40 else { return }
        let seen = scrollView.contentView.bounds.minY
        let held = seen > 40 ? layoutPage.items.first { $0.picture != nil && $0.y + Self.top >= seen } : nil
        layoutPage = PictureStoryLayout(
            story: story, dates: dates, width: room, opened: opened, shape: { [unowned self] in shape(of: $0) },
            isGone: { [unowned self] in isGone($0) }, measure: Self.height)
        page.frame = NSRect(
            x: 0, y: 0, width: width, height: max(layoutPage.height + Self.top + Self.bottom, scrollView.contentSize.height))
        if fading, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            page.wantsLayer = true
            let fade = CATransition()
            fade.duration = 0.35
            page.layer?.add(fade, forKey: "retold")
        }
        if let held, let now = layoutPage.items.first(where: { $0.picture == held.picture }) {
            scroll(to: seen + now.y - held.y)
        } else {
            reveal()
        }
    }

    private static func height(of text: PictureStoryLayout.Text, _ words: String, _ width: Double) -> Double {
        let font = MacTheme.Ramp.font(text.role)
        let box = (words as NSString).boundingRect(
            with: NSSize(width: width - 4, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
            attributes: [.font: font])
        let line = ceil(font.ascender - font.descender + font.leading)
        return min(ceil(box.height), line * Double(text.lines)) + 2
    }

    private func shape(of index: Int) -> Double? {
        guard pictures.indices.contains(index) else { return nil }
        let picture = pictures[index]
        let small = PictureSmall.shared
        guard let held = small.picture(picture.file, leads: true) ?? small.picture(picture.file, rows: picture.rows),
            held.size.height > 0
        else { return nil }
        return held.size.width / held.size.height
    }

    private func isGone(_ index: Int) -> Bool {
        guard pictures.indices.contains(index) else { return true }
        let picture = pictures[index]
        return PictureSmall.shared.isGone(picture.file) && shape(of: index) == nil
    }

    /// Builds what is near the screen, and takes away what is not.
    private func reveal() {
        let clip = scrollView.contentView.bounds
        let reach = max(clip.height, 400) * 0.5
        let left = ((scrollView.contentSize.width - layoutPage.width) / 2).rounded(.down)
        var near: Set<String> = []
        let from = Double(clip.minY - reach - Self.top), to = Double(clip.maxY + reach - Self.top)
        for item in layoutPage.items(from: from, to: to) {
            near.insert(item.id)
            let view = view(for: item)
            view.frame = NSRect(x: left + item.x, y: item.y + Self.top, width: item.width, height: item.height)
        }
        for (id, view) in built where !near.contains(id) {
            view.removeFromSuperview()
            built[id] = nil
        }
    }

    private func view(for item: PictureStoryLayout.Item) -> NSView {
        switch item.kind {
        case .text(let text, let words): return label(item.id, text, words)
        case .fewer:
            if let held = built[item.id] { return held }
            let button = RowKit.ActionButton(title: PictureStoryWords.fewer) { [weak self] in self?.toggle(item.scene) }
            button.bezelStyle = .rounded
            button.font = MacTheme.Ramp.font(.control)
            return add(button, as: item.id)
        case .lead, .before, .tile, .more:
            let index = item.picture ?? 0
            let tile = built[item.id] as? PictureStoryTile ?? {
                let made = PictureStoryTile(pictures[index])
                made.onWant = { [weak self] in self?.onWant?($0, $1) }
                return add(made, as: item.id)
            }()
            tile.show(pictures[index], as: item.kind, isPaired: isPaired(item.scene))
            tile.onPress = { [weak self] picture in
                if case .more = item.kind { self?.toggle(item.scene) } else { self?.onPress?(picture) }
            }
            return tile
        }
    }

    private func isPaired(_ scene: Int) -> Bool {
        layoutPage.items.contains { if $0.scene == scene, case .before = $0.kind { true } else { false } }
    }

    private func label(_ id: String, _ text: PictureStoryLayout.Text, _ words: String) -> NSTextField {
        let label = built[id] as? NSTextField ?? {
            let made = RowKit.label(words, font: MacTheme.Ramp.font(text.role), color: ink(text))
            made.translatesAutoresizingMaskIntoConstraints = true
            made.maximumNumberOfLines = text.lines
            made.cell?.truncatesLastVisibleLine = true
            made.lineBreakMode = text.lines == 1 ? .byTruncatingTail : .byWordWrapping
            return add(made, as: id)
        }()
        if label.stringValue != words { label.stringValue = words }
        if text == .byline { label.alphaValue = story?.isWriting == true ? 0.55 : 1 }
        return label
    }

    private func ink(_ text: PictureStoryLayout.Text) -> NSColor {
        text == .byline ? MacTheme.Color.mark : MacTheme.Color.label.withAlphaComponent(text.ink)
    }

    private func add<View: NSView>(_ view: View, as id: String) -> View {
        page.addSubview(view)
        built[id] = view
        return view
    }

    func toggle(_ scene: Int) {
        if opened.remove(scene) == nil { opened.insert(scene) }
        place(fading: true)
    }

    /// The scenes with something folded, for a check that opens one.
    var folded: [Int] {
        layoutPage.items.compactMap { if case .more = $0.kind { $0.scene } else { nil } }
    }

    private func landed(_ key: String) {
        var isShaping = false
        for tile in tiles where tile.answers(to: key) {
            tile.needsDisplay = true
            if tile.isLarge || PictureSmall.shared.isGone(tile.picture.file) { isShaping = true }
        }
        guard isShaping, !isRelayDue else { return }
        isRelayDue = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            self?.isRelayDue = false
            self?.place(fading: false)
        }
    }
}

/// A picture of a story: a scene's own at its own shape, or a small square of the way there. The last square
/// of a folded scene counts what is behind it.
@MainActor
final class PictureStoryTile: NSView, KeyboardPressable, PictureStanding {
    private(set) var picture: SeenPicture
    private var kind = PictureStoryLayout.Kind.tile(0)
    private var isPaired = false
    private var isOut = false
    var onPress: ((SeenPicture) -> Void)?
    var onWant: ((FileReference, Bool) -> Void)?

    init(_ picture: SeenPicture) {
        self.picture = picture
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        HoverPlate.attach(to: self, placement: .over, radius: PictureFeedLayout.radius)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var isLarge: Bool {
        switch kind {
        case .lead, .before: true
        default: false
        }
    }

    func show(_ next: SeenPicture, as kind: PictureStoryLayout.Kind, isPaired: Bool) {
        guard next != picture || kind != self.kind || isPaired != self.isPaired || toolTip == nil else { return }
        picture = next
        self.kind = kind
        self.isPaired = isPaired
        let words = if case .more(let count, _) = kind { PictureStoryWords.spokenMore(count) } else { "\(next.name)\n\(next.story)" }
        toolTip = words
        setAccessibilityLabel(words.replacingOccurrences(of: "\n", with: ", "))
        needsDisplay = true
    }

    func answers(to key: String) -> Bool {
        key == PictureSmall.key(picture.file) || key == PictureSmall.key(picture.file, leads: true)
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

    private var exact: NSImage? { PictureSmall.shared.picture(picture.file, leads: isLarge) }
    private var held: NSImage? { exact ?? PictureSmall.shared.picture(picture.file, rows: picture.rows) }

    func pictureStand(for key: String) -> PictureStand? {
        if case .more = kind { return nil }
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
        if exact == nil, !PictureSmall.shared.isGone(picture.file) { onWant?(picture.file, isLarge) }
        guard !isOut else { return }
        if held == nil, PictureSmall.shared.isGone(picture.file) {
            return centred(ViewerWords.missing, font: MacTheme.Ramp.font(.panelFootnote), ink: MacTheme.Color.secondaryLabel)
        }
        switch kind {
        case .more(let count, _):
            NSColor.black.withAlphaComponent(0.58).setFill()
            shape(inset: 0).fill()
            centred(PictureStoryWords.more(count), font: MacTheme.Ramp.font(.cardTitle), ink: .white)
        case .before: chip(PictureStoryWords.before)
        case .lead: if isPaired { chip(PictureStoryWords.after) }
        case .tile: if picture.isShown { ring() }
        case .text, .fewer: break
        }
    }

    private func ring() {
        let ring = shape(inset: 1)
        ring.lineWidth = 2
        MacTheme.Color.accent.withAlphaComponent(0.75).setStroke()
        ring.stroke()
    }

    private func centred(_ words: String, font: NSFont, ink: NSColor) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let text = NSAttributedString(
            string: words, attributes: [.font: font, .foregroundColor: ink, .paragraphStyle: style])
        let room = bounds.insetBy(dx: 6, dy: 6)
        let needed = text.boundingRect(with: room.size, options: [.usesLineFragmentOrigin])
        text.draw(
            with: NSRect(x: room.minX, y: bounds.midY - needed.height / 2, width: room.width, height: needed.height),
            options: [.usesLineFragmentOrigin])
    }

    private func chip(_ words: String) {
        let text = NSAttributedString(
            string: words, attributes: [.font: MacTheme.Ramp.font(.panelFootnote), .foregroundColor: NSColor.white])
        let size = text.size()
        let chip = NSRect(x: 8, y: bounds.maxY - 8 - size.height - 6, width: size.width + 16, height: size.height + 6)
        NSColor.black.withAlphaComponent(0.66).setFill()
        NSBezierPath(roundedRect: chip, xRadius: chip.height / 2, yRadius: chip.height / 2).fill()
        text.draw(at: NSPoint(x: chip.minX + 8, y: chip.minY + 3))
    }
}
