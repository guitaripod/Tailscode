import TailscodeCore
import UIKit

/// Anything in the face's panel that is pressed: it fills the pane or the part of one it is given, wears what is put on
/// it, and answers a finger that slid onto it from the face as it answers one that tapped it.
@MainActor
class FaceKey: UIButton {
    /// Whatever is drawn on the key, which gives way under a finger.
    let face = UIView()
    private let wash = UIView()
    private let corner: CGFloat?

    /// `corner` rounds the light a press lays over the key; a capsule's has none of its own.
    init(corner: CGFloat? = nil) {
        self.corner = corner
        super.init(frame: .zero)
        wash.backgroundColor = UIColor.label.withAlphaComponent(0.1)
        wash.alpha = 0
        wash.layer.cornerCurve = .continuous
        for part in [wash, face] {
            part.isUserInteractionEnabled = false
            addSubview(part)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        hoverStyle = UIHoverStyle(effect: .highlight, shape: corner.map { .rect(cornerRadius: $0) } ?? .capsule)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Opens what `build` makes the moment it opens.
    func open(_ build: @escaping @MainActor () -> [UIMenuElement]) {
        menu = UIMenu(children: [UIDeferredMenuElement.offered { completion in completion(build()) }])
        showsMenuAsPrimaryAction = true
    }

    /// A finger that slid here from the face let go.
    func take() {
        if showsMenuAsPrimaryAction { performPrimaryAction() } else { sendActions(for: .touchUpInside) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        wash.frame = bounds
        wash.layer.cornerRadius = corner ?? bounds.height / 2
        face.bounds = CGRect(origin: .zero, size: bounds.size)
        face.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            let down = isHighlighted
            UIView.animate(withDuration: down ? 0.1 : 0.24, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.wash.alpha = down ? 1 : 0
                self.face.transform = down ? CGAffineTransform(scaleX: 0.97, y: 0.97) : .identity
            }
        }
    }

    /// Hangs `content` on the key, `inset` from its edges.
    func wear(_ content: UIView, inset: UIEdgeInsets) {
        content.translatesAutoresizingMaskIntoConstraints = false
        face.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: face.leadingAnchor, constant: inset.left),
            content.trailingAnchor.constraint(equalTo: face.trailingAnchor, constant: -inset.right),
            content.centerYAnchor.constraint(equalTo: face.centerYAnchor),
        ])
    }

    static func label(_ style: UIFont.TextStyle, size: CGFloat, weight: UIFont.Weight, ink: UIColor) -> UILabel {
        let label = UILabel()
        label.font = UIFontMetrics(forTextStyle: style).scaledFont(for: .systemFont(ofSize: size, weight: weight))
        label.adjustsFontForContentSizeCategory = true
        label.textColor = ink
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    static func glyph(_ symbol: String, size: CGFloat, weight: UIImage.SymbolWeight, ink: UIColor) -> UIImageView {
        let view = UIImageView(image: UIImage(systemName: symbol))
        view.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
            font: UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: size)), scale: .default
        ).applying(UIImage.SymbolConfiguration(weight: weight))
        view.tintColor = ink
        view.contentMode = .center
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        return view
    }
}

/// A verb of the turn: the loudest thing in the panel. The one that leads its row is filled with its colour and says
/// what is running for how long; the ones beside it are plain glass.
@MainActor
final class FaceTurnKey: FaceKey {
    private let clock = FaceKey.label(.body, size: 17, weight: .medium, ink: .white)
    private let word: UILabel

    init(title: String, symbol: String, leads: Bool, ink: UIColor, isWide: Bool) {
        word = FaceKey.label(.headline, size: leads ? 20 : 16, weight: leads ? .bold : .semibold, ink: ink)
        super.init()
        let glyph = FaceKey.glyph(symbol, size: leads ? 19 : 17, weight: .bold, ink: ink)
        word.text = title
        word.adjustsFontSizeToFitWidth = true
        word.minimumScaleFactor = 0.75
        clock.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedDigitSystemFont(ofSize: 17, weight: .medium))
        clock.textColor = ink.withAlphaComponent(0.82)
        clock.isHidden = true
        clock.setContentCompressionResistancePriority(.required, for: .horizontal)
        clock.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: isWide ? [glyph, word, clock] : [glyph, word])
        row.spacing = leads ? 12 : 7
        row.alignment = .center
        let side: CGFloat = leads ? 22 : 14
        if isWide {
            wear(row, inset: UIEdgeInsets(top: 0, left: side, bottom: 0, right: side))
        } else {
            row.translatesAutoresizingMaskIntoConstraints = false
            face.addSubview(row)
            NSLayoutConstraint.activate([
                row.centerXAnchor.constraint(equalTo: face.centerXAnchor),
                row.centerYAnchor.constraint(equalTo: face.centerYAnchor),
                row.leadingAnchor.constraint(greaterThanOrEqualTo: face.leadingAnchor, constant: 10),
            ])
        }
        accessibilityLabel = title
    }

    /// For a round pane, whose glyph says enough beside the words next to it.
    func showGlyphAlone() { word.isHidden = true }

    /// How long the turn has run, and nothing where nobody knows.
    func say(_ time: String?) {
        guard clock.text != time else { return }
        clock.text = time
        clock.isHidden = time == nil
        accessibilityValue = time
    }
}

/// Find, copy and share: a glyph and a word on a pane of their own, pressed often and never first.
@MainActor
final class FaceQuickKey: FaceKey {
    init(title: String, spoken: String, symbol: String) {
        super.init()
        let word = FaceKey.label(.subheadline, size: 15, weight: .medium, ink: Theme.Color.onGlass)
        word.text = title
        word.adjustsFontSizeToFitWidth = true
        word.minimumScaleFactor = 0.7
        let row = UIStackView(arrangedSubviews: [FaceKey.glyph(symbol, size: 15, weight: .semibold, ink: Theme.Color.onGlass), word])
        row.spacing = 7
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        face.addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: face.centerXAnchor),
            row.centerYAnchor.constraint(equalTo: face.centerYAnchor),
            row.leadingAnchor.constraint(greaterThanOrEqualTo: face.leadingAnchor, constant: 10),
        ])
        accessibilityLabel = spoken
    }

    override var isEnabled: Bool { didSet { face.alpha = isEnabled ? 1 : 0.35 } }
}

/// A place the quieter verbs are filed under, with the one fact about it worth reading before it is opened.
@MainActor
final class FacePlaceKey: FaceKey {
    static let side: CGFloat = 32
    private let fact = FaceKey.label(.caption1, size: 12, weight: .regular, ink: FaceGlass.quiet)

    init(title: String, symbol: String, hue: UIColor) {
        super.init(corner: 20)
        let badge = UIView()
        badge.backgroundColor = hue.withAlphaComponent(0.2)
        badge.layer.cornerRadius = 10
        badge.layer.cornerCurve = .continuous
        let glyph = FaceKey.glyph(symbol, size: 15, weight: .semibold, ink: hue)
        glyph.translatesAutoresizingMaskIntoConstraints = false
        badge.addSubview(glyph)
        let name = FaceKey.label(.subheadline, size: 15, weight: .medium, ink: Theme.Color.onGlass)
        name.text = title
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.8
        let words = UIStackView(arrangedSubviews: [name, fact])
        words.axis = .vertical
        words.spacing = 1
        let row = UIStackView(arrangedSubviews: [badge, words])
        row.spacing = 10
        row.alignment = .center
        wear(row, inset: UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 8))
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: Self.side),
            badge.heightAnchor.constraint(equalToConstant: Self.side),
            glyph.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: badge.centerYAnchor),
        ])
        accessibilityLabel = title
    }

    func say(_ words: String?) {
        fact.text = words
        fact.isHidden = words?.isEmpty ?? true
        accessibilityValue = words
    }
}
