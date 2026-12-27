import AppKit
import CodingAgentKit
import TailscodeCore

/// The videos of one turn as a strip of small squares (`VideoStrip`), so a turn that rendered ten
/// clips costs the height a turn's pictures do. Each tile is a first frame with a play mark, its
/// length, and its name under it. A press opens the clip in the viewer, a square being too small to
/// watch one in; the last tile counts the ones the row could not hold and opens them.
///
/// The tiles are placed by frame rather than constraint, asked again of Core whenever the row's
/// width changes, and only the ones drawn are read from the server.
@MainActor
final class VideoStripView: NSView {
    private let videos: [TranscriptRow.GalleryPicture]
    private let key: String
    private weak var context: TranscriptContext?
    private(set) var tiles: [Tile] = []
    private var isOpen: Bool
    private var laid: PictureGalleryLayout.Arrangement = .empty

    init(_ videos: [TranscriptRow.GalleryPicture], key: String, context: TranscriptContext) {
        self.videos = videos
        self.key = key
        self.context = context
        isOpen = context.isExpanded(key)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setAccessibilityRole(.group)
        setAccessibilityLabel(
            videos.map { MediaTileReading.name(of: $0.reference) }.joined(separator: ", "))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        let width = bounds.width > 1 ? bounds.width : CGFloat(ImagePreview.deskWidth)
        return NSSize(width: NSView.noIntrinsicMetric, height: CGFloat(VideoStrip.height(of: grid(at: width))))
    }

    private func grid(at width: CGFloat) -> PictureGalleryLayout.Arrangement {
        VideoStrip.grid(
            count: videos.count,
            side: PictureGalleryLayout.side(metrics: ChatLayout.metrics, width: Double(width)),
            available: Double(width), isOpen: isOpen)
    }

    override func layout() {
        super.layout()
        guard bounds.width > 1 else { return }
        let next = grid(at: bounds.width)
        guard next != laid else { return }
        if VideoStrip.height(of: next) != VideoStrip.height(of: laid) { invalidateIntrinsicContentSize() }
        laid = next
        while tiles.count > next.tiles.count { tiles.removeLast().removeFromSuperview() }
        for place in next.tiles {
            if place.index == tiles.count { add(videos[place.index].reference) }
            let tile = tiles[place.index]
            tile.frame = NSRect(
                x: place.x, y: place.y, width: place.width, height: place.height + VideoStrip.nameHeight)
            tile.stand(
                at: place.index, of: videos.count,
                hiding: place.index == next.tiles.count - 1 ? next.hidden : 0)
        }
    }

    private func add(_ reference: FileReference) {
        let tile = Tile(reference)
        tile.onPress = { [weak self, weak tile] in tile.map { self?.press($0) } }
        tile.onStudio = { [weak self] errand in self?.context?.studioMedia?(reference, errand, nil) }
        tile.onShare = { [weak self] anchor in self?.context?.shareMedia?(reference, anchor) }
        tiles.append(tile)
        addSubview(tile)
        if NamedMediaStore.shared.state(for: reference) == nil { context?.requestMedia?(reference, false) }
    }

    private func press(_ tile: Tile) {
        guard tile.counted > 0 else {
            context?.playMedia?(tile.reference, nil)
            return
        }
        isOpen = true
        context?.onToggle?(key, true)
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    /// One video of a strip: its first frame filling the square, and its name under it.
    final class Tile: NSView {
        let reference: FileReference
        private(set) var counted = 0
        var onPress: (() -> Void)?
        var onShare: ((NSView) -> Void)?
        var onStudio: ((StudioErrand) -> Void)?

        private let name: String
        private let plate = NSView()
        private let glyph = NSImageView()
        private let length: Chip
        private let more: Chip
        private let label: NSTextField
        private let spinner = NSProgressIndicator()
        private var isReady = false
        private var listening: NSObjectProtocol?

        init(_ reference: FileReference) {
            self.reference = reference
            name = MediaTileReading.name(of: reference)
            length = Chip(.monospacedDigitSystemFont(ofSize: 11, weight: .medium))
            more = Chip(.systemFont(ofSize: CGFloat(PictureGalleryLayout.chipFontSize), weight: .bold))
            label = RowKit.label(name, font: .systemFont(ofSize: 11), color: MacTheme.Color.secondaryLabel)
            super.init(frame: .zero)
            plate.wantsLayer = true
            plate.layer?.cornerRadius = CGFloat(ChatChrome.Radius.control)
            plate.layer?.cornerCurve = .continuous
            plate.layer?.masksToBounds = true
            plate.layer?.contentsGravity = .resizeAspectFill
            glyph.wantsLayer = true
            glyph.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
            glyph.layer?.cornerRadius = Self.markSide / 2
            glyph.contentTintColor = .white
            glyph.imageScaling = .scaleNone
            label.lineBreakMode = .byTruncatingMiddle
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.isDisplayedWhenStopped = false
            for view in [plate, glyph, spinner, length, more, label] {
                view.translatesAutoresizingMaskIntoConstraints = true
                addSubview(view)
            }
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            let key = NamedMediaStore.key(reference)
            listening = NotificationCenter.default.addObserver(
                forName: NamedMediaStore.changed, object: nil, queue: .main
            ) { [weak self] note in
                guard (note.userInfo?[NamedMediaStore.keyInfo] as? String) == key else { return }
                MainActor.assumeIsolated { self?.refresh() }
            }
            refresh()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        isolated deinit {
            if let listening { NotificationCenter.default.removeObserver(listening) }
        }

        private static let markSide: CGFloat = 26

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
        override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }

        /// Where the tile stands in its strip, and how many videos after it the strip only counts.
        func stand(at index: Int, of count: Int, hiding hidden: Int) {
            self.counted = hidden
            more.words = PictureGalleryReading.badge(hidden: hidden)
            let said = VideoStrip.spoken(name: name, index: index, count: count, hidden: hidden)
            setAccessibilityLabel(said)
            toolTip = hidden > 0 ? said : name
            needsLayout = true
        }

        /// Draws what the store knows of the file: its first frame, that it is on its way, or that
        /// a press tries it again.
        private func refresh() {
            var symbol: String? = "play.fill"
            isReady = false
            switch NamedMediaStore.shared.state(for: reference) {
            case .ready(let ready)?:
                isReady = true
                plate.layer?.contents = ready.poster
                length.words = MediaTileReading.progress(at: nil, of: ready.duration)
                setAccessibilityHelp(nil)
            case .failed(let failure)?:
                symbol = failure.isRetryable ? "arrow.clockwise" : "video.slash.fill"
                length.words = nil
                setAccessibilityHelp(MediaTileReading.words(failure, name: name))
            default:
                symbol = nil
                length.words = nil
            }
            glyph.isHidden = symbol == nil
            glyph.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .semibold))
            if symbol == nil { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
            needsLayout = true
            needsDisplay = true
        }

        override var wantsUpdateLayer: Bool { true }

        override func updateLayer() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                plate.layer?.backgroundColor = MacTheme.Color.canvasRaised.cgColor
            }
        }

        override func layout() {
            super.layout()
            let side = bounds.width
            let foot = bounds.height - CGFloat(VideoStrip.nameHeight)
            let air = CGFloat(PictureGalleryLayout.chipInset)
            plate.frame = NSRect(x: 0, y: 0, width: side, height: foot)
            glyph.frame = NSRect(
                x: (side - Self.markSide) / 2, y: (foot - Self.markSide) / 2, width: Self.markSide,
                height: Self.markSide)
            spinner.frame = NSRect(x: side / 2 - 8, y: foot / 2 - 8, width: 16, height: 16)
            length.setFrameOrigin(NSPoint(x: air, y: foot - air - length.frame.height))
            more.setFrameOrigin(NSPoint(x: side - air - more.frame.width, y: foot - air - more.frame.height))
            label.frame = NSRect(x: 0, y: foot + 2, width: side, height: CGFloat(VideoStrip.nameHeight) - 2)
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(
                NSTrackingArea(
                    rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self,
                    userInfo: nil))
        }

        override func mouseEntered(with event: NSEvent) { plate.alphaValue = 0.86 }
        override func mouseExited(with event: NSEvent) { plate.alphaValue = 1 }
        override func mouseDown(with event: NSEvent) {}

        override func mouseUp(with event: NSEvent) {
            guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            onPress?()
        }

        override func keyDown(with event: NSEvent) {
            if [49, 36, 76].contains(event.keyCode) { onPress?() } else { super.keyDown(with: event) }
        }

        override func accessibilityPerformPress() -> Bool {
            onPress?()
            return onPress != nil
        }

        override var focusRingMaskBounds: NSRect { plate.frame }

        override func drawFocusRingMask() {
            let radius = CGFloat(ChatChrome.Radius.control)
            NSBezierPath(roundedRect: plate.frame, xRadius: radius, yRadius: radius).fill()
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard isReady, counted == 0 else { return nil }
            let menu = NSMenu()
            menu.addItem(ClosureMenuItem(title: Localized.text("Play")) { [weak self] in self?.onPress?() })
            menu.addItem(
                ClosureMenuItem(title: Localized.text("Share…")) { [weak self] in
                    guard let self else { return }
                    self.onShare?(self)
                })
            menu.addItem(
                ClosureMenuItem(title: Localized.text("Copy path")) { [reference] in
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(
                        ServerFile.path(of: reference) ?? reference.path ?? "", forType: .string)
                })
            StudioCourier.items(StudioErrand.clip) { [weak self] in self?.onStudio?($0) }.forEach(menu.addItem)
            return menu
        }
    }

    /// White words on a dark plate over a first frame, sized to what they say and gone when they say
    /// nothing.
    private final class Chip: NSView {
        private let label = NSTextField(labelWithString: "")

        var words: String? {
            didSet {
                isHidden = words == nil
                label.stringValue = words ?? ""
                label.sizeToFit()
                label.setFrameOrigin(NSPoint(x: 3, y: 1))
                setFrameSize(NSSize(width: label.frame.width + 6, height: label.frame.height + 2))
            }
        }

        init(_ font: NSFont) {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor
            layer?.cornerRadius = 4
            label.font = font
            label.textColor = .white
            addSubview(label)
            isHidden = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }
    }
}
