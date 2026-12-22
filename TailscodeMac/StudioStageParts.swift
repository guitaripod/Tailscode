import AppKit
import ImageIO
import TailscodeCore

/// A small label on a dark pill, over picture content: the sketch's caption and the drop target's
/// sentence. The fill is the scrim token, so the ink clears contrast over a bright sketch as well as
/// a dark one.
@MainActor
final class StudioPill: NSView {
    var text: String = "" {
        didSet {
            guard text != oldValue else { return }
            label.stringValue = text
            invalidateIntrinsicContentSize()
            superview?.needsLayout = true
        }
    }

    private let label = StudioTheme.label(.panelFootnote, color: MacTheme.Color.label)
    private var fitted: (text: String, size: NSSize)?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        addSubview(label)
        setAccessibilityElement(false)
        restyle()
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    @objc private func themeChanged() { restyle() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = StudioTheme.scrim.cgColor
        }
        label.font = MacTheme.Ramp.font(.panelFootnote)
        fitted = nil
    }

    override var fittingSize: NSSize {
        if let fitted, fitted.text == label.stringValue { return fitted.size }
        let size = NSSize(
            width: ceil(label.intrinsicContentSize.width) + 28,
            height: StudioTheme.height(of: .panelFootnote) + 10)
        fitted = (label.stringValue, size)
        return size
    }

    override var intrinsicContentSize: NSSize { fittingSize }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
        label.frame = NSRect(x: 10, y: 5, width: max(0, bounds.width - 20), height: bounds.height - 10)
    }
}

/// The sentence that stands for a machine working out what it was asked: a glyph that breathes on the
/// shared swell while the wait is on, and the words Core wrote for it. It holds no state of its own —
/// the stage hands it a line, and it is perfectly still the moment `working` is false.
@MainActor
final class StudioStatusView: NSView {
    private let badge = ActivityBadgeView(pointSize: 26)
    private let line = StudioTheme.label(.cardTitle, color: MacTheme.Color.label, lines: 3, alignment: .center)
    private var fitted: (text: String, width: CGFloat, working: Bool, size: NSSize)?

    init() {
        super.init(frame: .zero)
        addSubview(badge)
        addSubview(line)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(line words: String, working: Bool) {
        if line.stringValue != words {
            line.stringValue = words
            line.font = MacTheme.Ramp.font(.cardTitle)
            needsLayout = true
            superview?.needsLayout = true
        }
        badge.activity = working ? .working : nil
        badge.isHidden = !working
    }

    func fitting(width: CGFloat) -> NSSize {
        let working = !badge.isHidden
        if let fitted, fitted.text == line.stringValue, fitted.width == width, fitted.working == working {
            return fitted.size
        }
        let size = measured(width: width, working: working)
        fitted = (line.stringValue, width, working, size)
        return size
    }

    /// The sentence wrapped to the room it is given, remembered by its words and that room: the
    /// stage asks for a fit on every layout pass, and the same sentence wraps the same way.
    private func measured(width: CGFloat, working: Bool) -> NSSize {
        let text = line.attributedStringValue.boundingRect(
            with: NSSize(width: max(40, width), height: 400),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        let badgeHeight: CGFloat = working ? 36 : 0
        return NSSize(width: ceil(min(width, text.width + 8)), height: ceil(text.height) + badgeHeight + 4)
    }

    override func layout() {
        super.layout()
        let badgeHeight: CGFloat = badge.isHidden ? 0 : 36
        badge.frame = NSRect(x: (bounds.width - 36) / 2, y: 0, width: 36, height: badgeHeight)
        line.frame = NSRect(x: 0, y: badgeHeight + 2, width: bounds.width, height: bounds.height - badgeHeight - 2)
    }
}

/// One honest sentence in the failure tone, what it means for the person where that is not plain, and
/// what can be done about it: the first of them is the one worth a press without reading the rest. It
/// holds perfectly still: nothing here is animated into looking busy.
@MainActor
final class StudioFailureCard: StudioRaisedView {
    var onRemedy: ((StudioRemedy) -> Void)?
    private let icon = NSImageView()
    private let sentence = StudioTheme.label(.cardBody, color: MacTheme.Color.label, lines: 6)
    private let note = StudioTheme.label(.panelFootnote, color: MacTheme.Color.secondaryLabel, lines: 2)
    private var remedies: [StudioRemedy] = []
    private var buttons: [NSButton] = []
    private var fitted: (words: String, width: CGFloat, size: NSSize)?
    private var wrapped: [String: (width: CGFloat, size: NSSize)] = [:]

    init() {
        super.init(radius: StudioTheme.stageRadius)
        icon.image = StudioTheme.symbol("exclamationmark.triangle.fill", size: 18, weight: .semibold)
        icon.imageScaling = .scaleProportionallyDown
        for view in [icon, sentence, note] { addSubview(view) }
        setAccessibilityRole(.group)
        restyle()
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    @objc private func themeChanged() { restyle() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        icon.contentTintColor = MacTheme.Color.danger
        sentence.font = MacTheme.Ramp.font(.cardBody)
        note.font = MacTheme.Ramp.font(.panelFootnote)
        buttons.first?.bezelColor = MacTheme.Color.accent
        fitted = nil
        wrapped = [:]
    }

    /// News arrives several times a second while other renders go on, and a button rebuilt under the
    /// pointer loses the press, so the buttons are only made again when there are different ones.
    func show(reason: String, note words: String? = nil, remedies next: [StudioRemedy]) {
        sentence.stringValue = reason
        note.stringValue = words ?? ""
        note.isHidden = words == nil
        setAccessibilityLabel([reason, words].compactMap { $0 }.joined(separator: " "))
        needsLayout = true
        guard next != remedies else { return }
        remedies = next
        for button in buttons { button.removeFromSuperview() }
        buttons = next.enumerated().map { index, remedy in
            let button = RowKit.ActionButton(title: remedy.title) { [weak self] in self?.onRemedy?(remedy) }
            button.bezelStyle = .rounded
            button.controlSize = .regular
            button.keyEquivalent = ""
            if index == 0 { button.bezelColor = MacTheme.Color.accent }
            addSubview(button)
            return button
        }
        fitted = nil
    }

    private static let pad: CGFloat = 20
    private static let iconSide: CGFloat = 26
    private static let gap: CGFloat = 8
    private static let buttonHeight: CGFloat = 28
    private static var textX: CGFloat { pad + iconSide + 12 }

    func fitting(width: CGFloat) -> NSSize {
        let words = sentence.stringValue + "\n" + note.stringValue
        if let fitted, fitted.words == words, fitted.width == width { return fitted.size }
        let room = max(120, width - Self.textX - Self.pad)
        let text = size(of: sentence, in: room)
        let under = note.isHidden ? .zero : size(of: note, in: room)
        let row = buttonRows(in: room)
        let used = max(text.width, under.width, row.width)
        let height =
            2 * Self.pad + text.height + (note.isHidden ? 0 : under.height + 4) + 14 + row.height
        let size = NSSize(
            width: max(min(width, Self.textX + used + Self.pad + 4), min(width, 280)), height: height)
        fitted = (words, width, size)
        return size
    }

    /// Words wrapped to the room they are given, remembered by the words and that room: the stage asks
    /// for a fit on every layout pass and the card measures itself again when it is placed, and neither
    /// has any reason to lay the text out twice.
    private func size(of label: NSTextField, in width: CGFloat) -> NSSize {
        if let held = wrapped[label.stringValue], held.width == width { return held.size }
        let box = label.attributedStringValue.boundingRect(
            with: NSSize(width: width, height: 600), options: [.usesLineFragmentOrigin, .usesFontLeading])
        let size = NSSize(width: ceil(box.width), height: ceil(box.height))
        wrapped[label.stringValue] = (width, size)
        return size
    }

    /// The buttons side by side, or under one another where the card is too narrow for that.
    private func buttonRows(in width: CGFloat) -> (stacked: Bool, width: CGFloat, height: CGFloat) {
        let widths = buttons.map(\.fittingSize.width)
        let across = widths.reduce(0, +) + Self.gap * CGFloat(max(0, widths.count - 1))
        guard across > width else { return (false, across, Self.buttonHeight) }
        let count = CGFloat(buttons.count)
        return (true, widths.max() ?? 0, count * Self.buttonHeight + (count - 1) * 6)
    }

    override func layout() {
        super.layout()
        let room = bounds.width - Self.textX - Self.pad
        let text = size(of: sentence, in: room)
        icon.frame = NSRect(x: Self.pad, y: Self.pad - 2, width: Self.iconSide, height: Self.iconSide)
        sentence.frame = NSRect(x: Self.textX, y: Self.pad, width: room, height: text.height)
        var y = Self.pad + text.height
        if !note.isHidden {
            let height = size(of: note, in: room).height
            note.frame = NSRect(x: Self.textX, y: y + 4, width: room, height: height)
            y += height + 4
        }
        y += 14
        let stacked = buttonRows(in: room).stacked
        var x = Self.textX
        for button in buttons {
            let width = button.fittingSize.width
            button.frame = NSRect(x: x, y: y, width: width, height: Self.buttonHeight)
            if stacked { y += Self.buttonHeight + 6 } else { x += width + Self.gap }
        }
    }
}

/// One line that is not part of any state (a picture saved, copied, hidden) on a dark pill over the
/// foot of the stage, with what can be done about it at its end when something can.
@MainActor
final class StudioNotice: NSView {
    private let label = StudioTheme.label(.panelFootnote, color: MacTheme.Color.label)
    private let button = NSButton(title: "", target: nil, action: nil)
    private var offer: StudioOffer?
    private var hiding: Timer?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        button.isBordered = false
        button.target = self
        button.action = #selector(pressed)
        addSubview(label)
        addSubview(button)
        isHidden = true
        restyle()
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    isolated deinit { hiding?.invalidate() }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func themeChanged() { restyle() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.canvas.withAlphaComponent(0.92).cgColor
            layer?.borderColor = MacTheme.Color.separator.cgColor
        }
        layer?.borderWidth = 1
        label.font = MacTheme.Ramp.font(.panelFootnote)
        titleButton()
    }

    private func titleButton() {
        button.attributedTitle = NSAttributedString(
            string: offer?.title ?? "",
            attributes: [
                .font: MacTheme.Ramp.font(.control), .foregroundColor: MacTheme.Color.accent,
            ])
    }

    /// Says a line for a moment: longer when it can be answered, because a hand has to get there.
    func say(_ words: String, offer next: StudioOffer?) {
        label.stringValue = words
        offer = next
        titleButton()
        button.isHidden = next == nil
        isHidden = false
        alphaValue = 1
        superview?.needsLayout = true
        hiding?.invalidate()
        hiding = Timer.scheduledTimer(withTimeInterval: next == nil ? 2.8 : 7, repeats: false) {
            [weak self] _ in
            MainThread.call { self?.fade() }
        }
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    private func fade() {
        let words = label.stringValue
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = StudioTheme.motionAllowed ? 0.25 : 0
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainThread.call {
                guard let self, self.alphaValue == 0, self.label.stringValue == words else { return }
                self.isHidden = true
            }
        })
    }

    @objc private func pressed() {
        let chosen = offer
        hiding?.invalidate()
        isHidden = true
        chosen?.perform()
    }

    /// The line it is saying, and what it offers with it, for a check that reads it.
    var spoken: (words: String, offer: String?)? {
        isHidden ? nil : (label.stringValue, offer?.title)
    }

    func press() { pressed() }

    func fitting(width: CGFloat) -> NSSize {
        let words = ceil(label.intrinsicContentSize.width)
        let extra = button.isHidden ? 0 : ceil(button.fittingSize.width) + 12
        return NSSize(
            width: min(width, words + extra + 30), height: StudioTheme.height(of: .panelFootnote) + 14)
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
        let offered = button.isHidden ? 0 : ceil(button.fittingSize.width)
        let height = StudioTheme.height(of: .panelFootnote)
        label.frame = NSRect(
            x: 14, y: (bounds.height - height) / 2,
            width: max(0, bounds.width - 28 - (offered > 0 ? offered + 12 : 0)), height: height)
        button.frame = NSRect(x: bounds.width - 14 - offered, y: 0, width: offered, height: bounds.height)
    }
}

/// The empty stage's invitation: one sentence about what the box is for and four worked examples,
/// each a brief that was actually rendered and came back right. A starter is the first half of a
/// sentence — it lands in the words box and the person finishes it; nothing is sent by touching one.
@MainActor
final class StudioInvitationView: NSView {
    static var examples: [ImageGenBrief.Example] { ImageGenBrief.examples }

    var onPick: ((ImageGenBrief.Example) -> Void)?
    private let title = StudioTheme.label(.headline, color: MacTheme.Color.label, lines: 2, alignment: .center)
    private let subtitle = StudioTheme.label(.panelFootnote, color: MacTheme.Color.secondaryLabel, alignment: .center)
    private var cards: [StudioStarterCard] = []
    /// How many of them the room it was last given can hold.
    private var shown = 0

    init() {
        super.init(frame: .zero)
        title.stringValue = Localized.text("Describe a picture, or drop one here to edit")
        subtitle.stringValue = Localized.text("Or start from one of these")
        addSubview(title)
        addSubview(subtitle)
        setAccessibilityRole(.group)
        setAccessibilityLabel(title.stringValue)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ examples: [ImageGenBrief.Example]) {
        guard cards.count != examples.count else { return }
        for card in cards { card.removeFromSuperview() }
        cards = examples.map { example in
            let card = StudioStarterCard(example: example)
            card.onPress = { [weak self] in self?.onPick?(example) }
            addSubview(card)
            return card
        }
        needsLayout = true
    }

    private static let cardHeight: CGFloat = 60
    private static let gap: CGFloat = 12

    private static func columns(in width: CGFloat) -> Int { width >= 520 ? 2 : 1 }

    /// The words over the examples, wrapped the way the width makes of them.
    private func titleHeight(in width: CGFloat) -> CGFloat {
        let whole = NSRect(x: 0, y: 0, width: max(1, width), height: .greatestFiniteMagnitude)
        return ceil(min(title.cell?.cellSize(forBounds: whole).height ?? 0, StudioTheme.height(of: .headline) * 2 + 4))
    }

    /// As tall as its words and the examples the room can hold, whole rows at a time: a small stage
    /// offers fewer of them, never one that runs out of its frame.
    func fitting(_ room: NSSize) -> NSSize {
        let columns = Self.columns(in: room.width)
        let words = titleHeight(in: room.width)
        let head = words + 6 + StudioTheme.height(of: .panelFootnote) + 22
        let wanted = (cards.count + columns - 1) / columns
        let rows = min(wanted, max(0, Int((room.height - head + Self.gap) / (Self.cardHeight + Self.gap))))
        shown = rows * columns
        guard rows > 0 else { return NSSize(width: room.width, height: words) }
        return NSSize(
            width: room.width,
            height: head + CGFloat(rows) * Self.cardHeight + CGFloat(rows - 1) * Self.gap)
    }

    override func layout() {
        super.layout()
        let words = titleHeight(in: bounds.width)
        title.frame = NSRect(x: 0, y: 0, width: bounds.width, height: words)
        let line = StudioTheme.height(of: .panelFootnote)
        subtitle.isHidden = shown == 0
        subtitle.frame = NSRect(x: 0, y: words + 6, width: bounds.width, height: line)
        let columns = Self.columns(in: bounds.width)
        let cardWidth = (bounds.width - CGFloat(columns - 1) * Self.gap) / CGFloat(columns)
        let top = words + 6 + line + 22
        for (index, card) in cards.enumerated() {
            card.isHidden = index >= shown
            card.frame = NSRect(
                x: CGFloat(index % columns) * (cardWidth + Self.gap),
                y: top + CGFloat(index / columns) * (Self.cardHeight + Self.gap), width: cardWidth,
                height: Self.cardHeight)
        }
    }
}

/// One worked example, as a raised card that answers the pointer before it is pressed.
@MainActor
final class StudioStarterCard: NSView {
    var onPress: (() -> Void)?
    private let plate = PointerPlate()
    private let glyph = NSImageView()
    private let title = StudioTheme.label(.rowTitleStrong, color: MacTheme.Color.label)
    private let detail = StudioTheme.label(.panelFootnote, color: MacTheme.Color.secondaryLabel)
    private var tracking: NSTrackingArea?
    private var pressing = false

    init(example: ImageGenBrief.Example) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        plate.radius = 12
        addSubview(plate)
        glyph.image = StudioTheme.symbol(Self.symbol(for: example.id), size: 15, weight: .medium)
        glyph.imageScaling = .scaleProportionallyDown
        glyph.contentTintColor = MacTheme.Color.secondaryLabel
        addSubview(glyph)
        title.stringValue = example.title
        detail.stringValue = example.detail
        addSubview(title)
        addSubview(detail)
        setAccessibilityRole(.button)
        setAccessibilityLabel("\(example.title). \(example.detail)")
        toolTip = example.detail
        restyle()
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func themeChanged() { restyle() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.canvasRaised.cgColor
            layer?.borderColor = MacTheme.Color.separator.cgColor
        }
        layer?.borderWidth = 1
        title.font = MacTheme.Ramp.font(.rowTitleStrong)
        detail.font = MacTheme.Ramp.font(.panelFootnote)
        glyph.contentTintColor = MacTheme.Color.secondaryLabel
    }

    private static func symbol(for id: String) -> String {
        switch id {
        case "menu": return "textformat"
        case "portrait": return "scope"
        case "diagram": return "square.grid.3x3"
        case "cutout": return "scissors"
        default: return "photo"
        }
    }

    override func layout() {
        super.layout()
        plate.frame = bounds
        glyph.frame = NSRect(x: 14, y: (bounds.height - 28) / 2, width: 28, height: 28)
        let x: CGFloat = 54
        let width = bounds.width - x - 12
        let titleHeight = StudioTheme.height(of: .rowTitleStrong)
        let detailHeight = StudioTheme.height(of: .panelFootnote)
        let top = (bounds.height - titleHeight - detailHeight - 2) / 2
        title.frame = NSRect(x: x, y: top, width: width, height: titleHeight)
        detail.frame = NSRect(x: x, y: top + titleHeight + 2, width: width, height: detailHeight)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { plate.show(.hover) }

    override func mouseExited(with event: NSEvent) {
        pressing = false
        plate.show(.rest)
    }

    override func mouseDown(with event: NSEvent) {
        pressing = true
        plate.show(.press)
    }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        plate.show(inside ? .hover : .rest)
        if pressing, inside { onPress?() }
        pressing = false
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}
