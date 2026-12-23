import TailscodeCore
import UIKit

/// One starter idea on an empty stage: a few words that put a whole brief in the box.
struct StudioStarter: Equatable {
    let title: String
    let detail: String
    let symbol: String
}

/// The starters as cards of one size, two to a line, or one to a line for somebody who reads large. Every
/// card is measured and placed by hand: the stage has to know what they take before it decides to show them.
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

    /// How tall the cards are in this much width, with what each brief is good for under its name or without.
    func height(within width: CGFloat, detailed: Bool) -> CGFloat {
        cards.forEach { $0.showsDetail = detailed }
        setNeedsLayout()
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

/// One starter: its mark, its name and what the brief behind it is good for.
private final class StudioStarterCard: UIControl {
    var showsDetail = true {
        didSet { detail.isHidden = !showsDetail }
    }

    private let glass = Theme.Glass.view()
    private let glyph = UIImageView()
    private let title = UILabel()
    private let detail = UILabel()

    private static let margin: CGFloat = 12

    init(_ starter: StudioStarter) {
        super.init(frame: .zero)
        glass.isUserInteractionEnabled = false
        if #available(iOS 26.0, *) {
            glass.cornerConfiguration = .uniformCorners(radius: .fixed(Theme.Radius.card))
        } else {
            glass.layer.cornerRadius = Theme.Radius.card
            glass.layer.cornerCurve = .continuous
            glass.clipsToBounds = true
        }
        glyph.image = UIImage(
            systemName: starter.symbol,
            withConfiguration: UIImage.SymbolConfiguration(font: Theme.Ramp.font(.cardTitle), scale: .medium))
        glyph.tintColor = Theme.Color.accent
        glyph.contentMode = .center
        title.numberOfLines = 0
        title.attributedText = NSAttributedString(
            string: starter.title, attributes: Theme.Ramp.attributes(.rowTitleStrong, color: Theme.Color.label))
        detail.numberOfLines = 0
        detail.attributedText = NSAttributedString(
            string: starter.detail,
            attributes: Theme.Ramp.attributes(.panelFootnote, color: Theme.Color.secondaryLabel))
        [glass, glyph, title, detail].forEach(addSubview)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = starter.title
        accessibilityHint = starter.detail
        sinks(self)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func height(within width: CGFloat) -> CGFloat { rows(within: width).last.map { $0.maxY + Self.margin } ?? 0 }

    /// The mark, the name and, where it is said, what it is good for, one under the other. Every mark has the
    /// same height, however tall its symbol is, so names side by side stand on one line.
    private func rows(within width: CGFloat) -> [CGRect] {
        let room = max(0, width - 2 * Self.margin)
        var top = Self.margin
        return ([glyph, title] + (showsDetail ? [detail] : [])).map { view in
            let size = view.sizeThatFits(CGSize(width: room, height: .greatestFiniteMagnitude))
            let isMark = view === glyph
            let height = isMark ? Theme.Ramp.font(.cardTitle).lineHeight : size.height
            let row = CGRect(x: Self.margin, y: top, width: isMark ? size.width : room, height: ceil(height))
            top = row.maxY + (isMark ? 6 : 2)
            return row
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        let isMirrored = effectiveUserInterfaceLayoutDirection == .rightToLeft
        for (view, row) in zip([glyph, title, detail], rows(within: bounds.width)) {
            view.frame = isMirrored ? row.offsetBy(dx: bounds.width - row.maxX - row.minX, dy: 0) : row
        }
    }

    /// A tap here is the card's alone, as it is a button's, and not the stage's under it as well.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        gesture is UITapGestureRecognizer && gesture.view !== self
            ? false : super.gestureRecognizerShouldBegin(gesture)
    }
}
