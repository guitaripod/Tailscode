import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore

/// The sheet a person with a server of opencode's or Oh My Pi's own meets on the first launch
/// after the app moved to one server on each machine: what changed, every machine with where its
/// move has got to, and one press for everything the app can carry out itself. It hangs on the
/// main window until it is answered, and draws Core's `MovingDay` and nothing of its own.
@MainActor
final class MovingDaySheet: NSObject {
    private static var open: MovingDaySheet?

    /// Hangs the sheet on the main window when it is owed, the window is on screen and nothing
    /// else hangs on it. `TAILSCODE_MOVING_DAY_FIXTURE=<name>` in a debug build stands it on one
    /// of `MovingDayFixtures` first.
    static func presentIfDue(on parent: NSWindow?) {
        #if DEBUG
            if let day = ProcessInfo.processInfo.environment["TAILSCODE_MOVING_DAY_FIXTURE"]
                .flatMap(MovingDayFixtures.day)
            {
                MovingDayDesk.shared.stand(on: day)
            }
        #endif
        guard open == nil, let parent, parent.isVisible, parent.attachedSheet == nil,
            MovingDayDesk.shared.isDue(servers: ServerDirectory.shared.moveServers)
        else { return }
        let sheet = MovingDaySheet()
        open = sheet
        sheet.parent = parent
        sheet.render(MovingDayDesk.shared.day(servers: ServerDirectory.shared.moveServers))
        MidgarLog.info("moving day shown", category: .lifecycle)
        parent.beginSheet(sheet.window)
    }

    /// The board changed: the sheet on screen draws it.
    static func refresh() {
        guard let open else { return }
        open.render(MovingDayDesk.shared.day(servers: ServerDirectory.shared.moveServers))
    }

    /// One face of the day drawn into a sheet nobody sees, for a check or a picture.
    static func staged(_ day: MovingDay) -> MovingDaySheet {
        let sheet = MovingDaySheet()
        sheet.render(day)
        return sheet
    }

    private let window: FloatingWindow
    private let column = FillingStack(topDown: true)
    private let rows = FillingStack(topDown: true)
    private let primaryButton = RowKit.ActionButton(title: "") {}
    private let secondaryButton = RowKit.ActionButton(title: "") {}
    private let busy = NSProgressIndicator()
    private let working = RowKit.label(
        "", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
    private weak var parent: NSWindow?
    private var shown: MovingDay?

    private static let escape = "\u{1b}"

    private override init() {
        window = FloatingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 640),
            styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        column.spacing = MacTheme.Spacing.l
        column.edgeInsets = NSEdgeInsets(top: 26, left: 28, bottom: 18, right: 28)
        rows.spacing = MacTheme.Spacing.s
        window.contentView = shell()
    }

    /// The scrolling column over the answers, which are pinned under it: a day with many
    /// machines scrolls its rows and never its way on.
    private func shell() -> NSView {
        let scroll = MacDialogs.scrollColumn(holding: column)
        let rule = RowKit.hairline()
        busy.style = .spinning
        busy.controlSize = .small
        busy.isIndeterminate = true
        busy.isDisplayedWhenStopped = false
        primaryButton.keyEquivalent = "\r"
        primaryButton.setAccessibilityIdentifier("movingday.primary")
        primaryButton.setAction { [weak self] in
            guard let self, let primary = self.shown?.primary else { return }
            self.answer(primary.answer)
        }
        secondaryButton.keyEquivalent = Self.escape
        secondaryButton.setAction { [weak self] in
            guard let self, let secondary = self.shown?.secondary else { return }
            self.answer(secondary.answer)
        }
        let actions = NSStackView(views: [busy, working, RowKit.spacer(), secondaryButton, primaryButton])
        actions.orientation = .horizontal
        actions.spacing = MacTheme.Spacing.s
        let shell = NSView()
        for part in [scroll, rule, actions] {
            part.translatesAutoresizingMaskIntoConstraints = false
            shell.addSubview(part)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: shell.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: shell.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: shell.trailingAnchor),
            rule.topAnchor.constraint(equalTo: scroll.bottomAnchor),
            rule.leadingAnchor.constraint(equalTo: shell.leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: shell.trailingAnchor),
            actions.topAnchor.constraint(equalTo: rule.bottomAnchor, constant: 14),
            actions.leadingAnchor.constraint(equalTo: shell.leadingAnchor, constant: 28),
            actions.trailingAnchor.constraint(equalTo: shell.trailingAnchor, constant: -28),
            actions.bottomAnchor.constraint(equalTo: shell.bottomAnchor, constant: -16),
            actions.heightAnchor.constraint(greaterThanOrEqualToConstant: 30),
        ])
        return shell
    }

    /// The sheet is as tall as what it says, between a floor that holds the three points and a
    /// ceiling a laptop screen holds.
    private func fit() {
        column.layoutSubtreeIfNeeded()
        let wanted = column.fittingSize.height + 62
        window.setContentSize(NSSize(width: 600, height: min(max(wanted, 420), 720)))
    }

    var drawnTexts: [String] { Self.texts(in: window.contentView) }

    var buttonTitles: [String] {
        Self.buttons(in: window.contentView).filter { !$0.isHidden }.map(\.title)
    }

    /// The button Return presses, when there is one on screen, and whether it can be pressed.
    var returnButton: (title: String, isEnabled: Bool)? {
        guard !primaryButton.isHidden, primaryButton.keyEquivalent == "\r" else { return nil }
        return (primaryButton.title, primaryButton.isEnabled)
    }

    var escapeButton: String? {
        secondaryButton.isHidden || secondaryButton.keyEquivalent != Self.escape ? nil : secondaryButton.title
    }

    var isSpinning: Bool { !busy.isHidden }

    /// The sheet as it stands, as PNG bytes, whether or not it is on a screen.
    var png: Data? {
        guard let content = window.contentView else { return nil }
        content.layoutSubtreeIfNeeded()
        return MacShot.png(of: content, over: window.backgroundColor)
    }

    private func render(_ day: MovingDay) {
        guard day != shown else { return }
        shown = day
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let emblem = emblem(done: day.isDone)
        let title = centered(day.title, role: .headline, color: MacTheme.Color.label)
        let lead = centered(day.lead, role: .panelDetail, color: MacTheme.Color.secondaryLabel)
        let marks = FirstRunAgentMarks(marks: FirstRunPlan.agentMarks, centered: true)
        [emblem, title, lead, marks].forEach(column.addArrangedSubview)
        column.setCustomSpacing(MacTheme.Spacing.s, after: emblem)
        column.setCustomSpacing(MacTheme.Spacing.s, after: title)

        let points = FillingStack(topDown: true)
        points.spacing = MacTheme.Spacing.m
        day.points.map(point).forEach(points.addArrangedSubview)
        column.addArrangedSubview(points)

        day.rows.map(card).forEach(rows.addArrangedSubview)
        column.addArrangedSubview(rows)
        if let footnote = day.footnote {
            column.addArrangedSubview(
                RowKit.wrapping(
                    footnote, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel))
        }
        answers(day)
        fit()
    }

    private func emblem(done: Bool) -> NSView {
        let image = NSImageView()
        image.image = NSImage(
            systemSymbolName: done ? "checkmark.circle.fill" : "arrow.triangle.merge",
            accessibilityDescription: nil)?
            .withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 30 * MacTheme.UIScale.factor, weight: .light))
        image.contentTintColor = MacTheme.Color.accent
        image.setAccessibilityElement(false)
        return image
    }

    private func centered(_ text: String, role: TypeRole, color: NSColor) -> NSTextField {
        let label = RowKit.wrapping(text, font: MacTheme.Ramp.font(role), color: color)
        label.alignment = .center
        label.isSelectable = false
        return label
    }

    private func point(_ point: MovingDay.Point) -> NSView {
        let glyph = NSImageView()
        glyph.image = NSImage(systemSymbolName: point.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 15 * MacTheme.UIScale.factor, weight: .medium))
        glyph.contentTintColor = MacTheme.Color.accent
        glyph.translatesAutoresizingMaskIntoConstraints = false
        glyph.widthAnchor.constraint(equalToConstant: 26 * MacTheme.UIScale.factor).isActive = true
        glyph.setAccessibilityElement(false)
        let words = FillingStack(topDown: true)
        words.spacing = 1
        words.addArrangedSubview(
            RowKit.wrapping(point.title, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label))
        words.addArrangedSubview(
            RowKit.wrapping(
                point.detail, font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.secondaryLabel))
        let line = NSStackView(views: [glyph, words])
        line.orientation = .horizontal
        line.alignment = .top
        line.spacing = MacTheme.Spacing.s
        line.translatesAutoresizingMaskIntoConstraints = false
        return line
    }

    private func card(_ row: MovingDay.Row) -> NSView {
        let card = RowKit.card(symbol: row.symbol, title: row.title, detail: row.line, tint: tint(row.state))
        if let command = row.command { card.addArrangedSubview(FirstRunBlocks.commandLine(command)) }
        if !row.actions.isEmpty {
            card.addArrangedSubview(
                FirstRunBlocks.buttonRow(
                    row.actions.map { action in
                        RowKit.ActionButton(title: action.title) { [weak self] in self?.act(action, on: row) }
                    }))
        }
        return card
    }

    private func tint(_ state: MovingDay.State) -> NSColor {
        switch state {
        case .moved: return MacTheme.Color.success
        case .ready, .manual: return MacTheme.Color.accent
        case .failed: return MacTheme.Color.warning
        case .looking, .running, .waiting: return MacTheme.Color.secondaryLabel
        }
    }

    private func answers(_ day: MovingDay) {
        let moving = day.working != nil || day.rows.contains(where: \.isBusy)
        busy.isHidden = !moving
        if moving { busy.startAnimation(nil) } else { busy.stopAnimation(nil) }
        working.stringValue = day.working ?? ""
        working.isHidden = day.working == nil
        primaryButton.title = day.primary?.title ?? ""
        primaryButton.isHidden = day.primary == nil
        secondaryButton.title = day.secondary?.title ?? ""
        secondaryButton.isHidden = day.secondary == nil
    }

    private func answer(_ answer: MovingDay.Answer) {
        MidgarLog.info("moving day answered: \(answer)", category: .lifecycle)
        guard MovingDayDesk.shared.press(answer) else { return }
        parent?.endSheet(window)
        window.orderOut(nil)
        Self.open = nil
    }

    private func act(_ action: MovingDay.RowAction, on row: MovingDay.Row) {
        switch action.act {
        case .take:
            MovingDayDesk.shared.take(row)
        case .copyCommand:
            guard let command = row.command else { return }
            RowKit.copyToClipboard(command)
        case .pasteLink:
            guard let text = NSPasteboard.general.string(forType: .string) else { return }
            FirstRunWindow.receive(link: text)
        }
    }

    private static func texts(in view: NSView?) -> [String] {
        guard let view, !view.isHidden else { return [] }
        var found: [String] = []
        if let field = view as? NSTextField, !field.stringValue.isEmpty { found.append(field.stringValue) }
        if let button = view as? NSButton, !button.title.isEmpty { found.append(button.title) }
        for child in view.subviews { found += texts(in: child) }
        return found
    }

    private static func buttons(in view: NSView?) -> [NSButton] {
        guard let view, !view.isHidden else { return [] }
        return (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons)
    }
}

extension ServerDirectory {
    /// Every saved server as the move to one server reads it.
    var moveServers: [BridgeMoveEnvironment.Server] {
        savedProfiles.map { BridgeMoveEnvironment.Server(profile: $0, resting: isResting($0.id)) }
    }
}
