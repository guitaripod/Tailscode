import TailscodeCore
import UIKit

/// The words an empty box says. While they are a suggestion a finger goes through them to the box beneath, so a press
/// puts the caret there and takes nothing; a screen reader and a pad, which have no swipe, still press them.
final class ComposerGhostLabel: UILabel {
    var onPress: (() -> Void)?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        event == nil ? super.hitTest(point, with: event) : nil
    }

    override func accessibilityActivate() -> Bool {
        guard let onPress, isUserInteractionEnabled else { return false }
        onPress()
        return true
    }
}

/// The swipe over a suggestion in the empty box. To the right the words light up behind the finger, and are taken once
/// all of them are lit; to the left they go with it and are gone. Let go of early they are as they were.
@MainActor
final class ComposerGhost: NSObject, UIGestureRecognizerDelegate {
    enum Outcome { case take, clear }

    /// How far a finger goes for either, in points, and how fast a flick is that need not go all the way.
    private static let reach: CGFloat = 84
    private static let flick: CGFloat = 600

    var onOutcome: ((Outcome) -> Void)?
    private let words: UILabel
    private let field: UIView
    private let lit = UILabel()
    private let light = CAGradientLayer()
    private let arrow = UIImageView()
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
    /// Keeps the arrow its place at the end of a suggestion as long as the line.
    private lazy var clearance = words.trailingAnchor.constraint(lessThanOrEqualTo: field.trailingAnchor, constant: -24)
    private var isOffered = false
    private var isRipe = false

    init(words: UILabel, field: UIView, in host: UIView) {
        self.words = words
        self.field = field
        super.init()
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        host.addGestureRecognizer(pan)
        lit.isAccessibilityElement = false
        lit.isUserInteractionEnabled = false
        lit.textColor = Theme.Color.accent
        light.startPoint = CGPoint(x: 0, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 0.5)
        light.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        lit.layer.mask = light
        arrow.image = UIImage(systemName: "chevron.right.2", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
        arrow.tintColor = Theme.Color.tertiaryLabel
        arrow.translatesAutoresizingMaskIntoConstraints = false
        lit.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(lit)
        host.addSubview(arrow)
        NSLayoutConstraint.activate([
            lit.topAnchor.constraint(equalTo: words.topAnchor),
            lit.bottomAnchor.constraint(equalTo: words.bottomAnchor),
            lit.leadingAnchor.constraint(equalTo: words.leadingAnchor),
            lit.trailingAnchor.constraint(equalTo: words.trailingAnchor),
            arrow.leadingAnchor.constraint(equalTo: words.trailingAnchor, constant: Theme.Spacing.s),
            arrow.centerYAnchor.constraint(equalTo: words.centerYAnchor),
        ])
        offer(false)
    }

    func offer(_ isOffered: Bool) {
        self.isOffered = isOffered
        pan.isEnabled = isOffered
        clearance.isActive = isOffered
        arrow.isHidden = !isOffered
        lit.isHidden = true
        for view in [words, lit, arrow] { view.transform = .identity }
        arrow.alpha = 1
        words.layer.removeAnimation(forKey: "opacity")
        if isOffered { words.alpha = 1 }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let host = pan.view else { return false }
        return field.convert(field.bounds, to: host).insetBy(dx: 0, dy: -18).contains(touch.location(in: host))
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        let speed = pan.velocity(in: pan.view)
        return isOffered && abs(speed.x) > abs(speed.y) * 1.2
    }

    /// The swipe back out of the chat, which begins anywhere on the screen, waits until this one is none.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool { other is UIPanGestureRecognizer }

    @objc private func panned() {
        let along = pan.translation(in: pan.view).x
        switch pan.state {
        case .began:
            isRipe = false
            lit.text = words.text
            lit.font = words.font
            lit.adjustsFontSizeToFitWidth = words.adjustsFontSizeToFitWidth
            lit.minimumScaleFactor = words.minimumScaleFactor
            lit.isHidden = false
            follow(along)
        case .changed: follow(along)
        case .ended:
            let speed = pan.velocity(in: pan.view).x
            let isFlick = abs(speed) > Self.flick && abs(along) > 16 && (speed > 0) == (along > 0)
            guard isRipe || isFlick else { return settle() }
            finish(along > 0 ? .take : .clear)
        default: settle()
        }
    }

    private func follow(_ along: CGFloat) {
        let share = min(1, abs(along) / Self.reach)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let wide = words.bounds.width + 40
        light.frame = CGRect(x: 0, y: 0, width: max(0, along > 0 ? wide * share : 0), height: words.bounds.height)
        light.locations = [0, NSNumber(value: Double(max(0, 1 - 40 / max(41, light.frame.width)))), 1]
        CATransaction.commit()
        let shift = along < 0 && !UIAccessibility.isReduceMotionEnabled ? along * 0.6 : 0
        words.transform = CGAffineTransform(translationX: shift, y: 0)
        words.alpha = along < 0 ? 1 - 0.75 * share : 1
        arrow.alpha = along < 0 ? 1 - share : 1
        arrow.transform = CGAffineTransform(translationX: along > 0 ? 6 * share : shift, y: 0)
        guard (share >= 1) != isRipe else { return }
        isRipe = share >= 1
        Theme.Haptics.selection()
    }

    private func settle() {
        lit.isHidden = true
        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.words.transform = .identity
            self.words.alpha = 1
            self.arrow.transform = .identity
            self.arrow.alpha = 1
        }
    }

    private func finish(_ outcome: Outcome) {
        onOutcome?(outcome)
        if outcome == .clear, !isOffered, !UIAccessibility.isReduceMotionEnabled {
            words.alpha = 0
            UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction]) { self.words.alpha = 1 }
        } else {
            words.alpha = 1
        }
    }
}
