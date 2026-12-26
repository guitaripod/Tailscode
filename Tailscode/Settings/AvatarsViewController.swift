import CodingAgentKit
import TailscodeCore
import UIKit

/// The Avatars page: what the person gave an avatar of its own, the packs (`AvatarPackViewController`), and every maker, service, agent and model the person's
/// servers offer, each wearing its avatar as it is now, where a press on any of them opens the picker
/// (`AvatarPickerViewController`). What is listed and in what order is Core's (`MarkCatalog`), the same on both
/// desks. A maker's models are a page of their own, and a search reaches all of them from here.
final class AvatarsViewController: UIViewController {
    private enum Item: Hashable {
        case pack(AvatarPack)
        case corner
        case subject(section: String, MarkSubject)
        case models(section: String)
        case resetAll
    }

    /// The most rows a search draws.
    private static let most = 60
    private static let side: CGFloat = 30
    private static let packsSection = "packs"
    private static let cornerSection = "corner"
    private static let resetSection = "reset"

    /// The one stretch of the catalog this page lists, for a maker's models; nil lists all of it.
    private let only: MarkCatalog.Section?
    private var catalog: MarkCatalog
    private var query = ""
    private var shown: [MarkCatalog.Section] = []
    private var list: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<String, Item>!

    init(only: MarkCatalog.Section? = nil) {
        self.only = only
        catalog = Self.read()
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static func read() -> MarkCatalog {
        MarkCatalog(
            models: ConnectionController.shared.machines.flatMap { ModelCatalog.cached(for: $0.id) },
            agents: AgentType.allCases)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = only?.title ?? MarkLookWords.pageTitle
        if only == nil { explain(.look) }
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.Color.groupedBackground
        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = MarkLookWords.search
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        buildList()
        buildSource()
        apply()
        NotificationCenter.default.addObserver(
            self, selector: #selector(looksChanged), name: MarkLookStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(catalogChanged), name: ModelCatalog.didChange, object: nil)
    }

    private func buildList() {
        var layout = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        layout.headerMode = .supplementary
        layout.footerMode = .supplementary
        list = UICollectionView(
            frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.readableList(using: layout))
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        list.backgroundColor = .clear
        list.delegate = self
        list.keyboardDismissMode = .onDrag
        view.addSubview(list)
    }

    private func buildSource() {
        let row = UICollectionView.CellRegistration<SurfaceListCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, item)
        }
        let pack = UICollectionView.CellRegistration<AvatarPackCell, AvatarPack> { cell, _, pack in cell.show(pack) }
        source = UICollectionViewDiffableDataSource(collectionView: list) { list, path, item in
            guard case .pack(let offered) = item else {
                return list.dequeueConfiguredReusableCell(using: row, for: path, item: item)
            }
            return list.dequeueConfiguredReusableCell(using: pack, for: path, item: offered)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.header()
            content.text = self?.headerText(at: path.section)
            view.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.footer()
            content.text = self?.footerText(at: path.section)
            view.contentConfiguration = content
        }
        source.supplementaryViewProvider = { list, kind, path in
            kind == UICollectionView.elementKindSectionHeader
                ? list.dequeueConfiguredReusableSupplementary(using: header, for: path)
                : list.dequeueConfiguredReusableSupplementary(using: footer, for: path)
        }
    }

    private func headerText(at index: Int) -> String? {
        guard let id = source.sectionIdentifier(for: index) else { return nil }
        if id == MarkCatalog.givenID { return AvatarWords.given }
        if id == Self.packsSection { return AvatarWords.packs }
        if id == Self.modelsSection { return Localized.text("Models") }
        guard only == nil || isSearching else { return nil }
        return shown.first { $0.id == id }?.title
    }

    private func footerText(at index: Int) -> String? {
        guard let id = source.sectionIdentifier(for: index) else { return nil }
        if id == Self.cornerSection { return MarkLookWords.pageDetail + "\n\n" + MarkLooks.current.corner.detail }
        return shown.first { $0.id == id }?.footer
    }

    private static let modelsSection = "all-models"
    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private func apply() {
        var snapshot = NSDiffableDataSourceSnapshot<String, Item>()
        let offered = only.map { alone in catalog.matching(query).filter { $0.id == alone.id } } ?? catalog.matching(query)
        shown = offered
        if only == nil, !isSearching {
            if let given = catalog.given() {
                snapshot.appendSections([given.id])
                snapshot.appendItems(given.subjects.map { .subject(section: given.id, $0) })
            }
            snapshot.appendSections([Self.packsSection])
            snapshot.appendItems(AvatarPack.allCases.map(Item.pack))
            snapshot.appendSections([Self.cornerSection])
            snapshot.appendItems([.corner])
        }
        var left = isSearching ? Self.most : Int.max
        let folds = only == nil && !isSearching
        for section in offered where left > 0 && !(folds && section.isModels) {
            snapshot.appendSections([section.id])
            snapshot.appendItems(section.subjects.prefix(left).map { .subject(section: section.id, $0) })
            left -= section.subjects.count
        }
        let models = offered.filter(\.isModels)
        if folds, !models.isEmpty {
            snapshot.appendSections([Self.modelsSection])
            snapshot.appendItems(models.map { .models(section: $0.id) })
        }
        if only == nil, !isSearching, !MarkLooks.current.isAutomatic {
            snapshot.appendSections([Self.resetSection])
            snapshot.appendItems([.resetAll])
        }
        let held = Set(source.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter(held.contains))
        source.apply(snapshot, animatingDifferences: false)
        contentUnavailableConfiguration =
            isSearching && snapshot.numberOfItems == 0 ? UIContentUnavailableConfiguration.search() : nil
    }

    private func configure(_ cell: SurfaceListCell, _ item: Item) {
        var content = UIListContentConfiguration.cell()
        content.textProperties.color = Theme.Color.label
        content.secondaryTextProperties.color = Theme.Color.secondaryLabel
        content.imageToTextPadding = Theme.Spacing.m
        switch item {
        case .pack: break
        case .corner:
            content.text = MarkLookWords.cornerTitle
            cell.accessories = [.customView(configuration: .init(customView: cornerButton(), placement: .trailing()))]
        case .subject(let section, let subject):
            content.text = subject.title
            content.secondaryText = section == MarkCatalog.givenID ? subject.look()?.spoken : subject.detail()
            content.imageProperties.reservedLayoutSize = CGSize(width: Self.side, height: Self.side)
            if let look = subject.look() {
                content.image = BrandMarkImage.image(look, side: Self.side)
                content.imageProperties.tintColor = Theme.Color.brandMark(look.mark)
            }
            cell.accessories = [.disclosureIndicator()]
        case .models(let id):
            let section = catalog.sections.first { $0.id == id }
            content = .valueCell()
            content.text = section?.title
            content.secondaryText = section.map { "\($0.subjects.count)" }
            cell.accessories = [.disclosureIndicator()]
        case .resetAll:
            content.text = MarkLookWords.resetAll
            content.textProperties.color = Theme.Color.danger
            cell.accessories = []
        }
        cell.contentConfiguration = content
    }

    /// What stands in a corner nobody chose a decoration for, as a menu on its row.
    private func cornerButton() -> UIButton {
        var look = UIButton.Configuration.plain()
        look.title = MarkLooks.current.corner.title
        look.image = UIImage(
            systemName: "chevron.up.chevron.down", withConfiguration: UIImage.SymbolConfiguration(scale: .small))
        look.imagePlacement = .trailing
        look.imagePadding = 4
        look.baseForegroundColor = Theme.Color.secondaryLabel
        look.contentInsets = .zero
        let button = UIButton(configuration: look)
        button.showsMenuAsPrimaryAction = true
        button.menu = UIMenu(
            options: .singleSelection,
            children: MarkCorner.allCases.map { corner in
                UIAction(
                    title: corner.title, subtitle: corner.detail,
                    state: corner == MarkLooks.current.corner ? .on : .off
                ) { _ in MarkLookStore.update { $0.corner = corner } }
            })
        button.sizeToFit()
        return button
    }

    /// The choices changed: every row wears its avatar as it is now, where it stands.
    @objc private func looksChanged() {
        apply()
        for path in list.indexPathsForVisibleSupplementaryElements(ofKind: UICollectionView.elementKindSectionFooter) {
            guard let view = list.supplementaryView(forElementKind: UICollectionView.elementKindSectionFooter, at: path)
                as? UICollectionViewListCell, var content = view.contentConfiguration as? UIListContentConfiguration
            else { continue }
            content.text = footerText(at: path.section)
            view.contentConfiguration = content
        }
    }

    @objc private func catalogChanged() {
        catalog = Self.read()
        apply()
    }

    private func confirmReset(from cell: UIView?) {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(
            UIAlertAction(title: MarkLookWords.resetAll, style: .destructive) { _ in
                MarkLookStore.update { $0 = .automatic }
            })
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = cell ?? view
        sheet.popoverPresentationController?.sourceRect = (cell ?? view).bounds
        present(sheet, animated: true)
    }
}

extension MarkCatalog.Section {
    /// Whether this is one maker's models.
    fileprivate var isModels: Bool { id.hasPrefix("models:") }
}

extension AvatarsViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let next = searchController.searchBar.text ?? ""
        guard next != query else { return }
        query = next
        apply()
    }
}

extension AvatarsViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        source.itemIdentifier(for: indexPath) != .corner
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let item = source.itemIdentifier(for: indexPath) else { return }
        Theme.Haptics.tap()
        switch item {
        case .corner: break
        case .pack(let pack): navigationController?.pushViewController(AvatarPackViewController(pack), animated: true)
        case .subject(_, let subject): AvatarPickerViewController.present(subject, from: self)
        case .models(let id):
            guard let section = catalog.sections.first(where: { $0.id == id }) else { return }
            navigationController?.pushViewController(AvatarsViewController(only: section), animated: true)
        case .resetAll: confirmReset(from: collectionView.cellForItem(at: indexPath))
        }
    }
}

/// A pack on the Avatars page: its name, whether it is worn, and a few of its avatars across the whole row.
private final class AvatarPackCell: UICollectionViewListCell {
    private static let side: CGFloat = 46

    private let name = UILabel()
    private let state = UILabel()
    private let cover = UIStackView()
    private var watch: SculptWatch?
    private var pack: AvatarPack?

    override init(frame: CGRect) {
        super.init(frame: frame)
        name.font = Theme.Ramp.font(.rowTitleStrong)
        name.textColor = Theme.Color.label
        state.font = Theme.Ramp.font(.rowDetail)
        state.textColor = Theme.Color.secondaryLabel
        for label in [name, state] { label.adjustsFontForContentSizeCategory = true }
        state.setContentCompressionResistancePriority(.required, for: .horizontal)
        let words = UIStackView(arrangedSubviews: [name, state])
        words.distribution = .equalSpacing
        words.spacing = Theme.Spacing.s
        cover.distribution = .equalSpacing
        let column = UIStackView(arrangedSubviews: [words, cover])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.m),
            column.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.m),
            column.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
        ])
        accessories = [.disclosureIndicator()]
        isAccessibilityElement = true
        accessibilityTraits = .button
        watch = SculptWatch { [weak self] in
            guard let self, let pack else { return }
            show(pack)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ pack: AvatarPack) {
        self.pack = pack
        name.text = pack.title
        state.text = pack.summary()
        cover.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for avatar in pack.cover {
            let picture = UIImageView(image: BrandMarkImage.image(MarkLook(avatar), side: Self.side))
            picture.tintColor = Theme.Color.brandMark(avatar)
            cover.addArrangedSubview(picture)
        }
        accessibilityLabel = pack.title
        accessibilityValue = pack.summary()
    }
}
