import MidgarCore
import TailscodeCore
import UIKit

/// A button of the pad as its own maker prints it.
final class PadGlyphView: UIImageView {
    private static var known: [PadGlyph: UIImage] = [:]

    init(size: CGFloat, color: UIColor = Theme.Color.label) {
        super.init(frame: .zero)
        contentMode = .scaleAspectFit
        tintColor = color
        preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ button: PadButton, on kind: PadKind) {
        image = Self.image(of: button, on: kind)
        accessibilityLabel = kind.name(of: button)
    }

    static func image(of button: PadButton, on kind: PadKind) -> UIImage? {
        let glyph = PadGlyph.of(button, on: kind)
        if let known = known[glyph] { return known }
        let image = glyph.symbols.lazy.compactMap { UIImage(systemName: $0) }.first ?? UIImage(systemName: "circle.fill")
        known[glyph] = image
        return image
    }
}

/// The buttons something comes on, one after the other.
final class PadKeysView: UIStackView {
    init(_ presses: [PadPress], on kind: PadKind, none: String = "", size: CGFloat = 18) {
        super.init(frame: .zero)
        spacing = Theme.Spacing.xs
        alignment = .center
        isUserInteractionEnabled = false
        if presses.isEmpty, !none.isEmpty { addArrangedSubview(small(none)) }
        for (index, press) in presses.enumerated() {
            if index > 0 { addArrangedSubview(small("/")) }
            if press.isHeld { addArrangedSubview(small(PadWords.held)) }
            for button in [press.with, press.button].compactMap({ $0 }) {
                let glyph = PadGlyphView(size: size)
                glyph.show(button, on: kind)
                addArrangedSubview(glyph)
            }
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func small(_ text: String) -> UILabel {
        let label = UILabel()
        label.font = Theme.Font.caption()
        label.textColor = Theme.Color.secondaryLabel
        label.text = text
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .horizontal)
        return label
    }
}

/// What the buttons do where the ring is, in one line, for as long as a pad is the last thing used.
final class PadHintBar: UIView {
    private let glass = Theme.Glass.view()
    private let row = UIStackView()
    private var shown: [PadHint] = []
    private var kind = PadKind.xbox
    private var width: CGFloat = 0

    static let height: CGFloat = 28
    /// What is left free over it and under it.
    static let air: CGFloat = 4
    /// What the bar the system draws at the foot of the screen takes, and a little air over it.
    static let indicator: CGFloat = 15

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        tag = PadFinder.overlay
        layer.zPosition = 1_000_001
        glass.isUserInteractionEnabled = false
        glass.clipsToBounds = true
        glass.layer.cornerRadius = Self.height / 2
        glass.layer.cornerCurve = .continuous
        row.spacing = Theme.Spacing.m
        row.alignment = .center
        addSubview(glass)
        glass.contentView.addSubview(row)
        alpha = 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Says these, as many as there is room for.
    func say(_ hints: [PadHint], on kind: PadKind, width: CGFloat) {
        guard hints != shown || kind != self.kind || width != self.width else { return }
        shown = hints
        self.kind = kind
        self.width = width
        for view in row.arrangedSubviews { view.removeFromSuperview() }
        var used = Theme.Spacing.l * 2
        for hint in hints {
            let item = Self.item(hint, on: kind)
            let size = item.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
            guard used + size.width <= width else { break }
            used += size.width + row.spacing
            row.addArrangedSubview(item)
        }
        bounds.size = CGSize(width: min(width, max(0, used - row.spacing)), height: Self.height)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        row.frame = bounds.insetBy(dx: Theme.Spacing.l, dy: 0)
    }

    func show(_ isShown: Bool) {
        let isShown = isShown && !row.arrangedSubviews.isEmpty
        guard (alpha > 0.5) != isShown else { return }
        UIView.animate(withDuration: 0.18, delay: 0, options: .beginFromCurrentState) { self.alpha = isShown ? 1 : 0 }
    }

    /// Says louder that something has to be held.
    func insist(on action: PadAction) {
        guard let index = shown.firstIndex(where: { $0.action == action }), row.arrangedSubviews.indices.contains(index) else { return }
        let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
        pulse.preferredFrameRateRange = MidgarFrameRate.motion.range()
        pulse.values = [1, 1.18, 1]
        pulse.duration = 0.3
        row.arrangedSubviews[index].layer.add(pulse, forKey: "insist")
    }

    private static func item(_ hint: PadHint, on kind: PadKind) -> UIView {
        let item = UIStackView()
        item.spacing = 5
        item.alignment = .center
        for press in hint.presses {
            if let with = press.with { item.addArrangedSubview(glyph(with, on: kind)) }
            item.addArrangedSubview(glyph(press.button, on: kind))
        }
        let words = UILabel()
        words.font = .systemFont(ofSize: 13, weight: .semibold)
        words.textColor = Theme.Color.onGlass
        words.text = hint.isHeld ? Localized.text("Hold: %@", hint.words) : hint.words
        item.addArrangedSubview(words)
        return item
    }

    private static func glyph(_ button: PadButton, on kind: PadKind) -> PadGlyphView {
        let view = PadGlyphView(size: 17, color: Theme.Color.onGlass)
        view.show(button, on: kind)
        return view
    }
}
