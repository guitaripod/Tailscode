import TailscodeCore
import UIKit

/// Home's one way to the agents: the presence orb worn as a bar button, always there and always
/// saying, in colour, motion and satellites, what every machine's agents are doing. A press grows it
/// into the Colosseum, which goes back into it; a long press offers Car mode, and on an iPad that
/// can hold several windows the Colosseum in one of its own. Where Metal cannot draw the bead the
/// button wears the Colosseum's mark instead, so the way in never disappears; a side bar, which
/// never takes in a custom view, gets a plain item with the same press and the same menu.
@MainActor
final class AgentsOrbButton: UIButton {
    static let side: CGFloat = 36

    private let orb = PresenceOrbView()
    var onPress: (() -> Void)?

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.side),
            heightAnchor.constraint(equalToConstant: Self.side),
        ])
        if orb.isAvailable {
            orb.frame = bounds
            orb.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(orb)
        } else {
            var configuration = UIButton.Configuration.plain()
            configuration.image = UIImage(systemName: AgentsPresenter.symbol)
            self.configuration = configuration
        }
        addAction(UIAction { [weak self] _ in self?.onPress?() }, for: .primaryActionTriggered)
        menu = Self.menu()
        showsMenuAsPrimaryAction = false
        isPointerInteractionEnabled = true
        showsLargeContentViewer = true
        largeContentTitle = "Colosseum"
        largeContentImage = UIImage(systemName: AgentsPresenter.symbol)
        addInteraction(UILargeContentViewerInteraction())
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Colosseum"
        accessibilityHint = String(localized: "Shows what every agent is doing")
        accessibilityValue = orb.signal.spoken
        accessibilityIdentifier = "home.agents"
        if CarModePresenter.isAvailable {
            accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: String(localized: "Car mode")) { _ in
                    CarModePresenter.presentInKeyWindow()
                    return true
                }
            ]
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            let pressed = isHighlighted
            UIView.animate(
                withDuration: pressed ? 0.12 : 0.32, delay: 0, usingSpringWithDamping: 0.62,
                initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.orb.transform = pressed ? CGAffineTransform(scaleX: 0.84, y: 0.84) : .identity
            }
        }
    }

    func update(signal: PresenceSignal) {
        orb.update(signal: signal)
        accessibilityValue = signal.spoken
    }

    func setHeld(_ held: Bool, by hold: PresenceOrbView.Hold) {
        orb.setHeld(held, by: hold)
    }

    /// What a long press offers, here and on the plain item a side bar takes in instead; nil where
    /// there is nothing more than the press itself.
    static func menu() -> UIMenu? {
        var actions: [UIMenuElement] = []
        if ColosseumWindow.isAvailable {
            actions.append(
                UIAction(
                    title: String(localized: "Open in New Window"),
                    image: UIImage(systemName: "macwindow.badge.plus")
                ) { _ in ColosseumWindow.open() })
        }
        if CarModePresenter.isAvailable {
            actions.append(
                UIAction(
                    title: String(localized: "Car mode"), image: UIImage(systemName: CarModePresenter.symbol)
                ) { _ in CarModePresenter.presentInKeyWindow() })
        }
        return actions.isEmpty ? nil : UIMenu(children: actions)
    }
}

/// The bead is the globe while the globe is out, and is felt landing when it comes home.
extension AgentsOrbButton: ColosseumDoorway {
    func globeLeft() { orb.alpha = 0 }

    func globeCameHome() {
        orb.alpha = 1
        guard !UIAccessibility.isReduceMotionEnabled, window != nil else { return }
        Theme.Haptics.land(strength: 0.5)
        orb.transform = CGAffineTransform(scaleX: 0.62, y: 0.62)
        UIView.animate(
            withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.42, initialSpringVelocity: 9, options: [.allowUserInteraction, .beginFromCurrentState]
        ) { self.orb.transform = .identity }
    }
}
