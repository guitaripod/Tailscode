import AppKit
import MidgarCore
import TailscodeCore

/// The buttons something comes on, as the pad in hand prints them.
@MainActor
final class PadKeysView: NSStackView {
    private static var known: [PadGlyph: NSImage] = [:]

    init(_ presses: [PadPress], on kind: PadKind, none: String = "", size: CGFloat = 16, ink: NSColor = MacTheme.Color.label) {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = 4
        setHuggingPriority(.required, for: .horizontal)
        if presses.isEmpty, !none.isEmpty { addArrangedSubview(Self.small(none)) }
        for (index, press) in presses.enumerated() {
            if index > 0 { addArrangedSubview(Self.small("/")) }
            if press.isHeld { addArrangedSubview(Self.small(PadWords.held)) }
            for button in [press.with, press.button].compactMap({ $0 }) { addArrangedSubview(Self.glyph(button, on: kind, size: size, ink: ink)) }
        }
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    static func glyph(_ button: PadButton, on kind: PadKind, size: CGFloat, ink: NSColor) -> NSImageView {
        let view = NSImageView(image: image(of: button, on: kind))
        view.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        view.contentTintColor = ink
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        view.setContentHuggingPriority(.required, for: .horizontal)
        return view
    }

    private static func image(of button: PadButton, on kind: PadKind) -> NSImage {
        let glyph = PadGlyph.of(button, on: kind)
        if let known = known[glyph] { return known }
        let image = glyph.symbols.lazy.compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: kind.name(of: button)) }.first
            ?? NSImage(systemSymbolName: "circle.fill", accessibilityDescription: kind.name(of: button)) ?? NSImage()
        known[glyph] = image
        return image
    }

    private static func small(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = MacTheme.Ramp.font(.panelLabel)
        label.textColor = MacTheme.Color.secondaryLabel
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        return label
    }

    static func spoken(_ presses: [PadPress], on kind: PadKind) -> String {
        guard !presses.isEmpty else { return PadWords.unbound }
        return presses.map { press in
            [press.isHeld ? PadWords.held : nil, press.with.map(kind.name(of:)), kind.name(of: press.button)].compactMap { $0 }.joined(separator: " ")
        }.joined(separator: ", ")
    }
}

/// What the buttons do where the ring is, in one line, for as long as a pad is the last thing used.
@MainActor
final class PadHintBar: NSView {
    private let row = NSStackView()
    private lazy var glass = MacTheme.glass(around: row, cornerRadius: Self.height / 2)
    private var shown: [PadHint] = []
    private var kind = PadKind.xbox
    private var room: CGFloat = 0
    private(set) var isShown = false

    static let height: CGFloat = 28
    /// What is left free over it and under it.
    static let air: CGFloat = 6

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        alphaValue = 0
        setAccessibilityElement(false)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 14
        row.edgeInsets = NSEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        addSubview(glass)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor), glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor), glass.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Says these, as many as there is room for.
    func say(_ hints: [PadHint], on kind: PadKind, width: CGFloat) {
        guard hints != shown || kind != self.kind || width != room else { return }
        (shown, self.kind, room) = (hints, kind, width)
        for view in row.arrangedSubviews { view.removeFromSuperview() }
        var used: CGFloat = 28
        for hint in hints {
            let item = Self.item(hint, on: kind), size = item.fittingSize.width
            guard used + size <= width else { break }
            used += size + row.spacing
            row.addArrangedSubview(item)
        }
        setFrameSize(NSSize(width: max(0, used - row.spacing), height: Self.height))
    }

    func show(_ shows: Bool) {
        let shows = shows && !row.arrangedSubviews.isEmpty
        guard isShown != shows else { return }
        isShown = shows
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            animator().alphaValue = shows ? 1 : 0
        }
    }

    /// Says louder that something has to be held.
    func insist(on action: PadAction) {
        guard let index = shown.firstIndex(where: { $0.action == action }), row.arrangedSubviews.indices.contains(index) else { return }
        let item = row.arrangedSubviews[index]
        item.wantsLayer = true
        let pulse = CAKeyframeAnimation(keyPath: "opacity")
        pulse.preferredFrameRateRange = MidgarFrameRate.motion.range()
        pulse.values = [1, 0.25, 1, 0.25, 1]
        pulse.duration = 0.45
        item.layer?.add(pulse, forKey: "insist")
    }

    private static func item(_ hint: PadHint, on kind: PadKind) -> NSView {
        let item = NSStackView()
        item.orientation = .horizontal
        item.alignment = .centerY
        item.spacing = 5
        for press in hint.presses {
            if let with = press.with { item.addArrangedSubview(PadKeysView.glyph(with, on: kind, size: 14, ink: .labelColor)) }
            item.addArrangedSubview(PadKeysView.glyph(press.button, on: kind, size: 14, ink: .labelColor))
        }
        let words = NSTextField(labelWithString: hint.isHeld ? Localized.text("Hold: %@", hint.words) : hint.words)
        words.font = .systemFont(ofSize: 12, weight: .semibold)
        words.setContentCompressionResistancePriority(.required, for: .horizontal)
        item.addArrangedSubview(words)
        return item
    }
}

/// Everything the pad does where the ring is, on a card.
@MainActor
final class PadHelpCard: NSView {
    init(_ rows: [(title: String, presses: [PadPress])], on kind: PadKind, within room: NSSize) {
        super.init(frame: .zero)
        let title = NSTextField(labelWithString: PadWords.help)
        title.font = MacTheme.Ramp.font(.cardTitle)
        let most = max(4, Int((room.height * 0.8 - 90) / 30)), columns = NSStackView()
        columns.orientation = .horizontal
        columns.alignment = .top
        columns.spacing = 32
        for start in stride(from: 0, to: rows.count, by: most) {
            let grid = NSGridView(views: rows[start..<min(rows.count, start + most)].map { row in
                let words = NSTextField(labelWithString: row.title)
                words.font = MacTheme.Ramp.font(.panelLabel)
                return [PadKeysView(row.presses, on: kind), words]
            })
            grid.rowSpacing = 10
            grid.columnSpacing = 14
            grid.column(at: 0).xPlacement = .trailing
            grid.rowAlignment = .none
            for index in 0..<grid.numberOfRows { grid.row(at: index).yPlacement = .center }
            columns.addArrangedSubview(grid)
        }
        let column = NSStackView(views: [title, columns])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 16
        column.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 22, right: 24)
        let glass = MacTheme.glass(around: column)
        addSubview(glass)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor), glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor), glass.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setFrameSize(fittingSize)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
