import TailscodeCore
import UIKit
import WidgetKit

/// The usage meters are picked by looking at them, the way the app's own theme is: every row
/// draws the whole walk on the surface it will sit on, from empty at the left to the wall at the
/// right, so Hetero's hue wheel and each Tailscode theme's own signals can be compared by eye.
@MainActor
final class UsageMeterPickerViewController: UIViewController {
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override init(nibName: String?, bundle: Bundle?) { super.init(nibName: nibName, bundle: bundle) }
    convenience init() { self.init(nibName: nil, bundle: nil) }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Meter theme")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.Color.groupedBackground
        buildCollectionView()
        buildDataSource()
        apply()
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshRows), name: QuotaBoardStore.didChange, object: nil)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (controller: UsageMeterPickerViewController, _: UITraitCollection) in
            controller.refreshRows()
        }
    }

    private func buildCollectionView() {
        var layout = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        layout.headerMode = .supplementary
        collectionView = UICollectionView(
            frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.readableList(using: layout))
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = Theme.Color.groupedBackground
        collectionView.delegate = self
        view.addSubview(collectionView)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func buildDataSource() {
        let cell = UICollectionView.CellRegistration<UsageMeterSwatchCell, String> {
            cell, _, id in
            let theme = UsageMeterTheme.named(id)
            cell.show(theme, chosen: QuotaBoardStore.current.meterTheme == theme)
        }
        dataSource = UICollectionViewDiffableDataSource<Int, String>(collectionView: collectionView) {
            collection, indexPath, id in
            collection.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { view, _, _ in
            var content = view.defaultContentConfiguration()
            content.text = Localized.text("Usage meter")
            content.textProperties.color = Theme.Color.secondaryLabel
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }

    private func apply() {
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(UsageMeterTheme.all.map(\.id))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    @objc private func refreshRows() {
        guard let dataSource else { return }
        var snapshot = dataSource.snapshot()
        let present = UsageMeterTheme.all.map(\.id).filter { snapshot.itemIdentifiers.contains($0) }
        guard !present.isEmpty else { return }
        snapshot.reconfigureItems(present)
        dataSource.apply(snapshot, animatingDifferences: false)
    }
}

extension UsageMeterPickerViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let id = dataSource.itemIdentifier(for: indexPath) else { return }
        let theme = UsageMeterTheme.named(id)
        guard theme != QuotaBoardStore.current.meterTheme else { return }
        Theme.Haptics.selection()
        QuotaBoardStore.update { $0.meterTheme = theme }
        WidgetCenter.shared.reloadTimelines(ofKind: UsageWidgetStore.kind)
        refreshRows()
    }
}

/// One meter theme as the walk it paints: the name, what it follows, and a full-width gradient of
/// the same stops a bar would draw, measured against the grouped surface it sits on.
@MainActor
final class UsageMeterSwatchCell: UICollectionViewListCell {
    private let nameLabel = UILabel()
    private let blurbLabel = UILabel()
    private let walk = UsageMeterWalkView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        nameLabel.font = Theme.Ramp.font(.cardTitle)
        nameLabel.textColor = Theme.Color.label
        nameLabel.numberOfLines = 1
        blurbLabel.font = Theme.Ramp.font(.panelDetail)
        blurbLabel.textColor = Theme.Color.secondaryLabel
        blurbLabel.numberOfLines = 2
        let stack = UIStackView(arrangedSubviews: [nameLabel, blurbLabel, walk])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.xs
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        let inset = Theme.Spacing.m
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: inset),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -inset),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -inset),
            walk.heightAnchor.constraint(equalToConstant: 8),
        ])
        var background = UIBackgroundConfiguration.listGroupedCell()
        background.backgroundColor = Theme.Color.groupedSurface
        backgroundConfiguration = background
    }

    func show(_ theme: UsageMeterTheme, chosen: Bool) {
        let canvas = Theme.Color.groupedSurface.resolvedColor(with: traitCollection).hexString
        nameLabel.text = theme.name
        blurbLabel.text = theme.blurb
        walk.show(theme, canvas: canvas)
        accessories = chosen ? [.checkmark(options: .init(tintColor: Theme.Color.accent))] : []
        accessibilityLabel = "\(theme.name). \(theme.blurb)"
        accessibilityTraits = chosen ? [.button, .selected] : .button
        isAccessibilityElement = true
    }
}

/// The full walk of a usage meter as one horizontal gradient, repainted whenever its theme or the
/// surface under it changes.
@MainActor
final class UsageMeterWalkView: UIView {
    private let gradient = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 4
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(gradient)
        translatesAutoresizingMaskIntoConstraints = false
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ theme: UsageMeterTheme, canvas: String) {
        let spectrum = UsageSpectrum(canvas: canvas, theme: theme)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = spectrum.stops.map { UIColor($0.rgb).cgColor }
        gradient.locations = spectrum.stops.map { NSNumber(value: $0.position) }
        CATransaction.commit()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        CATransaction.commit()
    }
}
