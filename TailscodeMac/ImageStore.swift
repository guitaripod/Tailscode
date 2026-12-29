import AppKit
import CodingAgentKit
import TailscodeCore

/// A decoded picture crossing back from the decode task to the main actor, exactly once.
///
/// `image` is the picture at its own size, for the viewer that shows it pixel for pixel; `preview`
/// is the same picture reduced to what a tile or a thumbnail can draw, decoded once, so a gallery
/// of sixteen screenshots repaints from sixteen small bitmaps rather than scaling sixteen full ones
/// on every draw.
struct DecodedImage: @unchecked Sendable {
    let image: NSImage
    let preview: NSImage
    let data: Data
    let pixelWidth: Int
    let pixelHeight: Int
    /// What holding this picture costs in bytes: the server's own bytes and the preview's pixels.
    /// The picture at its own size is decoded only when the viewer shows it and is not counted.
    let cost: Int

    init(image: NSImage, preview: NSImage? = nil, data: Data, pixelWidth: Int, pixelHeight: Int) {
        self.image = image
        self.preview = preview ?? image
        self.data = data
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        let drawn = preview?.representations.first.map { $0.pixelsWide * $0.pixelsHigh }
        cost = data.count + (drawn ?? pixelWidth * pixelHeight) * 4
    }

    /// The longest side a preview keeps, in pixels: twice the tallest tile the layout draws on a
    /// retina display, so a preview is never upscaled.
    static let previewPixels = 1200
}

/// A view that shows pictures out of the store, and would ask for one again if it were let go of.
@MainActor
protocol PictureDrawing: NSView {
    /// The pictures it shows, by the keys the store has them under.
    var drawnPictures: [String] { get }
}

extension PictureDrawing {
    /// Whether it is within a screen of being seen, which is where the transcript fetches what a row wants.
    fileprivate var isNear: Bool {
        guard window != nil else { return false }
        guard let clip = enclosingScrollView?.contentView else { return true }
        return clip.bounds.insetBy(dx: 0, dy: -ImageStore.reach(of: clip)).intersects(convert(bounds, to: clip))
    }
}

/// The pictures the transcript has shown: decoded ones in memory keyed by row so a repaint is a
/// lookup, and every byte ever fetched on disk keyed by the server path — a conversation reopened
/// shows its pictures from the first frame, and a bridge that takes thirty seconds to answer
/// costs each picture exactly once.
@MainActor
final class ImageStore {
    static let shared = ImageStore()

    private var entries: [String: DecodedImage] = [:]
    private var order: [String] = []
    private var icons: [String: NSImage] = [:]
    private var iconOrder: [String] = []
    private var shapes: [String: CGSize] = [:]
    private let drawers = NSHashTable<NSView>.weakObjects()
    /// The pictures whose server said they are no longer there, by the keys their rows ask under.
    private var gone: Set<String> = []
    /// The gallery's ear while it is open: a page whose bytes were still being fetched repaints
    /// the moment they land.
    var onStored: ((String) -> Void)?

    private init() {}

    func entry(forKey key: String) -> DecodedImage? {
        entries[key]
    }

    func isGone(_ key: String) -> Bool { gone.contains(key) }

    /// The server no longer has this picture. What is drawn of it stays; an open viewer says so.
    func markGone(_ key: String) {
        guard gone.insert(key).inserted else { return }
        onStored?(key)
    }

    /// The pixel size of a picture whose bytes are in hand but not yet decoded, one just sent, or
    /// of one decoded before and let go of since, so its row is laid out at its own shape from the
    /// first frame instead of a placeholder's.
    func shape(forKey key: String) -> CGSize? {
        shapes[key]
    }

    func store(shape: CGSize, forKey key: String) {
        shapes[key] = shape
        while shapes.count > 512, let first = shapes.keys.first { shapes.removeValue(forKey: first) }
    }

    /// The pixel size written in a picture's header, read without decoding it.
    nonisolated static func pixelSize(of data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return nil }
        return CGSize(width: width, height: height)
    }

    /// The most decoded pictures kept, and the most bytes they may take together. A screenshot is
    /// a megabyte or four of its own bytes and as much again as a preview, so a count alone let
    /// forty-eight of them hold three hundred megabytes.
    static let mostPictures = 48
    static let mostBytes = 96 * 1024 * 1024

    private(set) var heldBytes = 0

    /// How far beyond what a transcript shows its pictures are fetched and kept.
    static func reach(of clip: NSView) -> CGFloat { max(clip.bounds.height, 400) }

    /// Keeps what `view` shows for as long as it is near enough to be seen.
    func keep(for view: some PictureDrawing) { drawers.add(view) }

    /// What the views that are near show, or only those in a window somebody can see.
    private func drawn(inSight: Bool = false) -> Set<String> {
        drawers.allObjects.reduce(into: []) { keys, view in
            guard let view = view as? PictureDrawing, view.isNear else { return }
            guard !inSight || view.window?.occlusionState.contains(.visible) == true else { return }
            keys.formUnion(view.drawnPictures)
        }
    }

    /// Decoded pictures are kept across chat switches, bounded by count and by bytes: past either
    /// the least recently decoded is released — its bytes are still on disk, one frame away. The
    /// newest is always kept, whatever it weighs, and so is every picture a view near enough to be
    /// seen shows: that one would be asked for again at once, and coming back would push out the
    /// next, so a screen of more screenshots than the bound holds decoded them without end.
    func store(_ entry: DecodedImage, forKey key: String) {
        heldBytes += entry.cost - (entries[key]?.cost ?? 0)
        entries[key] = entry
        store(shape: CGSize(width: entry.pixelWidth, height: entry.pixelHeight), forKey: key)
        onStored?(key)
        order.removeAll { $0 == key }
        order.append(key)
        guard isOver(Self.mostBytes) else { return }
        trim(toBytes: Self.mostBytes, sparing: drawn().union([key]))
    }

    private func isOver(_ bytes: Int) -> Bool { order.count > Self.mostPictures || heldBytes > bytes }

    /// Releases the least recently decoded pictures but for `spared` until no more than `bytes` are held.
    private func trim(toBytes bytes: Int, sparing spared: Set<String>) {
        for key in order where isOver(bytes) && !spared.contains(key) {
            heldBytes -= entries.removeValue(forKey: key)?.cost ?? 0
            order.removeAll { $0 == key }
        }
    }

    /// Gives decoded pictures back when the Mac is short of memory or nobody is looking: half the
    /// bound, or all of them, but for those somebody has in sight.
    func relieve(_ depth: ReliefDepth) {
        trim(toBytes: depth == .all ? 0 : Self.mostBytes / 2, sparing: drawn(inSight: true))
        if depth == .all {
            icons = [:]
            iconOrder = []
        }
    }

    func icon(forKey key: String) -> NSImage? {
        icons[key]
    }

    /// The little pictures link cards wear, kept apart from the transcript's own so a chat full of
    /// cards cannot push a screenshot out. Bounded the same way: past the cap the least recently
    /// stored is released, and its bytes are one cached fetch away.
    func store(icon: NSImage, forKey key: String) {
        icons[key] = icon
        iconOrder.removeAll { $0 == key }
        iconOrder.append(key)
        while iconOrder.count > 96 {
            icons[iconOrder.removeFirst()] = nil
        }
    }

    /// The picture reduced to `DecodedImage.previewPixels` on its long side and decoded at once,
    /// honouring its orientation; nil when the source will not make one.
    nonisolated private static func preview(of source: CGImageSource) -> NSImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: DecodedImage.previewPixels,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return NSImage(cgImage: thumbnail, size: .zero)
    }

    /// The decode, off the main actor: a large PNG decoded on the UI loop is a visible freeze.
    nonisolated static func decode(_ data: Data) -> DecodedImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let image = NSImage(cgImage: cgImage, size: .zero)
        return DecodedImage(
            image: image, preview: preview(of: source) ?? image, data: data,
            pixelWidth: cgImage.width, pixelHeight: cgImage.height)
    }
}

/// The bytes of every picture on disk, mirroring the Linux cache's shape under this platform's
/// cache root. Keyed by the server path of the file — the same screenshot re-read in a later
/// turn is the same bytes.
enum ImageDisk {
    private static let keep: TimeInterval = 30 * 86_400
    private static let cap = 256 << 20

    private static var directory: URL {
        let base =
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                "Library/Caches")
        return base.appendingPathComponent("tailscode/images", isDirectory: true)
    }

    /// How much room the pictures kept for opening chats faster take on disk.
    static func bytesUsed() -> Int {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.fileSizeKey],
                options: .skipsHiddenFiles)) ?? []
        return files.reduce(0) {
            $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    /// Lets go of every kept picture. They are copies of what the servers hold, fetched again the
    /// next time a row asks for one.
    static func clear() {
        try? FileManager.default.removeItem(at: directory)
    }

    static func load(_ reference: FileReference) -> Data? {
        #if DEBUG
            if let staged = staged(reference) { return staged }
        #endif
        return PictureFiling.name(of: reference).flatMap(read)
    }

    #if DEBUG
        private static let stageLock = NSLock()
        nonisolated(unsafe) private static var stage: [String: String] = [:]

        /// Stands files of this Mac in for pictures a server would have, by the address each is asked
        /// for by, so a staged turn goes the way a real one does from the first ask on.
        static func stage(_ pictures: [PictureWorkDemo.Staged]) {
            stageLock.withLock {
                for picture in pictures { picture.file.url.map { stage[$0] = picture.source } }
            }
        }

        private static func staged(_ reference: FileReference) -> Data? {
            guard let url = reference.url else { return nil }
            let whole = url.range(of: "&fit=", options: .backwards).map { String(url[..<$0.lowerBound]) } ?? url
            return stageLock.withLock { stage[whole] }.flatMap { FileManager.default.contents(atPath: $0) }
        }
    #endif

    /// A copy filed by path alone, by a build from before each version had a name of its own: what
    /// is left of a picture whose server no longer has it.
    static func loadOlder(_ reference: FileReference) -> Data? {
        PictureFiling.olderName(of: reference).flatMap(read)
    }

    private static func read(_ identity: String) -> Data? {
        let file = directory.appendingPathComponent(identity)
        guard let data = try? Data(contentsOf: file) else { return nil }
        CacheDiet.touch(file)
        return data
    }

    static func save(_ data: Data, for reference: FileReference) {
        guard let identity = PictureFiling.name(of: reference) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent(identity), options: .atomic)
        CacheDiet.prune(directory, keep: keep, cap: cap)
    }
}

/// A picture in the flow is a thumbnail, not a poster: the transcript is for reading, and a
/// picture in it is a reference — small, scaled to fit, one click from the full-window viewer.
///
/// A row that has no picture yet draws a placeholder of a fixed size and says that it wants bytes.
/// It does not say when: the placeholder is a fixed frame and the thumbnail that replaces it is the
/// picture's own shape, so a decode that lands above the viewport is a height change above whoever
/// has scrolled back. Which of those wants are worth crossing the tailnet for right now is the
/// transcript's judgement, made against where the row actually sits.
@MainActor
enum ImageRowView {
    /// A picture as a thumbnail: never taller than the table's bound, as wide as its proportions
    /// make it, with its filename as the tooltip and the accessibility label rather than a caption
    /// row under it. Its row is exactly the picture and hugs its width, which is what lets the
    /// column set consecutive pictures side by side in one strip.
    static func make(
        _ reference: FileReference, mine: Bool, key: String, context: TranscriptContext
    ) -> NSView {
        let maxHeight = CGFloat(
            ImagePreview.deskBound(ChatLayout.metrics.imageMaxHeight, mine: mine))
        let name =
            reference.filename
            ?? reference.path.map { URL(fileURLWithPath: $0, isDirectory: false).lastPathComponent }
            ?? "file"
        let isImage = (reference.mime ?? "").hasPrefix("image/")
        guard isImage, !(context.isImageRefused?(key) ?? false) else {
            let caption = RowKit.label(
                "", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
            caption.attributedStringValue = RowKit.symbolText(
                "paperclip", name, font: MacTheme.Ramp.font(.panelFootnote),
                color: MacTheme.Color.secondaryLabel)
            return caption
        }

        if let entry = ImageStore.shared.entry(forKey: key) {
            let size = PictureThumb.size(
                pixels: CGSize(width: entry.pixelWidth, height: entry.pixelHeight),
                maxHeight: maxHeight, maxWidth: PictureThumb.widest)
            let imageView = PictureView(image: entry.image)
            imageView.pictureKey = key
            ImageStore.shared.keep(for: imageView)
            let toast = context.toast
            imageView.pictureMenu = { [weak imageView] in
                PictureDesk.menu(
                    key: key, name: name, reference: reference, in: { imageView?.window },
                    open: { context.openImage?(key, name) }, say: { toast?($0) })
            }
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.wantsLayer = true
            imageView.layer?.cornerRadius = CGFloat(ChatChrome.Radius.control)
            imageView.layer?.masksToBounds = true
            imageView.translatesAutoresizingMaskIntoConstraints = false
            imageView.setContentHuggingPriority(.required, for: .horizontal)
            NSLayoutConstraint.activate([
                imageView.widthAnchor.constraint(equalToConstant: size.width),
                imageView.heightAnchor.constraint(equalToConstant: size.height),
            ])
            let open = context.openImage
            imageView.addGestureRecognizer(
                ClickRelay { open?(key, name) })
            imageView.onPress = { open?(key, name) }
            HoverPlate.attach(
                to: imageView, placement: .behind(NSEdgeInsets(top: 3, left: 3, bottom: 3, right: 3)),
                radius: CGFloat(ChatChrome.Radius.control))
            imageView.setAccessibilityRole(.button)
            imageView.setAccessibilityLabel(Localized.text("Open %@", name))
            imageView.toolTip = name
            imageView.flowWidth = size.width
            return imageView
        }
        let shape = ImageStore.shared.shape(forKey: key)
        let size =
            shape.map {
                PictureThumb.size(pixels: $0, maxHeight: maxHeight, maxWidth: PictureThumb.widest)
            } ?? PictureThumb.placeholder(maxHeight: maxHeight)
        let frame = GroundView(cornerRadius: CGFloat(ChatChrome.Radius.control), fill: MacTheme.Color.canvasRaised)
        frame.translatesAutoresizingMaskIntoConstraints = false
        frame.setContentHuggingPriority(.required, for: .horizontal)
        let label = RowKit.label(
            shape == nil ? Localized.text("%@ — loading…", name) : "",
            font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel)
        frame.addSubview(label)
        NSLayoutConstraint.activate([
            frame.widthAnchor.constraint(equalToConstant: size.width),
            frame.heightAnchor.constraint(equalToConstant: size.height),
            label.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: frame.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: frame.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(lessThanOrEqualTo: frame.trailingAnchor, constant: -6),
        ])
        frame.toolTip = name
        frame.flowWidth = size.width
        context.requestImage?(reference, key)
        return frame
    }

    /// A thumbnail that opens the way a button does: clicked, pressed with Space or Return once Full
    /// Keyboard Access puts it in the Tab loop, or pressed by VoiceOver. A picture that only a
    /// mouse could open was a picture a keyboard user could see and never reach.
    final class PictureView: NSImageView, KeyboardPressable, PictureStanding, PictureDrawing {
        var onPress: (() -> Void)?
        /// The picture this thumbnail is, as the conversation's gallery names it.
        var pictureKey: String?
        var drawnPictures: [String] { pictureKey.map { [$0] } ?? [] }
        /// What a right click on the thumbnail offers.
        var pictureMenu: (() -> NSMenu)?

        override func menu(for event: NSEvent) -> NSMenu? { pictureMenu?() ?? super.menu(for: event) }

        func pictureStand(for key: String) -> PictureStand? {
            guard key == pictureKey, let image else { return nil }
            return PictureStand(
                view: self, rect: bounds, radius: CGFloat(ChatChrome.Radius.control), picture: image,
                setOut: { [weak self] out in self?.alphaValue = out ? 0 : 1 })
        }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
        override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
        override var focusRingMaskBounds: NSRect { bounds }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func drawFocusRingMask() {
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }

        override func keyDown(with event: NSEvent) {
            guard [49, 36, 76].contains(event.keyCode), let onPress else {
                return super.keyDown(with: event)
            }
            onPress()
        }

        override func accessibilityPerformPress() -> Bool {
            onPress?()
            return onPress != nil
        }
    }

    /// A click gesture that carries its closure, for image views built in static functions.
    private final class ClickRelay: NSClickGestureRecognizer {
        private let handler: () -> Void

        init(handler: @escaping () -> Void) {
            self.handler = handler
            super.init(target: nil, action: nil)
            target = self
            action = #selector(fire)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        @objc private func fire() {
            handler()
        }
    }
}

/// A window unowned by any controller — a picture viewer, a summary reader — that holds itself
/// open in a shared registry until the person closes it, and Esc closes it like the panel it is.
@MainActor
class FloatingWindow: NSWindow {
    private static var open: [FloatingWindow] = []

    override init(
        contentRect: NSRect, styleMask style: NSWindow.StyleMask,
        backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool
    ) {
        super.init(
            contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        isReleasedWhenClosed = false
        Self.open.append(self)
    }

    /// The name every window of one kind remembers its size and place under, so the next one opens
    /// where the last was left rather than at a size somebody already had to fix once.
    private var frameMemory: String?

    /// Puts the window where the last one of its kind was left, and says whether there was one.
    @discardableResult
    func restoreFrame(named name: String) -> Bool {
        frameMemory = name
        return setFrameUsingName(name)
    }

    override func close() {
        if let frameMemory { saveFrame(usingName: frameMemory) }
        super.close()
        Self.open.removeAll { $0 === self }
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }
}
