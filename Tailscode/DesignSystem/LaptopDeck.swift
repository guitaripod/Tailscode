import UIKit

/// The base of a laptop pose: the half of the screen under the crease, where the thumbs already
/// are and where nothing but the composer usually sits. On a real Duo held open on a table that
/// half is the deck — the surface closest to your hands — so it carries the screen's own actions,
/// the same ones the side bar's foot would carry if the bar ran down an edge, as pads wide enough
/// to hit without looking: symbol over a word, in a scroll that fits as many as it is given.
@MainActor
final class LaptopDeck: UIView {
    private let row = UIStackView()
    private let scroll = UIScrollView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        row.axis = .horizontal
        row.spacing = Theme.Spacing.s
        row.alignment = .fill
        row.distribution = .fillEqually
        row.translatesAutoresizingMaskIntoConstraints = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(row)
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            row.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static let height: CGFloat = 78

    /// The pads, rebuilt only when the set of them changes, so a redraw every layout pass costs
    /// nothing.
    func set(_ items: [UIBarButtonItem]) {
        let wanted = items.map { "\($0.title ?? "")|\($0.image?.accessibilityIdentifier ?? "")" }
        guard wanted != applied else { return }
        applied = wanted
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for item in items {
            row.addArrangedSubview(pad(for: item))
        }
    }

    private var applied: [String] = []

    private func pad(for item: UIBarButtonItem) -> UIButton {
        var config = Theme.Glass.buttonConfiguration()
        config.cornerStyle = .large
        config.image = item.image
        config.imagePlacement = .top
        config.imagePadding = 4
        var title = AttributedString(item.title ?? "")
        title.font = Theme.Font.capped(.caption1, maximum: 13)
        config.attributedTitle = title
        config.titleAlignment = .center
        config.baseForegroundColor = Theme.Color.label
        let button = UIButton(configuration: config)
        button.titleLabel?.numberOfLines = 1
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.8
        button.isEnabled = item.isEnabled
        if let action = item.primaryAction {
            button.addAction(action, for: .touchUpInside)
        }
        button.accessibilityLabel = item.accessibilityLabel ?? item.title
        button.accessibilityHint = item.accessibilityHint
        return button
    }
}
