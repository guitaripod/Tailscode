import TailscodeCore
import UIKit

/// The row of levels as the keyboard takes one: the first row over its own keys, coming and going with
/// it (`PowerKeyboard` says where one may stand).
@MainActor
final class PowerDeckRow: UIInputView, UIInputViewAudioFeedback {
    let deck = PowerDeckView()
    /// How tall the row is, and whether it stands on the keyboard. One that does not is a row of no height,
    /// with its keys behind the keyboard and nothing of them seen.
    private let full = CGFloat(KeyboardFinish.of(.current).build.height)
    private lazy var tall = heightAnchor.constraint(equalToConstant: full)
    private(set) var isOut = true
    /// What stood beside the keyboard when the row went out of sight for a turn, and what keeps it so.
    private var company: [UIView] = [], lookout: CFRunLoopObserver?
    /// How much of the keys under it a finger left in sight when it let go of the keyboard.
    private var left: CGFloat = 0
    /// How much of the keyboard's height is the row's.
    var reach: CGFloat { window == nil ? 0 : tall.constant }

    var enableInputClicksWhenVisible: Bool { true }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: full), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        clipsToBounds = false
        deck.translatesAutoresizingMaskIntoConstraints = false
        addSubview(deck)
        NSLayoutConstraint.activate([
            tall,
            deck.topAnchor.constraint(equalTo: topAnchor),
            deck.leadingAnchor.constraint(equalTo: leadingAnchor),
            deck.trailingAnchor.constraint(equalTo: trailingAnchor),
            deck.heightAnchor.constraint(equalToConstant: full),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Comes into view with a keyboard that was up before it was handed the row, which brings the row out from
    /// behind its keys by itself.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { KeyboardPlace.row = self } else if KeyboardPlace.row === self { KeyboardPlace.row = nil }
        appear()
    }

    /// Comes back into view where it stands on the keyboard and is out of sight.
    func appear() {
        if let lookout { CFRunLoopObserverInvalidate(lookout) }
        lookout = nil
        guard window != nil, isOut, deck.alpha < 1 else { return }
        KeyboardPlace.pace { self.deck.alpha = 1 }
    }

    /// Wears the light and the theme of the box it is written in, which the keyboard's own window does not.
    func dress(like box: UIView) {
        let style = box.traitCollection.userInterfaceStyle, theme = box.traitCollection[ThemeIdentityTrait.self]
        if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
        if traitCollection[ThemeIdentityTrait.self] != theme { traitOverrides[ThemeIdentityTrait.self] = theme }
    }

    /// Takes its place across a keyboard this `wide` before the keyboard has it, so it comes up made: in full
    /// view, or unseen until the keyboard brings it out where that one `isUp`. A row the keyboard had before was
    /// left without a width of its own, and would come in from the side.
    func stand(across wide: CGFloat, isUp: Bool) {
        UIView.performWithoutAnimation {
            removeFromSuperview()
            tall.constant = full
            translatesAutoresizingMaskIntoConstraints = true
            frame = CGRect(x: 0, y: 0, width: wide, height: full)
            come(out: true)
            if isUp { deck.alpha = 0 }
        }
    }

    /// Comes out from behind the keyboard, or goes back there.
    func come(out isOut: Bool) {
        self.isOut = isOut
        tall.constant = isOut ? full : 0
        deck.alpha = isOut ? 1 : 0
        (window ?? self).layoutIfNeeded()
    }

    /// Goes with the keys where a finger let go of the keyboard with some of them still in sight. The system
    /// takes those away the moment nobody writes any more, and would show the row alone at the foot of the screen
    /// on its way out. One that has only the row left there leaves with it.
    func letGo(isLeaving: Bool, isWriting: Bool) {
        guard !isLeaving || !isWriting else {
            if KeyboardPlace.isPulled(to: keys) { left = max(left, keys) }
            return
        }
        if isLeaving, left > 8 { UIView.performWithoutAnimation { deck.alpha = 0 } }
        left = 0
    }

    /// How much of the keys is in sight under the row, in the frame that is on the glass.
    private var keys: CGFloat {
        guard let window, let glass = window.layer.presentation(), let shown = layer.presentation() else { return 0 }
        return glass.bounds.maxY - shown.convert(shown.bounds, to: glass).maxY
    }

    /// Goes out of sight until it is told to `appear`, for a turn on which it has no place. The system turns a
    /// picture of the row in its place, which comes away from the keyboard on the way and lies over what stands
    /// there, so every frame is looked over for one before it is shown.
    func vanish() {
        UIView.performWithoutAnimation { deck.alpha = 0 }
        guard lookout == nil else { return }
        company = beside
        lookout = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { [weak self] lookout, _ in
            guard let self else { return CFRunLoopObserverInvalidate(lookout) }
            MainActor.assumeIsolated { self.hidePicture() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), lookout, .commonModes)
    }

    /// Hides whatever has come to stand beside the row's keyboard since the row went out of sight, and is like
    /// nothing that stood there. An iPad shows frames while it is still at work on its turn, so what the keyboard
    /// announces meanwhile asks for it too.
    func hidePicture() {
        guard lookout != nil else { return }
        for picture in beside where !company.contains(where: { type(of: $0) == type(of: picture) }) { picture.isHidden = true }
    }

    private var beside: [UIView] { window?.subviews.flatMap(\.subviews) ?? [] }

    /// Fits the light to the keyboard it stands on, which reaches `below` under the row.
    func stand(over below: CGFloat) { deck.stand(over: below) }
}
