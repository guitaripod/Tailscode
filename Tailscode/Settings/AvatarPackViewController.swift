import TailscodeCore
import UIKit

/// The way an avatar is put on, in one place: a pack is part of Pro (`AvatarGate`), so a press on one that this copy
/// may not wear opens Pro led by the packs, and the avatar goes on once Pro is open.
@MainActor
enum AvatarDoor {
    static func isOpen(_ avatar: BrandMark?) -> Bool {
        AvatarGate.allows(
            avatar, hasProAccess: ProAccess.shared.hasProAccess, sells: ProAccess.shared.sellsPro,
            demo: ConnectionController.shared.isDemoMode)
    }

    static func wear(_ avatar: BrandMark?, from presenter: UIViewController, _ change: @escaping () -> Void) {
        guard !isOpen(avatar) else { return change() }
        ProUpgradeViewController.present(from: presenter, lead: .avatars, placement: .feature, onAccess: change)
    }

    /// Power as it is drawn where nobody turned it down, for the pages that are there to show an avatar in it.
    static var power: Power { PowerBoard.dressed(in: .named(Power.current.setting.style)) }
}

#if DEBUG
    extension AvatarDoor {
        /// `TAILSCODE_WEAR_PACK=<pack>`: the demo world with the whole of a pack worn, for pictures of the app in it.
        static func stagePackIfAsked() {
            guard let pack = ProcessInfo.processInfo.environment["TAILSCODE_WEAR_PACK"].flatMap(AvatarPack.init(rawValue:))
            else { return }
            MarkLookStore.pose(.automatic)
            MarkLookStore.update { $0.pack = pack }
        }
    }
#endif

/// A pack: a few of its avatars on a stage, each burning at a level of its own, the button that dresses every model
/// in it at once, and all of them by their shelf. A press on one opens its page (`AvatarViewController`).
final class AvatarPackViewController: UIViewController {
    private enum Item: Hashable {
        case head
        case avatar(BrandMark)
    }

    private static let headSection = "head"

    private let pack: AvatarPack
    private let head: AvatarPackHead
    private var catalog = AvatarsViewController.read()
    private var grid: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<String, Item>!
    private var watch: SculptWatch?

    init(_ pack: AvatarPack) {
        self.pack = pack
        head = AvatarPackHead(pack)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = pack.title
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.Color.groupedBackground
        head.onWear = { [weak self] in self?.wearSet() }
        buildGrid()
        var snapshot = NSDiffableDataSourceSnapshot<String, Item>()
        snapshot.appendSections([Self.headSection])
        snapshot.appendItems([.head])
        for shelf in pack.shelves {
            snapshot.appendSections([shelf.title])
            snapshot.appendItems(shelf.avatars.map(Item.avatar))
        }
        source.apply(snapshot, animatingDifferences: false)
        for name in [MarkLookStore.didChange, ModelCatalog.didChange, ProAccess.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        watch = SculptWatch { [weak self] in self?.refresh() }
        head.refresh()
    }

    private func buildGrid() {
        let layout = UICollectionViewCompositionalLayout { index, environment in
            let width = environment.container.effectiveContentSize.width
            let edge = max(Theme.Spacing.l, (width - AvatarPackHead.widest) / 2)
            guard index > 0 else {
                let whole = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(360))
                let section = NSCollectionLayoutSection(
                    group: .vertical(layoutSize: whole, subitems: [NSCollectionLayoutItem(layoutSize: whole)]))
                section.contentInsets = .init(top: Theme.Spacing.s, leading: edge, bottom: Theme.Spacing.s, trailing: edge)
                return section
            }
            let columns = width - 2 * edge >= 560 ? 6 : 3
            let item = NSCollectionLayoutItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1 / CGFloat(columns)), heightDimension: .fractionalHeight(1)))
            item.contentInsets = .init(top: 3, leading: 3, bottom: 3, trailing: 3)
            let row = NSCollectionLayoutGroup.horizontal(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(PackAvatarCell.height)),
                subitems: [item])
            let section = NSCollectionLayoutSection(group: row)
            section.contentInsets = .init(top: 0, leading: edge, bottom: Theme.Spacing.m, trailing: edge)
            section.boundarySupplementaryItems = [
                NSCollectionLayoutBoundarySupplementaryItem(
                    layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(34)),
                    elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
            ]
            return section
        }
        grid = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        grid.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        grid.backgroundColor = .clear
        grid.delegate = self
        view.addSubview(grid)
        let headCell = UICollectionView.CellRegistration<UICollectionViewCell, Item> { [head] cell, _, _ in
            guard head.superview !== cell.contentView else { return }
            head.pin(to: cell.contentView)
        }
        let cell = UICollectionView.CellRegistration<PackAvatarCell, BrandMark> { [weak self] cell, _, avatar in
            guard let self else { return }
            cell.show(avatar, worn: AvatarWearers.summary(of: avatar, in: catalog))
        }
        source = UICollectionViewDiffableDataSource(collectionView: grid) { grid, path, item in
            switch item {
            case .head: grid.dequeueConfiguredReusableCell(using: headCell, for: path, item: item)
            case .avatar(let avatar): grid.dequeueConfiguredReusableCell(using: cell, for: path, item: avatar)
            }
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.header()
            content.text = self?.source.sectionIdentifier(for: path.section)
            content.directionalLayoutMargins.leading = Theme.Spacing.xs
            view.contentConfiguration = content
        }
        source.supplementaryViewProvider = { grid, _, path in
            grid.dequeueConfiguredReusableSupplementary(using: header, for: path)
        }
    }

    /// Every model wears the pack, or none does where it was worn already. Taking it off is never asked for Pro.
    func wearSet() {
        let pack = self.pack
        Theme.Haptics.selection()
        guard !pack.isWorn() else { return MarkLookStore.update { $0.pack = nil } }
        AvatarDoor.wear(pack.avatars.first, from: self) { MarkLookStore.update { $0.pack = pack } }
    }

    @objc private func refresh() {
        catalog = AvatarsViewController.read()
        head.refresh()
        var snapshot = source.snapshot()
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { $0 != .head })
        source.apply(snapshot, animatingDifferences: false)
    }
}

extension AvatarPackViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        source.itemIdentifier(for: indexPath) != .head
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard case .avatar(let avatar)? = source.itemIdentifier(for: indexPath) else { return }
        Theme.Haptics.tap()
        navigationController?.pushViewController(AvatarViewController(avatar), animated: true)
    }
}

/// The head of a pack's page: its stage, what it is, and the button that wears it whole.
private final class AvatarPackHead: UIView {
    static let widest: CGFloat = 680

    var onWear: (() -> Void)?
    private let pack: AvatarPack
    private let podium: AvatarPodiumView
    private let wear = PrimaryButton(title: AvatarWords.wearSet)
    private let takeOff = SecondaryButton(title: AvatarWords.takeOff)
    private let promise = UILabel()

    init(_ pack: AvatarPack) {
        self.pack = pack
        podium = AvatarPodiumView(pack.podium)
        super.init(frame: .zero)
        let detail = UILabel()
        detail.text = pack.detail
        detail.font = Theme.Ramp.font(.rowTitle)
        detail.textColor = Theme.Color.label
        promise.font = Theme.Ramp.font(.rowDetail)
        promise.textColor = Theme.Color.secondaryLabel
        for label in [detail, promise] {
            label.numberOfLines = 0
            label.textAlignment = .center
            label.adjustsFontForContentSizeCategory = true
        }
        for button in [wear, takeOff] {
            button.addAction(UIAction { [weak self] _ in self?.onWear?() }, for: .touchUpInside)
        }
        let column = UIStackView(arrangedSubviews: [podium, detail, wear, takeOff, promise])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.setCustomSpacing(Theme.Spacing.l, after: detail)
        column.pin(to: self)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        let isWorn = pack.isWorn()
        let isLocked = !isWorn && !AvatarDoor.isOpen(pack.avatars.first)
        wear.isHidden = isWorn
        takeOff.isHidden = !isWorn
        wear.configuration?.image = isLocked ? UIImage(systemName: "lock.fill") : nil
        wear.configuration?.imagePadding = Theme.Spacing.s
        promise.text = isLocked ? AvatarGate.requirement : AvatarWords.setDetail
    }
}

/// The stage of a pack: a few of its avatars on a raised plate, each as large as its share of it.
private final class AvatarPodiumView: UIView {
    init(_ stands: [AvatarPack.Stand]) {
        super.init(frame: .zero)
        backgroundColor = Theme.Color.groupedSurface
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous
        let row = UIStackView(arrangedSubviews: [AvatarStandsView(stands, tallest: 132, headroom: 1.3)])
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = .init(top: Theme.Spacing.s, leading: Theme.Spacing.l, bottom: Theme.Spacing.l, trailing: Theme.Spacing.l)
        row.pin(to: self)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

/// Avatars side by side, alive, each burning at its own level and all of them as large as the width allows.
final class AvatarStandsView: UIView {
    private static let gap: CGFloat = 10

    private let stands: [AvatarPack.Stand]
    private let tallest: CGFloat
    private let headroom: CGFloat
    private let spreads: Bool
    private let row = UIStackView()
    private var side: CGFloat = 0
    private lazy var height = heightAnchor.constraint(equalToConstant: tallest)

    /// - Parameters:
    ///   - tallest: How large one with a whole share may be.
    ///   - headroom: How many times its own height the row is, for the flames over it.
    ///   - spreads: Whether each stands in the middle of an equal part of the width, so rows over each other line up.
    init(_ stands: [AvatarPack.Stand], tallest: CGFloat, headroom: CGFloat, spreads: Bool = false) {
        self.stands = stands
        self.tallest = tallest
        self.headroom = headroom
        self.spreads = spreads
        super.init(frame: .zero)
        row.alignment = .bottom
        row.spacing = spreads ? 0 : Self.gap
        row.distribution = spreads ? .fillEqually : .fill
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        height.priority = .init(999)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: centerXAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor), height,
        ])
        if spreads { row.widthAnchor.constraint(equalTo: widthAnchor).isActive = true }
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let shares = stands.map(\.share).reduce(0, +) * (spreads ? 1.24 : 1.1)
        let room = bounds.width - CGFloat(stands.count - 1) * row.spacing
        let next = min(tallest, (room / shares).rounded(.down))
        guard next > 0, next != side else { return }
        side = next
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for stand in stands {
            let face = AgentFaceView(size: .shown((next * stand.share).rounded()), power: AvatarDoor.power)
            face.show(.showing(stand.avatar, at: stand.tier), icon: nil, seed: stand.avatar.rawValue)
            row.addArrangedSubview(spreads ? Self.centred(face) : face)
        }
        height.constant = (next * 1.1 * headroom).rounded()
        invalidateIntrinsicContentSize()
        superview?.setNeedsLayout()
    }

    private static func centred(_ face: AgentFaceView) -> UIView {
        let place = UIView()
        face.translatesAutoresizingMaskIntoConstraints = false
        place.addSubview(face)
        NSLayoutConstraint.activate([
            face.centerXAnchor.constraint(equalTo: place.centerXAnchor), face.topAnchor.constraint(equalTo: place.topAnchor),
            face.bottomAnchor.constraint(equalTo: place.bottomAnchor),
        ])
        return place
    }
}

/// One avatar of a pack, its name, and who wears it now.
private final class PackAvatarCell: UICollectionViewCell {
    static let height: CGFloat = 124
    private static let side: CGFloat = 72

    private let picture = UIImageView()
    private let name = UILabel()
    private let worn = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .center
        name.font = Theme.Ramp.font(.rowMeta)
        name.textColor = Theme.Color.secondaryLabel
        worn.font = Theme.Ramp.font(.rowMeta)
        worn.textColor = Theme.Color.accent
        for label in [name, worn] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.75
        }
        contentView.layer.cornerRadius = Theme.Radius.control
        contentView.layer.cornerCurve = .continuous
        for part in [picture, name, worn] { contentView.addSubview(part) }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { contentView.backgroundColor = isHighlighted ? Theme.Color.accent.withAlphaComponent(0.16) : .clear }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = contentView.bounds.width
        picture.frame = CGRect(x: 0, y: 6, width: width, height: Self.side)
        name.frame = CGRect(x: 2, y: 82, width: width - 4, height: 18)
        worn.frame = CGRect(x: 2, y: 99, width: width - 4, height: 18)
    }

    func show(_ avatar: BrandMark, worn words: String?) {
        picture.image = BrandMarkImage.image(MarkLook(avatar), side: Self.side)
        picture.tintColor = Theme.Color.brandMark(avatar)
        name.text = avatar.character
        worn.text = words
        accessibilityLabel = avatar.character
        accessibilityValue = words
    }
}
