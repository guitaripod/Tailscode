import TailscodeCore
import UIKit

/// The level a waiting message goes with, as a chip under its bubble that opens the model's
/// ladder. It is the bubble's caption rather than a row anyone reads on its own, so it sits close
/// under the words and trails the way the bubble does.
final class QueuedLevelCell: UICollectionViewCell, RowGapCell {
    static let reuseID = "QueuedLevelCell"

    private let chip = UIButton(type: .system)
    private lazy var chipTop = chip.topAnchor.constraint(equalTo: contentView.topAnchor)
    private var shownTitle: String?
    private var shownRowID: String?

    var gapAbove: CGFloat = 0 {
        didSet { chipTop.constant = gapAbove }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        var config = UIButton.Configuration.gray()
        config.cornerStyle = .capsule
        config.buttonSize = .mini
        config.image = UIImage(
            systemName: "chevron.up.chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .semibold))
        config.imagePlacement = .trailing
        config.imagePadding = Theme.Spacing.xs
        config.baseForegroundColor = Theme.Color.secondaryLabel
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var attributes = $0
            attributes.font = UIFont.preferredFont(forTextStyle: .caption2)
            return attributes
        }
        chip.configuration = config
        chip.showsMenuAsPrimaryAction = true
        chip.translatesAutoresizingMaskIntoConstraints = false
        chip.setContentCompressionResistancePriority(.required, for: .vertical)
        contentView.addSubview(chip)
        NSLayoutConstraint.activate([
            chipTop,
            chip.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            chip.trailingAnchor.constraint(
                equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.l),
            chip.leadingAnchor.constraint(
                greaterThanOrEqualTo: contentView.leadingAnchor, constant: Theme.Spacing.l),
        ])
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        shownTitle = nil
        shownRowID = nil
        chip.menu = nil
    }

    /// Names the level and hands the chip its ladder. The same row changing its level crossfades
    /// the word in place, so a pick reads as the chip answering rather than a row redrawn.
    func configure(rowID: String, title: String, spoken: String, menu: UIMenu, dimmed: Bool) {
        let changed = shownRowID == rowID && shownTitle != nil && shownTitle != title
        let apply = {
            self.chip.configuration?.title = title
            self.chip.alpha = dimmed ? 0.5 : 1
        }
        if changed, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(
                with: chip, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: apply)
        } else {
            apply()
        }
        shownTitle = title
        shownRowID = rowID
        chip.menu = menu
        chip.accessibilityLabel = spoken
        chip.accessibilityHint = QueueReading.effortMenuTitle
    }
}
