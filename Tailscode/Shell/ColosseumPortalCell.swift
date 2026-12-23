import MidgarUI
import TailscodeCore
import UIKit

/// The Colosseum in the iPad's sidebar: the portal the phone's drawer shows, drawn by the same view, as one button.
@MainActor
final class ColosseumPortalCell: UICollectionViewListCell {
    private let glass = MidgarSidebarWindowView()
    private var isPressed = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundConfiguration = .clear()
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = String(localized: "Shows what every agent is doing")
        glass.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(glass)
        let bottom = glass.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Self.gap)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Self.gap), bottom,
            glass.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        ])
        answersPointer(cornerRadius: Theme.Radius.card)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static let gap: CGFloat = 4

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        backgroundConfiguration = .clear()
        guard state.isHighlighted != isPressed else { return }
        isPressed = state.isHighlighted
        glass.press(isPressed)
    }

    func show(_ signal: PresenceSignal, onto portal: ColosseumGlimpseView) {
        let window = SidebarOutline.portal(signal)
        glass.show(window)
        glass.liveView = portal
        accessibilityLabel = window.title
        accessibilityValue = window.detail
    }
}
