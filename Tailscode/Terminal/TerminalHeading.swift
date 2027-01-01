import UIKit

/// The terminal's name over where it stands, in the bar of a system whose bars take one line only.
@MainActor
final class TerminalHeading: UIStackView {
    private let name = UILabel()
    private let place = UILabel()

    init() {
        super.init(frame: .zero)
        axis = .vertical
        alignment = .center
        name.font = .systemFont(ofSize: 17, weight: .semibold)
        name.textColor = Theme.Color.label
        place.font = .systemFont(ofSize: 12)
        place.textColor = Theme.Color.secondaryLabel
        place.lineBreakMode = .byTruncatingMiddle
        for line in [name, place] { addArrangedSubview(line) }
        isAccessibilityElement = true
        accessibilityTraits = .header
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    func say(_ words: String, _ whereabouts: String) {
        name.text = words
        place.text = whereabouts
        accessibilityLabel = "\(words), \(whereabouts)"
        sizeToFit()
    }
}
