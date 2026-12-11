import AppKit
import CodingAgentKit
import TailscodeCore

/// One answer in a list of which only one holds: a mark that is filled when it does, the answer,
/// and under it what tells it from the others.
@MainActor
final class InspectorChoiceRow: NSView {
    var onPress: (() -> Void)?
    private var hovered = false
    private let isOn: Bool

    init(title: String, detail: String, isOn: Bool, mark: String?, dimmed: Bool) {
        self.isOn = isOn
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        let radio = NSTextField(labelWithString: isOn ? "◉" : "○")
        radio.font = MacTheme.Ramp.font(.panelLabel)
        radio.textColor = isOn ? MacTheme.Color.accent : MacTheme.Color.tertiaryLabel
        radio.setContentHuggingPriority(.required, for: .horizontal)
        let name = FittedWrapLabel()
        name.stringValue = title
        name.font = .systemFont(ofSize: 12.5 * MacTheme.UIScale.factor, weight: .semibold)
        name.textColor = dimmed ? MacTheme.Color.secondaryLabel : MacTheme.Color.label
        let under = FittedWrapLabel()
        under.stringValue = detail
        under.font = MacTheme.Ramp.font(.rowNote)
        under.textColor = MacTheme.Color.secondaryLabel
        let words = NSStackView(views: [name, under])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        words.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var parts: [NSView] = [radio, words]
        if let mark {
            let tag = NSTextField(labelWithString: mark)
            tag.font = MacTheme.Ramp.font(.rowNote)
            tag.textColor = MacTheme.Color.accent
            tag.setContentHuggingPriority(.required, for: .horizontal)
            tag.setContentCompressionResistancePriority(.required, for: .horizontal)
            parts.append(tag)
        }
        let line = NSStackView(views: parts)
        line.orientation = .horizontal
        line.alignment = .top
        line.distribution = .fill
        line.spacing = 8
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            name.widthAnchor.constraint(equalTo: words.widthAnchor),
            under.widthAnchor.constraint(equalTo: words.widthAnchor),
        ])
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil))
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title + ", " + detail)
        setAccessibilityValue(isOn)
        restyle()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor =
                isOn
                ? MacTheme.Color.accent.withAlphaComponent(0.12).cgColor
                : NSColor.labelColor.withAlphaComponent(hovered ? 0.07 : 0).cgColor
        }
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        restyle()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        restyle()
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onPress?()
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}

/// The pane beside the full list: the model under the cursor, read out.
///
/// A row has room for a name and a line; it cannot say that the same model runs on three servers
/// and which of them this person actually uses, nor let them choose the level before they take
/// it. This says both, for whichever row the arrows or the pointer rest on, so walking the list
/// is reading the catalog and nothing has to be picked to be understood. Its level ladder and its
/// list of servers are controls: a press on a rung sets the level a pick will run at, and a press
/// on a server moves the list to that server's row.
@MainActor
final class ModelInspectorPane: NSView {
    /// What the two presses at the foot of the pane say, which is the caller's to decide: a
    /// chooser filling a slot takes a model differently from one switching a chat.
    struct Verbs: Equatable {
        var take: String
        var canTake: Bool
        var party: String?
    }

    var onLevel: ((String?) -> Void)?
    var onRoute: ((ModelRoute) -> Void)?
    var onTake: (() -> Void)?
    var onParty: (() -> Void)?
    /// Opens the week's board from the press that asked; nil when the week is not known.
    var onWeek: ((NSView) -> Void)?

    static var width: CGFloat { 304 * MacTheme.UIScale.factor }
    private static let pad: CGFloat = 16

    private let scroll = NSScrollView()
    private let column = NSStackView()
    private let foot = NSStackView()
    private let edge = NSView()
    private var shown: ModelInspector?
    private var shownVerbs: Verbs?
    private var shownEmpty: String?
    private var isFilled = false
    private var idButton: NSButton?
    private var idGeneration = 0

    init() {
        super.init(frame: .zero)
        edge.wantsLayer = true
        edge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(edge)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 0
        column.edgeInsets = NSEdgeInsets(top: 4, left: Self.pad, bottom: 10, right: 4)
        column.translatesAutoresizingMaskIntoConstraints = false
        let document = PartyFlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(column)
        scroll.documentView = document
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        foot.orientation = .vertical
        foot.alignment = .leading
        foot.spacing = 6
        foot.edgeInsets = NSEdgeInsets(top: 8, left: Self.pad, bottom: 2, right: 4)
        foot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(foot)
        NSLayoutConstraint.activate([
            edge.leadingAnchor.constraint(equalTo: leadingAnchor),
            edge.topAnchor.constraint(equalTo: topAnchor),
            edge.bottomAnchor.constraint(equalTo: bottomAnchor),
            edge.widthAnchor.constraint(equalToConstant: 1),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            foot.topAnchor.constraint(equalTo: scroll.bottomAnchor),
            foot.leadingAnchor.constraint(equalTo: leadingAnchor),
            foot.trailingAnchor.constraint(equalTo: trailingAnchor),
            foot.bottomAnchor.constraint(equalTo: bottomAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            column.topAnchor.constraint(equalTo: document.topAnchor),
            column.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            column.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
        restyle()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            edge.layer?.backgroundColor = MacTheme.Color.separator.cgColor
        }
    }

    var shownInspector: ModelInspector? { shown }

    /// The words the pane is showing, for a check that reads it as a person would.
    var spoken: [String] {
        guard let shown else { return shownEmpty.map { [$0] } ?? [] }
        return [shown.title, shown.id] + shown.routes.map(\.place) + [shown.consequence]
            + (shown.intel.map { [$0.spoken] } ?? [])
    }

    private var lineWidth: CGFloat { Self.width - Self.pad - 4 - 12 }

    /// Draws a model, or `empty` where the row in focus has no catalog entry to read. A reading
    /// that says what the pane already shows redraws nothing, so a cursor that moves over the
    /// same model, or a list that rebuilt around it, does not flicker the pane.
    /// Forgets what the pane last drew, so the next `show` draws it again: a change of what the
    /// pane offers around the same reading, such as the week's way, is not in the reading itself.
    func invalidate() { isFilled = false }

    func show(_ inspector: ModelInspector?, verbs: Verbs, empty: String) {
        guard !isFilled || inspector != shown || verbs != shownVerbs || empty != shownEmpty else {
            return
        }
        isFilled = true
        shown = inspector
        shownVerbs = verbs
        shownEmpty = empty
        idGeneration += 1
        idButton = nil
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        foot.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let inspector else {
            let note = line(empty, font: MacTheme.Ramp.font(.panelLabel), colour: MacTheme.Color.secondaryLabel)
            note.alignment = .center
            add(note, top: 60)
            foot.isHidden = true
            return
        }
        foot.isHidden = false
        add(head(inspector), top: 8)
        if !inspector.tags.isEmpty {
            add(
                line(
                    inspector.tags.joined(separator: " · "), font: MacTheme.Ramp.font(.rowNote),
                    colour: MacTheme.Color.secondaryLabel), top: 9)
        }
        if !inspector.facts.isEmpty { add(facts(inspector.facts), top: 12) }
        if let card = inspector.intel {
            add(ModelIntelCardView(card: card, width: lineWidth, onWeek: onWeek), top: 12)
        }
        if inspector.takesLevels { levels(inspector) }
        routes(inspector)
        fillFoot(inspector, verbs: verbs)
    }

    private func add(_ view: NSView, top: CGFloat) {
        if let last = column.arrangedSubviews.last { column.setCustomSpacing(top, after: last) }
        column.addArrangedSubview(view)
        view.widthAnchor.constraint(equalToConstant: lineWidth).isActive = true
    }

    private func line(_ words: String, font: NSFont, colour: NSColor) -> FittedWrapLabel {
        let label = FittedWrapLabel()
        label.stringValue = words
        label.font = font
        label.textColor = colour
        label.preferredMaxLayoutWidth = lineWidth
        return label
    }

    private func heading(_ words: String) -> NSTextField {
        let label = NSTextField(labelWithString: words.uppercased())
        label.font = PartyMetrics.headFont
        label.textColor = MacTheme.Color.tertiaryLabel
        return label
    }

    private func head(_ inspector: ModelInspector) -> NSView {
        let ball = PartyBallView()
        ball.translatesAutoresizingMaskIntoConstraints = false
        let hue = inspector.chip.map(MacTheme.Color.modelIdentity) ?? MacTheme.Color.secondaryLabel
        ball.show(hue: hue)
        let title = FittedWrapLabel()
        title.stringValue = inspector.title
        title.font = .systemFont(ofSize: 15 * MacTheme.UIScale.factor, weight: .bold)
        title.textColor = MacTheme.Color.label
        let id = NSButton()
        id.isBordered = false
        id.alignment = .left
        id.lineBreakMode = .byCharWrapping
        id.cell?.wraps = true
        id.attributedTitle = Self.idTitle(inspector.id)
        id.toolTip = Localized.text("Copy the model's id")
        id.setAccessibilityLabel(Localized.text("Copy %@", inspector.id))
        id.target = self
        id.action = #selector(copyID)
        idButton = id
        let words = NSStackView(views: [title, id])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        let row = NSStackView(views: [ball, words])
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = 12
        let size = 38 * MacTheme.UIScale.factor
        let room = lineWidth - size - 12
        title.preferredMaxLayoutWidth = room
        NSLayoutConstraint.activate([
            ball.widthAnchor.constraint(equalToConstant: size),
            ball.heightAnchor.constraint(equalToConstant: size),
            title.widthAnchor.constraint(equalToConstant: room),
            id.widthAnchor.constraint(lessThanOrEqualToConstant: room),
        ])
        return row
    }

    private static func idTitle(_ words: String) -> NSAttributedString {
        NSAttributedString(
            string: words,
            attributes: [
                .font: MacTheme.Font.mono(11), .foregroundColor: MacTheme.Color.secondaryLabel,
            ])
    }

    /// The id a request carries, as a press that copies it: a person who wants it wants it in a
    /// config file, and a label to drag across is a slower way to the same clipboard.
    @objc private func copyID() {
        guard let shown, let idButton else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(shown.id, forType: .string)
        idButton.attributedTitle = Self.idTitle(Localized.text("Copied"))
        let generation = idGeneration
        let id = shown.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
            guard let self, self.idGeneration == generation else { return }
            self.idButton?.attributedTitle = Self.idTitle(id)
        }
    }

    /// The numbers, each over the word that says what it counts, in columns of one width.
    private func facts(_ facts: [ModelInspector.Fact]) -> NSView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.alignment = .top
        row.spacing = 6
        for fact in facts {
            let value = NSTextField(labelWithString: fact.value)
            value.font = .systemFont(ofSize: 14 * MacTheme.UIScale.factor, weight: .semibold)
            value.textColor = MacTheme.Color.label
            value.alignment = .center
            let label = FittedWrapLabel()
            label.stringValue = fact.label
            label.font = .systemFont(ofSize: 10.5 * MacTheme.UIScale.factor)
            label.textColor = MacTheme.Color.tertiaryLabel
            label.alignment = .center
            let cell = NSStackView(views: [value, label])
            cell.orientation = .vertical
            cell.alignment = .centerX
            cell.spacing = 1
            cell.setAccessibilityElement(true)
            cell.setAccessibilityLabel(fact.value + " " + fact.label)
            label.widthAnchor.constraint(equalTo: cell.widthAnchor).isActive = true
            row.addArrangedSubview(cell)
        }
        return row
    }

    private func levels(_ inspector: ModelInspector) {
        add(heading(Localized.text("Level")), top: 14)
        let ladder = PartyLadderView()
        ladder.translatesAutoresizingMaskIntoConstraints = false
        ladder.show(inspector.rungs, on: inspector.rung)
        ladder.onPick = { [weak self] level in self?.onLevel?(level) }
        let size = ladder.fitted(limit: lineWidth)
        if let last = column.arrangedSubviews.last { column.setCustomSpacing(5, after: last) }
        column.addArrangedSubview(ladder)
        NSLayoutConstraint.activate([
            ladder.widthAnchor.constraint(equalToConstant: size.width),
            ladder.heightAnchor.constraint(equalToConstant: size.height),
        ])
        guard let held = inspector.rungs.first(where: { $0.id == inspector.rung }) else { return }
        let words = held.isServer ? held.title + ": " + held.caption : held.caption
        guard !words.isEmpty else { return }
        add(
            line(words, font: MacTheme.Ramp.font(.rowNote), colour: MacTheme.Color.secondaryLabel),
            top: 5)
    }

    /// Every server that runs the model, the row's own lit. A press goes to that server's row.
    private func routes(_ inspector: ModelInspector) {
        guard !inspector.routes.isEmpty else { return }
        add(heading(Localized.text("Runs on")), top: 14)
        for (index, route) in inspector.routes.enumerated() {
            let row = InspectorChoiceRow(
                title: route.server, detail: route.detail, isOn: route.id == inspector.route,
                mark: route.isCurrent ? Localized.text("this chat") : nil,
                dimmed: route.answers == false)
            row.onPress = { [weak self] in self?.onRoute?(route) }
            add(row, top: index == 0 ? 3 : 1)
        }
    }

    private func fillFoot(_ inspector: ModelInspector, verbs: Verbs) {
        func note(_ words: String, colour: NSColor, centred: Bool = false) {
            let label = line(words, font: MacTheme.Ramp.font(.rowNote), colour: colour)
            if centred { label.alignment = .center }
            foot.addArrangedSubview(label)
            label.widthAnchor.constraint(equalToConstant: lineWidth).isActive = true
        }
        note(inspector.consequence, colour: MacTheme.Color.label)
        if let wall = inspector.wall { note(wall, colour: MacTheme.Color.warning) }
        if let cost = inspector.switchCost { note(cost, colour: MacTheme.Color.secondaryLabel) }
        let take = NSButton(title: verbs.take, target: self, action: #selector(pressTake))
        take.bezelStyle = .rounded
        take.controlSize = .large
        take.keyEquivalent = ""
        take.bezelColor = verbs.canTake ? MacTheme.Color.accent : nil
        take.isEnabled = verbs.canTake
        foot.addArrangedSubview(take)
        take.widthAnchor.constraint(equalToConstant: lineWidth).isActive = true
        if let slot = inspector.slot {
            note(
                Localized.text("In your party, slot %d", slot + 1),
                colour: MacTheme.Color.secondaryLabel, centred: true)
        } else if let words = verbs.party, onParty != nil {
            let party = NSButton(title: words, target: self, action: #selector(pressParty))
            party.bezelStyle = .rounded
            party.controlSize = .regular
            foot.addArrangedSubview(party)
            party.widthAnchor.constraint(equalToConstant: lineWidth).isActive = true
        }
    }

    @objc private func pressTake() {
        onTake?()
    }

    @objc private func pressParty() {
        onParty?()
    }
}
