import TailscodeCore
import UIKit

/// Every part of the app this device has, each with what it is for under its name, in the groups
/// the guide gives them. A row opens the part's page.
@MainActor
final class FeatureGuideListViewController: UIViewController {
    private var groups: [(title: String, areas: [FeatureArea])] = []
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, FeatureArea>!

    override func viewDidLoad() {
        super.viewDidLoad()
        title = FeatureGuide.title
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.Color.groupedBackground
        groups = FeatureArea.Group.allCases.map { group in
            (
                group.title,
                FeatureGuide.areas(in: group, distribution: .appStore, evidence: ParityManifest.evidence(for:))
                    .filter { $0 != .deviceChat || DeviceChatDesk.shared.isExplained }
            )
        }.filter { !$0.areas.isEmpty }
        configure()
        var snapshot = NSDiffableDataSourceSnapshot<Int, FeatureArea>()
        for (index, group) in groups.enumerated() {
            snapshot.appendSections([index])
            snapshot.appendItems(group.areas, toSection: index)
        }
        dataSource.applySnapshotUsingReloadData(snapshot)
    }

    private func configure() {
        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.headerMode = .supplementary
        collectionView = UICollectionView(
            frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.readableList(using: config))
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        view.addSubview(collectionView)
        let cell = UICollectionView.CellRegistration<SurfaceListCell, FeatureArea> { cell, _, area in
            let guide = area.guide
            var content = cell.defaultContentConfiguration()
            content.text = guide.title
            content.secondaryText = guide.purpose
            content.secondaryTextProperties.color = Theme.Color.secondaryLabel
            content.image = area.tile.image(for: cell.traitCollection)
            content.imageProperties.maximumSize = SettingsTile.size(for: cell.traitCollection)
            cell.contentConfiguration = content
            cell.accessories = [.disclosureIndicator()]
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.header()
            content.text = self?.groups[indexPath.section].title
            view.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { list, indexPath, area in
            list.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: area)
        }
        dataSource.supplementaryViewProvider = { list, _, indexPath in
            list.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }
}

extension FeatureGuideListViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let area = dataSource.itemIdentifier(for: indexPath) else { return }
        navigationController?.pushViewController(FeatureGuideViewController(area: area), animated: true)
    }
}
