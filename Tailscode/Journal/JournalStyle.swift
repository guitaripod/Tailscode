import TailscodeCore
import TailscodeMetal
import UIKit

/// What the Journal is set in: a newspaper's face for what is read, the app's own for what is
/// counted.
@MainActor
enum JournalStyle {
    static let cardRadius: CGFloat = 20
    static let tileSide: CGFloat = 34

    private static func serif(_ size: CGFloat, _ weight: UIFont.Weight, _ style: UIFont.TextStyle, most: CGFloat) -> UIFont {
        let plain = UIFont.systemFont(ofSize: size, weight: weight)
        let face = plain.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? plain
        return UIFontMetrics(forTextStyle: style).scaledFont(for: face, maximumPointSize: most)
    }

    static func headline(_ traits: UITraitCollection) -> InkStyle {
        let isWide = traits.horizontalSizeClass == .regular
        return ink(serif(isWide ? 40 : 32, .bold, .largeTitle, most: isWide ? 64 : 48), Theme.Color.label, traits, leading: 0.98, tracking: -0.35)
    }

    static func lede(_ traits: UITraitCollection) -> InkStyle {
        ink(serif(18.5, .regular, .body, most: 32), soft, traits, leading: 1.08)
    }

    /// Between what is read first and what is only noted.
    private static let soft = UIColor { Theme.Color.label.resolvedColor(with: $0).withAlphaComponent($0.accessibilityContrast == .high ? 0.9 : 0.74) }

    static func line(_ traits: UITraitCollection) -> InkStyle {
        ink(Theme.Ramp.font(.rowTitle), Theme.Color.label, traits)
    }

    static func figure(_ size: CGFloat = 26) -> UIFont {
        let plain = UIFont.systemFont(ofSize: size, weight: .bold)
        let face = plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? plain
        return UIFontMetrics(forTextStyle: .title2).scaledFont(for: face, maximumPointSize: size * 1.55).monospacedDigits()
    }

    static func weekday() -> UIFont {
        UIFontMetrics(forTextStyle: .caption2).scaledFont(for: .systemFont(ofSize: 11, weight: .semibold), maximumPointSize: 18)
    }

    static func small(_ weight: UIFont.Weight = .regular) -> UIFont {
        UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 13.5, weight: weight)).monospacedDigits()
    }

    static func tiny(_ weight: UIFont.Weight = .regular) -> UIFont {
        UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: 12, weight: weight)).monospacedDigits()
    }

    static func chapter() -> UIFont { serif(23, .bold, .title2, most: 38) }

    private static func ink(
        _ font: UIFont, _ color: UIColor, _ traits: UITraitCollection, leading: CGFloat = 1, tracking: CGFloat = 0
    ) -> InkStyle {
        InkStyle(
            font: font as CTFont, ink: color.resolvedColor(with: traits).cgColor,
            dim: Theme.Color.secondaryLabel.resolvedColor(with: traits).withAlphaComponent(0.34).cgColor, leading: leading,
            tracking: tracking)
    }

    static func tint(_ kind: JournalKind) -> UIColor {
        switch kind {
        case .feature: .systemPurple
        case .repair: .systemOrange
        case .design: .systemPink
        case .speed: .systemYellow
        case .writing: .systemTeal
        case .release: .systemGreen
        case .upkeep: .systemMint
        case .research: .systemBlue
        }
    }

    /// The colours of the lights over the lake, for a mark that says who wrote.
    static let lights: [UIColor] = [0x3FD9C4, 0x4A9DFF, 0x8F6BFF, 0xFF5FA8, 0xFF9A55].map {
        UIColor(red: CGFloat(($0 >> 16) & 255) / 255, green: CGFloat(($0 >> 8) & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1)
    }

    static func card() -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.Color.groupedSurface
        card.layer.cornerRadius = cardRadius
        card.layer.cornerCurve = .continuous
        return card
    }

    static func label(_ font: UIFont, _ color: UIColor, lines: Int = 0) -> UILabel {
        let label = UILabel()
        label.font = font
        label.textColor = color
        label.numberOfLines = lines
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    /// The line that opens the rest of a list, or closes it.
    static func more(_ title: String, _ act: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.title = title
        config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 14, bottom: 13, trailing: 14)
        config.baseForegroundColor = Theme.Color.accent
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = small(.medium)
            return outgoing
        }
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in act() })
        button.contentHorizontalAlignment = .leading
        return button
    }

    static func button(_ title: String, symbol: String, prominent: Bool = false, _ act: @escaping () -> Void) -> UIButton {
        var config = Theme.Glass.buttonConfiguration(prominent: prominent)
        config.title = title
        config.image = UIImage(systemName: symbol)
        config.imagePadding = 7
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(scale: .medium)
        return UIButton(configuration: config, primaryAction: UIAction { _ in act() })
    }
}

extension InkView.Words {
    /// The page's words as ink shows them.
    init(_ words: JournalBoard.Words, lines: Int) {
        switch words {
        case .awaited: self = .awaited(lines: lines)
        case .writing(let text): self = .writing(text)
        case .settled(let text): self = .settled(text)
        case .standIn(let text): self = .standIn(text)
        }
    }
}

/// Rows of chips that break where the width ends.
final class JournalFlow: UIView {
    private var chips: [UIView] = []
    private var laidWidth: CGFloat = 0
    private var tall: CGFloat = 0
    private let gap: CGFloat = 8

    func set(_ views: [UIView]) {
        chips.forEach { $0.removeFromSuperview() }
        chips = views
        views.forEach(addSubview)
        laidWidth = 0
        setNeedsLayout()
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: tall) }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.width != laidWidth else { return }
        laidWidth = bounds.width
        var at = CGPoint.zero
        var row: CGFloat = 0
        for chip in chips {
            var size = chip.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
            size.width = min(size.width, bounds.width)
            if at.x > 0, at.x + size.width > bounds.width {
                at = CGPoint(x: 0, y: at.y + row + gap)
                row = 0
            }
            chip.bounds = CGRect(origin: .zero, size: size)
            let x = effectiveUserInterfaceLayoutDirection == .rightToLeft ? bounds.width - at.x - size.width : at.x
            chip.center = CGPoint(x: x + size.width / 2, y: at.y + size.height / 2)
            at.x += size.width + gap
            row = max(row, size.height)
        }
        let next = chips.isEmpty ? 0 : at.y + row
        if next != tall {
            tall = next
            invalidateIntrinsicContentSize()
        }
    }
}
