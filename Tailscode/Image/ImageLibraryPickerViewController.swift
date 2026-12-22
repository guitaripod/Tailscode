import TailscodeCore
import UIKit

/// Every picture on the shelf as a picker: the same tiles, one tap to choose. Opened from the reference
/// chip's "From the Library", where the whole shelf is worth having in front of you rather than a
/// row of thumbnails under a keyboard.
@MainActor
final class ImageLibraryPickerViewController: UIViewController {
    private let studio: ImageStudio
    private let onPick: (ImageGenExhibit) -> Void
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!

    init(studio: ImageStudio, onPick: @escaping (ImageGenExhibit) -> Void) {
        self.studio = studio
        self.onPick = onPick
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = ImageGenLibraryWords.heading(machine: studio.library.machine)
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .cancel,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let layout = UICollectionViewCompositionalLayout { [weak self] _, environment in
            ImageStudioLayout.grid(
                environment: environment,
                evenColumns: self.map { FoldReading.prefersEvenColumns(in: $0.view) } ?? false)
        }
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        let tile = UICollectionView.CellRegistration<StudioTileCell, String> { [weak self] cell, _, id in
            guard let self, let entry = self.studio.entry(id) else { return }
            cell.apply(.init(entry, in: self.studio, selected: nil), library: self.studio.library)
        }
        dataSource = UICollectionViewDiffableDataSource<Int, String>(collectionView: collectionView) {
            view, indexPath, id in
            view.dequeueConfiguredReusableCell(using: tile, for: indexPath, item: id)
        }
        studio.watch(self) { [weak self] change in self?.studioChanged(change) }
        apply()
    }

    private func studioChanged(_ change: ImageStudio.Change) {
        switch change {
        case .state, .shelf(nil): apply()
        case .shelf(let id?):
            var snapshot = dataSource.snapshot()
            guard snapshot.indexOfItem(id) != nil else { return }
            snapshot.reconfigureItems([id])
            dataSource.apply(snapshot, animatingDifferences: false)
        case .progress, .sketch, .rewrite: return
        }
    }

    private func apply() {
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(studio.entries.filter { $0.exhibit != nil }.map(\.id))
        dataSource.apply(snapshot, animatingDifferences: view.window != nil)
    }
}

extension ImageLibraryPickerViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: indexPath), let exhibit = studio.entry(id)?.exhibit
        else { return }
        Theme.Haptics.selection()
        dismiss(animated: true) { [onPick] in onPick(exhibit) }
    }
}

/// The one grid every shelf of tiles is laid out on: three across on a phone, more as the width
/// allows, square, two points apart, inside the readable column on a wide window.
@MainActor
enum ImageStudioLayout {
    static let gap: CGFloat = 2

    /// - Parameter even: whether the count rounds up to an even one, so that no column sits on the
    ///   fold of a device held open like a book.
    static func columns(for width: CGFloat, even: Bool = false) -> Int {
        let fitted = max(3, min(6, Int(width / 128)))
        return even ? fitted + fitted % 2 : fitted
    }

    static func grid(
        environment: NSCollectionLayoutEnvironment, header: Bool = false, evenColumns: Bool = false
    ) -> NSCollectionLayoutSection {
        let columns = columns(
            for: environment.container.effectiveContentSize.width, even: evenColumns)
        let item = NSCollectionLayoutItem(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1 / CGFloat(columns)),
                heightDimension: .fractionalHeight(1)))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1),
                heightDimension: .fractionalWidth(1 / CGFloat(columns))),
            repeatingSubitem: item, count: columns)
        group.interItemSpacing = .fixed(gap)
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = gap
        section.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: Theme.Spacing.m, bottom: Theme.Spacing.l, trailing: Theme.Spacing.m)
        if environment.traitCollection.horizontalSizeClass == .regular {
            section.contentInsetsReference = .readableContent
        }
        if header {
            let size = NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1), heightDimension: .estimated(64))
            section.boundarySupplementaryItems = [
                NSCollectionLayoutBoundarySupplementaryItem(
                    layoutSize: size, elementKind: UICollectionView.elementKindSectionHeader,
                    alignment: .top)
            ]
        }
        return section
    }
}
