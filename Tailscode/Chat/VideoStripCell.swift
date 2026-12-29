import CodingAgentKit
import TailscodeCore
import UIKit

/// The videos of one turn as a strip of small squares (`VideoStrip`), so a turn that rendered ten
/// clips costs the height a turn's pictures do. Each tile is a first frame with a play mark, its
/// length and its name under it; a press plays it, a long press offers what a lone video offers, and
/// the last tile counts the ones the row could not hold and opens them. Only the tiles drawn are
/// asked for, and the height is the same whatever a fetch says.
final class VideoStripCell: UICollectionViewCell, RowGapCell {
    static let reuseID = "VideoStripCell"

    var onPlay: ((FileReference) -> Void)?
    /// Takes the clip to the Studio, as it ends or by a frame of it.
    var onStudio: ((FileReference, StudioErrand) -> Void)?
    var onRetry: ((FileReference) -> Void)?
    var onOpenAll: (() -> Void)?

    var gapAbove: CGFloat = 0 {
        didSet { setNeedsLayout() }
    }

    private var files: [FileReference] = []
    private var isOpen = false
    private var backend: (any CodingAgentBackend)?
    private var profileID = ""
    private var tiles: [VideoStripTile] = []
    private var listening: NSObjectProtocol?
    private static let inset = Theme.Spacing.l

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        if let listening { NotificationCenter.default.removeObserver(listening) }
        listening = nil
        clear()
        files = []
        backend = nil
        onPlay = nil
        onStudio = nil
        onRetry = nil
        onOpenAll = nil
    }

    func configure(files: [FileReference], isOpen: Bool, backend: (any CodingAgentBackend)?, profileID: String) {
        self.backend = backend
        self.profileID = profileID
        if files != self.files { clear() }
        self.files = files
        self.isOpen = isOpen
        if listening == nil {
            listening = NotificationCenter.default.addObserver(
                forName: NamedMediaStore.changed, object: nil, queue: .main
            ) { [weak self] note in
                let key = note.userInfo?[NamedMediaStore.keyInfo] as? String
                MainActor.assumeIsolated { self?.changed(key) }
            }
        }
        setNeedsLayout()
    }

    private func clear() {
        tiles.forEach { $0.removeFromSuperview() }
        tiles = []
    }

    private func changed(_ key: String?) {
        for tile in tiles where NamedMediaStore.key(tile.file) == key { tile.render() }
    }

    private func layout(in width: CGFloat) -> PictureGalleryLayout.Arrangement {
        VideoStrip.grid(
            count: files.count,
            side: PictureGalleryLayout.side(metrics: Theme.Chat.metrics, width: Double(width)),
            available: Double(width), isOpen: isOpen)
    }

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        let attributes = layoutAttributes.copy() as! UICollectionViewLayoutAttributes
        let width = max(0, layoutAttributes.size.width - 2 * Self.inset)
        attributes.size.height = ceil(gapAbove + CGFloat(VideoStrip.height(of: layout(in: width))))
        return attributes
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let arrangement = layout(in: max(0, bounds.width - 2 * Self.inset))
        while tiles.count > arrangement.tiles.count { tiles.removeLast().removeFromSuperview() }
        for place in arrangement.tiles {
            if place.index == tiles.count { add(files[place.index]) }
            let tile = tiles[place.index]
            tile.frame = CGRect(
                x: Self.inset + CGFloat(place.x), y: gapAbove + CGFloat(place.y),
                width: CGFloat(place.width), height: CGFloat(place.height + VideoStrip.nameHeight))
            let hidden = place.index == arrangement.tiles.count - 1 ? arrangement.hidden : 0
            tile.stand(at: place.index, of: files.count, hiding: hidden)
        }
    }

    private func add(_ file: FileReference) {
        let tile = VideoStripTile(file: file, profileID: profileID)
        tile.addAction(UIAction { [weak self, weak tile] _ in tile.map { self?.pressed($0) } }, for: .touchUpInside)
        tile.menu = { [weak self, weak tile] in tile.flatMap { self?.menu(for: $0) } }
        tiles.append(tile)
        contentView.addSubview(tile)
        NamedMediaStore.shared.read(file, backend: backend)
        tile.render()
    }

    private func pressed(_ tile: VideoStripTile) {
        if tile.counted > 0 {
            Theme.Haptics.tap()
            onOpenAll?()
            return
        }
        switch NamedMediaStore.shared.state(for: tile.file) {
        case .ready?: onPlay?(tile.file)
        case .failed(let failure)? where failure.isRetryable: onRetry?(tile.file)
        default: break
        }
    }

    private func menu(for tile: VideoStripTile) -> UIContextMenuConfiguration? {
        guard tile.counted == 0, case .ready(let ready)? = NamedMediaStore.shared.state(for: tile.file) else {
            return nil
        }
        return NamedVideoMenu.configuration(
            for: tile.file, ready: ready,
            keep: DownloadDesk.menu(for: DownloadSubject(tile.file, on: profileID, ready: ready)),
            play: { [weak self] in self?.onPlay?(tile.file) },
            studio: { [weak self] errand in self?.onStudio?(tile.file, errand) })
    }
}

/// One video of a strip: its first frame filling the square, and its name under it.
final class VideoStripTile: UIControl {
    let file: FileReference
    private let profileID: String
    private(set) var counted = 0
    var menu: (() -> UIContextMenuConfiguration?)?

    private let plate = UIView()
    private let poster = UIImageView()
    private let mark = UIImageView()
    private let length = PaddedLabel()
    private let more = PaddedLabel()
    private let keep = DownloadPill(.onSmallPicture)
    private let name = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var place = (index: 0, count: 1)

    init(file: FileReference, profileID: String) {
        self.file = file
        self.profileID = profileID
        super.init(frame: .zero)
        plate.backgroundColor = Theme.Color.assistantBubble
        plate.layer.cornerRadius = Theme.Radius.control
        plate.layer.cornerCurve = .continuous
        plate.layer.borderWidth = 1 / UIScreen.main.scale
        plate.layer.borderColor = UIColor.separator.cgColor
        plate.clipsToBounds = true
        plate.isUserInteractionEnabled = false
        poster.contentMode = .scaleAspectFill
        mark.contentMode = .center
        mark.tintColor = .white
        mark.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        mark.layer.cornerRadius = Self.markSide / 2
        mark.clipsToBounds = true
        for chip in [length, more] {
            chip.textColor = .white
            chip.backgroundColor = UIColor.black.withAlphaComponent(0.6)
            chip.layer.cornerRadius = 4
            chip.clipsToBounds = true
        }
        length.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        more.font = .systemFont(ofSize: CGFloat(PictureGalleryLayout.chipFontSize), weight: .bold)
        name.font = .systemFont(ofSize: 11)
        name.textColor = Theme.Color.secondaryLabel
        name.lineBreakMode = .byTruncatingMiddle
        name.text = MediaTileReading.name(of: file)
        spinner.color = Theme.Color.secondaryLabel
        spinner.hidesWhenStopped = true
        for view in [poster, mark, length, more, spinner] { plate.addSubview(view) }
        addSubview(plate)
        addSubview(name)
        addSubview(keep)
        isAccessibilityElement = true
        accessibilityTraits = [.button, .startsMediaSession]
        answersPointer(cornerRadius: Theme.Radius.control)
        isContextMenuInteractionEnabled = true
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (tile: VideoStripTile, _) in
            tile.plate.layer.borderColor = UIColor.separator.cgColor
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static let markSide: CGFloat = 26

    override var isHighlighted: Bool {
        didSet { plate.alpha = isHighlighted ? 0.7 : 1 }
    }

    /// Where the tile stands in its strip, and how many videos after it the strip only counts.
    func stand(at index: Int, of count: Int, hiding hidden: Int) {
        guard place != (index, count) || hidden != self.counted || accessibilityLabel == nil else { return }
        place = (index, count)
        self.counted = hidden
        more.text = PictureGalleryReading.badge(hidden: hidden)
        more.isHidden = hidden == 0
        keep.alpha = hidden == 0 ? 1 : 0
        accessibilityLabel = VideoStrip.spoken(
            name: MediaTileReading.name(of: file), index: index, count: count, hidden: hidden)
        setNeedsLayout()
    }

    /// Draws what the store knows of the file: its first frame, that it is on its way, or that a
    /// press tries it again.
    func render() {
        var symbol: String? = "play.fill"
        var clock: String?
        accessibilityValue = nil
        switch NamedMediaStore.shared.state(for: file) {
        case .ready(let ready)?:
            spinner.stopAnimating()
            poster.image = ready.poster.map { UIImage(cgImage: $0) }
            clock = MediaTileReading.progress(at: nil, of: ready.duration)
            keep.show(DownloadSubject(file, on: profileID, ready: ready))
        case .failed(let failure)?:
            spinner.stopAnimating()
            keep.show(nil)
            symbol = failure.isRetryable ? "arrow.clockwise" : "video.slash.fill"
            accessibilityValue = MediaTileReading.words(failure, name: MediaTileReading.name(of: file))
        default:
            symbol = nil
            keep.show(nil)
            spinner.startAnimating()
        }
        mark.isHidden = symbol == nil
        mark.image = symbol.flatMap {
            UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        }
        length.text = clock
        length.isHidden = clock == nil
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = bounds.width
        plate.frame = CGRect(x: 0, y: 0, width: side, height: bounds.height - CGFloat(VideoStrip.nameHeight))
        poster.frame = plate.bounds
        let middle = CGPoint(x: plate.bounds.midX, y: plate.bounds.midY)
        mark.frame = CGRect(
            x: middle.x - Self.markSide / 2, y: middle.y - Self.markSide / 2, width: Self.markSide,
            height: Self.markSide)
        spinner.center = middle
        let air: CGFloat = 3
        let clock = length.intrinsicContentSize
        length.frame = CGRect(
            x: air, y: plate.bounds.maxY - air - clock.height, width: clock.width, height: clock.height)
        let arrow = keep.intrinsicContentSize
        keep.frame = CGRect(x: side - air - arrow.width, y: air, width: arrow.width, height: arrow.height)
        let count = more.intrinsicContentSize
        more.frame = CGRect(
            x: side - air - count.width, y: plate.bounds.maxY - air - count.height, width: count.width,
            height: count.height)
        name.frame = CGRect(x: 0, y: plate.frame.maxY + 3, width: side, height: CGFloat(VideoStrip.nameHeight) - 3)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        menu?()
    }
}

/// What a long press on a named video offers, wherever it is drawn.
@MainActor
enum NamedVideoMenu {
    static func configuration(
        for file: FileReference, ready: NamedMediaStore.Ready, keep: [UIMenuElement], play: @escaping () -> Void,
        studio: @escaping @MainActor (StudioErrand) -> Void
    ) -> UIContextMenuConfiguration {
        UIContextMenuConfiguration.offering(
            identifier: nil, previewProvider: { NamedVideoPeek(ready: ready) }
        ) { _ in
            UIMenu(children: [
                UIAction(title: String(localized: "Play"), image: UIImage(systemName: "play.fill")) { _ in play() }
            ] + keep + [
                UIAction(title: String(localized: "Copy path"), image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.string = ServerFile.path(of: file) ?? file.path
                },
                StudioCourier.rows(StudioErrand.clip, act: studio),
            ])
        }
    }
}
