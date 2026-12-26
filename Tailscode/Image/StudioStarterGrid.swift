import TailscodeCore
import UIKit

/// One starter idea on an empty stage: a few words that put a whole brief in the box.
struct StudioStarter: Equatable {
    let title: String
    let detail: String
    let symbol: String
}

/// The starters as glass of one size, a mark and a name, two to a line, or one to a line for somebody who reads
/// large. Each is measured and placed by hand: the stage has to know what they take before it decides to show
/// them, because what they take is what the opening over them does not get.
final class StudioStarterGrid: UIView {
    var onPick: ((Int) -> Void)?

    private var starters: [StudioStarter] = []
    private var cards: [StudioStarterCard] = []

    /// The widest the cards are of any use.
    static let maximumWidth: CGFloat = 480
    private static let gap = Theme.Spacing.s

    /// Takes in what is offered now, and builds nothing for what it already shows.
    func show(_ next: [StudioStarter]) {
        guard next != starters else { return }
        starters = next
        build()
    }

    /// Takes in the size somebody reads at.
    func restyle() { build() }

    /// How tall the cards are in this much width.
    func height(within width: CGFloat) -> CGFloat {
        let lines = CGFloat((cards.count + across - 1) / across)
        return lines * cardHeight(within: width) + max(0, lines - 1) * Self.gap
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = CGSize(width: cardWidth(within: bounds.width), height: cardHeight(within: bounds.width))
        let isMirrored = effectiveUserInterfaceLayoutDirection == .rightToLeft
        for (index, card) in cards.enumerated() {
            let column = isMirrored ? across - 1 - index % across : index % across
            card.setFrameKeepingTransform(
                CGRect(
                    x: CGFloat(column) * (size.width + Self.gap),
                    y: CGFloat(index / across) * (size.height + Self.gap), width: size.width,
                    height: size.height))
        }
    }

    private var across: Int { traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 1 : 2 }

    private func cardWidth(within width: CGFloat) -> CGFloat {
        max(0, (width - CGFloat(across - 1) * Self.gap) / CGFloat(across))
    }

    private func cardHeight(within width: CGFloat) -> CGFloat {
        cards.map { $0.height(within: cardWidth(within: width)) }.max() ?? 0
    }

    private func build() {
        cards.forEach { $0.removeFromSuperview() }
        cards = starters.enumerated().map { index, starter in
            let card = StudioStarterCard(starter)
            card.addAction(UIAction { [weak self] _ in self?.onPick?(index) }, for: .touchUpInside)
            addSubview(card)
            return card
        }
        setNeedsLayout()
    }
}

/// One starter: its mark and its name. What the brief behind it is good for is said to a screen reader.
private final class StudioStarterCard: UIControl {
    private let glass = Theme.Glass.view(interactive: true)
    private let glyph = UIImageView()
    private let title = UILabel()

    private static let margin: CGFloat = 13
    /// The column the marks stand in, wider where somebody reads at a larger size.
    private lazy var column = max(22, ceil(glyph.image?.size.width ?? 0))
    private static let gap: CGFloat = 8
    private static let least: CGFloat = 46

    init(_ starter: StudioStarter) {
        super.init(frame: .zero)
        glass.isUserInteractionEnabled = false
        if #available(iOS 26.0, *) {
            glass.cornerConfiguration = .uniformCorners(radius: .fixed(Self.least / 2))
        } else {
            glass.layer.cornerRadius = Self.least / 2
            glass.layer.cornerCurve = .continuous
            glass.clipsToBounds = true
        }
        glyph.image = UIImage(
            systemName: starter.symbol,
            withConfiguration: UIImage.SymbolConfiguration(font: Theme.Ramp.font(.rowTitle), scale: .medium))
        glyph.tintColor = Theme.Color.accent
        glyph.contentMode = .center
        title.numberOfLines = 0
        title.attributedText = NSAttributedString(
            string: starter.title,
            attributes: [
                .font: UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 14, weight: .medium)),
                .foregroundColor: Theme.Color.label,
            ])
        [glass, glyph, title].forEach(addSubview)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = starter.title
        accessibilityHint = starter.detail
        sinks(self)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func height(within width: CGFloat) -> CGFloat {
        max(Self.least, ceil(words(within: width).height) + 2 * 8)
    }

    private func words(within width: CGFloat) -> CGSize {
        title.sizeThatFits(
            CGSize(
                width: max(0, width - 2 * Self.margin - column - Self.gap), height: .greatestFiniteMagnitude))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        let size = words(within: bounds.width)
        let isMirrored = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let mark = CGRect(x: Self.margin, y: 0, width: column, height: bounds.height)
        let line = CGRect(
            x: mark.maxX + Self.gap, y: (bounds.height - size.height) / 2,
            width: max(0, bounds.width - mark.maxX - Self.gap - Self.margin), height: size.height)
        for (view, rect) in [(glyph, mark), (title, line)] as [(UIView, CGRect)] {
            view.frame = isMirrored ? rect.offsetBy(dx: bounds.width - rect.maxX - rect.minX, dy: 0) : rect
        }
    }

    /// A tap here is the card's alone, as it is a button's, and not the stage's under it as well.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        gesture is UITapGestureRecognizer && gesture.view !== self
            ? false : super.gestureRecognizerShouldBegin(gesture)
    }
}
