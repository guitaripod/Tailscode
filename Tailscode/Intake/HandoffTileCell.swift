import TailscodeCore
import UIKit

/// A place a share can go, as a tile: its symbol on a square of its own colour, its name, and where
/// it is. A folder's colour is worked out from its name, so it is found by hue before it is
/// read.
@MainActor
final class HandoffTileCell: UICollectionViewCell {
    private let plate = UIView()
    private let symbol = UIImageView()
    private let title = UILabel()
    private let subtitle = UILabel()
    private var tint = Theme.Color.accent

    /// The colours of folders shown together: each the hue its own name comes to, and the next one
    /// free for a name whose hue a folder before it already wears or nearly does.
    static func tints(ofFolders names: [String]) -> [UIColor] {
        hues(ofFolders: names).map { hue in
            UIColor { traits in
                let isDark = traits.userInterfaceStyle == .dark
                let canvas = traits.palette?.canvas ?? (isDark ? "#1c1c1e" : "#ffffff")
                let hex = ModelTint.bucketHex(hue)
                return UIColor.cached(hex: Contrast.adjusted(hex, on: canvas, ratio: Contrast.readable) ?? hex)
                    ?? Theme.Color.accent.resolvedColor(with: traits)
            }
        }
    }

    static func hues(ofFolders names: [String]) -> [Int] {
        names.reduce(into: []) { taken, name in
            let own = ModelTint.hueBucket(name)
            let order = (0..<12).map { (own + $0 * 5) % 12 }
            let clear = order.first { hue in
                taken.allSatisfy { min(abs($0 - hue), 12 - abs($0 - hue)) > 1 }
            }
            taken.append(clear ?? order.first { !taken.contains($0) } ?? own)
        }
    }

    /// Two tiles across a phone, three where there is room, and one at the sizes where a name needs
    /// the whole width, inside the edges of the lists around them. Tiles in a row stand as tall as the
    /// tallest of them.
    static func section(in environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let isLarge = environment.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let columns = isLarge ? 1 : (environment.container.effectiveContentSize.width > 560 ? 3 : 2)
        let item = NSCollectionLayoutItem(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1 / CGFloat(columns)), heightDimension: .uniformAcrossSiblings(estimate: 60)))
        let row = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .fractionalWidth(1), heightDimension: .estimated(60)),
            repeatingSubitem: item, count: columns)
        row.interItemSpacing = .fixed(Theme.Spacing.s)
        let section = NSCollectionLayoutSection(group: row)
        section.interGroupSpacing = Theme.Spacing.s
        let list = UICollectionViewCompositionalLayout.readableSection(
            using: .themed(.insetGrouped), environment: environment)
        section.contentInsetsReference = list.contentInsetsReference
        section.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: list.contentInsets.leading, bottom: Theme.Spacing.s, trailing: list.contentInsets.trailing)
        section.boundarySupplementaryItems = [
            NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: NSCollectionLayoutSize(
                    widthDimension: .fractionalWidth(1), heightDimension: .estimated(38)),
                elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
        ]
        return section
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        plate.layer.cornerRadius = Theme.Radius.control
        plate.layer.cornerCurve = .continuous
        plate.translatesAutoresizingMaskIntoConstraints = false
        symbol.contentMode = .center
        symbol.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        symbol.translatesAutoresizingMaskIntoConstraints = false
        plate.addSubview(symbol)
        title.font = Theme.Ramp.font(.rowTitle)
        title.textColor = Theme.Color.label
        subtitle.font = Theme.Ramp.font(.panelFootnote)
        subtitle.textColor = Theme.Color.secondaryLabel
        for label in [title, subtitle] {
            label.adjustsFontForContentSizeCategory = true
            label.lineBreakMode = .byTruncatingMiddle
        }
        let words = UIStackView(arrangedSubviews: [title, subtitle])
        words.axis = .vertical
        words.spacing = 1
        let row = UIStackView(arrangedSubviews: [plate, words])
        row.alignment = .center
        row.spacing = Theme.Spacing.s + 2
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        let foot = row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Self.inset)
        foot.priority = .defaultHigh
        NSLayoutConstraint.activate([
            plate.widthAnchor.constraint(equalToConstant: Self.plateSide),
            plate.heightAnchor.constraint(equalToConstant: Self.plateSide),
            symbol.centerXAnchor.constraint(equalTo: plate.centerXAnchor),
            symbol.centerYAnchor.constraint(equalTo: plate.centerYAnchor),
            row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Self.inset),
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Self.inset),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Self.inset),
            foot,
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        hoverStyle = UIHoverStyle(effect: .highlight, shape: .rect(cornerRadius: Theme.Radius.card))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static let plateSide: CGFloat = 36
    private static let inset: CGFloat = 10

    func show(_ place: HandoffSheetViewController.Place) {
        tint = place.tint
        symbol.image = UIImage(systemName: place.symbol)
        symbol.tintColor = place.tint
        plate.backgroundColor = Self.wash(place.tint, 0.28)
        title.text = place.title
        subtitle.text = place.subtitle
        subtitle.isHidden = place.subtitle == nil
        accessibilityLabel = [place.spoken ?? place.title, place.subtitle].compactMap { $0 }.joined(separator: ", ")
        setNeedsUpdateConfiguration()
    }

    override func updateConfiguration(using state: UICellConfigurationState) {
        let held = state.isHighlighted || state.isSelected
        var background = UIBackgroundConfiguration.clear()
        background.cornerRadius = Theme.Radius.card
        background.backgroundColor = Self.wash(tint, held ? 0.28 : 0.12)
        backgroundConfiguration = background
        contentView.showsPress(state.isHighlighted)
    }

    /// The raised surface with a little of `tint` in it.
    static func wash(_ tint: UIColor, _ strength: CGFloat) -> UIColor {
        UIColor { traits in
            Theme.Color.groupedSurface.resolvedColor(with: traits)
                .mixed(with: tint.resolvedColor(with: traits), fraction: strength)
        }
    }
}
