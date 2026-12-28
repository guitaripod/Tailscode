import TailscodeCore
import UIKit

/// One row of the step list, drawn once for every place that lists steps: the list beside the head
/// and the rows a work line of the account unfolds into are the same pixels, because they are this
/// one view given a row and what the pointer and the cursor are doing.
///
/// The row is drawn rather than assembled: a zone edge, the bracket of calls made together, the
/// zone's glyph, the step's number, what it did in a sentence, its argument cut to the room there
/// is, and the mark of how it stands. A note the agent said is two lines tall and wears the quote
/// glyph in the accent; a thought is one muted line. The cursor row washes in the accent and keeps
/// its zone's edge; a failed row washes in danger and a fixed one does not.
@MainActor
final class BrainStepRowView: UIControl {
    struct Context {
        var previous: NeuralStepList.Row?
        var next: NeuralStepList.Row?
        var isCursor = false
        var isHovered = false
        var query = ""
        var input: ChatInput = .touch
        var total = 0
        /// A phone's compact list: a note is one line like every other row, and the type may grow
        /// with `scale`, Core's text scale, because the row does.
        var compact = false
        /// The row stands on a page of its own: an open one is washed rather than framed.
        var isPage = false
        var scale: CGFloat = 1
    }

    var onClick: ((String, Bool) -> Void)?
    var onHover: ((String?) -> Void)?
    var onMenu: ((NeuralBrowse.MenuItem, String) -> Void)?
    var onCopy: ((String) -> Void)?
    /// The entries the row's menu offers: the list it belongs to decides which of them a turn
    /// waiting on the person or holding failures has room for.
    var menuSections: ((NeuralStepList.Row) -> [NeuralBrowse.MenuSection])?

    private(set) var row: NeuralStepList.Row?
    private var context = Context()

    /// A row nobody is shown keeps no picture of itself, and is drawn again when it is shown: a
    /// list reuses its rows, and one it has put aside held a bitmap as wide as the screen.
    override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            setResting(isHidden)
        }
    }

    /// Lets go of the row's picture, or has it drawn again: for a list that is itself hidden.
    func setResting(_ resting: Bool) {
        if resting { layer.contents = nil } else { setNeedsDisplay() }
    }
    private let copyButton = UIButton(type: .system)
    private var pointerInside = false
    private var copiedUntil: CFTimeInterval = 0
    private let menuDelegate = RowMenuDelegate()

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (view: BrainStepRowView, _) in view.traitsChanged() }
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        addTarget(self, action: #selector(touchUp(_:event:)), for: .touchUpInside)
        addInteraction(UIContextMenuInteraction(delegate: menuDelegate))
        menuDelegate.row = self
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:)))
        addGestureRecognizer(hover)
        copyButton.isHidden = true
        copyButton.addAction(
            UIAction { [weak self] _ in
                guard let self, let row = self.row else { return }
                self.onCopy?(row.id)
                self.flashCopied()
            }, for: .touchUpInside)
        addSubview(copyButton)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(row new: NeuralStepList.Row, context newContext: Context) {
        let changed = row != new || context.isCursor != newContext.isCursor
            || context.isHovered != newContext.isHovered || context.query != newContext.query
            || context.previous?.group != newContext.previous?.group
            || context.next?.group != newContext.next?.group || context.compact != newContext.compact
            || context.scale != newContext.scale
        row = new
        context = newContext
        accessibilityLabel = spoken(new)
        accessibilityTraits = newContext.isCursor ? [.button, .selected] : .button
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: NeuralReading.copyLabel) { [weak self] _ in
                guard let self, let row = self.row else { return false }
                self.onCopy?(row.id)
                return true
            }
        ]
        if changed { setNeedsDisplay() }
    }

    private func spoken(_ row: NeuralStepList.Row) -> String {
        var parts = [Localized.text("%1$lld, %2$@", row.number, row.title)]
        let said = row.printed.isEmpty ? row.argument : row.printed
        if !said.isEmpty { parts.append(said) }
        if let word = row.markWord { parts.append(word) }
        return parts.joined(separator: ", ")
    }

    @objc private func touchUp(_ sender: BrainStepRowView, event: UIEvent) {
        guard let row, let touch = event.allTouches?.first else { return }
        Theme.Haptics.selection()
        onClick?(row.id, touch.tapCount >= 2)
    }

    @objc private func hovered(_ gesture: UIHoverGestureRecognizer) {
        guard let row else { return }
        switch gesture.state {
        case .began, .changed:
            guard !pointerInside else { return }
            pointerInside = true
            showCopy(true)
            onHover?(row.id)
        default:
            guard pointerInside else { return }
            pointerInside = false
            showCopy(false)
            onHover?(nil)
        }
    }

    private func showCopy(_ visible: Bool) {
        guard let row else { return }
        copyButton.isHidden = !visible && copiedUntil < CACurrentMediaTime()
        guard visible || copiedUntil > CACurrentMediaTime() else { return }
        var config = UIButton.Configuration.plain()
        config.attributedTitle = AttributedString(
            NSAttributedString(
                string: copiedUntil > CACurrentMediaTime() ? Localized.text("Copied") : NeuralReading.copyLabel,
                attributes: BrainType.attributes(traitCollection, .control, color: Theme.Color.label)))
        config.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 9, bottom: 2, trailing: 9)
        config.background.backgroundColor = Theme.Color.secondaryBackground
        config.background.strokeColor = BrainCanvas.rule
        config.background.strokeWidth = 1
        config.background.cornerRadius = 12
        copyButton.configuration = config
        let size = copyButton.sizeThatFits(CGSize(width: 200, height: 24))
        copyButton.frame = CGRect(
            x: bounds.width - 6 - size.width,
            y: (rowHeight(row) - 24) / 2, width: size.width, height: 24)
    }

    private func flashCopied() {
        copiedUntil = CACurrentMediaTime() + 1
        showCopy(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.showCopy(self.pointerInside)
            }
        }
    }

    private func rowHeight(_ row: NeuralStepList.Row) -> CGFloat {
        CGFloat(row.height(input: context.input))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if pointerInside { showCopy(true) }
    }

    private func traitsChanged() {
        setNeedsDisplay()
    }

    static let titleX: CGFloat = 83
    private static let glyphX: CGFloat = 34
    private static let numberRight: CGFloat = 75

    /// How wide the mark on the right is, for the room the argument has.
    private func markWidth(_ row: NeuralStepList.Row) -> CGFloat {
        guard let mark = markText(row) else { return 0 }
        return ceil(mark.text.size().width) + (mark.symbol == nil ? 0 : 18) + 10
    }

    private func markText(_ row: NeuralStepList.Row) -> (text: NSAttributedString, symbol: String?, tone: UIColor)? {
        let font = BrainFonts.rowStatus(scale: context.scale)
        func make(_ words: String, _ ink: UIColor) -> NSAttributedString {
            NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: ink])
        }
        switch row.verdict {
        case .done: return nil
        case .fixed:
            let number = row.related?.number
            let words = number.map { "\u{2192} \($0)" } ?? Localized.text("fixed")
            return (make(words, Theme.Color.secondaryLabel), BrainCanvas.symbol(for: .fixed), Theme.Color.secondaryLabel)
        case .movedOn:
            return (
                make(Localized.text("moved on"), Theme.Color.secondaryLabel), BrainCanvas.hopSymbol,
                Theme.Color.secondaryLabel
            )
        case .failed:
            return (make(NeuralReading.statusWord(.failed), Theme.Color.danger), "xmark", Theme.Color.danger)
        case .tryingAgain:
            return (
                make(NeuralReading.verdictHitError, Theme.Color.warning),
                BrainCanvas.symbol(for: .tryingAgain), Theme.Color.warning
            )
        case .running:
            return (make(NeuralReading.statusWord(.running), Theme.Color.secondaryLabel), "circle.fill", Theme.Color.accent)
        case .waiting:
            return (make(NeuralReading.statusWord(row.status), Theme.Color.secondaryLabel), "pause.fill", Theme.Color.warning)
        case .stalled:
            return (make(NeuralReading.verdictStuck, Theme.Color.secondaryLabel), BrainCanvas.symbol(for: .stalled), Theme.Color.warning)
        case .stopped:
            return (make(NeuralReading.statusWord(.stopped), Theme.Color.secondaryLabel), "stop.fill", Theme.Color.secondaryLabel)
        }
    }

    override func draw(_ rect: CGRect) {
        guard let row, let cg = UIGraphicsGetCurrentContext() else { return }
        let traits = traitCollection
        func color(_ ink: UIColor) -> UIColor { ink.resolvedColor(with: traits) }
        let height = bounds.height
        let width = bounds.width
        let accent = color(Theme.Color.accent)
        let zoneInk = color(BrainCanvas.zone(row.zone))
        let dim = color(Theme.Color.secondaryLabel)
        let ink = color(Theme.Color.label)

        if row.verdict == .failed {
            cg.setFillColor(color(Theme.Color.danger).withAlphaComponent(0.08).cgColor)
            cg.fill(bounds)
        }
        if context.isCursor {
            cg.setFillColor(accent.withAlphaComponent(0.14).cgColor)
            cg.fill(bounds)
        } else if context.isHovered || pointerInside {
            cg.setFillColor(ink.withAlphaComponent(0.06).cgColor)
            cg.fill(bounds)
        }
        cg.setFillColor(zoneInk.cgColor)
        cg.fill(CGRect(x: 0, y: 0, width: 3, height: height))
        if context.isCursor {
            cg.setFillColor(accent.cgColor)
            cg.fill(CGRect(x: 3, y: 0, width: 2, height: height))
            if !context.isPage {
                cg.setStrokeColor(accent.withAlphaComponent(0.9).cgColor)
                cg.setLineWidth(1)
                cg.stroke(bounds.insetBy(dx: 0.5, dy: 0.5))
            }
        }
        drawBracket(cg, row: row, color: dim)

        let said = row.isSaid && !context.compact
        let singleNote = row.isSaid && context.compact
        let band: CGFloat = said ? (context.input == .touch ? 30 : 28) : height
        let mid = band / 2
        if said {
            drawQuote(cg, at: CGPoint(x: Self.glyphX, y: (context.input == .touch ? 17 : 15)), color: accent)
        } else if singleNote {
            drawQuote(cg, at: CGPoint(x: Self.glyphX, y: mid), color: accent)
        } else {
            drawGlyph(cg, row.zone.shape, at: CGPoint(x: Self.glyphX, y: mid), color: zoneInk)
        }
        let numberFont = BrainFonts.rowNumber(scale: context.scale)
        let number = NSAttributedString(
            string: "\(row.number)", attributes: [.font: numberFont, .foregroundColor: dim])
        let numberSize = number.size()
        number.draw(at: CGPoint(x: Self.numberRight - numberSize.width, y: (band - numberSize.height) / 2))

        let markRoom = markWidth(row)
        let showsCopy = pointerInside || copiedUntil > CACurrentMediaTime()
        let limit = width - (showsCopy ? 74 : markRoom + 4) - 6
        if !showsCopy { drawMark(cg, row: row, right: width - 10, mid: band / 2) }
        if row.kind == .tool {
            let titleFont = BrainFonts.rowTitle(scale: context.scale)
            let title = NSAttributedString(
                string: row.title,
                attributes: [
                    .font: titleFont, .foregroundColor: ink, .paragraphStyle: Self.truncating,
                ])
            let titleRoom = {
                let rest = max(0, limit - Self.titleX)
                if context.isPage { return row.printed.isEmpty && row.argument.isEmpty ? rest : rest * 0.7 }
                if !row.printed.isEmpty {
                    return min(108, max(60, rest * 0.42))
                }
                return row.argument.isEmpty ? rest : min(168, max(60, rest * 0.62))
            }()
            let titleWidth = min(ceil(title.size().width), titleRoom)
            let titleSize = title.size()
            title.draw(
                in: CGRect(
                    x: Self.titleX, y: (height - titleSize.height) / 2, width: titleWidth,
                    height: titleSize.height))
            let argumentX = Self.titleX + titleWidth + 8
            let room = max(0, limit - argumentX)
            let characters = max(0, Int(room / BrainFonts.argumentCharacterWidth(scale: context.scale)))
            let printed = !row.printed.isEmpty
            let shown: String
            if printed {
                shown =
                    row.printed.count > characters && characters > 1
                    ? String(row.printed.prefix(characters - 1)) + "\u{2026}" : row.printed
            } else {
                shown = row.argument(fittingChars: characters)
            }
            let argument = highlighted(
                shown, font: BrainFonts.rowArgument(scale: context.scale),
                ink: printed ? ink.withAlphaComponent(0.86) : dim)
            let argumentSize = argument.size()
            argument.draw(
                in: CGRect(
                    x: argumentX, y: (height - argumentSize.height) / 2, width: room + 2,
                    height: argumentSize.height))
        } else if singleNote {
            let text = highlighted(
                row.lines.joined(separator: " "), font: BrainFonts.rowSaid(scale: context.scale), ink: ink)
            let size = text.size()
            text.draw(
                in: CGRect(
                    x: Self.titleX, y: (height - size.height) / 2, width: max(0, limit - Self.titleX),
                    height: size.height))
        } else if said {
            let text = NSAttributedString(
                string: row.lines.joined(separator: " "),
                attributes: [.font: BrainFonts.rowSaid(scale: context.scale), .foregroundColor: ink])
            text.draw(
                with: CGRect(x: Self.titleX, y: 4, width: max(0, limit - Self.titleX), height: height - 6),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        } else {
            let text = highlighted(row.argument, font: BrainFonts.rowNote(scale: context.scale), ink: dim)
            let size = text.size()
            text.draw(
                in: CGRect(
                    x: Self.titleX, y: (height - size.height) / 2, width: max(0, limit - Self.titleX),
                    height: size.height))
        }
    }

    private func highlighted(_ text: String, font: UIFont, ink: UIColor) -> NSAttributedString {
        let out = NSMutableAttributedString(
            string: text, attributes: [.font: font, .foregroundColor: ink])
        guard !context.query.isEmpty, let range = text.range(of: context.query, options: .caseInsensitive)
        else {
            out.addAttribute(.paragraphStyle, value: Self.truncating, range: NSRange(location: 0, length: out.length))
            return out
        }
        out.addAttribute(
            .backgroundColor,
            value: Theme.Color.warning.resolvedColor(with: traitCollection).withAlphaComponent(0.34),
            range: NSRange(range, in: text))
        out.addAttribute(.paragraphStyle, value: Self.truncating, range: NSRange(location: 0, length: out.length))
        return out
    }

    private static let truncating: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    private func drawGlyph(_ cg: CGContext, _ shape: NeuralShape, at center: CGPoint, color: UIColor) {
        cg.saveGState()
        cg.translateBy(x: center.x, y: center.y)
        cg.addPath(BrainShapes.glyph(shape, radius: 6.2))
        cg.setFillColor(color.withAlphaComponent(0.18).cgColor)
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(1.4)
        cg.setLineJoin(.round)
        cg.drawPath(using: .fillStroke)
        cg.restoreGState()
    }

    private func drawQuote(_ cg: CGContext, at center: CGPoint, color: UIColor) {
        cg.saveGState()
        cg.setFillColor(color.cgColor)
        cg.setStrokeColor(color.cgColor)
        cg.setLineCap(.round)
        for offset in [-4.2, 3.2] as [CGFloat] {
            let x = center.x + offset
            cg.fillEllipse(in: CGRect(x: x - 2.6, y: center.y + 2.2 - 2.6, width: 5.2, height: 5.2))
            cg.setLineWidth(2.2)
            cg.beginPath()
            cg.move(to: CGPoint(x: x + 2.3, y: center.y + 1.6))
            cg.addCurve(
                to: CGPoint(x: x - 0.6, y: center.y - 5.6),
                control1: CGPoint(x: x + 2.9, y: center.y - 2.4),
                control2: CGPoint(x: x + 1.8, y: center.y - 4.4))
            cg.strokePath()
        }
        cg.restoreGState()
    }

    private func drawBracket(_ cg: CGContext, row: NeuralStepList.Row, color: UIColor) {
        guard row.bracket != .none else { return }
        let joinsAbove = context.previous.map { $0.group == row.group && $0.bracket != .none } ?? false
        let joinsBelow = context.next.map { $0.group == row.group && $0.bracket != .none } ?? false
        guard joinsAbove || joinsBelow else { return }
        let mid = bounds.height / 2
        cg.saveGState()
        cg.setStrokeColor(color.withAlphaComponent(0.75).cgColor)
        cg.setLineWidth(1)
        let x: CGFloat = 9.5
        cg.beginPath()
        cg.move(to: CGPoint(x: x, y: joinsAbove ? 0 : mid))
        cg.addLine(to: CGPoint(x: x, y: joinsBelow ? bounds.height : mid))
        cg.move(to: CGPoint(x: x, y: mid))
        cg.addLine(to: CGPoint(x: x + 6, y: mid))
        cg.strokePath()
        cg.restoreGState()
    }

    private func drawMark(_ cg: CGContext, row: NeuralStepList.Row, right: CGFloat, mid: CGFloat) {
        guard let mark = markText(row) else { return }
        let size = mark.text.size()
        let left = right - ceil(size.width)
        mark.text.draw(at: CGPoint(x: left, y: mid - size.height / 2))
        guard let symbol = mark.symbol,
            let image = BrainCanvas.image(symbol, size: symbol == "circle.fill" ? 7 : 10)?
                .withTintColor(mark.tone.resolvedColor(with: traitCollection), renderingMode: .alwaysOriginal)
        else { return }
        image.draw(at: CGPoint(x: left - 5 - image.size.width, y: mid - image.size.height / 2))
    }
}

/// The menu a long press on a row opens: the entries Core's reducer offers for it, drawn in the
/// groups it names so copying, answering, filtering and finding stand apart.
@MainActor
final class RowMenuDelegate: NSObject, UIContextMenuInteractionDelegate {
    weak var row: BrainStepRowView?

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let row, let step = row.row else { return nil }
        return UIContextMenuConfiguration.offering(identifier: nil, previewProvider: nil) { [weak row] _ in
            guard let row, let sections = row.menuSections?(step) else { return nil }
            return UIMenu(children: sections.map { self.group($0, row: row, step: step) })
        }
    }

    private func group(
        _ section: NeuralBrowse.MenuSection, row: BrainStepRowView, step: NeuralStepList.Row
    ) -> UIMenu {
        UIMenu(
            title: NeuralBrowse.title(of: section.group), options: .displayInline,
            children: section.items.map { item in
                UIAction(title: NeuralBrowse.title(of: item), image: Self.icon(item)) { _ in
                    row.onMenu?(item, step.id)
                }
            })
    }

    private static func icon(_ item: NeuralBrowse.MenuItem) -> UIImage? {
        switch item {
        case .copySubject: return UIImage(systemName: "terminal")
        case .copyOutput: return UIImage(systemName: "doc.on.doc")
        case .copyMarkdown: return UIImage(systemName: "doc.richtext")
        case .reply: return UIImage(systemName: "arrowshape.turn.up.left")
        case .showOnlyThisZone: return UIImage(systemName: "line.3.horizontal.decrease")
        case .failedOnly: return UIImage(systemName: "exclamationmark.triangle")
        case .goToRelated: return UIImage(systemName: "arrow.turn.down.right")
        case .goToAsk: return UIImage(systemName: "hand.raised")
        case .showInRows: return UIImage(systemName: "list.bullet")
        }
    }
}
