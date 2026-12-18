import AppKit
import TailscodeCore

/// A soft tinted ground behind a small piece of content — the badge on a question card and the
/// capsule a question's topic sits in. The ground is resolved again whenever the appearance
/// changes, which a layer colour set once would not be.
final class TintedPill: NSView {
    private let radius: CGFloat?

    /// - Parameter radius: a fixed corner, or nil for a full capsule.
    init(content: NSView, insets: NSEdgeInsets, radius: CGFloat? = nil) {
        self.radius = radius
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor, constant: insets.top),
            content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -insets.bottom),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: insets.left),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -insets.right),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func layout() {
        super.layout()
        layer?.cornerRadius = radius ?? bounds.height / 2
    }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.accent.withAlphaComponent(0.14).cgColor
        }
    }
}

/// One answer a question offers, as a tile: the mark that says how many it takes, the answer in
/// words and what it means under them. Chosen, it wears the accent in its edge and a wash of it
/// behind; under the pointer it lifts a shade.
final class QuestionOptionRow: NSView {
    private let multiple: Bool
    private let mark = NSImageView()
    private let onTap: () -> Void
    private var hovered = false
    private var pressed = false

    var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            redrawMark()
            needsDisplay = true
            setAccessibilityValue(isOn ? Localized.text("selected") : "")
        }
    }

    private let compact: Bool

    /// A compact row is a pill: no mark, the answer in control type, the accent filling it once picked.
    init(title: String, detail: String, multiple: Bool, compact: Bool = false, onTap: @escaping () -> Void) {
        self.multiple = multiple
        self.compact = compact
        self.onTap = onTap
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = compact ? 13 : MacTheme.Radius.card - 2
        layer?.cornerCurve = .continuous
        translatesAutoresizingMaskIntoConstraints = false
        focusRingType = .exterior

        mark.imageScaling = .scaleNone
        mark.translatesAutoresizingMaskIntoConstraints = false
        mark.setContentHuggingPriority(.required, for: .horizontal)

        let words = NSStackView()
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        words.addArrangedSubview(
            RowKit.wrapping(
                title, font: MacTheme.Ramp.font(compact ? .control : .cardTitle), color: MacTheme.Color.label))
        if !detail.isEmpty {
            words.addArrangedSubview(
                RowKit.wrapping(
                    detail, font: MacTheme.Ramp.font(.panelDetail), color: MacTheme.Color.secondaryLabel))
        }
        for label in words.arrangedSubviews { (label as? NSTextField)?.isSelectable = false }

        let row = NSStackView(views: compact ? [words] : [mark, words])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = MacTheme.Spacing.m
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        let vertical: CGFloat = compact ? 5 : 10
        let horizontal: CGFloat = compact ? 11 : 12
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: vertical),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -vertical),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontal),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontal),
            mark.widthAnchor.constraint(equalToConstant: 22),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(multiple ? .checkBox : .radioButton)
        setAccessibilityLabel(detail.isEmpty ? title : "\(title). \(detail)")
        redrawMark()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let accent = MacTheme.Color.accent
            let ground = MacTheme.Color.label
            let base = ground.withAlphaComponent(pressed ? 0.12 : hovered ? 0.09 : 0.05)
            let picked = compact ? accent.withAlphaComponent(0.28) : accent.withAlphaComponent(0.13)
            layer?.backgroundColor = (isOn ? picked : base).cgColor
            layer?.borderColor = (isOn ? accent : MacTheme.Color.separator.withAlphaComponent(0.6)).cgColor
            layer?.borderWidth = isOn ? 1.5 : 0.5
        }
    }

    private func redrawMark() {
        let name =
            isOn
            ? (multiple ? "checkmark.square.fill" : "checkmark.circle.fill")
            : (multiple ? "square" : "circle")
        let configuration = NSImage.SymbolConfiguration(pointSize: 18, weight: isOn ? .semibold : .light)
        mark.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        mark.contentTintColor = isOn ? MacTheme.Color.accent : MacTheme.Color.tertiaryLabel
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        redrawMark()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { pressed = true; needsDisplay = true }

    override func mouseUp(with event: NSEvent) {
        pressed = false
        needsDisplay = true
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onTap() }
    }

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " || event.keyCode == 36 { onTap() } else { super.keyDown(with: event) }
    }

    override func accessibilityPerformPress() -> Bool {
        onTap()
        return true
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        let radius = compact ? 13 : MacTheme.Radius.card - 2
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}

/// The line an answer of your own is typed on: the same tile as the options above it, a pencil at
/// its head, and the accent in its edge while it is being written in.
final class AnswerFrame: NSView {
    var focused = false {
        didSet { needsDisplay = true }
    }

    init(field: NSTextField) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = MacTheme.Radius.card - 2
        layer?.cornerCurve = .continuous
        translatesAutoresizingMaskIntoConstraints = false
        let pencil = NSImageView(
            image: NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .regular)) ?? NSImage())
        pencil.contentTintColor = MacTheme.Color.tertiaryLabel
        pencil.translatesAutoresizingMaskIntoConstraints = false
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        addSubview(pencil)
        addSubview(field)
        NSLayoutConstraint.activate([
            pencil.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            pencil.centerYAnchor.constraint(equalTo: centerYAnchor),
            pencil.widthAnchor.constraint(equalToConstant: 22),
            field.leadingAnchor.constraint(equalTo: pencil.trailingAnchor, constant: MacTheme.Spacing.m),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 40),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.label.withAlphaComponent(0.05).cgColor
            layer?.borderColor =
                (focused ? MacTheme.Color.accent : MacTheme.Color.separator.withAlphaComponent(0.6)).cgColor
            layer?.borderWidth = focused ? 1.5 : 0.5
        }
    }
}
