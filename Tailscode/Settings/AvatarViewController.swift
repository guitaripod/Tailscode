import TailscodeCore
import UIKit

/// One avatar: its face at the level the person presses, all five levels under it, and everything it can be given
/// to, with a check on what wears it now. It is the picker the other way round, for a person who has an avatar in
/// mind and looks for who should wear it.
final class AvatarViewController: UIViewController {
    private enum Item: Hashable {
        case levels
        case subject(section: String, MarkSubject)
    }

    /// The most rows a search draws.
    private static let most = 60
    private static let side: CGFloat = 32
    private static let levelsSection = "levels"

    private let avatar: BrandMark
    private let levels: AvatarLevelsView
    private var wearers: AvatarWearers
    private var shown: [MarkCatalog.Section] = []
    private var query = ""
    private var list: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<String, Item>!

    init(_ avatar: BrandMark) {
        self.avatar = avatar
        levels = AvatarLevelsView(avatar)
        wearers = AvatarWearers(avatar, catalog: AvatarsViewController.read())
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = avatar.character
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.Color.groupedBackground
        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = AvatarWords.searchWearers
        navigationItem.searchController = search
        definesPresentationContext = true
        buildList()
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
        let stage = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [levels] cell, _, _ in
            cell.backgroundConfiguration = {
                var ground = UIBackgroundConfiguration.listCell()
                ground.backgroundColor = Theme.Color.groupedSurface
                return ground
            }()
            guard levels.superview !== cell.contentView else { return }
            levels.pin(to: cell.contentView)
        }
        let row = UICollectionView.CellRegistration<SurfaceListCell, MarkSubject> { [weak self] cell, _, subject in
            self?.configure(cell, subject)
        }
        source = UICollectionViewDiffableDataSource(collectionView: list) { list, path, item in
            switch item {
            case .levels: list.dequeueConfiguredReusableCell(using: stage, for: path, item: item)
            case .subject(_, let subject): list.dequeueConfiguredReusableCell(using: row, for: path, item: subject)
            }
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.header()
            content.text = self?.section(at: path.section)?.title
            view.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.footer()
            content.text = path.section == 0 && self?.isSearching == false ? AvatarWords.giveTo : self?.section(at: path.section)?.footer
            view.contentConfiguration = content
        }
        source.supplementaryViewProvider = { list, kind, path in
            kind == UICollectionView.elementKindSectionHeader
                ? list.dequeueConfiguredReusableSupplementary(using: header, for: path)
                : list.dequeueConfiguredReusableSupplementary(using: footer, for: path)
        }
    }

    private func section(at index: Int) -> MarkCatalog.Section? {
        source.sectionIdentifier(for: index).flatMap { id in shown.first { $0.id == id } }
    }

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private func apply() {
        shown = wearers.sections(query)
        var snapshot = NSDiffableDataSourceSnapshot<String, Item>()
        if !isSearching {
            snapshot.appendSections([Self.levelsSection])
            snapshot.appendItems([.levels])
        }
        var left = isSearching ? Self.most : Int.max
        for section in shown where left > 0 {
            snapshot.appendSections([section.id])
            snapshot.appendItems(section.subjects.prefix(left).map { .subject(section: section.id, $0) })
            left -= section.subjects.count
        }
        source.apply(snapshot, animatingDifferences: false)
        contentUnavailableConfiguration =
            isSearching && snapshot.numberOfItems == 0 ? UIContentUnavailableConfiguration.search() : nil
    }

    private func configure(_ cell: SurfaceListCell, _ subject: MarkSubject) {
        let looks = MarkLooks.current
        let standing = wearers.standing(subject, looks: looks)
        var content = UIListContentConfiguration.cell()
        content.textProperties.color = Theme.Color.label
        content.secondaryTextProperties.color = Theme.Color.secondaryLabel
        content.imageToTextPadding = Theme.Spacing.m
        content.text = subject.title
        content.secondaryText = AvatarWords.standing(standing, subject, looks: looks)
        content.imageProperties.reservedLayoutSize = CGSize(width: Self.side, height: Self.side)
        if let look = subject.look(in: looks) {
            content.image = BrandMarkImage.image(look, side: Self.side)
            content.imageProperties.tintColor = Theme.Color.brandMark(look.mark)
        }
        cell.contentConfiguration = content
        let ink = standing == .follows ? Theme.Color.secondaryLabel : Theme.Color.accent
        cell.accessories = standing == .no ? [] : [.checkmark(options: .init(tintColor: ink))]
        cell.accessibilityTraits = standing == .no ? .button : [.button, .selected]
    }

    /// The choices changed: each row says what it wears now, where it stands, so nothing moves under the finger.
    @objc private func looksChanged() {
        var snapshot = source.snapshot()
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { $0 != .levels })
        source.apply(snapshot, animatingDifferences: false)
    }

    @objc private func catalogChanged() {
        wearers = AvatarWearers(avatar, catalog: AvatarsViewController.read())
        apply()
    }

    /// Gives the avatar to `subject`, or takes back the one the person gave it, which never asks for Pro.
    func toggle(_ subject: MarkSubject) {
        let wearers = self.wearers
        Theme.Haptics.selection()
        let change = { MarkLookStore.update { wearers.toggle(subject, in: &$0) } }
        if wearers.standing(subject) == .chosen { change() } else { AvatarDoor.wear(avatar, from: self, change) }
    }

    #if DEBUG
        func stagedClimb(to tier: PowerTier) { levels.climb(to: tier) }
    #endif
}

extension AvatarViewController: UISearchResultsUpdating, UICollectionViewDelegate {
    func updateSearchResults(for searchController: UISearchController) {
        let next = searchController.searchBar.text ?? ""
        guard next != query else { return }
        query = next
        apply()
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        source.itemIdentifier(for: indexPath) != .levels
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard case .subject(_, let subject)? = source.itemIdentifier(for: indexPath) else { return }
        toggle(subject)
    }
}

/// An avatar large, at one level of power, and small at all five. A press on one takes the large one there, which
/// transforms where it is a climb.
final class AvatarLevelsView: UIView {
    private let avatar: BrandMark
    private let face = AgentFaceView(size: .shown(120), power: AvatarDoor.power)
    private var keys: [LevelKey] = []

    init(_ avatar: BrandMark) {
        self.avatar = avatar
        super.init(frame: .zero)
        let words = AvatarDoor.power.setting.style(of: .names)
        keys = PowerTier.lit.map { tier in
            let key = LevelKey(avatar, tier: tier, title: words.title(tier) ?? "")
            key.addAction(
                UIAction { [weak self] _ in
                    Theme.Haptics.selection()
                    self?.climb(to: tier)
                }, for: .touchUpInside)
            return key
        }
        let row = UIStackView(arrangedSubviews: keys)
        row.distribution = .fillEqually
        row.spacing = 2
        for part in [face, row] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            face.topAnchor.constraint(equalTo: topAnchor, constant: 38),
            face.centerXAnchor.constraint(equalTo: centerXAnchor),
            row.topAnchor.constraint(equalTo: face.bottomAnchor, constant: Theme.Spacing.l),
            row.centerXAnchor.constraint(equalTo: centerXAnchor),
            row.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Theme.Spacing.s),
            row.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.m),
        ])
        let wide = row.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * Theme.Spacing.s)
        wide.priority = .defaultHigh
        wide.isActive = true
        climb(to: .top)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func climb(to tier: PowerTier) {
        face.show(.showing(avatar, at: tier), icon: nil, seed: avatar.rawValue)
        for key in keys { key.isSelected = key.tier == tier }
    }
}

/// One level of an avatar's page: the avatar small, burning at it, and what the level is called.
private final class LevelKey: UIControl {
    let tier: PowerTier
    private let name = UILabel()

    init(_ avatar: BrandMark, tier: PowerTier, title: String) {
        self.tier = tier
        super.init(frame: .zero)
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous
        let face = AgentFaceView(size: .shown(36), power: AvatarDoor.power)
        face.show(.showing(avatar, at: tier), icon: nil, seed: "\(avatar.rawValue)\(tier.rawValue)")
        name.text = title
        name.font = Theme.Ramp.font(.rowMeta)
        name.textAlignment = .center
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.7
        for part in [face, name] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            face.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            face.centerXAnchor.constraint(equalTo: centerXAnchor),
            name.topAnchor.constraint(equalTo: face.bottomAnchor, constant: Theme.Spacing.s),
            name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            name.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            name.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.s),
        ])
        isAccessibilityElement = true
        accessibilityLabel = title
        isSelected = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isSelected: Bool {
        didSet {
            backgroundColor = isSelected ? Theme.Color.accent.withAlphaComponent(0.22) : .clear
            name.textColor = isSelected ? Theme.Color.label : Theme.Color.secondaryLabel
            accessibilityTraits = isSelected ? [.button, .selected] : .button
        }
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }
}
