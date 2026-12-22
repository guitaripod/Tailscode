import AppKit
import TailscodeCore

/// What the welcome says about how the app looks: the two themes that are places as previews a
/// press apart, why these two in a sentence, and that every other theme is in Settings.
@MainActor
final class WelcomeLookRow: NSView {
    private static let cardWidth: CGFloat = 200
    private var cards: [WelcomeLookCard] = []

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let look = ThemeSelection.welcomeLook
        cards = look.choices.map { choice in
            WelcomeLookCard(choice: choice, width: Self.cardWidth) { [weak self] in
                self?.choose(choice.id)
            }
        }
        let pair = NSStackView(views: cards)
        pair.orientation = .horizontal
        pair.alignment = .top
        pair.spacing = MacTheme.Spacing.l
        let caption = RowKit.wrapping(
            look.caption, font: MacTheme.Ramp.font(.panelFootnote),
            color: MacTheme.Color.secondaryLabel)
        caption.alignment = .center
        caption.isSelectable = false
        caption.preferredMaxLayoutWidth = 420
        let column = NSStackView(views: [pair, caption])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = MacTheme.Spacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel(look.title)
        setAccessibilityChildren(cards)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The repaint a choice asks for draws the welcome again, this row with it.
    private func choose(_ id: String) {
        guard ThemeSelection.themeID != id else { return }
        ThemeSelection.setThemeID(id)
        MacTheme.Chrome.apply()
    }

    /// The titles on the row in order, for a check that has no eyes.
    var choiceTitles: [String] { cards.map(\.choice.title) }
}

/// One theme as a press: the preview in that theme's own colours, its name under it, and a ring
/// and a check on the one being worn. It takes its place in the key loop and answers Space and
/// Return, as every other way on from the welcome does.
@MainActor
final class WelcomeLookCard: NSView {
    let choice: WelcomeLook.Choice
    private let action: () -> Void

    init(choice: WelcomeLook.Choice, width: CGFloat, action: @escaping () -> Void) {
        self.choice = choice
        self.action = action
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let surface = PressSurface(
            content: Self.content(choice, width: width),
            outset: NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6), radius: MacTheme.Radius.card)
        surface.onPress = action
        addSubview(surface)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(choice.title)
        setAccessibilityHelp(choice.theme.blurb)
        setAccessibilityValue(choice.isChosen ? 1 : 0)
        setAccessibilityIdentifier("welcome.look.\(choice.id)")
        toolTip = choice.theme.blurb
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func content(_ choice: WelcomeLook.Choice, width: CGFloat) -> NSView {
        let preview = ThemePreviewView(theme: choice.theme)
        preview.isChosen = choice.isChosen
        let check = NSImageView()
        check.image = NSImage(
            systemSymbolName: choice.isChosen ? "checkmark.circle.fill" : "circle",
            accessibilityDescription: nil)?
            .withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 12 * MacTheme.UIScale.factor, weight: .medium))
        check.contentTintColor =
            choice.isChosen ? MacTheme.Color.accent : MacTheme.Color.tertiaryLabel
        check.setAccessibilityElement(false)
        let name = RowKit.label(
            choice.title, font: MacTheme.Ramp.font(.panelLabel),
            color: choice.isChosen ? MacTheme.Color.label : MacTheme.Color.secondaryLabel)
        let line = NSStackView(views: [check, name])
        line.orientation = .horizontal
        line.spacing = MacTheme.Spacing.xs
        let column = NSStackView(views: [preview, line])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = MacTheme.Spacing.s
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalToConstant: width),
            preview.heightAnchor.constraint(
                equalTo: preview.widthAnchor, multiplier: ThemePreview.height / ThemePreview.width),
        ])
        return column
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(
            roundedRect: bounds, xRadius: MacTheme.Radius.control, yRadius: MacTheme.Radius.control
        ).fill()
    }

    /// Reached with Tab in a window too short for the whole welcome, the card comes into view.
    override func becomeFirstResponder() -> Bool {
        scrollToVisible(bounds)
        return super.becomeFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case " ", "\r": action()
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        action()
        return true
    }
}
