import AppKit
import TailscodeCore

/// What this machine has made, newest first, always with its picture: the machine's folder merged with
/// this session's own, the renders on their way leading as tiles that each wear the sketch they are
/// painting or say what they are waiting for. It is a 112-point rail beside the stage, and under 960
/// points of window width a strip above the dock: the same tiles either way, 88 points square,
/// aspect-filled, eight apart, the one on stage ringed in the accent. Click puts a tile on stage, a
/// render as much as a picture; double-click opens a picture full size; a right click offers
/// everything that can be done with what is under it; and dragging a picture out hands Finder or
/// another app a file promise of the original bytes the machine wrote, never the thumbnail it is drawn
/// from.
@MainActor
final class StudioShelfView: NSView, NSCollectionViewDelegate {
    enum Orientation { case rail, strip }

    var orientation: Orientation = .rail {
        didSet {
            guard orientation != oldValue else { return }
            flow.scrollDirection = orientation == .rail ? .vertical : .horizontal
            scroll.hasVerticalScroller = orientation == .rail
            scroll.hasHorizontalScroller = orientation == .strip
            heading.isHidden = orientation == .strip
            applyInsets()
            needsLayout = true
            collection.reloadData()
        }
    }

    private weak var lane: (any StudioLane)?
    private let heading = StudioTheme.label(.sectionLabel, color: MacTheme.Color.secondaryLabel)
    private let note = StudioTheme.label(.panelFootnote, color: MacTheme.Color.secondaryLabel, lines: 6)
    private let scroll = NSScrollView()
    private let collection = StudioCollectionView()
    private let flow = NSCollectionViewFlowLayout()
    private var items: [StudioShelfItem] = []
    private var byID: [String: StudioShelfItem] = [:]
    /// The tile last scrolled to, so a render that reports several times a second does not hold the
    /// shelf in place under a hand that is scrolling it.
    private var broughtIntoView: String?
    private lazy var source = NSCollectionViewDiffableDataSource<Int, String>(collectionView: collection) {
        [weak self] collection, indexPath, id in
        let tile = collection.makeItem(withIdentifier: StudioTileItem.identifier, for: indexPath)
        guard let tile = tile as? StudioTileItem, let self, let lane = self.lane, let item = self.byID[id]
        else { return tile }
        tile.show(item, lane: lane, selected: lane.selectedTile == id)
        tile.onActivate = { [weak self] in self?.lane?.select(tile: id) }
        tile.onOpen = { [weak self] in
            self?.lane?.select(tile: id)
            self?.lane?.open(tile: id)
        }
        tile.menuProvider = { [weak self] in self?.menu(for: id) }
        return tile
    }

    init(lane: any StudioLane) {
        self.lane = lane
        super.init(frame: .zero)
        heading.setAccessibilityElement(false)
        flow.itemSize = NSSize(width: StudioTheme.tile, height: StudioTheme.tile)
        flow.minimumLineSpacing = StudioTheme.gutter
        flow.minimumInteritemSpacing = StudioTheme.gutter
        flow.scrollDirection = .vertical
        collection.collectionViewLayout = flow
        collection.delegate = self
        collection.isSelectable = true
        collection.allowsMultipleSelection = false
        collection.backgroundColors = [.clear]
        collection.register(StudioTileItem.self, forItemWithIdentifier: StudioTileItem.identifier)
        collection.setDraggingSourceOperationMask(.copy, forLocal: false)
        collection.setDraggingSourceOperationMask(.copy, forLocal: true)
        collection.groundMenu = { [weak self] in
            self?.lane.flatMap { StudioMenuRow.menu($0.shelfMenu()) }
        }
        scroll.documentView = collection
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        addSubview(heading)
        addSubview(scroll)
        addSubview(note)
        applyInsets()
        setAccessibilityRole(.list)
        _ = source
        reload()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    private func applyInsets() {
        flow.sectionInset =
            orientation == .rail
            ? NSEdgeInsets(top: 2, left: 12, bottom: 12, right: 12)
            : NSEdgeInsets(top: 4, left: 16, bottom: 4, right: 16)
    }

    /// The shelf the lane describes, applied as a difference so a job tile slides in rather than the
    /// column being rebuilt under a hand that is scrolling it.
    func reload(animated: Bool = true) {
        guard let lane else { return }
        let next = lane.shelf
        let ids = next.map(\.id)
        let changed = ids != items.map(\.id)
        let old = byID
        items = next
        byID = Dictionary(uniqueKeysWithValues: next.map { ($0.id, $0) })
        updateHeading(lane.shelfTitle)
        if changed {
            var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
            snapshot.appendSections([0])
            snapshot.appendItems(ids)
            let slide = animated && StudioTheme.motionAllowed && window != nil
            if slide {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = StudioTheme.tileSlide
                    source.apply(snapshot, animatingDifferences: true)
                }
            } else {
                source.apply(snapshot, animatingDifferences: false)
            }
        }
        for tile in collection.visibleItems().compactMap({ $0 as? StudioTileItem }) {
            guard let id = tile.itemID, let item = byID[id] else { continue }
            if old[id] != item || tile.isSelectedTile != (lane.selectedTile == id) {
                tile.show(item, lane: lane, selected: lane.selectedTile == id)
            }
        }
        refreshJobs()
        updateNote()
    }

    private func updateHeading(_ title: String) {
        let shown = title.uppercased()
        guard shown != heading.stringValue else { return }
        heading.stringValue = shown
        setAccessibilityLabel(title)
    }

    func refreshSelection() {
        guard let lane else { return }
        for tile in collection.visibleItems().compactMap({ $0 as? StudioTileItem }) {
            guard let id = tile.itemID else { continue }
            tile.setSelected(lane.selectedTile == id)
        }
        scrollSelectionIntoView()
    }

    /// Something was learned about one tile, which is asked for afresh rather than drawn again as it
    /// was: its words and its age may be what arrived.
    func refreshTile(_ id: String) {
        guard let lane, let held = items.firstIndex(where: { $0.id == id }) else { return }
        let item = lane.shelf.first { $0.id == id } ?? items[held]
        items[held] = item
        byID[id] = item
        for tile in collection.visibleItems().compactMap({ $0 as? StudioTileItem }) where tile.itemID == id {
            tile.show(item, lane: lane, selected: lane.selectedTile == id)
        }
    }

    /// The sketch and the sampler's count on each render's tile, moved in place: a frame changes one
    /// layer's contents and one badge and never the tile's size.
    func refreshJobs() {
        guard let lane else { return }
        for tile in collection.visibleItems().compactMap({ $0 as? StudioTileItem }) where tile.isJob {
            guard let id = tile.itemID else { continue }
            tile.setFace(lane.face(of: id))
        }
    }

    private func scrollSelectionIntoView() {
        guard let id = lane?.selectedTile else {
            broughtIntoView = nil
            return
        }
        guard id != broughtIntoView, let index = items.firstIndex(where: { $0.id == id }) else { return }
        broughtIntoView = id
        collection.scrollToItems(
            at: [IndexPath(item: index, section: 0)],
            scrollPosition: [.nearestVerticalEdge, .nearestHorizontalEdge])
    }

    /// Whether there is nothing here and nothing to say about it that the stage does not say already.
    var isBare: Bool { items.isEmpty && lane?.shelfNote == nil }

    private func updateNote() {
        let text = lane?.shelfNote ?? (items.isEmpty ? ImageGenLibraryWords.emptyTitle : "")
        let hidden = text.isEmpty
        guard text != note.stringValue || hidden != note.isHidden else { return }
        note.stringValue = text
        note.isHidden = hidden
        needsLayout = true
    }

    override func layout() {
        super.layout()
        switch orientation {
        case .rail:
            let headingHeight = StudioTheme.height(of: .sectionLabel)
            heading.frame = NSRect(x: 16, y: 6, width: bounds.width - 24, height: headingHeight)
            var top = headingHeight + 12
            if !note.isHidden {
                let height = note.attributedStringValue.boundingRect(
                    with: NSSize(width: bounds.width - 24, height: 400),
                    options: [.usesLineFragmentOrigin]).height
                note.frame = NSRect(x: 12, y: top, width: bounds.width - 24, height: ceil(height) + 2)
                top += ceil(height) + 12
            }
            scroll.frame = NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
        case .strip:
            let side = max(32, bounds.height - 8)
            flow.itemSize = NSSize(width: side, height: side)
            if !note.isHidden, items.isEmpty {
                note.frame = NSRect(x: 16, y: (bounds.height - 16) / 2, width: bounds.width - 32, height: 16)
            } else {
                note.frame = .zero
            }
            scroll.frame = bounds
        }
        if orientation == .rail { flow.itemSize = NSSize(width: StudioTheme.tile, height: StudioTheme.tile) }
    }

    private func menu(for id: String) -> NSMenu? {
        guard let lane, let item = byID[id] else { return nil }
        return StudioMenuRow.menu(lane.tileMenu(for: item))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        lane.flatMap { StudioMenuRow.menu($0.shelfMenu()) }
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        collectionView.deselectItems(at: indexPaths)
        guard let index = indexPaths.first?.item, items.indices.contains(index) else { return }
        lane?.select(tile: items[index].id)
    }

    func collectionView(
        _ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent
    ) -> Bool {
        guard let index = indexPaths.first?.item, items.indices.contains(index) else { return false }
        return !items[index].isJob
    }

    func collectionView(
        _ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath
    ) -> NSPasteboardWriting? {
        guard let lane, items.indices.contains(indexPath.item) else { return nil }
        let item = items[indexPath.item]
        return item.isJob ? nil : lane.promise(of: item)
    }
}

extension StudioShelfView: KeyRows {
    func answersPress(onRow row: Int, of list: NSView) -> Bool {
        items.indices.contains(row) && lane?.answersPress(onTile: items[row].id) == true
    }
}

/// A collection view that knows which tile a click landed on without selecting it, because on this
/// shelf a click acts and the one on stage is the one that wears the ring. Between the tiles a right
/// click is about the shelf.
@MainActor
final class StudioCollectionView: NSCollectionView {
    var groundMenu: (() -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let path = indexPathForItem(at: point),
            let tile = item(at: path) as? StudioTileItem
        else { return groundMenu?() }
        return tile.menuProvider?()
    }
}

/// A shelf tile as it travels in a drag: the machine's file as a promise, and the tile's name beside
/// it so a drag that never leaves the window is read as the tile it is.
final class StudioTilePromise: NSFilePromiseProvider, @unchecked Sendable {
    nonisolated(unsafe) var tileID = ""

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        super.writableTypes(for: pasteboard) + [StudioDrop.tileType]
    }

    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        if type == StudioDrop.tileType { return tileID }
        return super.pasteboardPropertyList(forType: type)
    }
}

@MainActor
struct StudioPromiseRequest {
    let item: StudioShelfItem
    let name: String
    let lane: any StudioLane
}

/// Writes the original bytes where Finder or another app asked for the file. The promise is kept
/// when the drop lands, not when the drag starts, so a drag that goes nowhere costs the machine no
/// download.
@MainActor
final class StudioPromiseSource: NSObject, NSFilePromiseProviderDelegate {
    static let shared = StudioPromiseSource()

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        (filePromiseProvider.userInfo as? StudioPromiseRequest)?.name ?? "picture.png"
    }

    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        .main
    }

    func filePromiseProvider(
        _ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
        completionHandler: @escaping (Error?) -> Void
    ) {
        nonisolated(unsafe) let finish = completionHandler
        let request = filePromiseProvider.userInfo as? StudioPromiseRequest
        guard let request else {
            finish(CocoaError(.fileNoSuchFile))
            return
        }
        Task { @MainActor in
            guard let file = await request.lane.tileFile(request.item) else {
                finish(CocoaError(.fileReadUnknown))
                return
            }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try FileManager.default.copyItem(at: file.url, to: url)
                }.value
                finish(nil)
            } catch {
                finish(error)
            }
        }
    }
}

/// One tile: a picture aspect-filled into eighty-eight points, the ring on the one on stage, and, for
/// a render, the sketch it is painting with the sampler's count and a line under it, or a symbol for
/// what it is waiting for.
@MainActor
final class StudioTileItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("studio.tile")

    var onActivate: (() -> Void)?
    var onOpen: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?
    private(set) var itemID: String?
    private(set) var isJob = false
    private(set) var isSelectedTile = false
    private var task: Task<Void, Never>?
    private var tile: StudioTileView? { view as? StudioTileView }

    override func loadView() {
        let tile = StudioTileView()
        tile.onClick = { [weak self] count in
            if count >= 2 { self?.onOpen?() } else { self?.onActivate?() }
        }
        tile.onMenu = { [weak self] in self?.menuProvider?() }
        view = tile
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        itemID = nil
        isJob = false
        tile?.reset()
    }

    func show(_ item: StudioShelfItem, lane: any StudioLane, selected: Bool) {
        let landed = isJob && !item.isJob
        let changed = itemID != item.id || landed
        itemID = item.id
        isJob = item.isJob
        isSelectedTile = selected
        if landed { tile?.endJob() }
        tile?.configure(item: item, selected: selected, tooltip: lane.tileTooltip(item))
        if item.isJob {
            task?.cancel()
            tile?.setFace(lane.face(of: item.id))
            return
        }
        guard changed || tile?.hasPicture == false else { return }
        task?.cancel()
        task = Task { [weak self, weak lane] in
            guard let lane else { return }
            let image = await lane.tileThumbnail(item)
            guard !Task.isCancelled, self?.itemID == item.id, image != nil || !landed else { return }
            self?.tile?.setPicture(image)
        }
    }

    func setSelected(_ selected: Bool) {
        isSelectedTile = selected
        tile?.setSelected(selected)
    }

    func setFace(_ face: StudioTileFace) { tile?.setFace(face) }
}

/// Who painted a picture, in the corner of its tile.
@MainActor
final class StudioMakerMark: NSView {
    static let side: CGFloat = 18
    private let symbol = NSImageView()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Self.side / 2
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        symbol.contentTintColor = .white
        addSubview(symbol)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ painter: PaintSource?) {
        isHidden = painter == nil
        guard let painter else { return }
        symbol.image = StudioTheme.symbol(painter == .cloud ? painter.symbol + ".fill" : painter.symbol, size: 9)
    }

    override func layout() {
        super.layout()
        symbol.frame = bounds
    }
}

@MainActor
final class StudioTileView: NSView {
    var onClick: ((Int) -> Void)?
    var onMenu: (() -> NSMenu?)?
    private(set) var hasPicture = false
    private(set) var face: StudioTileFace?
    private let picture = CALayer()
    private let ring = CALayer()
    private let wash = CALayer()
    private let bar = CALayer()
    private let unseen = CALayer()
    private let badge = StudioPill()
    private let length = StudioPill()
    private let glyph = NSImageView()
    private let maker = StudioMakerMark()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = false
        picture.contentsGravity = .resizeAspectFill
        picture.masksToBounds = true
        picture.cornerRadius = 12
        picture.cornerCurve = .continuous
        wash.cornerRadius = 12
        wash.cornerCurve = .continuous
        ring.cornerRadius = 12
        ring.cornerCurve = .continuous
        ring.borderWidth = 2
        ring.isHidden = true
        bar.isHidden = true
        unseen.cornerRadius = Self.dot / 2
        unseen.borderWidth = 1.5
        unseen.isHidden = true
        layer?.addSublayer(wash)
        layer?.addSublayer(picture)
        layer?.addSublayer(bar)
        layer?.addSublayer(ring)
        layer?.addSublayer(unseen)
        glyph.imageScaling = .scaleProportionallyDown
        addSubview(glyph)
        addSubview(badge)
        addSubview(length)
        addSubview(maker)
        maker.isHidden = true
        badge.isHidden = true
        length.isHidden = true
        setAccessibilityRole(.button)
        restyle()
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The mark on a picture that landed while something else was on the stage.
    private static let dot: CGFloat = 10

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func themeChanged() { restyle() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            wash.backgroundColor = MacTheme.Color.canvasRaised.cgColor
            ring.borderColor = MacTheme.Color.accent.cgColor
            bar.backgroundColor = MacTheme.Color.accent.cgColor
            unseen.backgroundColor = MacTheme.Color.accent.cgColor
            unseen.borderColor = MacTheme.Color.canvas.cgColor
        }
        glyph.contentTintColor = MacTheme.Color.tertiaryLabel
    }

    func reset() {
        picture.contents = nil
        hasPicture = false
        face = nil
        unseen.isHidden = true
        ring.isHidden = true
        bar.isHidden = true
        badge.isHidden = true
        length.isHidden = true
        maker.isHidden = true
        glyph.image = nil
        picture.opacity = 1
    }

    func configure(item: StudioShelfItem, selected: Bool, tooltip: String) {
        toolTip = tooltip
        let fallback: String
        switch (item.kind, item.isJob) {
        case (.clip, true): fallback = Localized.text("Rendering")
        case (.clip, false): fallback = Localized.text("Clip")
        case (.picture, true): fallback = Localized.text("Painting")
        case (.picture, false): fallback = Localized.text("Picture")
        }
        setAccessibilityLabel(item.words.isEmpty ? fallback : item.words)
        setAccessibilityValue(item.painter?.title)
        maker.show(item.painter)
        setSelected(selected)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        unseen.isHidden = !item.isUnseen
        CATransaction.commit()
        if item.isMissing {
            glyph.image = StudioTheme.symbol("exclamationmark.triangle", size: 16)
            glyph.contentTintColor = MacTheme.Color.danger
        } else if item.kind == .clip {
            glyph.image = StudioTheme.symbol("play.fill", size: 16)
            glyph.contentTintColor = MacTheme.Color.tertiaryLabel
        } else if !hasPicture {
            glyph.image = StudioTheme.symbol("photo", size: 18)
        }
        glyph.isHidden = hasPicture && !item.isMissing
        picture.opacity = item.isMissing ? 0.35 : 1
        if let text = item.badge, !item.isJob {
            length.text = text
            length.isHidden = false
        } else {
            length.isHidden = true
        }
        needsLayout = true
    }

    func setSelected(_ selected: Bool) {
        ring.isHidden = !selected
        setAccessibilitySelected(selected)
    }

    func setPicture(_ image: NSImage?) {
        hasPicture = image != nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = image
        CATransaction.commit()
        glyph.isHidden = hasPicture
    }

    /// What a render's tile wears for now. One that is waiting or has not come has no picture yet, and
    /// says so with a symbol.
    func setFace(_ next: StudioTileFace) {
        guard next != face else { return }
        face = next
        hasPicture = next.sketch != nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = next.sketch
        bar.isHidden = next.fraction == nil
        CATransaction.commit()
        glyph.isHidden = hasPicture
        glyph.image = next.symbol.flatMap { StudioTheme.symbol($0, size: 16) }
        glyph.contentTintColor =
            next.isFailed && !next.isRefused ? MacTheme.Color.danger : MacTheme.Color.tertiaryLabel
        badge.text = next.badge ?? ""
        badge.isHidden = next.badge == nil
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    /// The render has landed: its sketch stays until the picture's own copy takes its place.
    func endJob() {
        face = nil
        bar.isHidden = true
        badge.isHidden = true
        glyph.image = nil
        glyph.contentTintColor = MacTheme.Color.tertiaryLabel
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [picture, wash, ring] { layer.frame = bounds }
        if let fraction = face?.fraction {
            bar.frame = CGRect(
                x: 0, y: bounds.height - 3, width: bounds.width * CGFloat(max(0, min(1, fraction))), height: 3)
        }
        unseen.frame = CGRect(
            x: bounds.width - Self.dot - 5, y: 5, width: Self.dot, height: Self.dot)
        CATransaction.commit()
        glyph.frame = NSRect(x: bounds.midX - 12, y: bounds.midY - 12, width: 24, height: 24)
        let size = badge.fittingSize
        badge.frame = NSRect(x: 6, y: 6, width: size.width, height: size.height)
        maker.frame = NSRect(
            x: 5, y: bounds.height - 5 - StudioMakerMark.side, width: StudioMakerMark.side, height: StudioMakerMark.side)
        let long = length.fittingSize
        length.frame = NSRect(
            x: bounds.width - 6 - long.width, y: bounds.height - 6 - long.height, width: long.width,
            height: long.height)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onClick?(2) }
        super.mouseDown(with: event)
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?(1)
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let menu = onMenu?() else { return false }
        menu.popUp(positioning: nil, at: NSPoint(x: bounds.midX, y: bounds.midY), in: self)
        return true
    }
}
