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
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshRows), name: ThemeSelection.didChange, object: nil)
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
            [weak self] cell, _, id in
            let theme = UsageMeterTheme.named(id)
            cell.show(
                theme, palette: self?.previewPalette(for: id),
                chosen: QuotaBoardStore.current.meterTheme == theme)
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

    private func previewPalette(for id: String) -> Palette? {
        guard let appThemeID = UsageMeterTheme.named(id).appThemeID else { return nil }
        let dark =
            ThemeSelection.appearance.pinnedDark ?? (traitCollection.userInterfaceStyle == .dark)
        return ThemeSelection.palette(themeID: appThemeID, dark: dark)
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

/// One meter theme as a card in the palette it follows: the name, what it follows, and a
/// full-width gradient of the same stops a bar would draw, measured against its own surface.
@MainActor
final class UsageMeterSwatchCell: UICollectionViewListCell {
    private let card = UIView()
    private let sky = SkyCardView()
    private let nameLabel = UILabel()
    private let blurbLabel = UILabel()
    private let walk = UsageMeterWalkView()
    private let check = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        card.translatesAutoresizingMaskIntoConstraints = false
        card.layer.cornerRadius = Theme.Radius.card
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.clipsToBounds = true
        contentView.addSubview(card)
        sky.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(sky)

        nameLabel.font = Theme.Ramp.font(.cardTitle)
        nameLabel.numberOfLines = 1
        blurbLabel.font = Theme.Ramp.font(.panelDetail)
        blurbLabel.numberOfLines = 2
        check.contentMode = .scaleAspectFit
        check.setContentHuggingPriority(.required, for: .horizontal)

        let heading = UIStackView(arrangedSubviews: [nameLabel, check])
        heading.axis = .horizontal
        heading.spacing = Theme.Spacing.s
        heading.alignment = .firstBaseline

        let stack = UIStackView(arrangedSubviews: [heading, blurbLabel, walk])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.xs
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)
        let inset = Theme.Spacing.m
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.s),
            card.bottomAnchor.constraint(
                equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.s),
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            sky.topAnchor.constraint(equalTo: card.topAnchor),
            sky.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            sky.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            sky.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: inset),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -inset),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -inset),
            walk.heightAnchor.constraint(equalToConstant: 8),
        ])
        var background = UIBackgroundConfiguration.clear()
        background.backgroundColor = .clear
        backgroundConfiguration = background
    }

    func show(_ theme: UsageMeterTheme, palette: Palette?, chosen: Bool) {
        nameLabel.text = theme.name
        blurbLabel.text = theme.blurb
        if let palette {
            card.backgroundColor = UIColor(hex: palette.canvas)
            sky.scenery = palette.scenery
            card.layer.borderColor =
                (chosen ? UIColor(hex: palette.accent) : UIColor(hex: palette.rule))?.cgColor
            card.layer.borderWidth = chosen ? 2 : 1
            nameLabel.textColor = UIColor(hex: palette.text)
            blurbLabel.textColor = UIColor(hex: palette.textDim)
            check.tintColor = UIColor(hex: palette.accent)
            check.isHidden = !chosen
            walk.show(theme, canvas: palette.canvasRaised)
        } else {
            let surface = Theme.Color.groupedSurface.resolvedColor(with: traitCollection)
            let accent = Theme.Color.accent.resolvedColor(with: traitCollection)
            let border = chosen ? accent : Theme.Color.separator.resolvedColor(with: traitCollection)
            card.backgroundColor = surface
            sky.scenery = nil
            card.layer.borderColor = border.cgColor
            card.layer.borderWidth = chosen ? 2 : 1
            nameLabel.textColor = Theme.Color.label.resolvedColor(with: traitCollection)
            blurbLabel.textColor = Theme.Color.secondaryLabel.resolvedColor(with: traitCollection)
            check.tintColor = accent
            check.isHidden = !chosen
            walk.show(theme, canvas: surface.hexString)
        }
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
