import AppKit
import CodingAgentKit
import TailscodeCore

/// The week's own column beside the pane, on a sheet wide enough for it: the one model the shown
/// machine's list suggests, as a card that says why and against what, with the press that takes
/// it and the one that turns it down; then the whole week's board under it. The card is rebuilt
/// only when the suggestion changes, never on a keystroke that leaves it as it was.
@MainActor
final class ModelWeekRailView: NSView {
    struct Asks {
        var take: () -> Void
        var skip: () -> Void
        var inspect: () -> Void
        var takeWord: (ModelChooserRow) -> String
    }

    static var width: CGFloat { 360 * MacTheme.UIScale.factor }
    private static let pad: CGFloat = 14

    let board: ModelIntelBoardController
    private let asks: Asks
    private let spotSlot = NSStackView()
    private var shownSuggestion: String?
    private(set) var spot: ModelWeekSpotView?

    init(
        read: @escaping (ModelIntelBoard.Order) -> ModelIntelBoard, asks: Asks,
        onReach: @escaping (ModelRoute) -> Void
    ) {
        self.asks = asks
        let inner = Self.width - 2 * Self.pad
        board = ModelIntelBoardController(read: read, width: inner, fills: true, onReach: onReach)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.cornerCurve = .continuous

        let title = NSTextField(labelWithString: Localized.text("This week").uppercased())
        title.font = PartyMetrics.headFont
        title.textColor = MacTheme.Color.secondaryLabel
        title.setContentHuggingPriority(.required, for: .horizontal)
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        let caption = NSTextField(labelWithString: board.board.caption)
        caption.font = MacTheme.Ramp.font(.gaugeCaption)
        caption.textColor = MacTheme.Color.tertiaryLabel
        caption.lineBreakMode = .byTruncatingTail
        caption.alignment = .right
        caption.toolTip = board.board.caption
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let source = NSStackView(views: [BrandMarkImage.slot(MarkLooks.current.house(.openRouter), side: 13 * MacTheme.UIScale.factor), caption])
        source.orientation = .horizontal
        source.alignment = .centerY
        source.spacing = 5
        source.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let head = NSStackView(views: [title, NSView(), source])
        head.orientation = .horizontal
        head.alignment = .centerY
        head.spacing = 8
        head.translatesAutoresizingMaskIntoConstraints = false

        spotSlot.orientation = .vertical
        spotSlot.alignment = .leading
        spotSlot.translatesAutoresizingMaskIntoConstraints = false

        let boardView = board.view
        boardView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(head)
        addSubview(spotSlot)
        addSubview(boardView)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.width),
            head.topAnchor.constraint(equalTo: topAnchor, constant: Self.pad),
            head.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.pad),
            head.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.pad),
            spotSlot.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 12),
            spotSlot.leadingAnchor.constraint(equalTo: head.leadingAnchor),
            spotSlot.trailingAnchor.constraint(equalTo: head.trailingAnchor),
            boardView.topAnchor.constraint(equalTo: spotSlot.bottomAnchor, constant: 14),
            boardView.leadingAnchor.constraint(equalTo: head.leadingAnchor),
            boardView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(Localized.text("This week on OpenRouter"))
        restyle()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.label.withAlphaComponent(0.035).cgColor
        }
    }

    /// Draws every mark again, as the icons are chosen now.
    func wearIcons() {
        shownSuggestion = nil
        board.renew()
    }

    /// Shows the suggestion the shown machine's list makes now, or nothing when it makes none.
    func sync(suggestion row: ModelChooserRow?, card: ModelIntelCard?) {
        let key = row.map { $0.profileID + "|" + $0.anchor + "|" + $0.detail + "|" + asks.takeWord($0) }
        guard key != shownSuggestion else { return }
        shownSuggestion = key
        spotSlot.arrangedSubviews.forEach { $0.removeFromSuperview() }
        spot = nil
        guard let row else { return }
        let made = ModelWeekSpotView(
            row: row, card: card, width: Self.width - 2 * Self.pad, takeWord: asks.takeWord(row), asks: asks)
        spotSlot.addArrangedSubview(made)
        made.widthAnchor.constraint(equalTo: spotSlot.widthAnchor).isActive = true
        spot = made
    }
}

/// Worth a look as a card of its own: the maker's mark, the model and why, its figures against
/// the person's own, and the two presses that settle it. A press on the head reads it in the pane.
@MainActor
final class ModelWeekSpotView: NSView {
    private static var markSide: CGFloat { 26 * MacTheme.UIScale.factor }
    let take: NSButton
    let skip: NSButton
    let head: ModelWeekSpotHead

    init(row: ModelChooserRow, card: ModelIntelCard?, width: CGFloat, takeWord: String, asks: ModelWeekRailView.Asks) {
        let inner = width - 28
        let scale = MacTheme.UIScale.factor
        let badgeSide = Self.markSide + 14
        let room = inner - badgeSide - 12
        let kicker = NSTextField(labelWithString: Localized.text("Worth a look").uppercased())
        kicker.font = .systemFont(ofSize: 10 * scale, weight: .heavy)
        kicker.textColor = MacTheme.Color.accent
        let title = ModelIntelCardView.wrapped(
            row.title, font: .systemFont(ofSize: 16 * scale, weight: .semibold), colour: MacTheme.Color.label,
            width: room)
        title.maximumNumberOfLines = 2
        let reason = ModelIntelCardView.wrapped(
            row.detail, font: MacTheme.Ramp.font(.rowNote), colour: MacTheme.Color.secondaryLabel, width: room)
        let words = NSStackView(views: row.detail.isEmpty ? [kicker, title] : [kicker, title, reason])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        words.setCustomSpacing(4, after: kicker)
        for label in [title, reason] { label.widthAnchor.constraint(equalToConstant: room).isActive = true }
        let badge = ModelWeekBadge(mark: row.mark, side: Self.markSide)
        let head = ModelWeekSpotHead(badge: badge, words: words)
        head.toolTip = Localized.text("Read it beside the list")
        head.setAccessibilityLabel([Localized.text("Worth a look"), row.title, row.detail].filter { !$0.isEmpty }.joined(separator: ", "))
        head.onPress = asks.inspect
        let take = NSButton(title: takeWord, target: nil, action: nil)
        take.bezelStyle = .push
        take.controlSize = .regular
        take.bezelColor = MacTheme.Color.accent
        take.keyEquivalent = ""
        take.setContentHuggingPriority(.required, for: .horizontal)
        let skip = NSButton(title: Localized.text("Don't suggest it"), target: nil, action: nil)
        skip.bezelStyle = .accessoryBarAction
        skip.controlSize = .regular
        skip.contentTintColor = MacTheme.Color.secondaryLabel
        skip.setContentHuggingPriority(.required, for: .horizontal)
        self.head = head
        self.take = take
        self.skip = skip
        self.asks = asks
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        take.target = self
        take.action = #selector(takePressed)
        skip.target = self
        skip.action = #selector(skipPressed)

        var rows: [NSView] = [head]
        if let card {
            var figures: [NSView] = []
            if let against = card.against {
                figures.append(
                    ModelIntelCardView.wrapped(
                        against, font: MacTheme.Ramp.font(.gaugeCaption), colour: MacTheme.Color.tertiaryLabel,
                        width: inner))
            }
            figures += card.lines.map { ModelIntelCardView.line($0, width: inner) }
            let facts = NSStackView(views: figures)
            facts.orientation = .vertical
            facts.alignment = .leading
            facts.spacing = 5
            for view in figures { view.widthAnchor.constraint(equalToConstant: inner).isActive = true }
            rows.append(facts)
        }
        let actions = NSStackView(views: [take, skip, NSView()])
        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = 8
        rows.append(actions)
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            head.widthAnchor.constraint(equalToConstant: inner),
            actions.widthAnchor.constraint(equalToConstant: inner),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(Localized.text("Worth a look"))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private let asks: ModelWeekRailView.Asks

    override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// The card is drawn rather than layered, so a picture taken of the sheet carries it: a wash of
    /// the accent strongest where the mark sits, and a hairline of it round the edge.
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        let accent = MacTheme.Color.accent
        NSGradient(
            colors: [accent.withAlphaComponent(0.2), accent.withAlphaComponent(0.07), accent.withAlphaComponent(0.03)],
            atLocations: [0, 0.55, 1], colorSpace: .sRGB)?
            .draw(in: shape, angle: 70)
        accent.withAlphaComponent(0.38).setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }

    @objc private func takePressed() { asks.take() }
    @objc private func skipPressed() { asks.skip() }
}

/// The maker's mark on a small tile of its own, so a mark of any shape sits on the same square.
@MainActor
final class ModelWeekBadge: NSView {
    private let side: CGFloat

    init(mark: MarkLook?, side: CGFloat) {
        self.side = side
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let face = BrandMarkImage.slot(mark ?? MarkLooks.current.house(.openRouter), side: side)
        addSubview(face)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: side + 14),
            heightAnchor.constraint(equalToConstant: side + 14),
            face.centerXAnchor.constraint(equalTo: centerXAnchor),
            face.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
        MacTheme.Color.canvas.withAlphaComponent(0.85).setFill()
        shape.fill()
        MacTheme.Color.label.withAlphaComponent(0.08).setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }
}

/// The card's head as one press: the badge and the words beside it, lit under the pointer.
@MainActor
final class ModelWeekSpotHead: NSView {
    var onPress: (() -> Void)?
    private var hovered = false

    init(badge: NSView, words: NSView) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let line = NSStackView(views: [badge, words])
        line.orientation = .horizontal
        line.alignment = .top
        line.spacing = 12
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect, .cursorUpdate],
                owner: self, userInfo: nil))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard hovered else { return }
        MacTheme.Color.label.withAlphaComponent(0.05).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: -6, dy: -4), xRadius: 9, yRadius: 9).fill()
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.pointingHand.set()
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onPress?()
    }

    override func accessibilityPerformPress() -> Bool {
        guard let onPress else { return false }
        onPress()
        return true
    }
}
