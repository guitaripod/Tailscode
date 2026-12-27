import ImageIO
import TailscodeCore
import UIKit
import UniformTypeIdentifiers

/// Where something another app handed over goes: a new chat in one of the folders the person
/// works in, a question to a machine, or a chat already under way. What arrived stands at the top
/// so the choice is made looking at it, the likeliest places come first, and one press puts the
/// files in that composer with the words beside them, unsent.
@MainActor
final class HandoffSheetViewController: UIViewController {
    enum Destination: Hashable {
        case newChat(profileID: String, directory: String?)
        case chooseFolder(profileID: String)
        case ask(profileID: String)
        case chat(sessionID: String)
        case studio(StudioErrand)
    }

    struct Place: Hashable {
        let destination: Destination
        let title: String
        let subtitle: String?
        let symbol: String
        /// A subtitle that is a path keeps its head and its end; any other wraps.
        var subtitleIsPath = false
    }

    struct Choices {
        var folders: [Place] = []
        var machines: [Place] = []
        var chats: [Place] = []
    }

    private enum Section: Int, CaseIterable {
        case preview
        case folders
        case machines
        case chats
    }

    private enum Item: Hashable {
        case preview
        case place(Place)
    }

    private let handoff: Handoff
    private let choices: Choices
    private let onChoose: (Destination) -> Void
    private let onCancel: () -> Void
    private var chosen = false
    private var collection: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    static func present(
        from presenter: UIViewController, handoff: Handoff, choices: Choices,
        onChoose: @escaping (Destination) -> Void, onCancel: @escaping () -> Void
    ) {
        let sheet = HandoffSheetViewController(
            handoff: handoff, choices: choices, onChoose: onChoose, onCancel: onCancel)
        let nav = UINavigationController(rootViewController: sheet)
        if let presentation = nav.sheetPresentationController {
            presentation.detents = [.medium(), .large()]
            presentation.prefersGrabberVisible = true
            presentation.prefersScrollingExpandsWhenScrolledToEdge = false
        }
        presenter.present(nav, animated: true)
    }

    init(
        handoff: Handoff, choices: Choices, onChoose: @escaping (Destination) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.handoff = handoff
        self.choices = choices
        self.onChoose = onChoose
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Send to Tailscode")
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .cancel,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        configureCollection()
        apply()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard !chosen else { return }
        chosen = true
        onCancel()
    }

    private func configureCollection() {
        let layout = UICollectionViewCompositionalLayout.readableList { index in
            var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
            let section = Section(rawValue: index)
            config.headerMode = section == .preview ? .none : .supplementary
            config.showsSeparators = section != .preview
            return config
        }
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.delegate = self
        collection.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collection)
        NSLayoutConstraint.activate([
            collection.topAnchor.constraint(equalTo: view.topAnchor),
            collection.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let preview = UICollectionView.CellRegistration<HandoffPreviewCell, Item> {
            [weak self, handoff] cell, _, _ in
            cell.show(handoff) { self?.choose(.studio($0)) }
        }
        let row = UICollectionView.CellRegistration<UICollectionViewListCell, Place> {
            cell, _, place in
            var content = UIListContentConfiguration.subtitleCell()
            content.text = place.title
            content.secondaryText = place.subtitle
            content.image = UIImage(systemName: place.symbol)
            content.imageProperties.tintColor = Theme.Color.accent
            content.textProperties.font = Theme.Ramp.font(.rowTitle)
            content.textProperties.color = Theme.Color.label
            content.secondaryTextProperties.font = Theme.Ramp.font(.rowDetail)
            content.secondaryTextProperties.color = Theme.Color.secondaryLabel
            content.secondaryTextProperties.numberOfLines = place.subtitleIsPath ? 1 : 0
            content.secondaryTextProperties.lineBreakMode =
                place.subtitleIsPath ? .byTruncatingMiddle : .byWordWrapping
            cell.contentConfiguration = content
            var background = UIBackgroundConfiguration.listCell()
            background.backgroundColor = Theme.Color.groupedSurface
            cell.backgroundConfiguration = background
            cell.accessories = Self.leadsOn(place.destination) ? [.disclosureIndicator()] : []
            cell.accessibilityTraits.insert(.button)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, path in
            var content = UIListContentConfiguration.groupedHeader()
            content.text = self?.heading(for: Section(rawValue: path.section))
            header.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collection) {
            collection, path, item in
            switch item {
            case .preview:
                return collection.dequeueConfiguredReusableCell(using: preview, for: path, item: item)
            case .place(let place):
                return collection.dequeueConfiguredReusableCell(using: row, for: path, item: place)
            }
        }
        dataSource.supplementaryViewProvider = { collection, _, path in
            collection.dequeueConfiguredReusableSupplementary(using: header, for: path)
        }
    }

    /// A row that opens something more before the files land: the folder chooser.
    private static func leadsOn(_ destination: Destination) -> Bool {
        if case .chooseFolder = destination { return true }
        return false
    }

    private func heading(for section: Section?) -> String? {
        switch section {
        case .folders: String(localized: "Start a chat in")
        case .machines: String(localized: "Ask a question")
        case .chats: String(localized: "Add to a recent chat")
        case .preview, nil: nil
        }
    }

    private func apply() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.preview])
        snapshot.appendItems([.preview], toSection: .preview)
        for (section, places) in [
            (Section.folders, choices.folders), (.machines, choices.machines), (.chats, choices.chats),
        ] where !places.isEmpty {
            snapshot.appendSections([section])
            snapshot.appendItems(places.map(Item.place), toSection: section)
        }
        dataSource.apply(snapshot, animatingDifferences: false)
    }
}

extension HandoffSheetViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath)
        -> Bool
    {
        if case .place = dataSource.itemIdentifier(for: indexPath) { return true }
        return false
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard case .place(let place) = dataSource.itemIdentifier(for: indexPath) else { return }
        choose(place.destination)
    }

    private func choose(_ destination: Destination) {
        guard !chosen else { return }
        Theme.Haptics.tap()
        chosen = true
        let choose = onChoose
        dismiss(animated: true) { choose(destination) }
    }
}

/// The top of the sheet: what arrived, drawn as itself — pictures as pictures, files by their kind
/// and name — with one line that counts it and the first words when words came too. One picture or clip by
/// itself has the way to the Studio under it.
@MainActor
final class HandoffPreviewCell: UICollectionViewCell {
    private let strip = UIStackView()
    private let headline = UILabel()
    private let glimpse = UILabel()
    private let leftBehind = UILabel()
    private let studio = UIStackView()
    private var loads: [Task<Void, Never>] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        strip.axis = .horizontal
        strip.spacing = Theme.Spacing.s
        strip.alignment = .center
        headline.font = Theme.Ramp.font(.cardTitle)
        headline.textColor = Theme.Color.label
        headline.numberOfLines = 2
        headline.adjustsFontForContentSizeCategory = true
        glimpse.font = Theme.Ramp.font(.rowDetail)
        glimpse.textColor = Theme.Color.secondaryLabel
        glimpse.numberOfLines = 3
        glimpse.adjustsFontForContentSizeCategory = true
        let scroller = UIScrollView()
        scroller.showsHorizontalScrollIndicator = false
        scroller.translatesAutoresizingMaskIntoConstraints = false
        strip.translatesAutoresizingMaskIntoConstraints = false
        scroller.addSubview(strip)
        leftBehind.font = Theme.Ramp.font(.rowDetail)
        leftBehind.textColor = Theme.Color.warning
        leftBehind.numberOfLines = 0
        leftBehind.adjustsFontForContentSizeCategory = true
        studio.spacing = Theme.Spacing.s
        studio.distribution = .fillEqually
        let column = UIStackView(arrangedSubviews: [scroller, headline, glimpse, leftBehind, studio])
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.m),
            column.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l),
            column.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.l),
            column.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.m),
            strip.topAnchor.constraint(equalTo: scroller.contentLayoutGuide.topAnchor),
            strip.bottomAnchor.constraint(equalTo: scroller.contentLayoutGuide.bottomAnchor),
            strip.leadingAnchor.constraint(equalTo: scroller.contentLayoutGuide.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: scroller.contentLayoutGuide.trailingAnchor),
            strip.heightAnchor.constraint(equalTo: scroller.frameLayoutGuide.heightAnchor),
            scroller.heightAnchor.constraint(equalToConstant: Self.tile),
        ])
        backgroundConfiguration = {
            var background = UIBackgroundConfiguration.listCell()
            background.backgroundColor = Theme.Color.groupedSurface
            return background
        }()
        isAccessibilityElement = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static let tile: CGFloat = 76

    override func prepareForReuse() {
        super.prepareForReuse()
        loads.forEach { $0.cancel() }
        loads = []
    }

    func show(_ handoff: Handoff, onStudio: @escaping @MainActor (StudioErrand) -> Void) {
        strip.arrangedSubviews.forEach { $0.removeFromSuperview() }
        strip.superview?.isHidden = handoff.files.isEmpty
        for file in handoff.files.prefix(12) {
            strip.addArrangedSubview(tile(for: file))
        }
        headline.text = handoff.headline
        glimpse.text = handoff.words.map { HandoffPreviewCell.glimpse($0) }
        glimpse.isHidden = handoff.words == nil
        leftBehind.text = handoff.leftLine
        leftBehind.isHidden = handoff.leftLine == nil
        accessibilityLabel = [handoff.headline, glimpse.text, handoff.leftLine].compactMap { $0 }
            .joined(separator: ", ")
        offer(handoff.studioErrands, act: onStudio)
    }

    /// Side by side while both titles fit, and one under the other at the largest type.
    private func offer(_ errands: [StudioErrand], act: @escaping @MainActor (StudioErrand) -> Void) {
        studio.arrangedSubviews.forEach { $0.removeFromSuperview() }
        studio.isHidden = errands.isEmpty
        studio.axis = traitCollection.preferredContentSizeCategory >= .extraExtraLarge ? .vertical : .horizontal
        for errand in errands {
            var look = UIButton.Configuration.tinted()
            look.title = errand.title
            look.image = UIImage(systemName: errand.symbol)
            look.imagePadding = 6
            look.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
            look.baseForegroundColor = Theme.Color.accent
            look.baseBackgroundColor = Theme.Color.accent
            look.cornerStyle = .capsule
            look.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10)
            look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { words in
                var words = words
                words.font = Theme.Ramp.font(.panelFootnote)
                return words
            }
            studio.addArrangedSubview(
                UIButton(configuration: look, primaryAction: UIAction { _ in act(errand) }))
        }
        accessibilityCustomActions = errands.map { errand in
            UIAccessibilityCustomAction(name: errand.title) { _ in
                act(errand)
                return true
            }
        }
    }

    private static func glimpse(_ words: String) -> String {
        words.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    private func tile(for file: URL) -> UIView {
        let frame = UIView()
        frame.backgroundColor = Theme.Color.secondaryBackground
        frame.layer.cornerRadius = Theme.Radius.control
        frame.layer.cornerCurve = .continuous
        frame.clipsToBounds = true
        frame.translatesAutoresizingMaskIntoConstraints = false
        let type = UTType(filenameExtension: file.pathExtension)
        let picture = type?.conforms(to: .image) == true
        NSLayoutConstraint.activate([
            frame.heightAnchor.constraint(equalToConstant: Self.tile),
            frame.widthAnchor.constraint(equalToConstant: picture ? Self.tile : Self.tile * 1.6),
        ])
        if picture {
            let image = UIImageView()
            image.contentMode = .scaleAspectFill
            image.translatesAutoresizingMaskIntoConstraints = false
            frame.addSubview(image)
            NSLayoutConstraint.activate([
                image.topAnchor.constraint(equalTo: frame.topAnchor),
                image.bottomAnchor.constraint(equalTo: frame.bottomAnchor),
                image.leadingAnchor.constraint(equalTo: frame.leadingAnchor),
                image.trailingAnchor.constraint(equalTo: frame.trailingAnchor),
            ])
            let side = Self.tile * (window?.screen.scale ?? 3)
            loads.append(Task { [weak image] in
                let thumbnail = await Task.detached(priority: .userInitiated) {
                    Self.thumbnail(of: file, side: side)
                }.value
                image?.image = thumbnail
            })
            return frame
        }
        let symbol = UIImageView(image: UIImage(systemName: Handoff.symbol(for: type)))
        symbol.tintColor = Theme.Color.secondaryLabel
        symbol.contentMode = .scaleAspectFit
        symbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 22)
        let name = UILabel()
        name.text = file.lastPathComponent
        name.font = Theme.Ramp.font(.rowMeta)
        name.textColor = Theme.Color.secondaryLabel
        name.numberOfLines = 2
        name.textAlignment = .center
        name.lineBreakMode = .byTruncatingMiddle
        let stack = UIStackView(arrangedSubviews: [symbol, name])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.xs
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        frame.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: frame.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: frame.leadingAnchor, constant: Theme.Spacing.xs),
            stack.trailingAnchor.constraint(equalTo: frame.trailingAnchor, constant: -Theme.Spacing.xs),
        ])
        return frame
    }

    nonisolated private static func thumbnail(of file: URL, side: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map(UIImage.init)
    }
}
