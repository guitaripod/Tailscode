import AppKit
import TailscodeCore

/// Core's `LocalAnswerCard` drawn: what is missing, the one line to paste, and what happens to the
/// words meanwhile. It has no ground of its own, because it stands on three: the glass over a
/// prompt box, an empty window's card and a sheet.
///
/// Its presses are made again only when they are other presses, so the keyboard stays on Copy while
/// the words around it move.
@MainActor
final class LocalAnswerCardView: FillingStack {
    private let heading = RowKit.wrapping("", font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label)
    private let detail = LocalAnswerCardView.sentence()
    private let presses = FillingStack(topDown: true)
    private let footRow = NSStackView()
    private let spinner = NSProgressIndicator()
    private let foot = LocalAnswerCardView.sentence()
    private(set) var shown: LocalAnswerCard?

    /// - Parameters:
    ///   - width: how wide its sentences run, where the host does not decide that.
    ///   - onClose: puts the card away, where it stands over something.
    init(width: CGFloat = 0, onClose: (() -> Void)? = nil) {
        super.init(topDown: true, stretches: true)
        spacing = MacTheme.Spacing.s
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        heading.isSelectable = false
        if width > 0 { for line in [detail, foot] { line.preferredMaxLayoutWidth = width } }
        presses.spacing = MacTheme.Spacing.s
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityElement(false)
        footRow.orientation = .horizontal
        footRow.alignment = .firstBaseline
        footRow.spacing = MacTheme.Spacing.s
        footRow.translatesAutoresizingMaskIntoConstraints = false
        for part in [spinner, foot, RowKit.spacer()] { footRow.addArrangedSubview(part) }
        for part in [header(onClose), detail, presses, footRow] { addArrangedSubview(part) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(restyle), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ card: LocalAnswerCard) {
        guard card != shown else { return }
        let pressesMoved = card.command != shown?.command || card.buttons != shown?.buttons
        shown = card
        setAccessibilityLabel(card.title)
        heading.stringValue = card.title
        detail.stringValue = card.detail ?? ""
        detail.isHidden = card.detail == nil
        foot.stringValue = card.foot ?? ""
        foot.isHidden = card.foot == nil
        spinner.isHidden = !card.isWaiting
        if card.isWaiting { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        footRow.isHidden = card.foot == nil && !card.isWaiting
        if pressesMoved { drawPresses(card) }
    }

    /// Drawn again as it stands, for a new palette or type size.
    @objc private func restyle() {
        heading.font = MacTheme.Ramp.font(.cardTitle)
        heading.textColor = MacTheme.Color.label
        for line in [detail, foot] {
            line.font = MacTheme.Ramp.font(.cardBody)
            line.textColor = MacTheme.Color.secondaryLabel
        }
        if let shown { drawPresses(shown) }
    }

    private func drawPresses(_ card: LocalAnswerCard) {
        presses.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let command = card.command { presses.addArrangedSubview(FirstRunBlocks.commandLine(command)) }
        let buttons = card.buttons.map(button)
        buttons.first?.bezelColor = MacTheme.Color.accent
        if !buttons.isEmpty { presses.addArrangedSubview(FirstRunBlocks.buttonRow(buttons)) }
        presses.isHidden = presses.arrangedSubviews.isEmpty
    }

    private func header(_ onClose: (() -> Void)?) -> NSView {
        let row = NSStackView(views: [heading, RowKit.spacer()])
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = MacTheme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        guard let onClose else { return row }
        let close = RowKit.ActionButton(title: "", action: onClose)
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: Localized.text("Close"))
        close.isBordered = false
        close.toolTip = Localized.text("Close")
        close.translatesAutoresizingMaskIntoConstraints = false
        close.setContentHuggingPriority(.required, for: .horizontal)
        row.addArrangedSubview(close)
        return row
    }

    private static func sentence() -> NSTextField {
        RowKit.wrapping("", font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.secondaryLabel)
    }

    private func button(_ button: LocalAnswerCard.Button) -> NSButton {
        RowKit.ActionButton(title: button.title) { LocalAnswerDesk.shared.press(button.press) }
    }
}
