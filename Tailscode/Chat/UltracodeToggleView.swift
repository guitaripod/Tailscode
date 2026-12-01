import TailscodeCore
import UIKit

/// The ultracode switch as a thing on the composer: a capsule that sits in the box's own row of
/// controls, quiet while the power is off and wearing the rainbow while it is on.
///
/// Off, it is an outline in the theme's hairline with the word in the second ink and one sparkle
/// beside it, so it reads as a control rather than a badge. On, the capsule's fill warms with a
/// slice of the aurora and the word is painted a letter at a time from the same six stops the ring
/// round the box is drawn from, so the switch and the light are obviously the same thing. Pressing
/// it is an event: the capsule takes a small breath, the ring comes up round the composer, and a
/// notch is felt, because a switch that changes every prompt for a whole machine should be felt.
@MainActor
final class UltracodeToggleView: UIControl {
    private let capsule = UIView()
    private let fill = CAGradientLayer()
    private let sparkle = UIImageView()
    private let word = UILabel()

    private var shownOn = false

    var isOn: Bool {
        get { shownOn }
        set {
            guard newValue != shownOn else { return }
            shownOn = newValue
            render(animated: true)
        }
    }

    var onToggle: (() -> Void)?

    private static let side: CGFloat = 30
    private static let pad: CGFloat = 10

    init() {
        super.init(frame: .zero)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.12) {
                self.capsule.transform =
                    self.isHighlighted ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity
            }
        }
    }

    private func build() {
        translatesAutoresizingMaskIntoConstraints = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "UltracodeToggle"

        capsule.isUserInteractionEnabled = false
        capsule.translatesAutoresizingMaskIntoConstraints = false
        capsule.layer.cornerCurve = .continuous
        capsule.layer.cornerRadius = Self.side / 2
        capsule.layer.borderWidth = 1
        capsule.clipsToBounds = true
        addSubview(capsule)

        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        fill.colors = Self.stops.map { $0.withAlphaComponent(0.9).cgColor }
        fill.opacity = 0
        capsule.layer.addSublayer(fill)

        sparkle.image = UIImage(
            systemName: "sparkles",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold))
        sparkle.contentMode = .center
        sparkle.translatesAutoresizingMaskIntoConstraints = false

        word.font = Theme.Ramp.font(.chip)
        word.translatesAutoresizingMaskIntoConstraints = false
        capsule.addSubview(sparkle)
        capsule.addSubview(word)

        NSLayoutConstraint.activate([
            capsule.topAnchor.constraint(equalTo: topAnchor),
            capsule.bottomAnchor.constraint(equalTo: bottomAnchor),
            capsule.leadingAnchor.constraint(equalTo: leadingAnchor),
            capsule.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(equalToConstant: Self.side),
            sparkle.leadingAnchor.constraint(equalTo: capsule.leadingAnchor, constant: Self.pad),
            sparkle.centerYAnchor.constraint(equalTo: capsule.centerYAnchor),
            word.leadingAnchor.constraint(equalTo: sparkle.trailingAnchor, constant: 5),
            word.centerYAnchor.constraint(equalTo: capsule.centerYAnchor),
            word.trailingAnchor.constraint(equalTo: capsule.trailingAnchor, constant: -Self.pad),
        ])

        addTarget(self, action: #selector(pressed), for: .touchUpInside)
        render(animated: false)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.frame = capsule.bounds
        CATransaction.commit()
    }

    @objc private func pressed() {
        Theme.Haptics.notch()
        onToggle?()
    }

    private func render(animated: Bool) {
        let on = shownOn
        accessibilityLabel = on
            ? String(localized: "Ultracode is on for this machine. Turns it off.")
            : String(localized: "Ultracode is off for this machine. Turns it on.")
        accessibilityValue = on ? String(localized: "On") : String(localized: "Off")
        sparkle.tintColor = on ? Self.stops[0] : Theme.Color.tertiaryLabel
        word.attributedText = on ? Self.auroraWord : nil
        word.text = on ? nil : UltracodeSwitch.label
        word.textColor = Theme.Color.secondaryLabel
        capsule.layer.borderColor =
            (on ? Self.stops[0].withAlphaComponent(0.5) : Theme.Color.separator).cgColor

        guard animated else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fill.opacity = on ? 0.16 : 0
            CATransaction.commit()
            return
        }
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.3) {
            self.fill.opacity = on ? 0.16 : 0
        }
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let breath = CAKeyframeAnimation(keyPath: "transform.scale")
        breath.values = [1, 1.05, 1]
        breath.keyTimes = [0, 0.45, 1]
        breath.duration = 0.42
        capsule.layer.add(breath, forKey: "breath")
    }

    /// The word painted from the aurora a letter at a time, the same ramp the ring and the terminal
    /// chips wear, so ultracode looks like itself wherever it is drawn.
    private static var auroraWord: NSAttributedString {
        let text = NSMutableAttributedString()
        let letters = Array(UltracodeSwitch.label)
        for (index, letter) in letters.enumerated() {
            let share = letters.count > 1 ? Double(index) / Double(letters.count - 1) : 0
            text.append(
                NSAttributedString(
                    string: String(letter),
                    attributes: [
                        .foregroundColor: aurora(at: share),
                        .font: Theme.Ramp.font(.chip),
                    ]))
        }
        return text
    }

    private static func aurora(at share: Double) -> UIColor {
        let stops = Ultracode.rainbowStops
        guard stops.count > 1 else { return stops.first.map { colour($0) } ?? Theme.Color.secondaryLabel }
        let position = share * Double(stops.count - 1)
        let low = min(Int(position), stops.count - 2)
        let ratio = position - Double(low)
        let a = stops[low]
        let b = stops[low + 1]
        return UIColor(
            red: CGFloat(a.red + (b.red - a.red) * ratio),
            green: CGFloat(a.green + (b.green - a.green) * ratio),
            blue: CGFloat(a.blue + (b.blue - a.blue) * ratio), alpha: 1)
    }

    private static func colour(_ stop: (red: Double, green: Double, blue: Double)) -> UIColor {
        UIColor(red: CGFloat(stop.red), green: CGFloat(stop.green), blue: CGFloat(stop.blue), alpha: 1)
    }

    private static var stops: [UIColor] {
        Ultracode.rainbowStops.map { colour($0) }
    }
}
