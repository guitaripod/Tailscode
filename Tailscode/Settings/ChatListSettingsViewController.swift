import CodingAgentKit
import TailscodeCore
import UIKit

/// The Chat list page on Appearance: how much a row says, with the real row drawn above the
/// choice, how RECENT is filed, the saved views and the two behaviours. The funnel reaches the
/// preset in one press, so this page is where a person looks once, not the daily path.
@MainActor
final class ChatListSettingsViewController: UIViewController, UICollectionViewDelegate {
    private enum Section: Hashable {
        case preview, rows, recent, views, advanced, reset
    }

    private enum Item: Hashable {
        case preview(String)
        case preset(ChatRowPreset)
        case order(ChatRecentOrder)
        case landmarks
        case views
        case keepFilter
        case reset
    }

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    /// The two rows the preview draws: a turn waiting on the person and an answer nobody has read,
    /// from the demo world, named in full so every fact a preset can give up is there to see go.
    private static let previewIDs = ["fx-asking", "fx-said"]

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
        let preview = UICollectionView.CellRegistration<ChatRowCell, String> { cell, _, id in
            let now = Date()
            guard let row = ChatListFixture.models(now: now).first(where: { $0.entry.session.id == id }) else {
                return
            }
            cell.paintsGroupedSurface = true
            cell.wantsAttention = row.state.needsYou
            cell.contentConfiguration = ChatRowConfiguration(
                facts: ChatRowFacts(
                    row: row, vocabulary: .full, ask: ChatListFixture.asks[id],
                    missed: ChatListFixture.missed[id], section: .recent))
            cell.isUserInteractionEnabled = false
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
            if case .preview(let id) = item {
                return view.dequeueConfiguredReusableCell(using: preview, for: path, item: id)
            }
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
        case .preview: return ChatListSettingsWords.previewTitle
        case .rows: return ChatListSettingsWords.rowsTitle
        case .recent: return ChatListSettingsWords.recentTitle
        case .views: return nil
        case .advanced: return ChatListSettingsWords.advancedTitle
        case .reset: return nil
        }
    }

    private static func footnote(_ section: Section) -> String? {
        switch section {
        case .rows: return ChatListSettingsWords.rowsFooter
        case .recent: return ChatListSettingsWords.landmarksExplanation
        case .advanced: return ChatListSettingsWords.keepFilterExplanation
        case .preview, .views, .reset: return nil
        }
    }

    private func reload() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.preview, .rows, .recent, .views, .advanced, .reset])
        snapshot.appendItems(Self.previewIDs.map(Item.preview), toSection: .preview)
        snapshot.appendItems(ChatRowPreset.allCases.map(Item.preset), toSection: .rows)
        snapshot.appendItems(ChatRecentOrder.allCases.map(Item.order) + [.landmarks], toSection: .recent)
        snapshot.appendItems([.views], toSection: .views)
        snapshot.appendItems([.keepFilter], toSection: .advanced)
        snapshot.appendItems([.reset], toSection: .reset)
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func dress(_ cell: UICollectionViewListCell, _ item: Item) {
        let settings = ChatListSettingsStore.current
        var content = UIListContentConfiguration.subtitleCell()
        content.secondaryTextProperties.color = Theme.Color.secondaryLabel
        cell.accessories = []
        switch item {
        case .preview:
            return
        case .preset(let preset):
            content.text = preset.title
            content.secondaryText = preset.explanation
            if preset == settings.preset { cell.accessories = [.checkmark()] }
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
        case .preview?, .landmarks?, .keepFilter?, nil: return false
        default: return true
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        switch item {
        case .preset(let preset):
            Theme.Haptics.selection()
            ChatListSettingsStore.update { $0.preset = preset }
        case .order(let order):
            Theme.Haptics.selection()
            ChatListSettingsStore.update { $0.recentOrder = order }
        case .views:
            Theme.Haptics.tap()
            navigationController?.pushViewController(ChatViewsViewController(), animated: true)
        case .reset:
            confirmReset(from: indexPath)
        case .preview, .landmarks, .keepFilter:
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
