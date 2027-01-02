import CodingAgentKit
import TailscodeCore
import UIKit

/// The Chat list page on Appearance: the looks side by side, each drawn by the real row, how RECENT is filed, the saved views and the two behaviours. The funnel reaches the
/// preset in one press, so this page is where a person looks once, not the daily path.
@MainActor
final class ChatListSettingsViewController: UIViewController, UICollectionViewDelegate {
    private enum Section: Hashable {
        case rows, recent, views, advanced, reset
    }

    private enum Item: Hashable {
        case looks
        case order(ChatRecentOrder)
        case landmarks
        case views
        case keepFilter
        case reset
    }

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    override func viewDidLoad() {
        super.viewDidLoad()
        title = ChatListSettingsWords.groupTitle
        view.backgroundColor = Theme.Color.groupedBackground
        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.headerMode = .supplementary
        config.footerMode = .supplementary
        collectionView = UICollectionView(
            frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config))
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.delegate = self
        view.addSubview(collectionView)
        configureDataSource()
        reload()
        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsDidChange), name: ChatListSettingsStore.didChange, object: nil)
    }

    @objc private func settingsDidChange() {
        reload()
    }

    private func configureDataSource() {
        let looks = UICollectionView.CellRegistration<ChatLooksCell, Item> { cell, _, _ in
            cell.show(ChatListSettingsStore.current.preset)
        }
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            self?.dress(cell, item)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.header()
            content.text = self?.dataSource.sectionIdentifier(for: path.section).flatMap(Self.heading)
            view.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.footer()
            content.text = self?.dataSource.sectionIdentifier(for: path.section).flatMap(Self.footnote)
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { view, path, item in
            if item == .looks { return view.dequeueConfiguredReusableCell(using: looks, for: path, item: item) }
            return view.dequeueConfiguredReusableCell(using: cell, for: path, item: item)
        }
        dataSource.supplementaryViewProvider = { view, kind, path in
            kind == UICollectionView.elementKindSectionHeader
                ? view.dequeueConfiguredReusableSupplementary(using: header, for: path)
                : view.dequeueConfiguredReusableSupplementary(using: footer, for: path)
        }
    }

    private static func heading(_ section: Section) -> String? {
        switch section {
        case .rows: return ChatListSettingsWords.rowsTitle
        case .recent: return ChatListSettingsWords.recentTitle
        case .views: return nil
        case .advanced: return ChatListSettingsWords.advancedTitle
        case .reset: return nil
        }
    }

    private static func footnote(_ section: Section) -> String? {
        switch section {
        case .rows:
            return "\(ChatListSettingsStore.current.preset.explanation)\n\n\(ChatListSettingsWords.rowsFooter)"
        case .recent: return ChatListSettingsWords.landmarksExplanation
        case .advanced: return ChatListSettingsWords.keepFilterExplanation
        case .views, .reset: return nil
        }
    }

    private func reload() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.rows, .recent, .views, .advanced, .reset])
        snapshot.appendItems([.looks], toSection: .rows)
        snapshot.appendItems(ChatRecentOrder.allCases.map(Item.order) + [.landmarks], toSection: .recent)
        snapshot.appendItems([.views], toSection: .views)
        snapshot.appendItems([.keepFilter], toSection: .advanced)
        snapshot.appendItems([.reset], toSection: .reset)
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
        restateFootnote()
    }

    /// The words under the looks are about the one that is on, and a snapshot with the same sections
    /// draws no footer again.
    private func restateFootnote() {
        guard let section = dataSource.snapshot().indexOfSection(.rows),
            let view = collectionView.supplementaryView(
                forElementKind: UICollectionView.elementKindSectionFooter, at: IndexPath(item: 0, section: section))
                as? UICollectionViewListCell
        else { return }
        var content = UIListContentConfiguration.footer()
        content.text = Self.footnote(.rows)
        view.contentConfiguration = content
    }

    private func dress(_ cell: UICollectionViewListCell, _ item: Item) {
        let settings = ChatListSettingsStore.current
        var content = UIListContentConfiguration.subtitleCell()
        content.secondaryTextProperties.color = Theme.Color.secondaryLabel
        cell.accessories = []
        switch item {
        case .looks:
            return
        case .order(let order):
            content = UIListContentConfiguration.cell()
            content.text = order.title
            if order == settings.recentOrder { cell.accessories = [.checkmark()] }
        case .landmarks:
            content = UIListContentConfiguration.cell()
            content.text = ChatListSettingsWords.landmarksTitle
            cell.accessories = [toggle(settings.landmarks) { on in ChatListSettingsStore.update { $0.landmarks = on } }]
        case .views:
            content = UIListContentConfiguration.valueCell()
            content.text = ChatListSettingsWords.viewsTitle
            content.secondaryText = ChatListSettingsWords.viewsCount(settings.views.count)
            cell.accessories = [.disclosureIndicator()]
        case .keepFilter:
            content = UIListContentConfiguration.cell()
            content.text = ChatListSettingsWords.keepFilterTitle
            cell.accessories = [
                toggle(settings.keepFilterWhileReading) { on in
                    ChatListSettingsStore.update { $0.keepFilterWhileReading = on }
                }
            ]
        case .reset:
            content = UIListContentConfiguration.cell()
            content.text = ChatListSettingsWords.resetTitle
            content.textProperties.color = Theme.Color.danger
            content.textProperties.alignment = .center
        }
        cell.contentConfiguration = content
    }

    private func toggle(_ on: Bool, changed: @escaping (Bool) -> Void) -> UICellAccessory {
        let control = UISwitch()
        control.isOn = on
        control.onTintColor = Theme.Color.accent
        control.addAction(
            UIAction { action in
                guard let control = action.sender as? UISwitch else { return }
                Theme.Haptics.selection()
                changed(control.isOn)
            }, for: .valueChanged)
        return .customView(
            configuration: .init(customView: control, placement: .trailing(displayed: .always)))
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .looks?, .landmarks?, .keepFilter?, nil: return false
        default: return true
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        switch item {
        case .order(let order):
            Theme.Haptics.selection()
            ChatListSettingsStore.update { $0.recentOrder = order }
        case .views:
            Theme.Haptics.tap()
            navigationController?.pushViewController(ChatViewsViewController(), animated: true)
        case .reset:
            confirmReset(from: indexPath)
        case .looks, .landmarks, .keepFilter:
            break
        }
    }

    private func confirmReset(from indexPath: IndexPath) {
        let sheet = UIAlertController(
            title: ChatListSettingsWords.resetTitle, message: ChatListSettingsWords.resetMessage,
            preferredStyle: .actionSheet)
        sheet.addAction(
            UIAlertAction(title: ChatListSettingsWords.resetConfirm, style: .destructive) { _ in
                ChatListSettingsStore.reset()
                Theme.Haptics.success()
            })
        sheet.addAction(UIAlertAction(title: Localized.text("Cancel"), style: .cancel))
        if let popover = sheet.popoverPresentationController,
            let cell = collectionView.cellForItem(at: indexPath)
        {
            popover.sourceView = cell
            popover.sourceRect = cell.bounds
        }
        present(sheet, animated: true)
    }
}

/// The looks as the first thing on the page, with no card round them: each is a card already.
@MainActor
private final class ChatLooksCell: UICollectionViewListCell {
    private let picker = ChatLookPicker()

    override init(frame: CGRect) {
        super.init(frame: frame)
        picker.translatesAutoresizingMaskIntoConstraints = false
        picker.onPick = { preset in ChatListSettingsStore.update { $0.preset = preset } }
        contentView.addSubview(picker)
        NSLayoutConstraint.activate([
            picker.topAnchor.constraint(equalTo: contentView.topAnchor),
            picker.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.m),
            picker.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            picker.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ preset: ChatRowPreset) { picker.show(preset) }

    override func updateConfiguration(using state: UICellConfigurationState) {
        backgroundConfiguration = .clear()
    }
}
