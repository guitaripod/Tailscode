import TailscodeCore
import UIKit

/// How a telling is drawn wherever it stands: a line of words, a stage's mark, the rail and the
/// rows that hold the place while the first telling is written. A phone's `BrainGistView` and a
/// tablet's `BrainDeskGistView` lay a telling out differently and draw it with these.
@MainActor
enum BrainGistInk {
    /// Draws one line cut at `maxWidth` and answers with the width it used. `traits` carry the
    /// type scale of the open Ironwit it stands in.
    @discardableResult
    static func line(
        _ text: String, _ role: TypeRole, _ color: UIColor, traits: UITraitCollection, x: CGFloat, midY: CGFloat,
        maxWidth: CGFloat = .greatestFiniteMagnitude, rightAligned: Bool = false
    ) -> CGFloat {
        guard maxWidth > 1, !text.isEmpty else { return 0 }
        var attributes = BrainType.attributes(traits, role, color: color)
        let paragraph =
            ((attributes[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle)
            ?? NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        attributes[.paragraphStyle] = paragraph
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        let used = min(ceil(size.width), maxWidth)
        let left = rightAligned ? x - used : x
        string.draw(
            with: CGRect(x: left, y: midY - size.height / 2, width: used + 1, height: ceil(size.height)),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        return used
    }

    static func width(_ text: String, _ role: TypeRole, traits: UITraitCollection) -> CGFloat {
        ceil(NSAttributedString(string: text, attributes: BrainType.attributes(traits, role)).size().width)
    }

    /// A stage that is over wears a tick; the one the turn is in, a dot.
    static func mark(_ mark: NeuralGistPane.Mark, x: CGFloat, midY mid: CGFloat) {
        let box = CGRect(x: x, y: mid - 9, width: 18, height: 18)
        switch mark {
        case .done:
            Theme.Color.info.setFill()
            UIBezierPath(ovalIn: box).fill()
            let tick = UIBezierPath()
            tick.move(to: CGPoint(x: box.minX + 5, y: mid + 0.5))
            tick.addLine(to: CGPoint(x: box.minX + 8, y: mid + 3.5))
            tick.addLine(to: CGPoint(x: box.minX + 13, y: mid - 3))
            tick.lineWidth = 1.8
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            Theme.Color.background.setStroke()
            tick.stroke()
        case .now:
            Theme.Color.accent.withAlphaComponent(0.18).setFill()
            UIBezierPath(ovalIn: box).fill()
            Theme.Color.accent.setFill()
            UIBezierPath(ovalIn: CGRect(x: box.midX - 3.5, y: mid - 3.5, width: 7, height: 7)).fill()
        }
    }

    /// The rail: a stretch a stage, as long as its share of the steps, with a quiet tick where the
    /// turn got past an error and a taller red one where it failed. With a stage open only its
    /// stretch is lit.
    static func rail(_ pane: NeuralGistPane, in rect: CGRect, open: Int? = nil) {
        let thick: CGFloat = 5
        let top = rect.midY - thick / 2
        guard !pane.rows.isEmpty else {
            Theme.Color.secondaryLabel.withAlphaComponent(0.22).setFill()
            UIBezierPath(
                roundedRect: CGRect(x: rect.minX, y: top, width: rect.width, height: thick), cornerRadius: 2.5
            ).fill()
            return
        }
        let gap: CGFloat = 3
        let usable = rect.width - gap * CGFloat(pane.rows.count - 1)
        var x = rect.minX
        for row in pane.rows {
            let length = max(4, usable * CGFloat(row.weight))
            stretchInk(of: row, in: pane, open: open).setFill()
            UIBezierPath(roundedRect: CGRect(x: x, y: top, width: length, height: thick), cornerRadius: 2.5).fill()
            if open == nil || open == row.index {
                for tick in row.ticks {
                    let tall: CGFloat = tick.failed ? 15 : 11
                    (tick.failed ? Theme.Color.danger : Theme.Color.secondaryLabel.withAlphaComponent(0.7)).setFill()
                    UIBezierPath(
                        roundedRect: CGRect(
                            x: x + length * CGFloat(tick.at) - 1, y: rect.midY - tall / 2, width: 2, height: tall),
                        cornerRadius: 1
                    ).fill()
                }
            }
            x += length + gap
        }
    }

    private static func stretchInk(of row: NeuralGistPane.Row, in pane: NeuralGistPane, open: Int?) -> UIColor {
        guard let open else { return row.mark == .now ? Theme.Color.accent : Theme.Color.info.withAlphaComponent(0.6) }
        guard open == row.index else { return Theme.Color.secondaryLabel.withAlphaComponent(0.22) }
        return pane.isModelWritten ? Theme.Color.special : Theme.Color.accent
    }

    /// Where the stages will stand, while the first telling is written.
    static func placeholders(in rects: [CGRect], inset: CGFloat, width: CGFloat) {
        for (index, row) in rects.enumerated() {
            Theme.Color.secondaryLabel.withAlphaComponent(0.16).setFill()
            UIBezierPath(ovalIn: CGRect(x: inset, y: row.midY - 9, width: 18, height: 18)).fill()
            let share: CGFloat = [0.62, 0.48, 0.55][index % 3]
            UIBezierPath(
                roundedRect: CGRect(x: inset + 28, y: row.midY - 6, width: max(100, width * share), height: 12),
                cornerRadius: 6
            ).fill()
        }
    }
}

/// The offer an outline ends with while no model is the person's: set one up, or not now. Its
/// words stand on a line of their own with the presses under them at the right end, because a
/// phone's width beside both presses cut the sentence to its first three words; a pane wide enough
/// for all of it (`isWide`) keeps one line.
@MainActor
final class BrainGistInviteView: UIView {
    private let go = UIButton(type: .system)
    private let later = UIButton(type: .system)
    private let isWide: Bool
    private static let lineHeight: CGFloat = 48

    var fittedHeight: CGFloat { isWide ? Self.lineHeight : Self.stackedHeight }
    static let stackedHeight: CGFloat = 96

    init(isWide: Bool = false) {
        self.isWide = isWide
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = false
        style()
        go.accessibilityHint = YourModelSetupWords.inviteBody
        go.accessibilityLabel = YourModelSetupWords.inviteTitle + ". " + YourModelSetupWords.inviteAction
        go.addAction(
            UIAction { _ in
                Theme.Haptics.tap()
                YourModelSetupViewController.present()
            }, for: .touchUpInside)
        later.addAction(
            UIAction { _ in
                Theme.Haptics.selection()
                NeuralGistInvite.decline()
            }, for: .touchUpInside)
        for button in [go, later] { addSubview(button) }
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitPreferredContentSizeCategory.self,
            BrainTypeScale.self,
        ]) { (view: BrainGistInviteView, _) in
            view.style()
            view.setNeedsLayout()
            view.setNeedsDisplay()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func style() {
        let font = BrainType.font(traitCollection, .control)
        let set = UIConfigurationTextAttributesTransformer {
            var attributes = $0
            attributes.font = font
            return attributes
        }
        var forward = UIButton.Configuration.filled()
        forward.cornerStyle = .capsule
        forward.baseBackgroundColor = Theme.Color.special.withAlphaComponent(0.18)
        forward.baseForegroundColor = Theme.Color.special
        forward.title = YourModelSetupWords.inviteAction
        forward.titleTextAttributesTransformer = set
        go.configuration = forward
        var quiet = UIButton.Configuration.plain()
        quiet.baseForegroundColor = Theme.Color.secondaryLabel
        quiet.title = YourModelSetupWords.inviteDismiss
        quiet.titleTextAttributesTransformer = set
        later.configuration = quiet
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let presses = bounds.height - Self.lineHeight / 2
        let laterSize = later.sizeThatFits(CGSize(width: bounds.width, height: 44))
        let goSize = go.sizeThatFits(CGSize(width: bounds.width, height: 44))
        later.frame = CGRect(
            x: bounds.width - 4 - laterSize.width, y: presses - 22, width: laterSize.width, height: 44)
        go.frame = CGRect(
            x: later.frame.minX - 2 - goSize.width, y: presses - goSize.height / 2, width: goSize.width,
            height: goSize.height)
    }

    override func draw(_ rect: CGRect) {
        let shape = UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 12)
        Theme.Color.special.withAlphaComponent(0.08).setFill()
        shape.fill()
        Theme.Color.special.withAlphaComponent(0.28).setStroke()
        shape.lineWidth = 1
        shape.stroke()
        let mid = isWide ? bounds.midY : Self.lineHeight / 2 + 2
        let x: CGFloat = 12
        let markWidth = BrainGistInk.line(
            NeuralGistWords.mark, .rowTitleStrong, Theme.Color.special, traits: traitCollection, x: x, midY: mid,
            maxWidth: 30)
        let right = isWide ? go.frame.minX - 8 : bounds.width - 12
        BrainGistInk.line(
            YourModelSetupWords.inviteTitle, .rowTitle, Theme.Color.label, traits: traitCollection,
            x: x + markWidth + 8, midY: mid, maxWidth: max(right - x - markWidth - 8, 40))
    }
}
