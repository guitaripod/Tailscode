import AppKit
import CodingAgentKit
import TailscodeCore

/// What is held, and the verbs that act on all of it.
///
/// It appears only while chats are marked, and every word on it comes from `BulkChatCopy` so this
/// Mac names a count exactly the way the phone and the Linux desktop do. Content rather than
/// chrome: the sidebar is already the system's own glass and glass never stacks on glass, so this
/// is a tinted strip inside the list, never a second material floating over it.
@MainActor
final class SidebarBulkBar: NSView {
    var onAction: ((BulkChatAction) -> Void)?
    var onClear: (() -> Void)?
    var onSplit: ((SplitArrangement) -> Void)?

    private let badge = NSTextField(labelWithString: "")
    private let grid = FillingStack()
    private let splitHeader = NSTextField(labelWithString: "")
    private let splitRow = FillingStack()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = MacTheme.Radius.control
        applyWash()

        badge.textColor = MacTheme.Color.accent
        badge.lineBreakMode = .byTruncatingTail
        badge.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let clear = NSButton(title: "", target: self, action: #selector(clearMarks))
        clear.image = NSImage(
            systemSymbolName: "xmark.circle.fill",
            accessibilityDescription: Localized.text("Clear the marks"))
        clear.isBordered = false
        clear.bezelStyle = .accessoryBar
        clear.contentTintColor = MacTheme.Color.secondaryLabel
        clear.toolTip = Localized.text("Clear the marks")
        clear.setAccessibilityLabel(Localized.text("Clear the marks"))
        clear.answers(to: "escape")
        clear.setContentHuggingPriority(.required, for: .horizontal)
        clear.setContentCompressionResistancePriority(.required, for: .horizontal)

        grid.spacing = 2
        splitHeader.textColor = MacTheme.Color.secondaryLabel
        splitRow.spacing = 2

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let top = NSStackView(views: [badge, spacer, clear])
        top.orientation = .horizontal
        top.spacing = MacTheme.Spacing.xs
        top.alignment = .centerY

        let column = FillingStack(views: [top, grid, splitHeader, splitRow])
        column.spacing = MacTheme.Spacing.xs
        column.setCustomSpacing(MacTheme.Spacing.s, after: grid)
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MacTheme.Spacing.s),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -MacTheme.Spacing.s),
            column.topAnchor.constraint(equalTo: topAnchor, constant: MacTheme.Spacing.xs),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -MacTheme.Spacing.xs),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The wash is a `CGColor`, which keeps the appearance it was resolved in — so it is written
    /// again wherever the light behind it could have changed, rather than once at construction.
    private func applyWash() {
        layer?.backgroundColor = MacTheme.Color.accent.withAlphaComponent(0.12).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyWash()
    }

    /// The verbs stand in two even columns, each one a glyph beside its word read from the left,
    /// so a larger type size makes the rows taller instead of pushing a word away from its glyph.
    /// The destructive verb goes last, where a hand reaching for the common ones never lands.
    func render(count: Int, actions: [BulkChatAction]) {
        applyWash()
        badge.font = MacTheme.Ramp.font(.panelLabel)
        badge.stringValue = "\(count) " + Localized.text("selected")
        badge.setAccessibilityLabel(badge.stringValue)
        splitHeader.font = MacTheme.Ramp.font(.panelFootnote)
        for stack in [grid, splitRow] {
            for view in stack.arrangedSubviews {
                stack.removeArrangedSubview(view)
                view.removeFromSuperview()
            }
        }
        let ordered = actions.filter { !$0.isDestructive } + actions.filter(\.isDestructive)
        let buttons = ordered.map { button($0, count: count) }
        for start in stride(from: 0, to: buttons.count, by: 2) {
            let pair = Array(buttons[start..<min(start + 2, buttons.count)])
            let row = NSStackView(views: pair.count == 2 ? pair : pair + [NSView()])
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = MacTheme.Spacing.xs
            grid.addArrangedSubview(row)
        }
        let arrangements = SplitEven.offers(count: count)
        splitHeader.isHidden = arrangements.isEmpty
        splitRow.isHidden = arrangements.isEmpty
        splitHeader.stringValue = SplitEven.header(count: count)
        let splits = arrangements.map { splitButton($0, count: count) }
        for start in stride(from: 0, to: splits.count, by: 2) {
            let pair = Array(splits[start..<min(start + 2, splits.count)])
            let row = NSStackView(views: pair.count == 2 ? pair : pair + [NSView()])
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = MacTheme.Spacing.xs
            splitRow.addArrangedSubview(row)
        }
    }

    private func splitButton(_ arrangement: SplitArrangement, count: Int) -> NSButton {
        let button = NSButton(
            title: " " + arrangement.title, target: self, action: #selector(splitPicked))
        button.isBordered = false
        button.bezelStyle = .accessoryBar
        button.font = MacTheme.Ramp.font(.panelFootnote)
        button.contentTintColor = MacTheme.Color.accent
        button.image = NSImage(
            systemSymbolName: arrangement.symbolName,
            accessibilityDescription: arrangement.title)
        button.imagePosition = .imageLeading
        button.alignment = .left
        button.lineBreakMode = .byTruncatingTail
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.toolTip = arrangement.caption(count: count)
        button.setAccessibilityLabel(arrangement.accessibleLabel(count: count))
        button.identifier = NSUserInterfaceItemIdentifier("split." + arrangement.rawValue)
        return button
    }

    @objc private func splitPicked(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue.split(separator: ".").last,
            let arrangement = SplitArrangement(rawValue: String(raw))
        else { return }
        onSplit?(arrangement)
    }

    private func button(_ action: BulkChatAction, count: Int) -> NSButton {
        let title = BulkChatCopy.button(action, count: count)
        let button = NSButton(title: " " + title, target: self, action: #selector(verbPicked))
        button.image = NSImage(
            systemSymbolName: action.nudge?.symbol ?? Self.symbol(action),
            accessibilityDescription: nil)
        button.imagePosition = .imageLeading
        button.alignment = .left
        button.isBordered = false
        button.bezelStyle = .accessoryBar
        button.font = MacTheme.Ramp.font(.panelFootnote)
        button.contentTintColor =
            action.isDestructive ? MacTheme.Color.danger : MacTheme.Color.accent
        button.lineBreakMode = .byTruncatingTail
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.toolTip = action.nudge?.hint ?? title
        button.identifier = NSUserInterfaceItemIdentifier(action.rawValue)
        button.wears(action.shortcut)
        return button
    }

    private static func symbol(_ action: BulkChatAction) -> String {
        switch action {
        case .delete: return "trash"
        case .archive: return "archivebox"
        case .unarchive: return "tray.and.arrow.up"
        case .save: return "bookmark"
        case .unsave: return "bookmark.slash"
        case .markRead: return "envelope.open"
        case .markUnread: return "envelope.badge"
        case .resume: return "play"
        case .status: return "questionmark.bubble"
        }
    }

    @objc private func verbPicked(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let action = BulkChatAction(rawValue: raw)
        else { return }
        onAction?(action)
    }

    @objc private func clearMarks() {
        onClear?()
    }
}
