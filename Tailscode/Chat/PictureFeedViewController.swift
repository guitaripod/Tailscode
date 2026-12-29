import CodingAgentKit
import TailscodeCore
import UIKit

/// What the model saw: every picture of one turn, the newest work first, under the words the agent
/// said on the way. A press on a square opens the viewer out of it, over the turn's pictures in the
/// order they were made. A turn still at work adds to the page as it goes, and what the reader is
/// looking at stays where it is.
///
/// It opens on the story of them (`PictureStoryView`), where the turn has enough for one; the plain squares
/// of everything stand beside it.
final class PictureFeedViewController: UIViewController {
    private var feed: PictureFeed
    private let backend: any CodingAgentBackend
    private var filter = PictureFeed.Filter.all
    private var sections: [PictureFeed.Section] = []
    private let layout = PictureFeedCollectionLayout()
    private lazy var grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private let filters = UISegmentedControl()
    private lazy var storyView = PictureStoryView(backend: backend)
    private let prompt: String?
    private var beta: UIBarButtonItem?
    /// The page is on its story rather than its squares.
    private var isStory = true
    private var stories: (any NSObjectProtocol)?
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    var turn: String { feed.turn }
    var isOpenTurn: Bool { feed.isOpen }

    /// - Parameter prompt: what the person asked for, which the model that names the scenes reads.
    init(feed: PictureFeed, backend: any CodingAgentBackend, prompt: String?) {
        self.feed = feed
        self.backend = backend
        self.prompt = prompt
        super.init(nibName: nil, bundle: nil)
        stories = NotificationCenter.default.addObserver(
            forName: PictureDirector.didChange, object: nil, queue: .main
        ) { [weak self] note in
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated {
                guard let self, self.isViewLoaded, PictureDirector.isAbout(self.feed.turn, note) else { return }
                self.tell()
            }
        }
    }

    isolated deinit {
        if let stories { NotificationCenter.default.removeObserver(stories) }
        PictureDirector.shared.putAway(feed.turn)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The page as it is presented: a tall sheet in the dark the viewer opens in, so a picture is seen
    /// on the same ground in both.
    static func sheet(
        _ feed: PictureFeed, backend: any CodingAgentBackend, prompt: String? = nil
    ) -> UINavigationController {
        let host = UINavigationController(
            rootViewController: PictureFeedViewController(feed: feed, backend: backend, prompt: prompt))
        host.overrideUserInterfaceStyle = .dark
        host.modalPresentationStyle = .pageSheet
        host.sheetPresentationController?.prefersGrabberVisible = true
        return host
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        grid.backgroundColor = .clear
        grid.alwaysBounceVertical = true
        grid.dataSource = self
        grid.delegate = self
        grid.register(PictureFeedTileCell.self, forCellWithReuseIdentifier: PictureFeedTileCell.reuseID)
        grid.register(
            PictureFeedWordsView.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
            withReuseIdentifier: PictureFeedWordsView.reuseID)
        grid.frame = view.bounds
        grid.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(grid)
        storyView.frame = view.bounds
        storyView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        storyView.onOpen = { [weak self] in self?.open($0) }
        view.addSubview(storyView)

        titleLabel.font = Theme.Ramp.font(.rowTitleStrong)
        subtitleLabel.font = Theme.Ramp.font(.panelFootnote)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.6)
        titleLabel.textColor = .white
        let titles = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        titles.axis = .vertical
        titles.alignment = .center
        navigationItem.titleView = titles
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })

        let badge = BetaBadge(feature: .pictureStory) { [weak self] in
            guard let self else { return [] }
            return self.storyView.story?.reportLines(pictures: self.feed.count) ?? []
        }
        let beta = UIBarButtonItem(customView: badge)
        if #available(iOS 26, *) { beta.hidesSharedBackground = true }
        navigationItem.leftBarButtonItem = beta
        self.beta = beta

        filters.addAction(UIAction { [weak self] _ in self?.choose() }, for: .valueChanged)
        toolbarItems = [.flexibleSpace(), UIBarButtonItem(customView: filters), .flexibleSpace()]
        fill()
    }

    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(
                title: String(localized: "Close"), action: #selector(closeFromKeyboard),
                input: UIKeyCommand.inputEscape),
            UIKeyCommand(title: PictureStoryWords.story, action: #selector(storyFromKeyboard), input: "s"),
        ] + PictureFeed.Filter.allCases.map { filter in
            UIKeyCommand(
                title: filter.title, action: #selector(chooseFromKeyboard), input: "\(filter.rawValue + 1)",
                propertyList: filter.rawValue)
        }
    }

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    @objc private func closeFromKeyboard() { dismiss(animated: true) }

    @objc private func chooseFromKeyboard(_ command: UIKeyCommand) {
        guard let filter = (command.propertyList as? Int).flatMap(PictureFeed.Filter.init) else { return }
        choose(.squares(filter))
    }

    @objc private func storyFromKeyboard() { choose(.story) }

    override func viewWillLayoutSubviews() {
        layout.minimum =
            traitCollection.horizontalSizeClass == .regular ? PictureFeedLayout.desk : PictureFeedLayout.phone
        super.viewWillLayoutSubviews()
    }

    /// What the page can be turned to: the story where there is one, and the squares by kind where there
    /// is more than one kind.
    private enum Page: Equatable {
        case story
        case squares(PictureFeed.Filter)

        var title: String {
            switch self {
            case .story: PictureStoryWords.story
            case .squares(let filter): filter.title
            }
        }
    }

    private var pages: [Page] = []

    private var page: Page { isStory ? .story : .squares(filter) }

    private func choose() {
        guard pages.indices.contains(filters.selectedSegmentIndex) else { return }
        choose(pages[filters.selectedSegmentIndex])
    }

    private func choose(_ next: Page) {
        guard next != page, pages.contains(next) else { return }
        isStory = next == .story
        if case .squares(let chosen) = next { filter = chosen } else { filter = .all }
        Theme.Haptics.selection()
        fill()
        if isStory {
            storyView.scrollToTop()
        } else {
            grid.setContentOffset(CGPoint(x: 0, y: -grid.adjustedContentInset.top), animated: false)
        }
    }

    /// The pages the turn has now. One that has no story, or has lost it, stands on its squares.
    private func turnPages() {
        let kinds = PictureFeed.Filter.allCases.dropFirst().filter { !feed.newestFirst($0).isEmpty }
        let squares: [PictureFeed.Filter] = kinds.count > 1 ? PictureFeed.Filter.allCases : [.all]
        let next = (PictureStory.isWorthTelling(feed) ? [.story] : []) + squares.map(Page.squares)
        if next != pages {
            pages = next
            filters.removeAllSegments()
            for (index, page) in pages.enumerated() {
                filters.insertSegment(withTitle: page.title, at: index, animated: false)
            }
        }
        if !pages.contains(page) {
            isStory = pages.contains(.story)
            filter = .all
        }
        filters.selectedSegmentIndex = pages.firstIndex(of: page) ?? 0
        filters.sizeToFit()
        navigationController?.setToolbarHidden(pages.count < 2, animated: false)
    }

    private func tell() {
        guard isStory, let story = PictureDirector.shared.show(feed, prompt: prompt) else { return }
        storyView.show(story, of: feed)
    }

    /// The turn worked on. Newer stretches arrive above, so a reader who has scrolled away from the top
    /// is moved down by exactly what was added and sees nothing move.
    func update(_ next: PictureFeed) {
        guard next != feed else { return }
        feed = next
        guard isViewLoaded else { return }
        let before = layout.collectionViewContentSize.height
        let isReading = grid.contentOffset.y + grid.adjustedContentInset.top > 40
        fill()
        grid.layoutIfNeeded()
        let grown = layout.collectionViewContentSize.height - before
        if isReading, grown > 0 { grid.contentOffset.y += grown }
    }

    private func fill() {
        titleLabel.text = feed.title
        subtitleLabel.text = feed.subtitle
        turnPages()
        storyView.isHidden = !isStory
        grid.isHidden = isStory
        beta?.isHidden = !isStory
        sections = feed.newestFirst(filter)
        if isStory { return tell() }
        layout.stretches = sections.map {
            PictureFeedCollectionLayout.Stretch(count: $0.pictures.count, words: $0.words)
        }
        UIView.performWithoutAnimation { grid.reloadData() }
    }

    /// Opens the viewer out of a square, over what the filter shows in the order it was made.
    func open(_ picture: SeenPicture) {
        let pages = sections.reversed().flatMap(\.pictures).map(GalleryImage.init)
        guard let start = pages.firstIndex(where: { $0.seen?.id == picture.id }) else { return }
        Theme.Haptics.tap()
        var companion = ImageViewerViewController.Companion()
        companion.album = PictureAlbum(feed: feed)
        present(
            ImageViewerViewController(
                items: pages, startIndex: start, backend: backend, homes: { [weak self] in self?.home(of: $0) },
                companion: companion),
            animated: false)
    }

    #if DEBUG
        /// Opens the square at a place counted from the newest, for a launch that photographs the way in.
        func stagedOpen(_ place: Int) {
            let shown = sections.flatMap { $0.pictures.reversed() }
            if shown.indices.contains(place) { open(shown[place]) }
        }

        func stagedUnfold() { storyView.stagedUnfold() }
    #endif

    private func home(of page: String) -> PictureHome? {
        if isStory { return storyView.home(of: page) }
        for (section, stretch) in sections.enumerated() {
            guard let item = stretch.pictures.firstIndex(where: { GalleryImage($0).id == page }) else { continue }
            return (grid.cellForItem(at: IndexPath(item: item, section: section)) as? PictureFeedTileCell)?.home
        }
        return nil
    }
}

extension PictureFeedViewController: UICollectionViewDataSource, UICollectionViewDelegate {
    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].pictures.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: PictureFeedTileCell.reuseID, for: indexPath) as! PictureFeedTileCell
        cell.configure(sections[indexPath.section].pictures[indexPath.item], backend: backend)
        return cell
    }

    func collectionView(
        _ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath
    ) -> UICollectionReusableView {
        let words = collectionView.dequeueReusableSupplementaryView(
            ofKind: kind, withReuseIdentifier: PictureFeedWordsView.reuseID, for: indexPath) as! PictureFeedWordsView
        words.show(sections[indexPath.section].words)
        return words
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        open(sections[indexPath.section].pictures[indexPath.item])
    }
}

/// What the agent said before a stretch of its work.
private final class PictureFeedWordsView: UICollectionReusableView {
    static let reuseID = "PictureFeedWordsView"
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 3
        label.textColor = UIColor.white.withAlphaComponent(0.78)
        label.frame = bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(label)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ words: String?) {
        label.font = PictureFeedCollectionLayout.font(traitCollection)
        label.text = words
    }
}

/// One picture's square: the picture filling it, which version it is, and a frame of the accent round
/// the ones the chat itself shows.
private final class PictureFeedTileCell: UICollectionViewCell {
    static let reuseID = "PictureFeedTileCell"

    private let picture = UIImageView()
    private let chip = UILabel()
    private let missing = UILabel()
    private var token = UUID()
    private var shown: SeenPicture?

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = PictureFeedLayout.radius
        picture.layer.cornerCurve = .continuous
        picture.layer.borderColor = Theme.Color.accent.cgColor
        picture.backgroundColor = UIColor(white: 0.13, alpha: 1)
        picture.frame = contentView.bounds
        picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(picture)
        chip.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        chip.textColor = .white
        chip.textAlignment = .center
        chip.backgroundColor = UIColor.black.withAlphaComponent(0.62)
        chip.layer.cornerRadius = 9
        chip.layer.cornerCurve = .continuous
        chip.clipsToBounds = true
        contentView.addSubview(chip)
        missing.font = Theme.Ramp.font(.rowMeta)
        missing.textColor = UIColor.white.withAlphaComponent(0.6)
        missing.textAlignment = .center
        missing.numberOfLines = 3
        missing.text = ViewerWords.missing
        missing.isHidden = true
        contentView.addSubview(missing)
        isAccessibilityElement = true
        accessibilityTraits = [.image, .button]
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { picture.alpha = isHighlighted ? 0.7 : 1 }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = chip.intrinsicContentSize
        chip.frame = CGRect(x: 6, y: bounds.height - 24, width: size.width + 12, height: 18)
        missing.frame = bounds.insetBy(dx: 8, dy: 8)
    }

    func configure(_ next: SeenPicture, backend: any CodingAgentBackend) {
        let isSame = shown?.id == next.id
        shown = next
        picture.layer.borderWidth = next.isShown ? 2.5 : 0
        chip.isHidden = next.versions < 2
        chip.text = "\(next.version)/\(next.versions)"
        accessibilityLabel = "\(next.name), \(next.story)"
        setNeedsLayout()
        guard !isSame || picture.image == nil else { return }
        token = UUID()
        missing.isHidden = true
        let store = AttachmentImageStore.shared, file = next.file
        picture.image = store.cachedThumbnail(file, box: .small) ?? store.standIn(for: file)
        guard picture.image == nil else { return }
        let mine = token
        Task { [weak self] in
            let image = await store.thumbnail(for: file, box: .small, using: backend)
            guard let self, self.token == mine else { return }
            self.picture.image = image
            self.missing.isHidden = image != nil || !store.isGone(file)
        }
    }

    var home: PictureHome {
        PictureHome(
            view: picture, pixels: picture.bounds, cornerRadius: PictureFeedLayout.radius, image: picture.image)
    }
}
