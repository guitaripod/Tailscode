import AppKit
import CodingAgentKit
import TailscodeCore

/// One rung of a level ladder: the level's word, lit in its own heat when it is the one held.
@MainActor
final class PartyRungButton: NSView {
    let rung: EffortRung
    let isOn: Bool
    var onPress: (() -> Void)?
    private let label = NSTextField(labelWithString: "")
    private var hovered = false

    static var height: CGFloat { 24 * PartyMetrics.scale }
    private static var font: NSFont {
        .systemFont(ofSize: 11.5 * PartyMetrics.scale, weight: .medium)
    }
    private static var litFont: NSFont {
        .systemFont(ofSize: 11.5 * PartyMetrics.scale, weight: .bold)
    }

    init(rung: EffortRung, isOn: Bool) {
        self.rung = rung
        self.isOn = isOn
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        label.stringValue = rung.isServer ? Localized.text("auto") : rung.title
        label.font = isOn ? Self.litFont : Self.font
        label.alignment = .center
        label.lineBreakMode = .byClipping
        addSubview(label)
        toolTip = rung.isServer ? rung.title + ": " + rung.caption : rung.caption
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil))
        focusRingType = .exterior
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(rung.title)
        setAccessibilityValue(isOn)
        restyle()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
    }

    /// The rung as wide as its word in the heavier of its two inks, so lighting it moves nothing.
    var fittedWidth: CGFloat {
        PartyMetrics.width(of: label.stringValue, font: Self.litFont) + 18 * PartyMetrics.scale
    }

    override func layout() {
        super.layout()
        let line = PartyMetrics.lineHeight(Self.litFont)
        label.frame = NSRect(x: 0, y: (bounds.height - line) / 2, width: bounds.width, height: line)
        layer?.cornerRadius = 7 * PartyMetrics.scale
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let heat = rung.level.flatMap(MacTheme.Color.modelEffort) ?? MacTheme.Color.accent
            if isOn {
                layer?.backgroundColor = heat.withAlphaComponent(0.2).cgColor
                label.textColor = rung.isServer ? MacTheme.Color.label : heat
            } else {
                layer?.backgroundColor =
                    NSColor.labelColor.withAlphaComponent(hovered ? 0.09 : 0).cgColor
                label.textColor = MacTheme.Color.secondaryLabel
            }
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

    override func keyDown(with event: NSEvent) {
        guard event.keyCode == 36 || event.keyCode == 49 || event.keyCode == 76 else {
            super.keyDown(with: event)
            return
        }
        onPress?()
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}

/// A model's levels as one row of words, coldest first, the held one lit in its own heat and the
/// server's choice last. One press picks a level, so the ladder is the control and the reading at
/// once: the party's bar and the inspector beside the full list draw the same one.
@MainActor
final class PartyLadderView: NSView {
    var onPick: ((String?) -> Void)?
    private(set) var buttons: [PartyRungButton] = []
    private var shown: [EffortRung] = []
    private var held: String?
    private var painted = false

    override var isFlipped: Bool { true }

    func show(_ rungs: [EffortRung], on held: String?) {
        guard !painted || rungs != shown || held != self.held else { return }
        painted = true
        shown = rungs
        self.held = held
        buttons.forEach { $0.removeFromSuperview() }
        buttons = rungs.map { rung in
            let button = PartyRungButton(rung: rung, isOn: rung.id == held)
            button.onPress = { [weak self] in self?.onPick?(rung.level) }
            addSubview(button)
            return button
        }
        wantsLayer = true
        layer?.cornerRadius = 9 * PartyMetrics.scale
        layer?.cornerCurve = .continuous
        needsLayout = true
        restyle()
    }

    /// The ladder on one line, or on as many as `limit` makes of it, for a column too narrow to
    /// hold six words side by side.
    func fitted(limit: CGFloat?) -> NSSize {
        place(limit: limit, apply: false)
    }

    override func layout() {
        super.layout()
        _ = place(limit: bounds.width, apply: true)
    }

    private func place(limit: CGFloat?, apply: Bool) -> NSSize {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var widest: CGFloat = 0
        let height = PartyRungButton.height
        for button in buttons {
            let width = button.fittedWidth
            if let limit, x > 0, x + width > limit + 0.5 {
                x = 0
                y += height + 2 * PartyMetrics.scale
            }
            if apply { button.frame = NSRect(x: x, y: y, width: width, height: height) }
            x += width
            widest = max(widest, x)
        }
        return NSSize(width: widest, height: buttons.isEmpty ? 0 : y + height)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
        }
    }
}

/// One model on one line: a slot's key or the house's dot, the name, where it runs, and the level
/// a pick would run at. The name and the place wrap rather than being cut, and the row is as
/// tall as the taller of them.
@MainActor
final class PartyRowView: NSView {
    struct Content: Equatable {
        var badge: Int?
        var chip: ModelChip?
        var title: String
        var place: String
        /// "3 routes", where Tab would turn the row to another of them.
        var others: String?
        var level: String?
        var spoken: String
        var isRunning = false
    }

    let content: Content
    var onPress: (() -> Void)?
    var onMenu: (() -> NSMenu?)?
    var isOn = false {
        didSet { if oldValue != isOn { restyle() } }
    }
    private let dot = CALayer()
    private let key: KeycapView?
    private let tab: KeycapView?
    private let title = NSTextField(wrappingLabelWithString: "")
    private let place = NSTextField(wrappingLabelWithString: "")
    private let others = NSTextField(labelWithString: "")
    private let level = NSTextField(labelWithString: "")
    private var hovered = false

    private static var pad: CGFloat { 8 * PartyMetrics.scale }
    private static var lead: CGFloat { 22 * PartyMetrics.scale }
    private static var levelFont: NSFont { PartyMetrics.levelFont }
    private static var othersFont: NSFont { .systemFont(ofSize: 10.5 * PartyMetrics.scale) }

    init(content: Content) {
        self.content = content
        key = content.badge.map { KeycapView([.cap("\($0 + 1)", .plain)]) }
        tab = content.others == nil ? nil : KeycapView([.cap("⇥", .plain)])
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        if let key { addSubview(key) } else { layer?.addSublayer(dot) }
        title.isSelectable = false
        title.font = PartyMetrics.rowFont
        title.textColor = MacTheme.Color.label
        title.maximumNumberOfLines = 2
        title.stringValue = content.title
        place.isSelectable = false
        place.font = PartyMetrics.placeFont
        place.textColor = MacTheme.Color.secondaryLabel
        place.maximumNumberOfLines = 2
        place.stringValue = content.place
        others.font = Self.othersFont
        others.textColor = MacTheme.Color.tertiaryLabel
        others.stringValue = content.others ?? ""
        level.font = Self.levelFont
        level.textColor = MacTheme.Color.secondaryLabel
        level.alignment = .right
        level.stringValue = content.level ?? ""
        for view in [title, place, others, level] as [NSView] { addSubview(view) }
        if let tab {
            tab.toolTip = Localized.text("Tab turns it to its next route")
            addSubview(tab)
        }
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(content.spoken)
        restyle()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Where the row's words go at `width`: the trailing words keep their own width, the name
    /// takes what it needs up to two fifths of the rest, and the place has what is left.
    private struct Plan {
        var titleFrame = NSRect.zero
        var placeFrame = NSRect.zero
        var othersFrame = NSRect.zero
        var tabFrame = NSRect.zero
        var levelFrame = NSRect.zero
        var height: CGFloat = 0
    }

    private static func plan(_ content: Content, width: CGFloat, tab: NSSize) -> Plan {
        let scale = PartyMetrics.scale
        var plan = Plan()
        var right = width - pad
        let line = PartyMetrics.lineHeight(levelFont)
        if let word = content.level {
            let wide = PartyMetrics.width(of: word, font: levelFont) + 2
            plan.levelFrame = NSRect(x: right - wide, y: 0, width: wide, height: line)
            right -= wide + 10 * scale
        }
        if let word = content.others {
            plan.tabFrame = NSRect(x: right - tab.width, y: 0, width: tab.width, height: tab.height)
            right -= tab.width + 5 * scale
            let wide = PartyMetrics.width(of: word, font: othersFont) + 2
            plan.othersFrame = NSRect(
                x: right - wide, y: 0, width: wide, height: PartyMetrics.lineHeight(othersFont))
            right -= wide + 10 * scale
        }
        let left = pad + lead + 6 * scale
        let room = max(80, right - left)
        let natural = PartyMetrics.width(of: content.title, font: PartyMetrics.rowFont) + 4
        let titleWidth = min(natural, floor(room * 0.46))
        let titleHeight = PartyMetrics.height(
            of: content.title, font: PartyMetrics.rowFont, width: titleWidth, maxLines: 2)
        let placeX = left + titleWidth + 10 * scale
        let placeWidth = max(40, right - placeX)
        let placeHeight = PartyMetrics.height(
            of: content.place, font: PartyMetrics.placeFont, width: placeWidth, maxLines: 2)
        let height = max(28 * scale, max(titleHeight, placeHeight) + 10 * scale)
        plan.titleFrame = NSRect(
            x: left, y: (height - titleHeight) / 2, width: titleWidth, height: titleHeight)
        plan.placeFrame = NSRect(
            x: placeX, y: (height - placeHeight) / 2, width: placeWidth, height: placeHeight)
        plan.levelFrame.origin.y = (height - plan.levelFrame.height) / 2
        plan.othersFrame.origin.y = (height - plan.othersFrame.height) / 2
        plan.tabFrame.origin.y = (height - plan.tabFrame.height) / 2
        plan.height = ceil(height)
        return plan
    }

    func height(at width: CGFloat) -> CGFloat {
        Self.plan(content, width: width, tab: tab?.intrinsicContentSize ?? .zero).height
    }

    /// The frames of the words that must never be cut, for a check that they are whole.
    var wordFrames: [NSRect] { [title.frame, place.frame] }

    override func layout() {
        super.layout()
        let plan = Self.plan(content, width: bounds.width, tab: tab?.intrinsicContentSize ?? .zero)
        title.frame = plan.titleFrame
        place.frame = plan.placeFrame
        others.frame = plan.othersFrame
        tab?.frame = plan.tabFrame
        level.frame = plan.levelFrame
        let mid = bounds.height / 2
        if let key {
            let size = key.intrinsicContentSize
            key.frame = NSRect(
                x: Self.pad + (Self.lead - size.width) / 2, y: mid - size.height / 2,
                width: size.width, height: size.height)
        } else {
            let size = 9 * PartyMetrics.scale
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dot.frame = CGRect(
                x: Self.pad + (Self.lead - size) / 2, y: mid - size / 2, width: size, height: size)
            dot.cornerRadius = size / 2
            CATransaction.commit()
        }
        layer?.cornerRadius = 8 * PartyMetrics.scale
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let hue = content.chip.map(MacTheme.Color.modelIdentity) ?? MacTheme.Color.secondaryLabel
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dot.backgroundColor = hue.cgColor
            layer?.backgroundColor =
                isOn
                ? MacTheme.Color.accent.withAlphaComponent(0.2).cgColor
                : NSColor.labelColor.withAlphaComponent(hovered ? 0.07 : 0).cgColor
            CATransaction.commit()
            title.textColor = content.isRunning ? hue : MacTheme.Color.label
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

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onPress?()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onMenu?()
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }
}

/// The bar the party leads with: what this place runs, where, and its levels as a ladder a press
/// climbs.
@MainActor
final class PartyNowBar: NSView {
    var onLevel: ((String?) -> Void)?
    private let head = NSTextField(labelWithString: "")
    private let dot = CALayer()
    private let title = NSTextField(wrappingLabelWithString: "")
    private let place = NSTextField(wrappingLabelWithString: "")
    let ladder = PartyLadderView()
    private(set) var now: PartyNow?

    private static var pad: CGFloat { 12 * PartyMetrics.scale }
    private static var titleFont: NSFont {
        .systemFont(ofSize: 13 * PartyMetrics.scale, weight: .semibold)
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.addSublayer(dot)
        head.font = PartyMetrics.headFont
        head.textColor = MacTheme.Color.secondaryLabel
        head.stringValue = Localized.text("Now").uppercased()
        title.isSelectable = false
        title.font = Self.titleFont
        title.textColor = MacTheme.Color.label
        title.maximumNumberOfLines = 2
        place.isSelectable = false
        place.font = PartyMetrics.placeFont
        place.textColor = MacTheme.Color.secondaryLabel
        place.maximumNumberOfLines = 2
        ladder.onPick = { [weak self] level in self?.onLevel?(level) }
        for view in [head, title, place, ladder] as [NSView] { addSubview(view) }
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ fresh: PartyNow?) {
        guard fresh != now || fresh == nil else { return }
        now = fresh
        isHidden = fresh == nil
        guard let fresh else { return }
        title.stringValue = fresh.title
        place.stringValue = fresh.place
        ladder.isHidden = !fresh.takesLevels
        ladder.show(fresh.rungs, on: fresh.rung)
        setAccessibilityLabel(fresh.spoken)
        needsLayout = true
        restyle()
    }

    private struct Plan {
        var ladder = NSRect.zero
        var words: CGFloat = 0
        var wordsX: CGFloat = 0
        var titleHeight: CGFloat = 0
        var placeHeight: CGFloat = 0
        var height: CGFloat = 0
    }

    /// The ladder on one line whenever the name still reads whole beside it and the place keeps
    /// room to fold between its parts, and folded into the bar's right 56% only when they would
    /// not. A language whose word for the server's choice is long ("automaattinen") otherwise
    /// broke a ladder the bar had room for.
    private func ladderSize(in width: CGFloat, wordsX: CGFloat, now: PartyNow) -> NSSize {
        let scale = PartyMetrics.scale
        let whole = ladder.fitted(limit: nil)
        let left = width - 8 * scale - whole.width - 12 * scale - wordsX
        let name = PartyMetrics.width(of: now.title, font: Self.titleFont) + 6 * scale
        if left >= max(ceil(name), width * 0.22) { return whole }
        return ladder.fitted(limit: floor(width * 0.56))
    }

    private func plan(width: CGFloat) -> Plan {
        let scale = PartyMetrics.scale
        var plan = Plan()
        guard let now else { return plan }
        var right = width - 8 * scale
        let headWidth = PartyMetrics.width(of: head.stringValue, font: PartyMetrics.headFont)
        plan.wordsX = Self.pad + headWidth + 8 * scale + 9 * scale + 8 * scale
        if now.takesLevels {
            let size = ladderSize(in: width, wordsX: plan.wordsX, now: now)
            plan.ladder = NSRect(x: right - size.width, y: 0, width: size.width, height: size.height)
            right -= size.width + 12 * scale
        }
        plan.words = max(60, right - plan.wordsX)
        plan.titleHeight = PartyMetrics.height(
            of: now.title, font: Self.titleFont, width: plan.words, maxLines: 2)
        plan.placeHeight = PartyMetrics.height(
            of: now.place, font: PartyMetrics.placeFont, width: plan.words, maxLines: 2)
        let words = plan.titleHeight + 1 * scale + plan.placeHeight
        plan.height = ceil(max(46 * scale, max(words, plan.ladder.height) + 14 * scale))
        return plan
    }

    /// The bar as tall as its words and its ladder need at `width`.
    func height(at width: CGFloat) -> CGFloat {
        now == nil ? 46 * PartyMetrics.scale : plan(width: width).height
    }

    override func layout() {
        super.layout()
        let scale = PartyMetrics.scale
        let plan = plan(width: bounds.width)
        let mid = bounds.height / 2
        head.sizeToFit()
        head.setFrameOrigin(NSPoint(x: Self.pad, y: mid - head.frame.height / 2))
        let size = 9 * scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.frame = CGRect(
            x: head.frame.maxX + 8 * scale, y: mid - size / 2, width: size, height: size)
        dot.cornerRadius = size / 2
        CATransaction.commit()
        let words = plan.titleHeight + 1 * scale + plan.placeHeight
        let top = mid - words / 2
        title.frame = NSRect(x: plan.wordsX, y: top, width: plan.words, height: plan.titleHeight)
        place.frame = NSRect(
            x: plan.wordsX, y: top + plan.titleHeight + 1 * scale, width: plan.words,
            height: plan.placeHeight)
        ladder.frame = NSRect(
            x: plan.ladder.minX, y: mid - plan.ladder.height / 2, width: plan.ladder.width,
            height: plan.ladder.height)
        layer?.cornerRadius = 12 * scale
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let hue = now?.chip.map(MacTheme.Color.modelIdentity) ?? MacTheme.Color.secondaryLabel
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dot.backgroundColor = hue.cgColor
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
            layer?.borderWidth = 1
            layer?.borderColor = MacTheme.Color.separator.cgColor
            CATransaction.commit()
        }
    }
}

/// The question the party is being asked, in the place of what runs now: which model goes into a
/// slot, or which slot makes room. One press of Cancel puts the party back as it was.
@MainActor
final class PartyBannerView: NSView {
    var onCancel: (() -> Void)?
    private let words = NSTextField(wrappingLabelWithString: "")
    private let cancel = NSButton()

    private static var font: NSFont {
        .systemFont(ofSize: 13 * PartyMetrics.scale, weight: .semibold)
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        words.isSelectable = false
        words.font = Self.font
        words.textColor = MacTheme.Color.label
        words.maximumNumberOfLines = 2
        cancel.bezelStyle = .rounded
        cancel.controlSize = .small
        cancel.title = Localized.text("Cancel")
        cancel.target = self
        cancel.action = #selector(pressCancel)
        cancel.answers(to: "escape", .always)
        addSubview(words)
        addSubview(cancel)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    var text: String { words.stringValue }

    func show(_ text: String) {
        guard text != words.stringValue else { return }
        words.stringValue = text
        needsLayout = true
    }

    private func wordsWidth(at width: CGFloat) -> CGFloat {
        cancel.sizeToFit()
        return max(80, width - 2 * 12 * PartyMetrics.scale - cancel.frame.width - 10 * PartyMetrics.scale)
    }

    func height(at width: CGFloat) -> CGFloat {
        let tall = PartyMetrics.height(
            of: words.stringValue, font: Self.font, width: wordsWidth(at: width), maxLines: 2)
        return ceil(max(46 * PartyMetrics.scale, tall + 14 * PartyMetrics.scale))
    }

    override func layout() {
        super.layout()
        let pad = 12 * PartyMetrics.scale
        let wide = wordsWidth(at: bounds.width)
        let tall = PartyMetrics.height(
            of: words.stringValue, font: Self.font, width: wide, maxLines: 2)
        words.frame = NSRect(x: pad, y: (bounds.height - tall) / 2, width: wide, height: tall)
        cancel.setFrameOrigin(
            NSPoint(
                x: bounds.width - pad - cancel.frame.width,
                y: (bounds.height - cancel.frame.height) / 2))
        layer?.cornerRadius = 12 * PartyMetrics.scale
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.accent.withAlphaComponent(0.14).cgColor
            layer?.borderWidth = 1
            layer?.borderColor = MacTheme.Color.accent.withAlphaComponent(0.5).cgColor
        }
    }

    @objc private func pressCancel() {
        onCancel?()
    }
}
