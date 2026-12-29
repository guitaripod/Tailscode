import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// A turn's pictures as a story (`PictureStory`): the newest scene first, its words over the picture that
/// shows where it ended up, the way there small beside it. `PictureStoryLayout` says where everything
/// stands; this only makes the cells near what is on screen.
///
/// The words arrive while the page is being read. A page at its top takes the new telling with a fade, and
/// one being read further down keeps what is under the reader's eyes where it is.
final class PictureStoryView: UIView {
    var onOpen: ((SeenPicture) -> Void)?

    private let backend: any CodingAgentBackend
    private let layout = PictureStoryCollectionLayout()
    private(set) lazy var grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private var feed: PictureFeed?
    private var pictures: [SeenPicture] = []
    private var dates: [Date] = []
    private(set) var story: PictureStory?
    private var opened: Set<Int> = []
    private var shapes: [String: Double] = [:]
    private var laidWidth: CGFloat = 0
    private var isRelayDue = false

    init(backend: any CodingAgentBackend) {
        self.backend = backend
        super.init(frame: .zero)
        grid.backgroundColor = .clear
        grid.alwaysBounceVertical = true
        grid.dataSource = self
        grid.delegate = self
        grid.register(PictureStoryWordsCell.self, forCellWithReuseIdentifier: PictureStoryWordsCell.reuseID)
        grid.register(PictureStoryTileCell.self, forCellWithReuseIdentifier: PictureStoryTileCell.reuseID)
        addSubview(grid)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _) in view.place() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        grid.frame = bounds
        guard room != laidWidth else { return }
        place()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    private var room: CGFloat {
        bounds.width - safeAreaInsets.left - safeAreaInsets.right - 2 * PictureStoryCollectionLayout.margin
    }

    func show(_ next: PictureStory, of feed: PictureFeed) {
        let isSame = self.feed == feed && story == next
        guard !isSame else { return }
        let isTelling = story != nil && story?.scenes != next.scenes
        if self.feed != feed {
            self.feed = feed
            pictures = feed.pictures
            dates = feed.sections.flatMap { section in section.pictures.map { _ in section.at } }
        }
        story = next
        guard laidWidth > 0 else { return }
        if isTelling, isAtTop, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: grid, duration: 0.35, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.place()
            }
        } else {
            place()
        }
    }

    private var isAtTop: Bool { grid.contentOffset.y + grid.adjustedContentInset.top < 40 }

    func scrollToTop() {
        grid.setContentOffset(CGPoint(x: 0, y: -grid.adjustedContentInset.top), animated: false)
    }

    /// Lays the page out again and keeps the scene being read under the reader's eyes.
    private func place() {
        guard let story, room > 0 else { return }
        laidWidth = room
        let held = isAtTop ? nil : anchor
        let traits = traitCollection
        layout.page = PictureStoryLayout(
            story: story, dates: dates, width: room, opened: opened, shape: { [unowned self] in self.shape(of: $0) },
            isGone: { [unowned self] in self.isGone($0) },
            measure: { text, words, width in
                PictureStoryWordsCell.height(of: words, as: text, width: width, traits: traits)
            })
        UIView.performWithoutAnimation {
            grid.reloadData()
            grid.layoutIfNeeded()
        }
        guard let held, let now = layout.page.items.first(where: { $0.picture == held.picture }) else { return }
        grid.contentOffset.y += now.y - held.y
    }

    /// The first picture on screen and where it stood.
    private var anchor: (picture: Int, y: Double)? {
        let top = grid.contentOffset.y + grid.adjustedContentInset.top - PictureStoryCollectionLayout.top
        return layout.page.items.first { $0.y >= top && $0.picture != nil }.flatMap { item in
            item.picture.map { ($0, item.y) }
        }
    }

    private func shape(of index: Int) -> Double? {
        guard pictures.indices.contains(index) else { return nil }
        let picture = pictures[index]
        if let known = shapes[picture.id] { return known }
        let store = AttachmentImageStore.shared
        guard let held = store.cachedThumbnail(picture.file, box: .small) ?? store.standIn(for: picture.file),
            held.size.height > 0
        else { return nil }
        let shape = held.size.width / held.size.height
        shapes[picture.id] = shape
        return shape
    }

    private func isGone(_ index: Int) -> Bool {
        guard pictures.indices.contains(index) else { return true }
        let store = AttachmentImageStore.shared
        return store.isGone(pictures[index].file) && store.standIn(for: pictures[index].file) == nil
    }

    /// A picture that stands at its own shape has arrived, or turned out to be gone, so the page is laid
    /// out again: once for all that land in one breath.
    private func landed(_ index: Int, wasKnown: Bool) {
        guard !wasKnown, !isRelayDue, let story,
            isGone(index) || story.scenes.contains(where: { $0.lead == index || $0.before == index })
        else { return }
        isRelayDue = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            self?.isRelayDue = false
            self?.place()
        }
    }

    func home(of page: String) -> PictureHome? {
        guard let index = pictures.firstIndex(where: { GalleryImage($0).id == page }),
            let item = layout.page.items.firstIndex(where: { $0.picture == index })
        else { return nil }
        return (grid.cellForItem(at: IndexPath(item: item, section: 0)) as? PictureStoryTileCell)?.home
    }

    #if DEBUG
        /// Opens the first folded scene, for a launch that photographs it.
        func stagedUnfold() {
            guard let more = layout.page.items.first(where: { if case .more = $0.kind { true } else { false } }) else { return }
            toggle(more.scene)
        }
    #endif

    private func toggle(_ scene: Int) {
        if opened.remove(scene) == nil { opened.insert(scene) }
        Theme.Haptics.selection()
        guard !UIAccessibility.isReduceMotionEnabled else { return place() }
        UIView.transition(with: grid, duration: 0.25, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.place()
        }
    }
}

extension PictureStoryView: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        layout.page.items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let item = layout.page.items[indexPath.item]
        guard let index = item.picture, pictures.indices.contains(index) else {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PictureStoryWordsCell.reuseID, for: indexPath) as! PictureStoryWordsCell
            cell.show(item, isWriting: story?.isWriting == true)
            return cell
        }
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: PictureStoryTileCell.reuseID, for: indexPath) as! PictureStoryTileCell
        let isPaired = layout.page.items.contains { $0.scene == item.scene && $0.kind.isBefore }
        cell.show(pictures[index], as: item, isPaired: isPaired, backend: backend) { [weak self] wasKnown in
            self?.landed(index, wasKnown: wasKnown)
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        if case .text = layout.page.items[indexPath.item].kind { return false }
        return true
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        let item = layout.page.items[indexPath.item]
        switch item.kind {
        case .text: break
        case .more, .fewer: toggle(item.scene)
        case .lead(let index), .before(let index), .tile(let index): onOpen?(pictures[index])
        }
    }
}

extension PictureStoryLayout.Kind {
    fileprivate var isBefore: Bool {
        if case .before = self { return true }
        return false
    }
}

/// Stands each item of a story's page where `PictureStoryLayout` put it.
private final class PictureStoryCollectionLayout: UICollectionViewLayout {
    static let margin: CGFloat = 16
    static let top: CGFloat = 10
    private static let bottom: CGFloat = 28

    var page = PictureStoryLayout(
        story: PictureStory.empty, dates: [], width: 0, shape: { _ in nil }, measure: { _, _, _ in 0 })
    {
        didSet { invalidateLayout() }
    }

    private var left: CGFloat { Self.margin + (collectionView?.safeAreaInsets.left ?? 0) }

    override var collectionViewContentSize: CGSize {
        CGSize(width: collectionView?.bounds.width ?? 0, height: page.height + Self.top + Self.bottom)
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        page.items.indices.filter { index in
            let item = page.items[index]
            return item.y + Self.top < rect.maxY && item.y + item.height + Self.top > rect.minY
        }.map(attributes)
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        page.items.indices.contains(indexPath.item) ? attributes(indexPath.item) : nil
    }

    private func attributes(_ index: Int) -> UICollectionViewLayoutAttributes {
        let item = page.items[index]
        let made = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: index, section: 0))
        made.frame = CGRect(x: left + item.x, y: item.y + Self.top, width: item.width, height: item.height)
        return made
    }
}

/// A line of a story's page: its title, what a scene came to, or the words that fold it again.
private final class PictureStoryWordsCell: UICollectionViewCell {
    static let reuseID = "PictureStoryWordsCell"
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.frame = contentView.bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(label)
        isAccessibilityElement = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static func height(of words: String, as text: PictureStoryLayout.Text, width: Double, traits: UITraitCollection) -> Double {
        let font = Theme.Ramp.font(text.role)
        let box = (words as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
            attributes: [.font: font], context: nil)
        return ceil(min(box.height, font.lineHeight * CGFloat(text.lines)))
    }

    func show(_ item: PictureStoryLayout.Item, isWriting: Bool) {
        layer.removeAnimation(forKey: Self.breath)
        guard case .text(let text, let words) = item.kind else {
            label.text = PictureStoryWords.fewer
            label.font = Theme.Ramp.font(.control)
            label.textColor = Theme.Color.accent
            label.numberOfLines = 1
            accessibilityLabel = label.text
            accessibilityTraits = .button
            return
        }
        label.text = words
        label.font = Theme.Ramp.font(text.role)
        label.textColor = text == .byline ? Theme.Color.special : UIColor.white.withAlphaComponent(text.ink)
        label.numberOfLines = text.lines
        accessibilityLabel = words
        accessibilityTraits = text == .says || text == .title ? .header : .staticText
        if text == .byline, isWriting { breathe() }
    }

    private static let breath = "reading"

    /// The line that says who is reading comes and goes slowly while they do.
    private func breathe() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let breath = CABasicAnimation(keyPath: "opacity")
        breath.fromValue = 1
        breath.toValue = 0.4
        breath.duration = 0.9
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        layer.add(breath, forKey: Self.breath)
    }
}

/// A picture of a story: a scene's own at its own shape, or a small square of the way there. The last
/// square of a folded scene counts what is behind it.
private final class PictureStoryTileCell: UICollectionViewCell {
    static let reuseID = "PictureStoryTileCell"

    private let picture = UIImageView()
    private let veil = UILabel()
    private let chip = UILabel()
    private let missing = UILabel()
    private var token = UUID()
    private var drawn: (id: String, isLarge: Bool)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = PictureFeedLayout.radius
        picture.layer.cornerCurve = .continuous
        picture.layer.borderColor = Theme.Color.accent.cgColor
        picture.backgroundColor = UIColor(white: 0.13, alpha: 1)
        veil.backgroundColor = UIColor.black.withAlphaComponent(0.58)
        veil.textColor = .white
        veil.textAlignment = .center
        veil.font = .monospacedDigitSystemFont(ofSize: 16, weight: .semibold)
        veil.layer.cornerRadius = PictureFeedLayout.radius
        veil.layer.cornerCurve = .continuous
        veil.clipsToBounds = true
        chip.font = .systemFont(ofSize: 11, weight: .semibold)
        chip.textColor = .white
        chip.textAlignment = .center
        chip.backgroundColor = UIColor.black.withAlphaComponent(0.66)
        chip.layer.cornerRadius = 10
        chip.layer.cornerCurve = .continuous
        chip.clipsToBounds = true
        missing.font = Theme.Ramp.font(.rowMeta)
        missing.textColor = UIColor.white.withAlphaComponent(0.6)
        missing.textAlignment = .center
        missing.numberOfLines = 3
        missing.text = ViewerWords.missing
        for view in [picture, veil, missing] {
            view.frame = contentView.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            contentView.addSubview(view)
        }
        contentView.addSubview(chip)
        isAccessibilityElement = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { picture.alpha = isHighlighted ? 0.7 : 1 }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = chip.intrinsicContentSize
        chip.frame = CGRect(x: 8, y: bounds.height - 28, width: size.width + 16, height: 20)
    }

    /// - Parameter landed: said once the picture is here or known to be gone, with whether its shape was
    ///   known when the page was laid out.
    func show(
        _ next: SeenPicture, as item: PictureStoryLayout.Item, isPaired: Bool, backend: any CodingAgentBackend,
        landed: @escaping (Bool) -> Void
    ) {
        var isLarge = false
        veil.isHidden = true
        chip.isHidden = true
        accessibilityLabel = "\(next.name), \(next.story)"
        accessibilityTraits = [.image, .button]
        switch item.kind {
        case .before:
            isLarge = true
            chip.isHidden = false
            chip.text = PictureStoryWords.before
        case .lead:
            isLarge = true
            chip.isHidden = !isPaired
            chip.text = PictureStoryWords.after
        case .more(let count, _):
            veil.isHidden = false
            veil.text = PictureStoryWords.more(count)
            accessibilityLabel = PictureStoryWords.spokenMore(count)
            accessibilityTraits = .button
        case .tile, .text, .fewer: break
        }
        picture.layer.borderWidth = next.isShown && !isLarge ? 2 : 0
        setNeedsLayout()
        load(next, isLarge: isLarge, backend: backend, landed: landed)
    }

    private func load(
        _ next: SeenPicture, isLarge: Bool, backend: any CodingAgentBackend, landed: @escaping (Bool) -> Void
    ) {
        let store = AttachmentImageStore.shared, file = next.file
        let box = isLarge ? Self.large : .small
        if let drawn, drawn == (next.id, isLarge), picture.image != nil { return }
        drawn = (next.id, isLarge)
        token = UUID()
        let mine = token
        let exact = store.cachedThumbnail(file, box: box)
        picture.image = exact ?? store.standIn(for: file)
        let wasKnown = picture.image != nil
        missing.isHidden = wasKnown || !store.isGone(file)
        guard exact == nil, !store.isGone(file) else { return }
        Task { [weak self] in
            let image = await store.thumbnail(for: file, box: box, using: backend)
            landed(wasKnown)
            guard let self, self.token == mine else { return }
            if let image { self.picture.image = image }
            self.missing.isHidden = self.picture.image != nil || !store.isGone(file)
        }
    }

    /// What a scene's own picture is cut to: the widest and tallest it is drawn on this device.
    private static var large: ThumbnailBox {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        return .pinnedWidth(isPad ? 680 : 400, maxHeight: isPad ? 340 : 270, scale: UIScreen.main.scale)
    }

    var home: PictureHome {
        PictureHome(
            view: picture, pixels: picture.bounds, cornerRadius: PictureFeedLayout.radius, image: picture.image)
    }
}
