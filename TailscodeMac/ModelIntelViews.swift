import AppKit
import CodingAgentKit
import TailscodeCore

/// The world's facts on the inspector: each figure beside the same figure for a model the person
/// uses, as two short bars where a bar means something, then the tags, the sources and, when the
/// week is known, the way onto the whole week.
@MainActor
final class ModelIntelCardView: NSView {
    private let onWeek: ((NSView) -> Void)?

    init(card: ModelIntelCard, width: CGFloat, onWeek: ((NSView) -> Void)?) {
        self.onWeek = onWeek
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        let inner = width - 20
        var rows: [NSView] = []
        rows.append(
            Self.wrapped(
                card.against ?? Localized.text("From OpenRouter"), font: MacTheme.Ramp.font(.rowNote),
                colour: MacTheme.Color.secondaryLabel, width: inner))
        for line in card.lines { rows.append(Self.line(line, width: inner)) }
        if !card.tags.isEmpty {
            rows.append(
                Self.wrapped(
                    card.tags.joined(separator: " · "), font: MacTheme.Ramp.font(.rowNote),
                    colour: card.retires ? MacTheme.Color.warning : MacTheme.Color.secondaryLabel, width: inner))
        }
        let source = Self.wrapped(
            card.source, font: MacTheme.Ramp.font(.gaugeCaption), colour: MacTheme.Color.tertiaryLabel,
            width: inner)
        if onWeek != nil {
            let week = NSButton(title: Localized.text("This week"), target: nil, action: nil)
            week.bezelStyle = .accessoryBarAction
            week.controlSize = .small
            week.contentTintColor = MacTheme.Color.info
            week.toolTip = Localized.text("This week on OpenRouter")
            week.setContentCompressionResistancePriority(.required, for: .horizontal)
            week.setContentHuggingPriority(.required, for: .horizontal)
            week.target = self
            week.action = #selector(openWeek(_:))
            source.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let foot = NSStackView(views: [source, week])
            foot.orientation = .horizontal
            foot.alignment = .centerY
            foot.spacing = 6
            rows.append(foot)
        } else {
            rows.append(source)
        }
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 9, left: 10, bottom: 9, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        for row in rows { row.widthAnchor.constraint(equalToConstant: inner).isActive = true }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(card.spoken)
        restyle()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.info.withAlphaComponent(0.08).cgColor
        }
    }

    @objc private func openWeek(_ sender: NSButton) {
        onWeek?(sender)
    }

    static func colour(_ tone: ModelIntelCard.Tone) -> NSColor {
        switch tone {
        case .better: return MacTheme.Color.success
        case .worse: return MacTheme.Color.warning
        case .same, .plain: return MacTheme.Color.label
        }
    }

    static func wrapped(_ words: String, font: NSFont, colour: NSColor, width: CGFloat) -> FittedWrapLabel {
        let label = FittedWrapLabel()
        label.stringValue = words
        label.font = font
        label.textColor = colour
        label.preferredMaxLayoutWidth = width
        return label
    }

    static func line(_ line: ModelIntelCard.Line, width: CGFloat) -> NSView {
        let name = NSTextField(labelWithString: line.label)
        name.font = MacTheme.Ramp.font(.rowNote)
        name.textColor = MacTheme.Color.tertiaryLabel
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.init(740), for: .horizontal)
        let size = 11.5 * MacTheme.UIScale.factor
        let value = NSMutableAttributedString(
            string: line.value,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold),
                .foregroundColor: colour(line.tone),
            ])
        if let baseline = line.baseline {
            value.append(
                NSAttributedString(
                    string: "  " + baseline,
                    attributes: [
                        .font: NSFont.monospacedDigitSystemFont(ofSize: size - 1, weight: .regular),
                        .foregroundColor: MacTheme.Color.tertiaryLabel,
                    ]))
        }
        let figure = NSTextField(labelWithAttributedString: value)
        figure.alignment = .right
        figure.setContentCompressionResistancePriority(.required, for: .horizontal)
        figure.setContentHuggingPriority(.required, for: .horizontal)
        let bars = PairBarsView(value: line.bar, baseline: line.baselineBar, tone: colour(line.tone))
        let row = NSStackView(views: [name, bars, figure])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        name.widthAnchor.constraint(equalToConstant: 82 * MacTheme.UIScale.factor).isActive = true
        return row
    }
}

/// Two thin bars, the model's over the one it is compared with. Empty where a bar means nothing,
/// which keeps the column the same width on every line.
@MainActor
private final class PairBarsView: NSView {
    private let value: Double?
    private let baseline: Double?
    private let tone: NSColor

    init(value: Double?, baseline: Double?, tone: NSColor) {
        self.value = value
        self.baseline = baseline
        self.tone = tone
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        heightAnchor.constraint(equalToConstant: 10).isActive = true
        widthAnchor.constraint(greaterThanOrEqualToConstant: 16).isActive = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let width = bounds.width
        if let value {
            tone.withAlphaComponent(0.85).setFill()
            NSBezierPath(
                roundedRect: NSRect(x: 0, y: 1, width: width * value, height: 3), xRadius: 1.5, yRadius: 1.5
            ).fill()
        }
        if let baseline {
            MacTheme.Color.tertiaryLabel.withAlphaComponent(0.45).setFill()
            NSBezierPath(
                roundedRect: NSRect(x: 0, y: 6, width: width * baseline, height: 3), xRadius: 1.5,
                yRadius: 1.5
            ).fill()
        }
    }
}

/// The week on OpenRouter as a short list: what this person can reach first, marked as theirs or
/// as reachable and named by the machine and door that run it, then what is elsewhere. A press on
/// a model a machine runs moves the chooser onto it.
@MainActor
final class ModelIntelBoardController: NSViewController {
    private let read: (ModelIntelBoard.Order) -> ModelIntelBoard
    private let onReach: (ModelRoute) -> Void
    private let picker = NSSegmentedControl(
        labels: ModelIntelBoard.Order.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
    private let list = NSStackView()
    private let scroll = NSScrollView()
    private var heightLimit: NSLayoutConstraint?
    private(set) var board: ModelIntelBoard
    let width: CGFloat
    /// Whether the board fills the column it stands in, as the sheet's rail holds it, rather than
    /// sizing itself to its rows for a popover; a column says where the figures come from itself.
    private let fills: Bool

    static var width: CGFloat { 380 * MacTheme.UIScale.factor }
    private static var tallest: CGFloat { 460 * MacTheme.UIScale.factor }

    init(
        read: @escaping (ModelIntelBoard.Order) -> ModelIntelBoard, width: CGFloat = ModelIntelBoardController.width,
        fills: Bool = false, onReach: @escaping (ModelRoute) -> Void
    ) {
        self.read = read
        self.onReach = onReach
        self.width = width
        self.fills = fills
        board = read(.rising)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()
        picker.selectedSegment = 0
        picker.setAccessibilityLabel(Localized.text("This week"))
        picker.target = self
        picker.action = #selector(orderChanged)
        picker.translatesAutoresizingMaskIntoConstraints = false
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 0
        list.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 10, right: 10)
        list.translatesAutoresizingMaskIntoConstraints = false
        let document = PartyFlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(list)
        scroll.documentView = document
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(picker)
        root.addSubview(scroll)
        if !fills {
            let height = scroll.heightAnchor.constraint(equalToConstant: 200)
            heightLimit = height
            height.isActive = true
        }
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: width),
            picker.topAnchor.constraint(equalTo: root.topAnchor, constant: fills ? 0 : 12),
            picker.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            scroll.topAnchor.constraint(equalTo: picker.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            list.topAnchor.constraint(equalTo: document.topAnchor),
            list.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
        view = root
        fill()
    }

    /// Shows an order, for the picker and for a harness.
    func show(_ order: ModelIntelBoard.Order) {
        picker.selectedSegment = ModelIntelBoard.Order.allCases.firstIndex(of: order) ?? 0
        board = read(order)
        fill()
    }

    /// Reads the board again in the order it stands in, for a change of what its rows wear.
    func renew() { orderChanged() }

    @objc private func orderChanged() {
        show(ModelIntelBoard.Order.allCases[max(0, picker.selectedSegment)])
    }

    private var inner: CGFloat { width - 20 }

    private func fill() {
        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let groups = [
            (Localized.text("On your machines"), board.reachable),
            (Localized.text("Elsewhere"), board.elsewhere),
        ].filter { !$0.1.isEmpty }
        for (title, entries) in groups {
            let heading = NSTextField(labelWithString: title.uppercased())
            heading.font = PartyMetrics.headFont
            heading.textColor = MacTheme.Color.tertiaryLabel
            append(heading, top: list.arrangedSubviews.isEmpty ? 4 : 14)
            for entry in entries {
                let row = ModelIntelBoardRow(entry: entry, width: inner)
                if let route = entry.route { row.onPress = { [weak self] in self?.onReach(route) } }
                append(row, top: 1)
            }
        }
        if !fills || board.captionStands {
            append(
                ModelIntelCardView.wrapped(
                    board.caption, font: MacTheme.Ramp.font(.gaugeCaption), colour: MacTheme.Color.tertiaryLabel,
                    width: inner), top: groups.isEmpty ? 24 : 12)
        }
        guard !fills else { return }
        list.layoutSubtreeIfNeeded()
        heightLimit?.constant = min(Self.tallest, max(80, list.fittingSize.height))
    }

    private func append(_ view: NSView, top: CGFloat) {
        if let last = list.arrangedSubviews.last { list.setCustomSpacing(top, after: last) }
        list.addArrangedSubview(view)
        view.widthAnchor.constraint(equalToConstant: inner).isActive = true
    }
}

/// One model on the week's board: its name over what it is to the person, the figure the board
/// is ordered by at the right. A model a machine runs is a press; one elsewhere is only read.
@MainActor
private final class ModelIntelBoardRow: NSView {
    var onPress: (() -> Void)? {
        didSet { setAccessibilityRole(onPress == nil ? .staticText : .button) }
    }
    private var hovered = false

    init(entry: ModelIntelBoard.Entry, width: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        let figure = NSTextField(labelWithString: entry.figure)
        figure.font = .monospacedDigitSystemFont(ofSize: 12 * MacTheme.UIScale.factor, weight: .semibold)
        figure.textColor =
            entry.figureTone == .better ? MacTheme.Color.success : MacTheme.Color.secondaryLabel
        figure.alignment = .right
        figure.setContentCompressionResistancePriority(.required, for: .horizontal)
        figure.setContentHuggingPriority(.required, for: .horizontal)
        let markSide = 16 * MacTheme.UIScale.factor
        let mark = BrandMarkImage.slot(entry.mark, side: markSide)
        let room = width - 16 - 8 - figure.fittingSize.width - markSide - 8
        let title = ModelIntelCardView.wrapped(
            entry.title, font: .systemFont(ofSize: 12.5 * MacTheme.UIScale.factor, weight: .semibold),
            colour: entry.relation == .elsewhere ? MacTheme.Color.secondaryLabel : MacTheme.Color.label,
            width: room)
        let detail = ModelIntelCardView.wrapped(
            entry.detail, font: MacTheme.Ramp.font(.rowNote),
            colour: entry.relation == .elsewhere ? MacTheme.Color.tertiaryLabel : MacTheme.Color.secondaryLabel,
            width: room)
        let words = NSStackView(views: entry.detail.isEmpty ? [title] : [title, detail])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        let line = NSStackView(views: [mark, words, figure])
        line.orientation = .horizontal
        line.alignment = .top
        line.spacing = 8
        line.setCustomSpacing(8, after: mark)
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            title.widthAnchor.constraint(equalToConstant: room),
            detail.widthAnchor.constraint(equalToConstant: room),
        ])
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self,
                userInfo: nil))
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel([entry.title, entry.figure, entry.detail].filter { !$0.isEmpty }.joined(separator: ", "))
        restyle()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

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
                NSColor.labelColor.withAlphaComponent(hovered && onPress != nil ? 0.07 : 0).cgColor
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
        guard let onPress else { return false }
        onPress()
        return true
    }
}

extension ModelIntelBoardRow: KeyAnswering {
    var answersPress: Bool { onPress != nil }
}
