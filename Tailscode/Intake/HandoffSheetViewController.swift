import TailscodeCore
import UIKit

/// Where something another app handed over goes: the chat that was open when it arrived, a new chat
/// in one of the folders the person works in, a chat already under way, or a question to a machine.
/// What arrived stands at the top so the choice is made looking at it, the likeliest places come
/// first, each in its own colour, and one press puts the files in that composer with the words
/// beside them, unsent.
@MainActor
final class HandoffSheetViewController: UIViewController {
    enum Destination: Hashable {
        case newChat(profileID: String, directory: String?)
        case chooseFolder(profileID: String)
        case ask(profileID: String)
        case chat(sessionID: String)
        case studio(StudioErrand)
    }

    /// A folder or a machine, drawn as a tile in its own colour.
    struct Place: Equatable {
        let destination: Destination
        let title: String
        let subtitle: String?
        let symbol: String
        let tint: UIColor
        /// What a screen reader is told where the tile's own words lean on the heading over it.
        var spoken: String?
    }

    /// A chat, drawn as the row it is everywhere else.
    struct Chat: Equatable {
        let sessionID: String
        let facts: ChatRowFacts
    }

    struct Choices: Equatable {
        var open: Chat?
        var folders: [Place] = []
        var chats: [Chat] = []
        var machines: [Place] = []
    }

    private enum Section: Hashable {
        case preview
        case open
        case folders
        case chats
        case machines

        var isTiled: Bool { self == .folders || self == .machines }
    }

    private enum Item: Hashable {
        case preview
        case place(Destination)
    }

    private let handoff: Handoff
    private var choices: Choices
    private let onChoose: (Destination) -> Void
    private let onCancel: () -> Void
    private var chosen = false
    /// Once a finger has been on the list nothing in it moves: the row aimed at is the row pressed.
    private var isSettled = false
    private var places: [Destination: Place] = [:]
    private var chats: [Destination: Chat] = [:]
    private var collection: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    /// A share brings the app forward from behind another one, and the system is already animating that,
    /// so the sheet stands there when the app arrives instead of climbing up after it.
    static func arrivesWithTheApp(_ state: UIApplication.State) -> Bool { state != .active }

    @discardableResult
    static func present(
        from presenter: UIViewController, handoff: Handoff, choices: Choices,
        onChoose: @escaping (Destination) -> Void, onCancel: @escaping () -> Void
    ) -> HandoffSheetViewController {
        let sheet = HandoffSheetViewController(
            handoff: handoff, choices: choices, onChoose: onChoose, onCancel: onCancel)
        let nav = UINavigationController(rootViewController: sheet)
        nav.modalPresentationStyle = .pageSheet
        if let presentation = nav.sheetPresentationController {
            presentation.detents = [.medium(), .large()]
            presentation.prefersGrabberVisible = true
            presentation.prefersScrollingExpandsWhenScrolledToEdge = true
        }
        presenter.present(nav, animated: !arrivesWithTheApp(UIApplication.shared.applicationState))
        return sheet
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
        apply(animated: false)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard !chosen, navigationController?.isBeingDismissed != false else { return }
        chosen = true
        onCancel()
    }

    /// The places as the servers have now told them. A share often starts the app, so the sheet
    /// opens on the listing this device kept and the chats of today land a moment later.
    func update(_ next: Choices) {
        guard !isSettled, !chosen, next != choices else { return }
        choices = next
        guard isViewLoaded else { return }
        apply(animated: view.window != nil)
    }

    private func configureCollection() {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            guard let section = self?.section(at: index) else { return nil }
            guard section.isTiled else {
                var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
                config.headerMode = section == .preview ? .none : .supplementary
                config.showsSeparators = section == .chats
                let list = UICollectionViewCompositionalLayout.readableSection(using: config, environment: environment)
                if section == .preview { list.contentInsets.top = Theme.Spacing.xs }
                return list
            }
            return HandoffTileCell.section(in: environment)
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
        configureDataSource()
    }

    private func configureDataSource() {
        let preview = UICollectionView.CellRegistration<HandoffPreviewCell, Item> {
            [weak self, handoff] cell, _, _ in
            cell.show(handoff) { self?.choose(.studio($0)) }
        }
        let tile = UICollectionView.CellRegistration<HandoffTileCell, Place> { cell, _, place in
            cell.show(place)
        }
        let row = UICollectionView.CellRegistration<ChatRowCell, Chat> { [weak self] cell, path, chat in
            let isOpen = self?.section(at: path.section) == .open
            cell.surfaceTint = isOpen ? { Self.openSurface($0) } : nil
            cell.contentConfiguration = ChatRowConfiguration(facts: chat.facts)
            cell.accessories = isOpen ? [Self.addMark] : []
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, path in
            var content = UIListContentConfiguration.groupedHeader()
            let section = self?.section(at: path.section)
            content.text = section.flatMap { Self.heading(for: $0) }
            if section?.isTiled == true { content.directionalLayoutMargins.leading += Theme.Spacing.m }
            header.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collection) {
            [weak self] collection, path, item in
            if case .place(let destination) = item {
                if let chat = self?.chats[destination] {
                    return collection.dequeueConfiguredReusableCell(using: row, for: path, item: chat)
                }
                if let place = self?.places[destination] {
                    return collection.dequeueConfiguredReusableCell(using: tile, for: path, item: place)
                }
            }
            return collection.dequeueConfiguredReusableCell(using: preview, for: path, item: item)
        }
        dataSource.supplementaryViewProvider = { collection, _, path in
            collection.dequeueConfiguredReusableSupplementary(using: header, for: path)
        }
    }

    private func section(at index: Int) -> Section? { dataSource?.sectionIdentifier(for: index) }

    /// The chat that was on screen wears the accent, so the likeliest answer is the first one seen.
    private static func openSurface(_ state: UICellConfigurationState) -> UIColor? {
        let strength: CGFloat = state.isHighlighted || state.isSelected ? 0.3 : 0.16
        return UIColor { traits in
            Theme.Color.groupedSurface.resolvedColor(with: traits)
                .mixed(with: Theme.Color.accent.resolvedColor(with: traits), fraction: strength)
        }
    }

    private static var addMark: UICellAccessory {
        let mark = UIImageView(
            image: UIImage(
                systemName: "plus.circle.fill",
                withConfiguration: UIImage.SymbolConfiguration(textStyle: .title2)))
        mark.tintColor = Theme.Color.accent
        return .customView(configuration: .init(customView: mark, placement: .trailing()))
    }

    private static func heading(for section: Section) -> String? {
        switch section {
        case .open: String(localized: "This chat")
        case .folders: String(localized: "Start a chat in")
        case .chats: String(localized: "Add to a recent chat")
        case .machines: String(localized: "Ask a question")
        case .preview: nil
        }
    }

    private func apply(animated: Bool) {
        places = Dictionary(
            (choices.folders + choices.machines).map { ($0.destination, $0) }, uniquingKeysWith: { first, _ in first })
        let listed = [choices.open].compactMap { $0 } + choices.chats
        chats = Dictionary(
            listed.map { (.chat(sessionID: $0.sessionID), $0) }, uniquingKeysWith: { first, _ in first })
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.preview])
        snapshot.appendItems([.preview], toSection: .preview)
        let sections: [(Section, [Destination])] = [
            (.open, choices.open.map { [.chat(sessionID: $0.sessionID)] } ?? []),
            (.folders, choices.folders.map(\.destination)),
            (.chats, choices.chats.map { .chat(sessionID: $0.sessionID) }),
            (.machines, choices.machines.map(\.destination)),
        ]
        for (section, destinations) in sections where !destinations.isEmpty {
            snapshot.appendSections([section])
            snapshot.appendItems(destinations.map(Item.place), toSection: section)
        }
        let shown = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { $0 != .preview && shown.contains($0) })
        dataSource.apply(snapshot, animatingDifferences: animated && !UIAccessibility.isReduceMotionEnabled)
    }
}

extension HandoffSheetViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        isSettled = true
        return dataSource.itemIdentifier(for: indexPath) != .preview
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath)
        -> Bool
    {
        dataSource.itemIdentifier(for: indexPath) != .preview
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard case .place(let destination) = dataSource.itemIdentifier(for: indexPath) else { return }
        choose(destination)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { isSettled = true }

    private func choose(_ destination: Destination) {
        guard !chosen else { return }
        Theme.Haptics.tap()
        chosen = true
        let choose = onChoose
        dismiss(animated: true) { choose(destination) }
    }
}
