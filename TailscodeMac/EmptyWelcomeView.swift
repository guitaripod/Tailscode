import AppKit
import TailscodeCore

/// What the main pane says when the app holds no real server: Core's `EmptyWelcome` drawn as a
/// title, a sentence, the one step standing between this person and a conversation, and the buttons
/// that open the checklist. It is content on the opaque canvas, so it carries no glass, and it
/// invents no sentence: what each button does is the hub's to say, through `onAction`. It is as
/// tall as what it says while the pane has the room, and scrolls in a pane that has not. It is as
/// wide as the pane, so its scroll bar stands at the pane's edge and not beside the words. The air
/// at its two ends is for the emblem, whose glyph is drawn past its own frame and would be cut.
@MainActor
final class EmptyWelcomeView: NSView {
    var onAction: ((EmptyWelcome.Intent) -> Void)?

    private let column = FillingStack(topDown: true, stretches: false)
    private let scroll = NSScrollView()
    private(set) var shown: EmptyWelcome?
    private(set) var look: WelcomeLookRow?
    private(set) var avatars: WelcomeAvatarTable?
    private var answerCard: LocalAnswerCardView?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isHidden = true
        column.spacing = MacTheme.Spacing.m
        column.alignment = .centerX
        column.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.s, left: 0, bottom: MacTheme.Spacing.s, right: 0)
        scroll.contentView = MasterFlippedClip()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.automaticallyAdjustsContentInsets = false
        scroll.verticalScrollElasticity = .none
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let page = NSView()
        page.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(column)
        scroll.documentView = page
        addSubview(scroll)
        let whole = heightAnchor.constraint(equalTo: column.heightAnchor)
        whole.priority = Self.wholePriority
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            page.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            page.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            column.topAnchor.constraint(equalTo: page.topAnchor),
            column.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            column.centerXAnchor.constraint(equalTo: page.centerXAnchor),
            column.widthAnchor.constraint(lessThanOrEqualTo: page.widthAnchor, constant: -MacTheme.Spacing.xl * 2),
            column.widthAnchor.constraint(lessThanOrEqualToConstant: max(460, WelcomeAvatarTable.width)),
            whole,
        ])
        setAccessibilityElement(false)
        NotificationCenter.default.addObserver(
            self, selector: #selector(repaint), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Gives way to the pane's edges and never to a window's size, so a short window scrolls the
    /// welcome instead of being held open by it.
    private static let wholePriority = NSLayoutConstraint.Priority(490)

    /// Stands the welcome in the middle of a pane, held under the title bar and over what floats
    /// at the foot. Every line of it is weaker than a window's size, for the reason above.
    func stand(in pane: NSView, above foot: NSView) -> [NSLayoutConstraint] {
        let middle = centerYAnchor.constraint(equalTo: pane.centerYAnchor)
        middle.priority = .init(480)
        let top = topAnchor.constraint(
            greaterThanOrEqualTo: pane.safeAreaLayoutGuide.topAnchor, constant: MacTheme.Spacing.s)
        let bottom = bottomAnchor.constraint(
            lessThanOrEqualTo: foot.topAnchor, constant: -MacTheme.Spacing.s)
        for edge in [top, bottom] { edge.priority = .init(495) }
        return [
            middle, top, bottom,
            leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            trailingAnchor.constraint(equalTo: pane.trailingAnchor),
        ]
    }

    override func layout() {
        avatars?.fit(bounds.width - MacTheme.Spacing.xl * 2)
        super.layout()
    }

    /// Whether the pane is too short for all of it, so some of it is a scroll away.
    var isCut: Bool { scroll.contentView.bounds.height < wholeHeight - 1 }
    var wholeHeight: CGFloat { column.frame.height }

    var buttonTitles: [String] {
        var found: [String] = []
        func gather(_ view: NSView) {
            if let button = view as? NSButton { found.append(button.title) }
            view.subviews.forEach(gather)
        }
        gather(self)
        return found
    }

    @objc private func repaint() {
        guard let shown else { return }
        draw(shown)
    }

    func show(_ welcome: EmptyWelcome) {
        guard welcome.movesOnlyTheAnswer(since: shown), let answer = welcome.step.answer else { return draw(welcome) }
        shown = welcome
        answerCard?.show(answer)
    }

    private func draw(_ welcome: EmptyWelcome) {
        shown = welcome
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        column.addArrangedSubview(emblem())
        column.addArrangedSubview(centered(welcome.title, role: .headline, color: MacTheme.Color.label))
        let detail = Self.middle(centered(welcome.detail, role: .panelDetail, color: MacTheme.Color.secondaryLabel))
        column.addArrangedSubview(detail)
        var aboveStep: NSView = detail
        if !welcome.agents.isEmpty {
            let marks = FirstRunAgentMarks(marks: welcome.agents, centered: true)
            column.addArrangedSubview(marks)
            aboveStep = marks
        }
        let step = Self.middle(step(welcome.step))
        column.addArrangedSubview(step)
        let look = WelcomeLookRow()
        self.look = look
        let avatars = WelcomeAvatarTable()
        self.avatars = avatars
        let presses = Self.middle(buttons(welcome))
        for part in [presses, avatars, Self.middle(look)] { column.addArrangedSubview(part) }
        column.setCustomSpacing(MacTheme.Spacing.l, after: aboveStep)
        column.setCustomSpacing(MacTheme.Spacing.l, after: step)
        column.setCustomSpacing(MacTheme.Spacing.l, after: presses)
        column.setCustomSpacing(MacTheme.Spacing.l, after: avatars)
    }

    /// How wide the words may be. The column is as wide as the table of avatars, which is more than a sentence is read at.
    private static let words: CGFloat = 460

    /// `part` in the middle of the column, which sets its rows at its leading edge.
    private static func middle(_ part: NSView) -> NSView {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        part.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(part)
        let whole = row.widthAnchor.constraint(equalToConstant: 2000)
        whole.priority = .init(200)
        NSLayoutConstraint.activate([
            part.topAnchor.constraint(equalTo: row.topAnchor), part.bottomAnchor.constraint(equalTo: row.bottomAnchor),
            part.centerXAnchor.constraint(equalTo: row.centerXAnchor),
            part.leadingAnchor.constraint(greaterThanOrEqualTo: row.leadingAnchor),
            part.widthAnchor.constraint(lessThanOrEqualToConstant: words * MacTheme.UIScale.factor), whole,
        ])
        return row
    }

    private func emblem() -> NSView {
        let image = NSImageView()
        image.image = NSImage(
            systemSymbolName: "point.3.connected.trianglepath.dotted", accessibilityDescription: nil)?
            .withSymbolConfiguration(
                NSImage.SymbolConfiguration(
                    pointSize: 30 * MacTheme.UIScale.factor, weight: .light))
        image.contentTintColor = MacTheme.Color.accent
        image.setAccessibilityElement(false)
        return image
    }

    private func centered(_ text: String, role: TypeRole, color: NSColor) -> NSTextField {
        let label = RowKit.wrapping(text, font: MacTheme.Ramp.font(role), color: color)
        label.alignment = .center
        label.isSelectable = false
        label.preferredMaxLayoutWidth = 420
        return label
    }

    private func step(_ step: EmptyWelcome.Step) -> NSView {
        if let answer = step.answer { return makeAnswerCard(answer) }
        let blocked = step.fix != nil && step.command == nil && !step.offers
        let card = RowKit.card(
            symbol: blocked ? "exclamationmark.triangle" : step.offers ? "text.bubble" : "desktopcomputer",
            title: step.title, detail: step.detail,
            tint: blocked ? MacTheme.Color.warning : MacTheme.Color.accent)
        if let command = step.command { card.addArrangedSubview(FirstRunBlocks.commandLine(command)) }
        if let fix = step.fix {
            card.addArrangedSubview(
                FirstRunBlocks.buttonRow([button(fix, primary: step.offers)]))
        }
        card.widthAnchor.constraint(equalToConstant: Self.stepWidth).isActive = true
        return card
    }

    private static let stepWidth: CGFloat = 420

    /// What it takes to answer this Mac's chats, on the ground every step stands on.
    private func makeAnswerCard(_ answer: LocalAnswerCard) -> NSView {
        let inset = MacTheme.Spacing.m
        let card = LocalAnswerCardView(width: Self.stepWidth - inset * 2)
        card.edgeInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
        card.show(answer)
        card.widthAnchor.constraint(equalToConstant: Self.stepWidth).isActive = true
        RowKit.ground(
            behind: card, fill: MacTheme.Color.subagentBackground, stroke: MacTheme.Color.separator,
            radius: MacTheme.Radius.card)
        answerCard = card
        return card
    }

    private func buttons(_ welcome: EmptyWelcome) -> NSView {
        let row = NSStackView(
            views: (welcome.primary.map { [button($0, primary: true)] } ?? [])
                + welcome.secondary.map { button($0, primary: false) })
        row.orientation = .horizontal
        row.spacing = MacTheme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        return row
    }

    private func button(_ action: EmptyWelcome.Action, primary: Bool) -> NSButton {
        let button = RowKit.ActionButton(title: action.title) { [weak self] in
            self?.onAction?(action.intent)
        }
        button.toolTip = action.help
        button.setAccessibilityHelp(action.help)
        if primary {
            button.keyEquivalent = "\r"
            button.setAccessibilityIdentifier("welcome.primary")
        }
        return button
    }
}
