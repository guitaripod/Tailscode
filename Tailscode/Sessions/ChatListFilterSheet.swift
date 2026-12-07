import CodingAgentKit
import TailscodeCore
import UIKit

/// The filter's deep path: every facet, the list's place, how much a row says and the saved views
/// on one inset-grouped sheet. Each touch changes the list behind it at once, so the sheet at its
/// medium height is a control panel over the very rows it narrows, and Done only closes it.
@MainActor
final class ChatListFilterSheet: UIViewController, UICollectionViewDelegate {
    private enum Section: Hashable {
        case show, place, rows, views, clear
    }

    private enum Item: Hashable {
        case state(ChatStateBucket)
        case unread
        case scope(ChatListScope)
        case preset(ChatRowPreset)
        case view(String)
        case saveView
        case manageViews
        case clear
    }

    private weak var list: SessionListViewController?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    init(list: SessionListViewController) {
        self.list = list
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = Localized.text("Filter & View")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.headerMode = .supplementary
        config.footerMode = .supplementary
        collectionView = UICollectionView(
            frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config))
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.delegate = self
        view.addSubview(collectionView)
        view.backgroundColor = Theme.Color.groupedBackground
        configureDataSource()
        reload()
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsDidChange), name: ChatListSettingsStore.didChange, object: nil)
    }

    @objc private func settingsDidChange() {
        reload()
    }

    private func configureDataSource() {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            self?.dress(cell, item)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.header()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section).flatMap(Self.heading)
            view.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.footer()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section).flatMap(Self.footnote)
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { view, path, item in
            view.dequeueConfiguredReusableCell(using: cell, for: path, item: item)
        }
        dataSource.supplementaryViewProvider = { view, kind, path in
            kind == UICollectionView.elementKindSectionHeader
                ? view.dequeueConfiguredReusableSupplementary(using: header, for: path)
                : view.dequeueConfiguredReusableSupplementary(using: footer, for: path)
        }
    }

    private static func heading(_ section: Section) -> String? {
        switch section {
        case .show: return Localized.text("Show")
        case .place: return Localized.text("Where")
        case .rows: return ChatListSettingsWords.rowsTitle
        case .views: return ChatListSettingsWords.viewsTitle
        case .clear: return nil
        }
    }

    private static func footnote(_ section: Section) -> String? {
        switch section {
        case .show:
            return Localized.text("A chat that is any of these is shown. The words typed narrow what is left.")
        case .rows:
            return ChatListSettingsWords.rowsFooter
        case .views:
            return Localized.text("A view keeps the filter, the words and the place. Six are kept at most.")
        case .place, .clear:
            return nil
        }
    }

    private func reload() {
        guard let list else { return }
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.show])
        snapshot.appendItems(ChatStateBucket.allCases.map(Item.state) + [.unread], toSection: .show)
        if !list.showsAsColumn {
            snapshot.appendSections([.place])
            var places: [Item] = [.scope(.all)]
            let counted = ChatListPlaces.reading(list.listedRows, lens: list.listLens)
            for server in list.viewModel.servers {
                places.append(.scope(.machine(profileID: server.id)))
                places += counted.projects.filter { $0.scope.profileID == server.id }.map { .scope(.project($0.scope)) }
            }
            snapshot.appendItems(places, toSection: .place)
        }
        snapshot.appendSections([.rows])
        snapshot.appendItems(ChatRowPreset.allCases.map(Item.preset), toSection: .rows)
        snapshot.appendSections([.views])
        let views = ChatListSettingsStore.current.sortedViews
        let canSave = list.listLens.narrows && list.activeView == nil
        snapshot.appendItems(views.map { .view($0.id) } + (canSave ? [.saveView] : []), toSection: .views)
        if !views.isEmpty { snapshot.appendItems([.manageViews], toSection: .views) }
        if list.effectiveFilter.isActive {
            snapshot.appendSections([.clear])
            snapshot.appendItems([.clear], toSection: .clear)
        }
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func dress(_ cell: UICollectionViewListCell, _ item: Item) {
        guard let list else { return }
        var content = UIListContentConfiguration.subtitleCell()
        content.secondaryTextProperties.color = Theme.Color.secondaryLabel
        var on = false
        var enabled = true
        switch item {
        case .state(let bucket):
            content.text = bucket.title
            content.secondaryText = ChatListStatus.count(list.listCounts.count(bucket))
            content.image = UIImage(systemName: SessionListViewController.symbol(for: bucket))
            on = list.listFilter.states.contains(bucket)
        case .unread:
            content.text = Localized.text("Unread")
            content.image = UIImage(systemName: "circle.fill")
            content.imageProperties.tintColor = Theme.Color.accent
            content.secondaryText = ChatListStatus.count(list.listCounts.unread)
            on = list.listFilter.unreadOnly
        case .scope(let scope):
            content.text = scope.title(serverName: list.serverName)
            switch scope {
            case .all: content.image = UIImage(systemName: "tray.full")
            case .machine(let id):
                let backend = list.viewModel.servers.first { $0.id == id }?.backend
                content.image = backend.flatMap(SessionListViewController.serverIcon(for:))
            case .project(let project):
                content.image = UIImage(systemName: "folder")
                content.text = project.name
                content.directionalLayoutMargins.leading += 16
            }
            on = list.listScope == scope
        case .preset(let preset):
            content.text = preset.title
            content.secondaryText = preset.explanation
            on = ChatListSettingsStore.current.preset == preset
        case .view(let id):
            guard let view = ChatListSettingsStore.current.views.first(where: { $0.id == id }) else { break }
            content.text = view.name
            let reason = view.unavailable(
                profiles: Set(list.viewModel.servers.map(\.id)), projects: list.listedProjects())
            content.secondaryText = ChatListViews.detail(
                view, profiles: Set(list.viewModel.servers.map(\.id)), projects: list.listedProjects(),
                serverName: list.serverName)
            content.image = UIImage(systemName: "line.3.horizontal.decrease")
            enabled = reason == nil
            on = list.applies(view)
        case .saveView:
            content.text = Localized.text("Save View…")
            content.secondaryText = list.listLens.suggestedName(serverName: list.serverName)
            content.textProperties.color = Theme.Color.accent
            content.image = UIImage(systemName: "plus")
        case .manageViews:
            content.text = Localized.text("Manage Views…")
            content.textProperties.color = Theme.Color.accent
            content.image = UIImage(systemName: "pencil")
        case .clear:
            content.text = ChatListStatus.clearTitle
            content.textProperties.color = Theme.Color.danger
            content.textProperties.alignment = .center
        }
        if !enabled {
            content.textProperties.color = Theme.Color.tertiaryLabel
        }
        cell.contentConfiguration = content
        cell.accessories = on ? [.checkmark()] : []
        cell.accessibilityTraits = on ? [.button, .selected] : .button
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let list, let item = dataSource.itemIdentifier(for: indexPath) else { return }
        Theme.Haptics.selection()
        switch item {
        case .state(let bucket):
            list.show(lens: list.listLens.toggling(bucket))
        case .unread:
            list.show(lens: list.listLens.togglingUnread())
        case .scope(let scope):
            list.show(scope: scope)
        case .preset(let preset):
            ChatListSettingsStore.update { $0.preset = preset }
        case .view(let id):
            guard let view = ChatListSettingsStore.current.views.first(where: { $0.id == id }) else { return }
            guard view.unavailable(
                profiles: Set(list.viewModel.servers.map(\.id)), projects: list.listedProjects()) == nil
            else { return }
            list.apply(view)
        case .saveView:
            dismiss(animated: true) { list.askToSaveView() }
            return
        case .manageViews:
            navigationController?.pushViewController(
                ChatViewsViewController(
                    profiles: Set(list.viewModel.servers.map(\.id)), projects: list.listedProjects()),
                animated: true)
            return
        case .clear:
            list.clearFilter()
        }
        reload()
    }
}

/// The saved views, renamed and deleted in one place. A view is never reordered, pinned or
/// coloured: the menu lists them by name, and six are kept at most.
@MainActor
final class ChatViewsViewController: UIViewController, UICollectionViewDelegate {
    private let profiles: Set<String>?
    private let projects: Set<ProjectScope>?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!

    /// - Parameter profiles: the machines set up here, to say which views cannot be applied now;
    ///   nil where the listing is not at hand, which leaves every view standing.
    init(profiles: Set<String>? = nil, projects: Set<ProjectScope>? = nil) {
        self.profiles = profiles
        self.projects = projects
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = ChatListSettingsWords.viewsTitle
        if navigationController?.viewControllers.first === self {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        }
        view.backgroundColor = Theme.Color.groupedBackground
        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.footerMode = .supplementary
        config.trailingSwipeActionsConfigurationProvider = { [weak self] path in
            guard let id = self?.dataSource.itemIdentifier(for: path) else { return nil }
            let delete = UIContextualAction(style: .destructive, title: Localized.text("Delete")) { _, _, done in
                ChatListSettingsStore.deleteView(id: id)
                done(true)
            }
            delete.image = UIImage(systemName: "trash")
            return UISwipeActionsConfiguration(actions: [delete])
        }
        collectionView = UICollectionView(
            frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config))
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.delegate = self
        view.addSubview(collectionView)
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            self?.dress(cell, id)
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { view, _, _ in
            var content = UIListContentConfiguration.footer()
            content.text = Localized.text(
                "Save a view from the filter menu. Tap one to rename it; swipe to delete it.")
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { view, path, id in
            view.dequeueConfiguredReusableCell(using: cell, for: path, item: id)
        }
        dataSource.supplementaryViewProvider = { view, _, path in
            view.dequeueConfiguredReusableSupplementary(using: footer, for: path)
        }
        reload()
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsDidChange), name: ChatListSettingsStore.didChange, object: nil)
    }

    @objc private func settingsDidChange() {
        reload()
    }

    private func reload() {
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(ChatListSettingsStore.current.sortedViews.map(\.id))
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: true)
        contentUnavailableConfiguration = snapshot.itemIdentifiers.isEmpty ? Self.empty : nil
    }

    private static var empty: UIContentUnavailableConfiguration {
        var config = UIContentUnavailableConfiguration.empty()
        config.image = UIImage(systemName: "line.3.horizontal.decrease.circle")
        config.text = Localized.text("No views")
        config.secondaryText = Localized.text("Save a view from the filter menu to keep a filter you use often.")
        return config
    }

    private func dress(_ cell: UICollectionViewListCell, _ id: String) {
        guard let view = ChatListSettingsStore.current.views.first(where: { $0.id == id }) else { return }
        var content = UIListContentConfiguration.subtitleCell()
        content.text = view.name
        let reason = profiles.map { view.unavailable(profiles: $0, projects: projects ?? []) } ?? nil
        content.secondaryText = reason ?? view.lens.summary(serverName: { _ in nil }, scopeTitle: view.scopeTitle)
        content.secondaryTextProperties.color = reason == nil ? Theme.Color.secondaryLabel : Theme.Color.warning
        cell.contentConfiguration = content
        cell.accessories = [.delete(displayed: .whenEditing)]
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let id = dataSource.itemIdentifier(for: indexPath),
            let view = ChatListSettingsStore.current.views.first(where: { $0.id == id })
        else { return }
        let alert = UIAlertController(title: Localized.text("Rename View"), message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = view.name
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: Localized.text("Cancel"), style: .cancel))
        alert.addAction(
            UIAlertAction(title: Localized.text("Rename"), style: .default) { [weak alert] _ in
                guard let name = alert?.textFields?.first?.text else { return }
                ChatListSettingsStore.renameView(id: id, to: name)
            })
        present(alert, animated: true)
    }
}
