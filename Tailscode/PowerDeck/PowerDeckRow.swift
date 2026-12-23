import TailscodeCore
import UIKit

/// The row of levels as the keyboard takes one: the first row over its own keys, coming and going with
/// it (`PowerKeyboard` says where one may stand).
@MainActor
final class PowerDeckRow: UIInputView, UIInputViewAudioFeedback {
    let deck = PowerDeckView()

    var enableInputClicksWhenVisible: Bool { true }

    init() {
        let height = CGFloat(KeyboardFinish.of(.current).build.height)
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: height), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        clipsToBounds = false
        deck.translatesAutoresizingMaskIntoConstraints = false
        addSubview(deck)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: height),
            deck.topAnchor.constraint(equalTo: topAnchor),
            deck.leadingAnchor.constraint(equalTo: leadingAnchor),
            deck.trailingAnchor.constraint(equalTo: trailingAnchor),
            deck.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Wears the light and the theme of the box it is written in, which the keyboard's own window does not.
    func dress(like box: UIView) {
        let style = box.traitCollection.userInterfaceStyle, theme = box.traitCollection[ThemeIdentityTrait.self]
        if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
        if traitCollection[ThemeIdentityTrait.self] != theme { traitOverrides[ThemeIdentityTrait.self] = theme }
    }

    /// Fits the light to the keyboard it stands on, which reaches `below` under the row.
    func stand(over below: CGFloat) { deck.stand(over: below) }
}
