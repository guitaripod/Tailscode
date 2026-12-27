import AVKit
import AppKit
import CodingAgentKit
import TailscodeCore
import UniformTypeIdentifiers

/// The words the viewer's sheet owns.
enum MediaViewerWords {
    static var dialogName: String { Localized.text("Viewer, dialog") }
    static var closeLabel: String { Localized.text("Close viewer") }
    static var previousTip: String { Localized.text("Previous picture") }
    static var nextTip: String { Localized.text("Next picture") }
    static var copyTip: String { Localized.text("Copy the picture") }
    static var saveTip: String { Localized.text("Save to Downloads") }
    static var fitTip: String { Localized.text("Show the whole picture") }
    static var actualTip: String { Localized.text("One image pixel per screen pixel") }
}

/// What the viewer's sheet holds: a content on the lights-down canvas and the toolbar row that goes
/// with it. A surface is told when it has been put in front of the person, when its sheet starts to
/// leave and when it is gone, and answers the keys the viewer's table gives it.
@MainActor
class ViewerSurface: NSView {
    let toolbar = SheetToolbarView()
    var onClose: (() -> Void)?
    var onSay: ((String) -> Void)?
    private(set) var layoutPasses = 0
    private let notice = ViewerNotice()

    override var isFlipped: Bool { true }

    /// Where the keyboard goes when the viewer comes up.
    var focusTarget: NSView { self }

    override var acceptsFirstResponder: Bool { true }

    override func layout() {
        super.layout()
        layoutPasses += 1
        let size = notice.intrinsicContentSize
        let width = min(size.width, max(0, bounds.width - 48))
        notice.frame = NSRect(
            x: (bounds.width - width) / 2, y: bounds.height - 24 - size.height, width: width, height: size.height)
    }

    func arrive() {}

    func leave() {}

    func finish() {}

    func handle(_ key: ViewerKey) -> Bool { false }

    func say(_ text: String) {
        if let onSay { onSay(text) } else { notify(text) }
    }

    func notify(_ text: String) {
        if notice.superview == nil { addSubview(notice) }
        notice.say(text)
        needsLayout = true
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    func makeDoneButton() -> NSButton {
        let done = RowKit.ActionButton(title: ImageGenSurface.dismissTitle) { [weak self] in self?.onClose?() }
        done.setAccessibilityLabel(MediaViewerWords.closeLabel)
        done.answers(to: "escape", .always)
        return done
    }

    func makeSymbolButton(_ symbol: String, label: String, tip: String, action: @escaping () -> Void) -> NSButton {
        let button = RowKit.ActionButton(title: "", action: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [MacTheme.Color.label]))
        button.imagePosition = .imageOnly
        button.bezelStyle = .texturedRounded
        button.showsBorderOnlyWhileMouseInside = true
        button.setAccessibilityLabel(label)
        button.toolTip = tip
        return button
    }
}

/// A capsule at the foot of the viewer that says what a press did — "Saved …", "Copied" — for a moment.
/// The viewer covers the places an answer would otherwise appear, so it carries its own.
@MainActor
private final class ViewerNotice: NSView {
    private let label = StudioTheme.label(.panelLabel, color: MacTheme.Color.label)
    private var generation = 0

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        isHidden = true
        label.lineBreakMode = .byTruncatingMiddle
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var intrinsicContentSize: NSSize {
        let text = label.intrinsicContentSize
        return NSSize(width: ceil(text.width) + 28, height: ceil(text.height) + 14)
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
        label.frame = bounds.insetBy(dx: 14, dy: 7)
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
    }

    override var wantsUpdateLayer: Bool { true }

    func say(_ text: String) {
        label.stringValue = text
        invalidateIntrinsicContentSize()
        isHidden = false
        alphaValue = 1
        generation += 1
        let mine = generation
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            guard let self, self.generation == mine else { return }
            self.isHidden = true
        }
    }
}

/// A scroll view a hand moves its picture in: a double-click fits a picture or takes it to true pixels,
/// a drag pulls one larger than the pane about, and the wheel with ⌃ or ⌘ held zooms, each of them about
/// the place the pointer is on.
@MainActor
private final class ViewerScrollView: NSScrollView {
    var onDoubleClick: ((NSPoint) -> Void)?
    var onWheelZoom: ((CGFloat, NSPoint) -> Void)?

    private func place(of event: NSEvent) -> NSPoint {
        (documentView ?? self).convert(event.locationInWindow, from: nil)
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        let scale = max(magnification, 0.001)
        let origin = contentView.bounds.origin
        contentView.scroll(to: NSPoint(x: origin.x - event.deltaX / scale, y: origin.y + event.deltaY / scale))
        reflectScrolledClipView(contentView)
    }

    override func mouseUp(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?(place(of: event)) }
    }

    override func scrollWheel(with event: NSEvent) {
        guard !event.modifierFlags.intersection([.control, .command]).isEmpty else {
            return super.scrollWheel(with: event)
        }
        let step: CGFloat = event.hasPreciseScrollingDeltas ? 0.01 : 0.12
        onWheelZoom?(event.scrollingDeltaY * step, place(of: event))
    }
}

/// A clip view that centres a document smaller than the pane, which a magnified-out picture is.
@MainActor
private final class ViewerClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard let document = documentView else { return rect }
        if rect.width > document.frame.width { rect.origin.x = document.frame.midX - rect.width / 2 }
        if rect.height > document.frame.height { rect.origin.y = document.frame.midY - rect.height / 2 }
        return rect
    }
}

extension NSButton {
    /// A choice in a viewer's bar that is the one in force, in the accent. The words carry it as well as
    /// the bezel, which AppKit draws grey in a window that is not key.
    func wearChosen(_ chosen: Bool) {
        bezelColor = chosen ? MacTheme.Color.accent.withAlphaComponent(0.3) : nil
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: font ?? MacTheme.Ramp.font(.control),
                .foregroundColor: chosen ? MacTheme.Color.accent : MacTheme.Color.label,
            ])
        setAccessibilityValue(chosen ? NSNumber(value: true) : nil)
    }
}

/// The name and the line under it — place among the pictures and size — in the middle of the toolbar.
@MainActor
final class ViewerTitle: NSView {
    let name = StudioTheme.label(.panelLabel, color: MacTheme.Color.label)
    let detail = StudioTheme.label(.panelFootnote, color: MacTheme.Color.secondaryLabel)

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        name.font = MacTheme.Ramp.font(.rowTitleStrong)
        name.lineBreakMode = .byTruncatingMiddle
        name.alignment = .center
        detail.lineBreakMode = .byTruncatingTail
        detail.alignment = .center
        addSubview(name)
        addSubview(detail)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var detailHeight: CGFloat { detail.isHidden ? 0 : StudioTheme.height(of: .panelFootnote) }

    override var intrinsicContentSize: NSSize {
        let detailWidth = detail.isHidden ? 0 : detail.intrinsicContentSize.width
        return NSSize(
            width: ceil(max(name.intrinsicContentSize.width, detailWidth)) + 4,
            height: StudioTheme.height(of: .rowTitleStrong) + detailHeight)
    }

    override var fittingSize: NSSize { intrinsicContentSize }

    override func layout() {
        super.layout()
        let nameHeight = StudioTheme.height(of: .rowTitleStrong)
        name.frame = NSRect(x: 0, y: 0, width: bounds.width, height: nameHeight)
        detail.frame = NSRect(x: 0, y: nameHeight, width: bounds.width, height: detailHeight)
    }
}

/// A gallery over every picture in the conversation: paged with ‹ › or the arrow keys, magnifiable
/// between fit and true 1:1 screen pixels with a double-click, `1`, `0` and `+ −`, and a save that hands
/// over the exact bytes the server sent under their sniffed extension. Pages whose bytes are still being
/// fetched paint the moment they land.
@MainActor
final class PictureGalleryView: ViewerSurface {
    private(set) var items: [ImageViewer.Item]
    private(set) var pager: ViewerPager
    private(set) var zoom = ViewerZoom()

    private var fetch: (FileReference, String) -> Void
    private let scrollView = ViewerScrollView()
    private let imageView = NSImageView()
    private let title = ViewerTitle()
    private let zoomButton = RowKit.ActionButton(title: "") {}
    private let versionsButton = RowKit.ActionButton(title: "") {}
    private let feedButton = RowKit.ActionButton(title: "") {}
    let strip = ViewerStrip()
    /// What the gallery was showing when it turned to one picture's versions, to go back to.
    private var album: (items: [ImageViewer.Item], index: Int)?
    /// The versions of the page being shown, read once for each page.
    private var family: (key: String, items: [ImageViewer.Item]) = ("", [])
    /// Which pictures the strip was last given, so other ones settle at once instead of sliding.
    private var stripHolds: [String] = []
    private var smallObserver: NSObjectProtocol?
    private var previousButton: NSButton?
    private var nextButton: NSButton?
    private var moreButton: NSButton?
    private var studioButton: NSButton?
    private var paneWhenFitted: CGSize = .zero
    private var magnifyObserver: NSObjectProtocol?
    /// The gallery turned to another page.
    var onTurned: (() -> Void)?
    /// What whoever raised the gallery adds to its pages.
    var companion = ViewerCompanion() {
        didSet {
            moreButton?.isHidden = companion.more == nil
            studioButton?.isHidden = companion.more != nil
            family = ("", [])
            toolbar.needsLayout = true
        }
    }

    init(items: [ImageViewer.Item], startKey: String, fetch: @escaping (FileReference, String) -> Void) {
        self.items = items
        self.pager = ViewerPager(count: items.count, index: items.firstIndex { $0.key == startKey } ?? 0)
        self.fetch = fetch
        super.init(frame: .zero)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.setAccessibilityRole(.image)
        scrollView.contentView = ViewerClipView()
        scrollView.documentView = imageView
        scrollView.allowsMagnification = true
        scrollView.minMagnification = ViewerZoom.limits.lowerBound
        scrollView.maxMagnification = ViewerZoom.limits.upperBound
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.onDoubleClick = { [weak self] place in self?.toggleZoom(about: place) }
        scrollView.onWheelZoom = { [weak self] step, place in self?.zoom(by: step, about: place) }
        addSubview(scrollView)
        addSubview(strip)
        strip.picture = { [weak self] at in
            guard let self, self.items.indices.contains(at) else { return nil }
            return self.small(of: self.items[at])
        }
        strip.ask = { [weak self] at in
            guard let self, self.items.indices.contains(at) else { return }
            self.companion.askSmall?(self.items[at])
        }
        strip.chosen = { [weak self] at in self?.go { $0.select(at) } }
        ImageStore.shared.keep(for: self)
        smallObserver = NotificationCenter.default.addObserver(
            forName: PictureSmall.landed, object: nil, queue: .main
        ) { [weak self] _ in
            MainThread.call { self?.smallLanded() }
        }
        magnifyObserver = NotificationCenter.default.addObserver(
            forName: NSScrollView.didEndLiveMagnifyNotification, object: scrollView, queue: .main
        ) { [weak self] _ in
            MainThread.call { self?.pinched() }
        }
        buildToolbar()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var focusTarget: NSView { self }

    var currentItem: ImageViewer.Item { items[pager.index] }

    var magnification: CGFloat { scrollView.magnification }

    var zoomTitle: String { zoomButton.title }

    var canPage: Bool { items.count > 1 }

    var showsVersions: Bool { album != nil }

    var detailWords: String { title.detail.stringValue }

    private func small(of item: ImageViewer.Item) -> NSImage? {
        ImageStore.shared.entry(forKey: item.key)?.preview ?? companion.small?(item)
    }

    /// The strip draws a small copy that landed, and so does a page that is waiting for its own.
    func smallLanded() {
        strip.needsDisplay = true
        guard imageView.image == nil, companion.small?(currentItem) != nil else { return }
        render()
    }

    private func buildToolbar() {
        var leading: [NSView] = []
        let previous = makeSymbolButton(
            "chevron.left", label: Localized.text("Previous picture"), tip: MediaViewerWords.previousTip
        ) { [weak self] in self?.step(-1) }
        let next = makeSymbolButton(
            "chevron.right", label: Localized.text("Next picture"), tip: MediaViewerWords.nextTip
        ) { [weak self] in self?.step(1) }
        previousButton = previous
        nextButton = next
        leading = [previous, next]
        zoomButton.setAction { [weak self] in self?.toggleZoom() }
        zoomButton.bezelStyle = .rounded
        zoomButton.font = MacTheme.Ramp.font(.control)
        let copy = makeSymbolButton(
            "doc.on.doc", label: Localized.text("Copy"), tip: MediaViewerWords.copyTip
        ) { [weak self] in self?.copyPicture() }
        let save = makeSymbolButton(
            "arrow.down.to.line", label: Localized.text("Save to Downloads"), tip: MediaViewerWords.saveTip
        ) { [weak self] in self?.savePicture() }
        let more = makeSymbolButton(
            "ellipsis", label: ImageGenWords.moreTitle, tip: ImageGenWords.moreTitle
        ) { [weak self] in self?.presentMore() }
        more.isHidden = true
        moreButton = more
        let studio = makeSymbolButton(
            StudioEntryPoint.symbol, label: StudioEntryPoint.title,
            tip: StudioErrand.picture.map(\.title).joined(separator: " · ")
        ) { [weak self] in self?.presentErrands() }
        studio.answers(to: "e")
        studioButton = studio
        versionsButton.setAction { [weak self] in self?.turnToVersions() }
        feedButton.setAction { [weak self] in self?.openFeed() }
        feedButton.title = ViewerWords.allPictures
        for button in [versionsButton, feedButton] {
            button.bezelStyle = .rounded
            button.font = MacTheme.Ramp.font(.control)
            button.isHidden = true
        }
        versionsButton.answers(to: "v")
        feedButton.answers(to: "a")
        previous.answers(to: "left")
        next.answers(to: "right")
        copy.answers(toCommand: "⌘C")
        save.answers(toCommand: "⌘S")
        toolbar.leading = leading
        toolbar.title = title
        toolbar.trailing = [versionsButton, feedButton, zoomButton, copy, save, studio, more, makeDoneButton()]
        updatePagingControls()
    }

    /// Under the button, what the Studio can make of the page being shown.
    private func presentErrands() {
        guard let studioButton else { return }
        let menu = NSMenu()
        for item in StudioCourier.items(StudioErrand.picture, act: { [weak self] in self?.carry(for: $0) })
        where !item.isSeparatorItem { menu.addItem(item) }
        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: studioButton.isFlipped ? studioButton.bounds.height + 6 : -6), in: studioButton)
    }

    /// Takes the page to the Studio. The Studio's own pages have their verbs under More instead.
    func carry(for errand: StudioErrand) {
        guard companion.more == nil else { return }
        StudioCourier.carry(
            key: currentItem.key, named: currentItem.title, for: errand, in: window
        ) { [weak self] in self?.say($0) }
    }

    private func presentMore() {
        guard let moreButton, let menu = companion.more?(currentItem.key) else { return }
        menu.popUp(
            positioning: nil, at: NSPoint(x: 0, y: moreButton.isFlipped ? moreButton.bounds.height + 6 : -6),
            in: moreButton)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        if let more = companion.more { return more(currentItem.key) }
        return PictureDesk.menu(
            key: currentItem.key, name: currentItem.title, reference: currentItem.reference,
            in: { [weak self] in self?.window }, open: nil, say: { [weak self] in self?.say($0) })
    }

    private func updatePagingControls() {
        previousButton?.isHidden = !canPage
        nextButton?.isHidden = !canPage
        toolbar.needsLayout = true
    }

    /// Points the gallery somewhere else while it stands: another set of pictures, or the same set at
    /// another one. The sheet does not move; the page does.
    func retarget(items next: [ImageViewer.Item], startKey: String, fetch: @escaping (FileReference, String) -> Void) {
        album = nil
        family = ("", [])
        items = next
        pager = ViewerPager(count: next.count, index: next.firstIndex { $0.key == startKey } ?? 0)
        self.fetch = fetch
        zoom.fit()
        updatePagingControls()
    }

    override func arrive() {
        render()
    }

    override func finish() {
        if let magnifyObserver { NotificationCenter.default.removeObserver(magnifyObserver) }
        magnifyObserver = nil
        if let smallObserver { NotificationCenter.default.removeObserver(smallObserver) }
        smallObserver = nil
    }

    /// A picture's bytes landed, or its server said it is gone: the page that was waiting for them
    /// paints and the strip draws it.
    func stored(_ key: String) {
        strip.needsDisplay = true
        guard key == currentItem.key else { return }
        render()
    }

    override func layout() {
        super.layout()
        let foot = canPage ? ViewerStrip.height + 8 : 0
        scrollView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - foot))
        strip.frame = NSRect(
            x: 0, y: scrollView.frame.maxY, width: bounds.width, height: ViewerStrip.height)
        guard zoom.mode != .custom, scrollView.contentSize != paneWhenFitted else { return }
        applyMagnification(about: zoom.mode == .actual ? visibleCentre : nil, inMiddle: true)
    }

    override func handle(_ key: ViewerKey) -> Bool {
        switch key {
        case .previous: step(-1)
        case .next, .advance: step(1)
        case .first: go { $0.first() }
        case .last: go { $0.last() }
        case .zoomIn: zoomStep(1)
        case .zoomOut: zoomStep(-1)
        case .fit:
            zoom.fit()
            applyMagnification()
        case .actual:
            zoom.actual()
            applyMagnification()
        case .toggleZoom: toggleZoom()
        case .copy: copyPicture()
        case .save: savePicture()
        case .versions: turnToVersions()
        case .feed: openFeed()
        case .edit: carry(for: .edit)
        case .close: return false
        }
        return true
    }

    /// The versions of the page's picture, itself among them, oldest first.
    private var versionsHere: [ImageViewer.Item] {
        let item = currentItem
        if family.key != item.key { family = (item.key, companion.album?.versions(of: item) ?? []) }
        return family.items
    }

    /// Between everything the gallery holds and the versions of the one picture, staying on the page:
    /// among versions the zoom and the place stay too, so going back and forth between two of them
    /// shows what changed.
    func turnToVersions() {
        let key = currentItem.key
        if let back = album {
            album = nil
            items = back.items
            pager = ViewerPager(
                count: back.items.count, index: back.items.firstIndex { $0.key == key } ?? back.index)
        } else {
            let versions = versionsHere
            guard versions.count > 1 else { return }
            album = (items, pager.index)
            items = versions
            pager = ViewerPager(
                count: versions.count, index: versions.firstIndex { $0.key == key } ?? versions.count - 1)
        }
        updatePagingControls()
        needsLayout = true
        layoutSubtreeIfNeeded()
        render()
        onTurned?()
    }

    private func openFeed() {
        guard let open = companion.openFeed, let turn = companion.album?.turn(of: currentItem) else { return }
        open(turn)
    }

    func step(_ delta: Int) {
        go { $0.step(delta) }
    }

    private func go(_ move: (inout ViewerPager) -> Void) {
        let before = pager.index
        move(&pager)
        guard pager.index != before else { return }
        if album == nil { zoom.fit() }
        render()
        onTurned?()
    }

    /// Where the page draws its picture right now, in `space`, while the whole picture is fitted
    /// in the pane: the rectangle a flight ends on and leaves from. Nil for a page with no
    /// picture yet and for one the reader has zoomed, which has no one rectangle to speak of.
    func pageFrame(in space: NSView) -> NSRect? {
        guard imageView.image != nil, zoom.mode == .fit, imageView.frame.width > 0 else { return nil }
        layoutSubtreeIfNeeded()
        return imageView.convert(imageView.bounds, to: space)
    }

    /// Whether the page's own picture is drawn, which it is not while the same picture is in the air.
    func setPageShown(_ shown: Bool) {
        imageView.alphaValue = shown ? 1 : 0
    }

    func toggleZoom() { toggleZoom(about: nil) }

    private func toggleZoom(about place: NSPoint?) {
        zoom.toggle()
        applyMagnification(about: place)
    }

    /// Follows a wheel turned with ⌃ or ⌘ held, about the place under the pointer.
    private func zoom(by step: CGFloat, about place: NSPoint) {
        guard imageView.image != nil, step != 0 else { return }
        zoom.mode = .custom
        let wanted = scrollView.magnification * exp(step)
        scrollView.setMagnification(
            min(ViewerZoom.limits.upperBound, max(ViewerZoom.limits.lowerBound, wanted)), centeredAt: place)
        zoomButton.title = zoomButtonTitle
        toolbar.needsLayout = true
    }

    private func zoomStep(_ direction: Int) {
        guard imageView.image != nil else { return }
        let scale = zoom.stepped(from: scrollView.magnification, in: direction)
        scrollView.setMagnification(scale, centeredAt: visibleCentre)
        zoomButton.title = zoomButtonTitle
    }

    private func pinched() {
        zoom.mode = .custom
        zoomButton.title = zoomButtonTitle
    }

    private var visibleCentre: NSPoint {
        let visible = scrollView.documentVisibleRect
        return NSPoint(x: visible.midX, y: visible.midY)
    }

    private var zoomButtonTitle: String {
        zoom.mode == .actual ? Localized.text("Fit") : Localized.text("1:1")
    }

    /// The line under the name: where this picture is among the others, how big it is, whose it was and
    /// that it is gone from its server. Among one picture's versions its story says which of them it is,
    /// so the counter does not say it again.
    private func setDetail(_ size: String?, story: String, gone: Bool) {
        let counter = album == nil || story.isEmpty ? pager.counter : nil
        title.detail.stringValue = [counter, size, story.isEmpty ? nil : story, gone ? ViewerWords.gone : nil]
            .compactMap { $0 }.joined(separator: "  ·  ")
        title.invalidateIntrinsicContentSize()
        toolbar.needsLayout = true
    }

    /// Draws the page from the whole picture, from its small copy while that is on its way, or says
    /// why there is nothing to draw, and has the pages beside it ready before anybody turns to them.
    func render() {
        let item = currentItem
        let story = companion.album?.seen(item)?.story ?? ""
        let isGone = ImageStore.shared.isGone(item.key)
        title.name.stringValue = item.title
        imageView.setAccessibilityLabel([item.title, story].filter { !$0.isEmpty }.joined(separator: ", "))
        refreshWorkButtons()
        refreshStrip()
        if let entry = ImageStore.shared.entry(forKey: item.key) {
            setDetail("\(entry.pixelWidth)×\(entry.pixelHeight)", story: story, gone: isGone)
            stand(
                entry.image, size: NSSize(width: CGFloat(entry.pixelWidth), height: CGFloat(entry.pixelHeight)),
                small: false)
        } else {
            if let small = companion.small?(item) {
                setDetail(isGone ? nil : Localized.text("Loading…"), story: story, gone: isGone)
                stand(small, size: Self.likelySize(of: small), small: true)
            } else {
                setDetail(isGone ? ViewerWords.missing : Localized.text("Loading…"), story: story, gone: false)
                imageView.image = nil
                applyMagnification()
            }
            companion.askSmall?(item)
            if !isGone { fetch(item.reference, item.key) }
        }
        fetchAhead()
    }

    /// The size a picture probably has whose small copy is all there is of it yet. One smaller than
    /// what was asked for was never cut down, and is drawn at the size it is.
    private static func likelySize(of small: NSImage) -> NSSize {
        let longest = max(small.size.width, small.size.height)
        guard longest >= CGFloat(PictureSmall.fit) else { return small.size }
        let scale = 2048 / longest
        return NSSize(width: small.size.width * scale, height: small.size.height * scale)
    }

    /// Puts a picture on the page. A page the reader has zoomed keeps the width it is drawn at and the
    /// place that is in the middle, which is what makes two versions comparable and what keeps a page
    /// still when the whole of its picture lands over the small one.
    private func stand(_ image: NSImage, size: NSSize, small: Bool) {
        let before = imageView.frame.size
        let centre = visibleCentre
        let shown = before.width * scrollView.magnification
        let isNew = imageView.image == nil || before.width <= 0 || before.height <= 0
        imageView.image = image
        if before != size { imageView.setFrameSize(size) }
        guard zoom.mode != .fit, !isNew else { return applyMagnification() }
        let place = NSPoint(
            x: centre.x / before.width * size.width, y: centre.y / before.height * size.height)
        if zoom.mode == .actual, !small { return applyMagnification(about: place, inMiddle: true) }
        rest(at: shown / size.width, centre: place)
        updateZoomButton()
    }

    /// The magnification, with `centre` of the document in the middle of the pane.
    private func rest(at scale: CGFloat, centre: NSPoint) {
        scrollView.setMagnification(scale, centeredAt: centre)
        let seen = scrollView.documentVisibleRect.size
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: centre.x - seen.width / 2, y: centre.y - seen.height / 2))
        scrollView.reflectScrolledClipView(clip)
    }

    /// The buttons that turn to a picture's versions and to its turn's feed, each only where there is
    /// something behind it.
    private func refreshWorkButtons() {
        let count = album == nil ? versionsHere.count : items.count
        versionsButton.isHidden = count < 2
        versionsButton.title = ViewerWords.versions(count)
        versionsButton.wearChosen(album != nil)
        feedButton.isHidden = companion.openFeed == nil || companion.album?.turn(of: currentItem) == nil
        toolbar.needsLayout = true
    }

    private func refreshStrip() {
        let holds = items.map(\.key)
        strip.show(count: items.count, index: pager.index, settled: holds != stripHolds)
        stripHolds = holds
    }

    /// The pages either side: a small copy of each, and the whole of the two a press away.
    private func fetchAhead() {
        for at in ViewerFilmstrip.neighbours(count: items.count, index: pager.index) {
            let item = items[at]
            guard ImageStore.shared.entry(forKey: item.key) == nil, !ImageStore.shared.isGone(item.key) else {
                continue
            }
            companion.askSmall?(item)
            if abs(at - pager.index) == 1 { fetch(item.reference, item.key) }
        }
    }

    private func updateZoomButton() {
        zoomButton.title = zoomButtonTitle
        zoomButton.toolTip = zoom.mode == .actual ? MediaViewerWords.fitTip : MediaViewerWords.actualTip
        zoomButton.answers(to: zoom.mode == .actual ? "0" : "1")
        toolbar.needsLayout = true
    }

    /// The zoom the mode asks for, in the pane as it is now, about `place` when a hand named one. The
    /// document view is sized in image pixels, so one image pixel per screen pixel is a magnification of
    /// one over the backing scale.
    private func applyMagnification(about place: NSPoint? = nil, inMiddle: Bool = false) {
        updateZoomButton()
        guard imageView.image != nil, imageView.frame.width > 0, imageView.frame.height > 0 else { return }
        paneWhenFitted = scrollView.contentSize
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        guard
            let scale = zoom.scale(
                pane: scrollView.contentSize, image: imageView.frame.size, backingScale: backing,
                margin: MacTheme.Spacing.l)
        else { return }
        let middle = NSPoint(x: imageView.frame.midX, y: imageView.frame.midY)
        guard let place, zoom.mode != .fit else { return scrollView.setMagnification(scale, centeredAt: middle) }
        if inMiddle { rest(at: scale, centre: place) } else { scrollView.setMagnification(scale, centeredAt: place) }
    }

    /// The original bytes on the pasteboard, under the type they actually are — never the bitmap a
    /// bubble downsampled to display.
    func copyPicture() {
        say(PictureDesk.copy(key: currentItem.key))
    }

    func savePicture() {
        say(PictureDesk.save(key: currentItem.key, named: currentItem.title))
    }
}

/// How a clip plays in the viewer: a clip of a few seconds loops like a picture that moves, a
/// longer one can open where it was left, and the viewer says where it was left when it closes. One that
/// is opened to have a frame chosen stands still.
struct ClipPlayback {
    var loops = false
    var startAt: Double?
    var isChoosing = false
    var left: (Double) -> Void = { _ in }
}

/// A clip at full size on the same canvas, with the system's own controls: the Studio's stage keeps its
/// room and a second look at a clip is not a reason to give up the first. Space plays and pauses, and
/// Picture in Picture keeps it playing small over whatever comes next. The frame it stands on goes to the
/// Studio, to be edited or set moving; while it is still, ← and → move by exactly one.
@MainActor
final class ClipPlayerView: ViewerSurface {
    let url: URL
    private let player: AVPlayer
    private let playback: ClipPlayback
    private var looper: AVPlayerLooper?
    private let playerView = AVPlayerView()
    private let title = ViewerTitle()
    private let save: ((@escaping @MainActor (String) -> Void) -> Void)?
    private let share: ((NSView) -> Void)?
    private var frames: ClipFrames?
    private var rateWatch: NSKeyValueObservation?
    private var taking = false
    private var errandButtons: [NSButton] = []

    init(
        url: URL, title name: String, save: ((@escaping @MainActor (String) -> Void) -> Void)?,
        share: ((NSView) -> Void)?, playback: ClipPlayback = ClipPlayback()
    ) {
        self.url = url
        self.save = save
        self.share = share
        self.playback = playback
        let item = AVPlayerItem(url: url)
        if playback.loops {
            let queue = AVQueuePlayer()
            looper = AVPlayerLooper(player: queue, templateItem: item)
            player = queue
        } else {
            player = AVPlayer(playerItem: item)
            if let start = playback.startAt, start > 0 {
                player.seek(
                    to: CMTime(seconds: start, preferredTimescale: 60_000), toleranceBefore: .zero,
                    toleranceAfter: playback.isChoosing ? .zero : .positiveInfinity)
            }
        }
        super.init(frame: .zero)
        playerView.controlsStyle = .floating
        playerView.videoGravity = .resizeAspect
        playerView.allowsPictureInPicturePlayback = true
        playerView.player = player
        addSubview(playerView)
        title.name.stringValue = name
        title.detail.isHidden = !playback.isChoosing
        title.detail.stringValue = StudioParcelWords.frameHint
        let saveButton = makeSymbolButton(
            "arrow.down.to.line", label: Localized.text("Save"), tip: Localized.text("Save")
        ) { [weak self] in self?.saveClip() }
        saveButton.answers(toCommand: "⌘S")
        let shareButton = makeSymbolButton(
            "square.and.arrow.up", label: Localized.text("Share"), tip: Localized.text("Share")
        ) { [weak self] in
            guard let self else { return }
            self.share?(self)
        }
        saveButton.isHidden = save == nil
        shareButton.isHidden = share == nil
        toolbar.leading = makeErrands()
        toolbar.title = title
        toolbar.trailing = [saveButton, shareButton, makeDoneButton()]
        rateWatch = player.observe(\.timeControlStatus) { [weak self] _, _ in
            MainThread.call { self?.standingChanged() }
        }
        Task { [weak self] in
            let frames = await ClipStills.frames(of: url)
            self?.frames = frames
            self?.standingChanged()
        }
    }

    /// What the Studio can make of the frame the clip stands on.
    private func makeErrands() -> [NSView] {
        let back = makeSymbolButton(
            "backward.frame", label: StudioParcelWords.earlier, tip: StudioParcelWords.earlier
        ) { [weak self] in self?.stepFrame(-1) }
        back.answers(to: "left")
        let on = makeSymbolButton(
            "forward.frame", label: StudioParcelWords.later, tip: StudioParcelWords.later
        ) { [weak self] in self?.stepFrame(1) }
        on.answers(to: "right")
        errandButtons = StudioErrand.picture.map { errand in
            let button = RowKit.ActionButton(title: errand.frameTitle) { [weak self] in self?.take(errand) }
            button.bezelStyle = .rounded
            button.font = MacTheme.Ramp.font(.control)
            button.image = NSImage(systemSymbolName: errand.symbol, accessibilityDescription: nil)
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
            button.toolTip = errand.hint
            button.answers(to: errand == .edit ? "e" : "a")
            return button
        }
        return [back, on] + errandButtons
    }

    /// Where the clip stands, said to the hundredth while it is still, because two neighbouring frames
    /// look alike and their numbers do not.
    private func standingChanged() {
        guard playback.isChoosing || !isPlaying else { return hideStanding() }
        let place = frames?.mark(at: seconds) ?? ClipFrames.label(seconds)
        title.detail.stringValue =
            playback.isChoosing && !isPlaying ? "\(place)  ·  \(StudioParcelWords.frameHint)" : place
        title.detail.isHidden = isPlaying
        title.invalidateIntrinsicContentSize()
        toolbar.needsLayout = true
    }

    private func hideStanding() {
        title.detail.isHidden = true
        title.invalidateIntrinsicContentSize()
        toolbar.needsLayout = true
    }

    private var seconds: Double {
        let now = CMTimeGetSeconds(player.currentTime())
        return now.isFinite ? now : 0
    }

    /// Moves a clip that stands still by exactly one frame.
    func stepFrame(_ step: Int) {
        guard let frames else { return }
        player.pause()
        let next = frames.step(from: seconds, by: step)
        player.seek(
            to: CMTime(seconds: next, preferredTimescale: 60_000), toleranceBefore: .zero, toleranceAfter: .zero
        ) { [weak self] _ in MainThread.call { self?.standingChanged() } }
    }

    /// Takes the frame on screen to the Studio. The clip stands still while it is read, and a second
    /// press while it is being read is not a second frame.
    func take(_ errand: StudioErrand) {
        guard !taking else { return }
        taking = true
        player.pause()
        for button in errandButtons { button.isEnabled = false }
        let place = frames.map { $0.moment($0.index(at: seconds)) } ?? seconds
        StudioCourier.carry(
            clip: url, named: title.name.stringValue, at: place, for: errand, in: window
        ) { [weak self] line in
            guard let self else { return }
            self.say(line)
            guard line != StudioParcelWords.fetching else { return }
            self.taking = false
            for button in self.errandButtons { button.isEnabled = true }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var focusTarget: NSView { playerView }

    var isPlaying: Bool { player.timeControlStatus != .paused }

    var hasControls: Bool { playerView.controlsStyle == .floating && playerView.player === player }

    var videoBounds: CGRect { playerView.videoBounds }

    var isReadyForDisplay: Bool { playerView.isReadyForDisplay }

    override func layout() {
        super.layout()
        playerView.frame = bounds
    }

    override func arrive() {
        if playback.isChoosing { standingChanged() } else { player.play() }
    }

    override func leave() {
        player.pause()
    }

    override func finish() {
        rateWatch = nil
        playback.left(seconds)
        player.pause()
        playerView.player = nil
    }

    func togglePlayback() {
        if player.timeControlStatus == .paused { player.play() } else { player.pause() }
    }

    override func handle(_ key: ViewerKey) -> Bool {
        switch key {
        case .advance:
            togglePlayback()
            return true
        case .save:
            saveClip()
            return true
        case .edit, .feed:
            take(key == .edit ? .edit : .animate)
            return true
        case .previous, .next:
            guard !isPlaying else { return false }
            stepFrame(key == .next ? 1 : -1)
            return true
        default:
            return false
        }
    }

    private func saveClip() {
        save? { [weak self] line in self?.say(line) }
    }
}

extension ViewerScrollView: KeyTwin {}

extension PictureGalleryView: PictureDrawing {
    var drawnPictures: [String] { [currentItem.key] }
}
