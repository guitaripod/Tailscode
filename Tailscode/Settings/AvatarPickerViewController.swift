import TailscodeCore
import UIKit

/// The picker: what the thing wears now, large, small as a list draws it and as a face, and under it
/// every avatar of the app by its kind, for the thing itself or for the decoration in its corner. A press
/// wears it at once, everywhere; one from a pack asks for Pro first where the copy sells it (`AvatarDoor`).
final class AvatarPickerViewController: UIViewController {
    private enum Item: Hashable {
        case automatic
        case none
        case mark(BrandMark)
    }

    private static let first = "first"

    private let subject: MarkSubject
    private var slot: MarkSlot
    private var query = ""
    private let stage = AvatarStageView()
    private let slots = UISegmentedControl(items: MarkSlot.allCases.map(\.title))
    private var grid: UICollectionView!
    private var source: UICollectionViewDiffableDataSource<String, Item>!
    private var tall: [NSLayoutConstraint] = []
    private var wide: [NSLayoutConstraint] = []

    init(_ subject: MarkSubject, slot: MarkSlot = .icon) {
        self.subject = subject
        self.slot = slot
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static func present(_ subject: MarkSubject, from presenter: UIViewController, slot: MarkSlot = .icon) {
        let host = UINavigationController(rootViewController: AvatarPickerViewController(subject, slot: slot))
        host.modalPresentationStyle = .pageSheet
        host.sheetPresentationController?.prefersGrabberVisible = true
        presenter.present(host, animated: true)
    }

    private var choice: MarkChoice { MarkLooks.current.choice(for: subject) }

    private func choose(_ next: MarkChoice) {
        let subject = self.subject
        MarkLookStore.update { $0.set(next, for: subject) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = subject.title
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: MarkLookWords.reset,
            primaryAction: UIAction(title: MarkLookWords.reset) { [weak self] _ in
                Theme.Haptics.selection()
                self?.choose(MarkChoice())
            })
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = MarkLookWords.searchAvatars
        navigationItem.searchController = search

        slots.selectedSegmentIndex = slot.rawValue
        slots.addAction(
            UIAction { [weak self] _ in
                guard let self, let next = MarkSlot(rawValue: self.slots.selectedSegmentIndex) else { return }
                Theme.Haptics.selection()
                self.slot = next
                self.apply()
            }, for: .valueChanged)
        buildGrid()
        place()
        apply()
        NotificationCenter.default.addObserver(
            self, selector: #selector(looksChanged), name: MarkLookStore.didChange, object: nil)
    }

    private func buildGrid() {
        let layout = UICollectionViewCompositionalLayout { index, environment in
            let width = environment.container.effectiveContentSize.width - 2 * Theme.Spacing.m
            let columns = max(3, Int(width / 84))
            let item = NSCollectionLayoutItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1 / CGFloat(columns)), heightDimension: .fractionalHeight(1)))
            item.contentInsets = .init(top: 2, leading: 2, bottom: 2, trailing: 2)
            let row = NSCollectionLayoutGroup.horizontal(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(AvatarCell.height)),
                subitems: [item])
            let section = NSCollectionLayoutSection(group: row)
            section.contentInsets = .init(
                top: 0, leading: Theme.Spacing.m, bottom: Theme.Spacing.s, trailing: Theme.Spacing.m)
            let header = NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(34)),
                elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
            section.boundarySupplementaryItems = index == 0 ? [] : [header]
            return section
        }
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        grid.backgroundColor = .clear
        grid.delegate = self
        grid.keyboardDismissMode = .onDrag
        let cell = UICollectionView.CellRegistration<AvatarCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, item)
        }
        source = UICollectionViewDiffableDataSource(collectionView: grid) { grid, path, item in
            grid.dequeueConfiguredReusableCell(using: cell, for: path, item: item)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.header()
            content.text = self?.source.sectionIdentifier(for: path.section)
            content.directionalLayoutMargins.leading = Theme.Spacing.s
            view.contentConfiguration = content
        }
        source.supplementaryViewProvider = { grid, _, path in
            grid.dequeueConfiguredReusableSupplementary(using: header, for: path)
        }
    }

    /// The stage and the choice of half over the characters, or beside them where the window is too
    /// short for both.
    private func place() {
        for part in [stage, slots, grid!] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let safe = view.safeAreaLayoutGuide
        let edge = Theme.Spacing.l
        NSLayoutConstraint.activate([
            stage.topAnchor.constraint(equalTo: safe.topAnchor, constant: Theme.Spacing.s),
            stage.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: edge),
            slots.topAnchor.constraint(equalTo: stage.bottomAnchor, constant: Theme.Spacing.m),
            slots.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            slots.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            grid.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
        ])
        tall = [
            stage.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -edge),
            grid.topAnchor.constraint(equalTo: slots.bottomAnchor, constant: Theme.Spacing.s),
            grid.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
        ]
        wide = [
            stage.widthAnchor.constraint(equalTo: safe.widthAnchor, multiplier: 0.42),
            grid.topAnchor.constraint(equalTo: view.topAnchor),
            grid.leadingAnchor.constraint(equalTo: stage.trailingAnchor, constant: Theme.Spacing.s),
        ]
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let isShort = traitCollection.verticalSizeClass == .compact
        guard wide.first?.isActive != isShort || !(wide.first?.isActive == true || tall.first?.isActive == true)
        else { return }
        NSLayoutConstraint.deactivate(isShort ? tall : wide)
        NSLayoutConstraint.activate(isShort ? wide : tall)
    }

    private func apply() {
        var snapshot = NSDiffableDataSourceSnapshot<String, Item>()
        snapshot.appendSections([Self.first])
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            snapshot.appendItems(slot == .decoration ? [.automatic, .none] : [.automatic])
        }
        for shelf in MarkSlot.shelves(query) {
            snapshot.appendSections([shelf.cast.title])
            snapshot.appendItems(shelf.marks.map(Item.mark))
        }
        let held = Set(source.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter(held.contains))
        source.apply(snapshot, animatingDifferences: false)
        showStage()
    }

    private func showStage() {
        navigationItem.leftBarButtonItem?.isEnabled = !choice.isAutomatic
        stage.show(subject)
    }

    @objc private func looksChanged() {
        var snapshot = source.snapshot()
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        source.apply(snapshot, animatingDifferences: false)
        showStage()
    }

    private func configure(_ cell: AvatarCell, _ item: Item) {
        let choice = self.choice
        switch item {
        case .automatic:
            let own = slot == .icon ? subject.automatic() : nil
            cell.show(own, symbol: "sparkle", name: MarkLookWords.automatic, isChosen: slot.isChosen(nil, in: choice))
        case .none:
            cell.show(nil, symbol: "circle.slash", name: MarkLookWords.noDecoration, isChosen: choice.badge == .none)
        case .mark(let mark):
            cell.show(mark, symbol: "", name: mark.character, isChosen: slot.isChosen(mark, in: choice))
        }
    }

    private func wear(_ item: Item) {
        Theme.Haptics.selection()
        switch item {
        case .automatic: choose(slot.choosing(nil, in: choice))
        case .mark(let mark):
            AvatarDoor.wear(mark, from: self) { [weak self] in
                self.map { $0.choose($0.slot.choosing(mark, in: $0.choice)) }
            }
        case .none:
            var next = choice
            next.badge = .none
            choose(next)
        }
    }

    #if DEBUG
        /// Wears `named` as a hand would, for a launch that photographs the picker.
        func stagedPick(_ named: String) {
            BrandMark.allCases.first { $0.character == named }.map { wear(.mark($0)) }
        }
    #endif
}

extension AvatarPickerViewController: UISearchResultsUpdating, UICollectionViewDelegate {
    func updateSearchResults(for searchController: UISearchController) {
        let next = searchController.searchBar.text ?? ""
        guard next != query else { return }
        query = next
        apply()
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        source.itemIdentifier(for: indexPath).map(wear)
    }
}

/// One thing's avatar as it stands: large, as a list draws it beside its name, and as the face of a chat.
private final class AvatarStageView: UIView {
    private let large = UIImageView()
    private let small = UIImageView()
    private let name = UILabel()
    private let detail = UILabel()
    private let face = AgentFaceView(size: .list(56))
    private var subject: MarkSubject?
    private var watch: SculptWatch?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.Color.groupedSurface
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous
        name.font = Theme.Ramp.font(.rowTitleStrong)
        name.textColor = Theme.Color.label
        detail.font = Theme.Ramp.font(.rowDetail)
        detail.textColor = Theme.Color.secondaryLabel
        detail.numberOfLines = 3
        for label in [name, detail] { label.adjustsFontForContentSizeCategory = true }
        let line = UIStackView(arrangedSubviews: [small, name])
        line.spacing = 6
        line.alignment = .center
        let words = UIStackView(arrangedSubviews: [line, detail])
        words.axis = .vertical
        words.spacing = 4
        words.alignment = .leading
        let row = UIStackView(arrangedSubviews: [large, words, face])
        row.spacing = Theme.Spacing.l
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        for (view, side) in [(large, 84.0), (small, 18.0), (face, 56.0)] as [(UIView, CGFloat)] {
            view.widthAnchor.constraint(equalToConstant: side).isActive = true
            view.heightAnchor.constraint(equalToConstant: side).isActive = true
        }
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.m),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),
        ])
        face.isAccessibilityElement = false
        watch = SculptWatch { [weak self] in
            guard let self, let subject else { return }
            show(subject)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ subject: MarkSubject) {
        self.subject = subject
        let look = subject.look()
        for (view, side) in [(large, 84.0), (small, 18.0)] as [(UIImageView, CGFloat)] {
            view.image = look.map { BrandMarkImage.image($0, side: side) }
            view.tintColor = look.map { Theme.Color.brandMark($0.mark) }
        }
        small.isHidden = look == nil
        name.text = subject.title
        detail.text = subject.detail()
        face.show(subject.crest(), icon: nil, seed: "icons")
    }
}

/// One character to choose, with its name under it.
private final class AvatarCell: UICollectionViewCell {
    static let height: CGFloat = 84

    private let picture = UIImageView()
    private let name = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .center
        name.font = Theme.Ramp.font(.rowMeta)
        name.textAlignment = .center
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.75
        contentView.layer.cornerRadius = Theme.Radius.control
        contentView.layer.cornerCurve = .continuous
        contentView.addSubview(picture)
        contentView.addSubview(name)
        isAccessibilityElement = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { contentView.alpha = isHighlighted ? 0.6 : 1 }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = CGRect(x: 0, y: 8, width: contentView.bounds.width, height: 44)
        name.frame = CGRect(x: 4, y: 56, width: contentView.bounds.width - 8, height: 20)
    }

    func show(_ mark: BrandMark?, symbol: String, name words: String, isChosen: Bool) {
        if let mark {
            picture.image = BrandMarkImage.image(MarkLook(mark), side: 40)
            picture.tintColor = Theme.Color.brandMark(mark)
        } else {
            picture.image = UIImage(
                systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .regular))
            picture.tintColor = Theme.Color.secondaryLabel
        }
        name.text = words
        name.textColor = isChosen ? Theme.Color.label : Theme.Color.secondaryLabel
        contentView.backgroundColor = isChosen ? Theme.Color.accent.withAlphaComponent(0.22) : .clear
        accessibilityLabel = words
        accessibilityTraits = isChosen ? [.button, .selected] : .button
    }
}
