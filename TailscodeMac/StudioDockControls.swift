import AppKit
import ImageIO
import TailscodeCore
import UniformTypeIdentifiers

/// The two-part control at the words box's trailing edge: Enhance asks the filed helper for the
/// paragraph, the chevron opens the list of every model on the way that could write it.
@MainActor
final class StudioEnhanceControl: NSView {
    enum Mode: Equatable {
        case find
        case looking
        case ready(ImageGenHelper)
        case off(ImageGenHelper)
        case writing
        case disabled
    }

    var onEnhance: (() -> Void)?
    var onPicker: ((NSView) -> Void)?
    var state: Mode = .find {
        didSet {
            guard state != oldValue else { return }
            refresh()
        }
    }

    private var hovering: Region?
    private var tracking: NSTrackingArea?

    private enum Region { case main, picker }

    init() {
        super.init(frame: .zero)
        setAccessibilityRole(.button)
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var title: String {
        switch state {
        case .find, .ready: return ImageGenWords.enhanceTitle
        case .looking: return ImageGenRewriteWords.lookingTitle
        case .off: return ImageGenWords.enhanceTitle + " · " + ImageGenWords.offMark
        case .writing: return ImageGenWords.enhancingTitle
        case .disabled: return ImageGenWords.enhanceTitle
        }
    }

    private func refresh() {
        switch state {
        case .ready(let helper): toolTip = ImageGenWords.enhanceHint(helper)
        case .find: toolTip = ImageGenWords.enhanceLookingHint
        case .off: toolTip = ImageGenWords.helperOffHint
        default: toolTip = isCompact ? title : nil
        }
        setAccessibilityLabel(title)
        alphaValue = state == .disabled ? 0.45 : 1
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private static let chevronWidth: CGFloat = 24

    /// Only its spark and its list, in a dock too narrow for the word beside them.
    var isCompact = false {
        didSet { if isCompact != oldValue { refresh() } }
    }

    override var intrinsicContentSize: NSSize {
        let word = isCompact ? 0 : 4 + StudioTheme.width(of: title, role: .control) + 6
        return NSSize(width: 12 + 14 + word + Self.chevronWidth, height: 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        MacTheme.Color.onGlass.withAlphaComponent(0.12).setFill()
        shape.fill()
        if let hovering {
            let region = hovering == .main
                ? NSRect(x: 0, y: 0, width: bounds.width - Self.chevronWidth, height: bounds.height)
                : NSRect(x: bounds.width - Self.chevronWidth, y: 0, width: Self.chevronWidth, height: bounds.height)
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            MacTheme.Color.onGlass.withAlphaComponent(0.1).setFill()
            region.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        let ink = MacTheme.Color.onGlass
        let attributes = MacTheme.Ramp.attributes(.control, color: ink)
        if let spark = StudioTheme.symbol("sparkle", size: 10, weight: .semibold) {
            let tinted = NSImage(size: spark.size, flipped: false) { rect in
                spark.draw(in: rect)
                ink.set()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: NSRect(x: 10, y: (bounds.height - 12) / 2, width: 12, height: 12))
        }
        if !isCompact {
            let size = (title as NSString).size(withAttributes: attributes)
            (title as NSString).draw(
                at: NSPoint(x: 26, y: (bounds.height - size.height) / 2), withAttributes: attributes)
        }
        let chevron = NSBezierPath()
        let x = bounds.width - Self.chevronWidth / 2 - 1
        let y = bounds.height / 2
        chevron.move(to: NSPoint(x: x - 3, y: y - 1.5))
        chevron.line(to: NSPoint(x: x, y: y + 1.5))
        chevron.line(to: NSPoint(x: x + 3, y: y - 1.5))
        ink.withAlphaComponent(0.7).setStroke()
        chevron.lineWidth = 1.2
        chevron.lineCapStyle = .round
        chevron.stroke()
    }

    private func region(at point: NSPoint) -> Region {
        point.x >= bounds.width - Self.chevronWidth ? .picker : .main
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        hovering = region(at: convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovering = nil
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point), state != .disabled else { return }
        switch region(at: point) {
        case .main:
            if state != .writing, state != .looking { onEnhance?() }
        case .picker:
            onPicker?(self)
        }
    }

    /// The control sits on the words box, and an NSView that does not take the press forwards it
    /// down the responder chain to the text view behind — which starts a selection and keeps the
    /// mouse until it is released, so the mouse-up this control answers never arrives. Taking the
    /// press here is what makes the button a button rather than a picture of one.
    override func mouseDown(with event: NSEvent) {
        guard state != .disabled else { return }
        hovering = region(at: convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func accessibilityPerformPress() -> Bool {
        guard state != .disabled, state != .writing, state != .looking else { return false }
        onEnhance?()
        return true
    }
}

/// Generate beside the words, with the way to ask for several at its trailing edge. A lane that makes
/// one thing at a time has Stop in its place while the machine works, because those are the same place
/// under the same hand. The accent is spent here once: the primary action of the whole surface.
@MainActor
final class StudioGoButton: NSView {
    enum Mode { case generate, stop }

    private enum Part { case main, several }

    var onPress: (() -> Void)?
    var onSeveral: ((NSView) -> Void)?
    var mode: Mode = .generate {
        didSet { if mode != oldValue { refresh() } }
    }

    var isEnabled = true {
        didSet { if isEnabled != oldValue { refresh() } }
    }

    /// What a press takes of what is counted, under the title: the short of it where the dock is narrow.
    struct Cost: Equatable {
        let short: String
        let long: String
    }

    var cost: Cost? {
        didSet { if cost != oldValue { refresh() } }
    }

    /// Whether there is a choice of how many beside the ordinary one.
    var offersSeveral = false {
        didSet { if offersSeveral != oldValue { refresh() } }
    }

    private var pressing: Part?
    private var hovering: Part?
    private var tracking: NSTrackingArea?
    var title = ImageGenWords.renderTitle(mode: .generate) {
        didSet { if title != oldValue { refresh() } }
    }

    init() {
        super.init(frame: .zero)
        setAccessibilityRole(.button)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private static let severalWidth: CGFloat = 34
    private static let gap: CGFloat = 10

    /// A round arrow instead of the word and its key, in a dock too narrow for them.
    var isCompact = false {
        didSet { if isCompact != oldValue { refresh() } }
    }

    private var showsSeveral: Bool { offersSeveral && mode == .generate }

    private var key: StudioKey { mode == .stop ? .stop : .generate }

    private var hint: String { key.written }

    /// The second line, which only a press that is counted has.
    private var under: String? { mode == .generate ? isCompact ? cost?.short : cost?.long : nil }

    /// What a pointer resting on it is told. The key is on the button's own face, and only where that is
    /// too narrow for it does the button wear it like any other.
    private var words: String {
        let does = mode == .stop ? ImageGenWords.stopTitle : title
        guard isCompact else { return "\(does) (\(hint))" }
        return under.map { "\(does), \($0)" } ?? does
    }

    /// Wide enough for the longer of the two words it can say, so that nothing beside it moves when it
    /// turns from one into the other.
    override var intrinsicContentSize: NSSize {
        let several = offersSeveral ? Self.severalWidth : 0
        if isCompact {
            let cost = under.map { StudioTheme.width(of: $0, role: .panelFootnote) + 20 } ?? 0
            return NSSize(width: max(44, ceil(cost)) + several, height: 44)
        }
        let hintWidth = StudioTheme.width(of: StudioKey.generate.written, role: .panelFootnote)
        let start = StudioTheme.width(of: title, role: .control)
        let stop = StudioTheme.width(of: ImageGenWords.stopTitle, role: .control) + 18
        let cost = self.cost.map { StudioTheme.width(of: $0.long, role: .panelFootnote) } ?? 0
        let main = max(148, ceil(max(max(start, stop) + Self.gap + hintWidth, cost)) + 40)
        return NSSize(width: main + several, height: 44)
    }

    private func refresh() {
        setAccessibilityLabel(mode == .stop ? ImageGenWords.stopTitle : title)
        setAccessibilityValue(mode == .stop ? nil : cost?.long)
        setAccessibilityEnabled(isEnabled)
        setAccessibilityCustomActions(
            showsSeveral
                ? [
                    NSAccessibilityCustomAction(name: ImageGenJobWords.severalTitle) { [weak self] in
                        MainThread.call { self?.openSeveral() ?? false }
                    }
                ] : [])
        toolTip = words
        wears(key: isCompact ? key.tag : nil)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private var severalRect: NSRect {
        NSRect(x: bounds.width - Self.severalWidth, y: 0, width: Self.severalWidth, height: bounds.height)
    }

    private var mainRect: NSRect {
        NSRect(
            x: 0, y: 0, width: bounds.width - (showsSeveral ? Self.severalWidth : 0), height: bounds.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        let ink: NSColor
        switch (mode, isEnabled) {
        case (.generate, true):
            MacTheme.Color.accent.setFill()
            ink = MacTheme.Color.onAccent
        case (.generate, false):
            MacTheme.Color.onGlass.withAlphaComponent(0.1).setFill()
            ink = MacTheme.Color.onGlassSecondary
        case (.stop, _):
            MacTheme.Color.onGlass.withAlphaComponent(0.13).setFill()
            ink = MacTheme.Color.onGlass
        }
        shape.fill()
        drawTouch(inside: shape)
        drawWords(ink)
        if showsSeveral { drawSeveral(ink) }
    }

    /// The part under the pointer, lit a little, or pressed into the ground.
    private func drawTouch(inside shape: NSBezierPath) {
        guard isEnabled, let part = pressing ?? hovering else { return }
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        let shade: NSColor = pressing == nil ? .white.withAlphaComponent(0.1) : .black.withAlphaComponent(0.2)
        shade.setFill()
        (part == .several ? severalRect : mainRect).fill(using: .sourceOver)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawWords(_ ink: NSColor) {
        if let under { return drawCounted(under, ink) }
        if isCompact { return drawMark(ink, at: NSPoint(x: mainRect.midX, y: mainRect.midY)) }
        let label = mode == .stop ? ImageGenWords.stopTitle : title
        let main = MacTheme.Ramp.attributes(.control, color: ink)
        let small = MacTheme.Ramp.attributes(.panelFootnote, color: ink.withAlphaComponent(0.75))
        let labelSize = (label as NSString).size(withAttributes: main)
        let hintSize = (hint as NSString).size(withAttributes: small)
        let square: CGFloat = mode == .stop ? 18 : 0
        let total = square + labelSize.width + Self.gap + hintSize.width
        var x = mainRect.minX + (mainRect.width - total) / 2
        if mode == .stop {
            MacTheme.Color.danger.setFill()
            NSBezierPath(
                roundedRect: NSRect(x: x, y: (bounds.height - 10) / 2, width: 10, height: 10), xRadius: 2,
                yRadius: 2
            ).fill()
            x += square
        }
        (label as NSString).draw(
            at: NSPoint(x: x, y: (bounds.height - labelSize.height) / 2), withAttributes: main)
        (hint as NSString).draw(
            at: NSPoint(x: x + labelSize.width + Self.gap, y: (bounds.height - hintSize.height) / 2),
            withAttributes: small)
    }

    /// The word, or in a narrow dock the arrow, over what the press takes. The key gives up its place here and is
    /// told by the pointer resting on it.
    private func drawCounted(_ under: String, _ ink: NSColor) {
        let small = MacTheme.Ramp.attributes(.panelFootnote, color: ink.withAlphaComponent(0.8))
        let size = (under as NSString).size(withAttributes: small)
        if isCompact {
            drawMark(ink, at: NSPoint(x: mainRect.midX, y: 15), side: 5)
            (under as NSString).draw(
                at: NSPoint(x: mainRect.midX - size.width / 2, y: 24), withAttributes: small)
            return
        }
        let main = MacTheme.Ramp.attributes(.control, color: ink)
        let title = (self.title as NSString).size(withAttributes: main)
        let top = (bounds.height - title.height - size.height) / 2
        (self.title as NSString).draw(
            at: NSPoint(x: mainRect.midX - title.width / 2, y: top), withAttributes: main)
        (under as NSString).draw(
            at: NSPoint(x: mainRect.midX - size.width / 2, y: top + title.height), withAttributes: small)
    }

    private func drawMark(_ ink: NSColor, at centre: NSPoint, side: CGFloat = 7) {
        guard mode == .generate else {
            MacTheme.Color.danger.setFill()
            NSBezierPath(
                roundedRect: NSRect(x: centre.x - 7, y: centre.y - 7, width: 14, height: 14), xRadius: 3,
                yRadius: 3
            ).fill()
            return
        }
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: centre.x, y: centre.y + side))
        arrow.line(to: NSPoint(x: centre.x, y: centre.y - side))
        arrow.move(to: NSPoint(x: centre.x - side + 1, y: centre.y - 1))
        arrow.line(to: NSPoint(x: centre.x, y: centre.y - side))
        arrow.line(to: NSPoint(x: centre.x + side - 1, y: centre.y - 1))
        ink.setStroke()
        arrow.lineWidth = 2
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        arrow.stroke()
    }

    private func drawSeveral(_ ink: NSColor) {
        let edge = severalRect.minX
        ink.withAlphaComponent(0.28).setFill()
        NSRect(x: edge, y: 11, width: 1, height: bounds.height - 22).fill(using: .sourceOver)
        let chevron = NSBezierPath()
        let x = edge + Self.severalWidth / 2 - 2
        let y = bounds.height / 2
        chevron.move(to: NSPoint(x: x - 4, y: y - 2))
        chevron.line(to: NSPoint(x: x, y: y + 2))
        chevron.line(to: NSPoint(x: x + 4, y: y - 2))
        ink.setStroke()
        chevron.lineWidth = 1.6
        chevron.lineCapStyle = .round
        chevron.lineJoinStyle = .round
        chevron.stroke()
    }

    private func part(at event: NSEvent) -> Part? {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return nil }
        return showsSeveral && severalRect.contains(point) ? .several : .main
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hover(part(at: event)) }

    override func mouseMoved(with event: NSEvent) { hover(part(at: event)) }

    override func mouseExited(with event: NSEvent) {
        pressing = nil
        hover(nil)
    }

    private func hover(_ part: Part?) {
        hovering = part
        toolTip = part == .several ? ImageGenJobWords.severalHint : words
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressing = part(at: event)
        needsDisplay = true
        guard pressing == .several else { return }
        openSeveral()
        pressing = nil
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let pressed = pressing
        pressing = nil
        needsDisplay = true
        if isEnabled, pressed == .main, part(at: event) == .main { onPress?() }
    }

    @discardableResult
    private func openSeveral() -> Bool {
        guard isEnabled, showsSeveral else { return false }
        onSeveral?(self)
        return true
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onPress?()
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool { openSeveral() }
}

/// A rewrite, as the card that rises out of the dock over the stage's lower third: who is writing,
/// the paragraph as it streams, and the four things to do with it — use these words, keep mine, write
/// again, or one line to change. Opaque raised canvas, because it carries prose and prose never sits
/// on glass; it floats above the stage and moves nothing.
@MainActor
final class StudioRewriteCard: StudioRaisedView {
    static let riseDistance: CGFloat = 20

    var onUse: (() -> Void)?
    var onKeep: (() -> Void)?
    var onAgain: (() -> Void)?
    var onRevise: ((String) -> Void)?

    private let headline = StudioTheme.label(.panelLabel, color: MacTheme.Color.label)
    private let scroll = NSScrollView()
    private let text = PlainCopyTextView()
    private let use = NSButton(title: ImageGenRewriteWords.useTitle, target: nil, action: nil)
    private let keep = NSButton(title: ImageGenRewriteWords.keepTitle, target: nil, action: nil)
    private let again = NSButton(title: ImageGenRewriteWords.againTitle, target: nil, action: nil)
    private let instruction = NSTextField()
    private var draft: ImageGenRewriteDraft?
    /// The way out that is still fading, by a name of its own.
    private var leaving: UUID?

    init() {
        super.init(radius: 16)
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: 0, height: 2)
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        for button in [use, keep, again] {
            button.bezelStyle = .rounded
            button.controlSize = .regular
            button.target = self
        }
        use.action = #selector(usePressed)
        use.keyEquivalent = ""
        use.bezelColor = MacTheme.Color.accent
        keep.action = #selector(keepPressed)
        again.action = #selector(againPressed)
        use.toolTip = ImageGenRewriteWords.useHint
        keep.toolTip = ImageGenRewriteWords.keepHint
        again.toolTip = ImageGenRewriteWords.againHint
        instruction.placeholderString = ImageGenRewriteWords.instructionPlaceholder
        instruction.font = MacTheme.Ramp.font(.panelFootnote)
        instruction.bezelStyle = .roundedBezel
        instruction.target = self
        instruction.action = #selector(revisePressed)
        for view in [headline, scroll, instruction, use, keep, again] { addSubview(view) }
        setAccessibilityRole(.group)
        setAccessibilityLabel(ImageGenRewriteWords.chooseTitle)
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
        headline.font = MacTheme.Ramp.font(.panelLabel)
        text.font = MacTheme.Ramp.font(.cardBody)
        text.textColor = MacTheme.Color.label
    }

    func show(_ next: ImageGenRewriteDraft) {
        stay()
        let grew = draft?.written != next.written
        draft = next
        headline.stringValue = next.headline
        switch next.phase {
        case .failed:
            headline.textColor = MacTheme.Color.danger
        default:
            headline.textColor = MacTheme.Color.label
        }
        if grew {
            text.string = next.written
            text.scrollToEndOfDocument(nil)
        }
        let writing = next.isWriting
        use.isEnabled = next.isUsable
        use.isHidden = writing
        again.isHidden = writing
        keep.title = writing ? ImageGenRewriteWords.stopTitle : ImageGenRewriteWords.keepTitle
        instruction.isHidden = writing || !next.isUsable
        if case .failed = next.phase {
            text.string = next.original
            again.isHidden = false
        }
        setAccessibilityValue(next.announcement)
        needsLayout = true
    }

    /// As tall as the paragraph it holds, between four lines and ten: a short rewrite is a short card
    /// and a long one scrolls inside it rather than growing over the whole stage.
    func fitting(width: CGFloat) -> CGFloat {
        let font = MacTheme.Ramp.font(.cardBody)
        let words = draft?.written ?? ""
        let measured = (words as NSString).boundingRect(
            with: NSSize(width: max(80, width - 32), height: 1000),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]).height
        let line = ceil(font.ascender - font.descender + font.leading)
        let body = min(max(ceil(measured) + 8, line * 4), line * 10)
        return 14 + StudioTheme.height(of: .panelLabel) + 8 + body + 10 + 28 + 14
    }

    func dismiss(animated: Bool) {
        guard !isHidden, leaving == nil else { return }
        draft = nil
        guard animated else {
            isHidden = true
            return
        }
        let going = UUID()
        leaving = going
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = StudioTheme.rewriteRise
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainThread.call {
                guard let self, self.leaving == going else { return }
                self.finishLeaving()
            }
        })
    }

    /// The end of a way out: the card is gone and ready for the next paragraph. A card that was asked
    /// for again is not leaving, and stays.
    func finishLeaving() {
        guard leaving != nil else { return }
        leaving = nil
        isHidden = true
        alphaValue = 1
    }

    /// Takes back a way out that is still fading: another pass puts the old paragraph away and has the
    /// next one a moment later. Only an animation replaces an animation, so this is one that takes no
    /// time.
    private func stay() {
        guard leaving != nil else { return }
        leaving = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            animator().alphaValue = 1
        }
    }

    override func layout() {
        super.layout()
        let pad: CGFloat = 16
        let width = bounds.width - 2 * pad
        let headlineHeight = StudioTheme.height(of: .panelLabel)
        headline.frame = NSRect(x: pad, y: 14, width: width, height: headlineHeight)
        let bottom = bounds.height - 14
        let rowHeight: CGFloat = 28
        let buttonsY = bottom - rowHeight
        var x = pad
        if !use.isHidden {
            let size = use.fittingSize
            use.frame = NSRect(x: x, y: buttonsY, width: size.width, height: rowHeight)
            x += size.width + 8
        }
        let keepSize = keep.fittingSize
        keep.frame = NSRect(x: x, y: buttonsY, width: keepSize.width, height: rowHeight)
        x += keepSize.width + 8
        if !again.isHidden {
            let size = again.fittingSize
            again.frame = NSRect(x: x, y: buttonsY, width: size.width, height: rowHeight)
            x += size.width + 12
        }
        if !instruction.isHidden {
            instruction.frame = NSRect(x: x, y: buttonsY, width: max(0, bounds.width - pad - x), height: rowHeight)
        }
        let textTop = 14 + headlineHeight + 8
        scroll.frame = NSRect(x: pad, y: textTop, width: width, height: max(0, buttonsY - 10 - textTop))
        text.frame.size.width = scroll.contentSize.width
    }

    @objc private func usePressed() { onUse?() }
    @objc private func keepPressed() { onKeep?() }
    @objc private func againPressed() { onAgain?() }

    @objc private func revisePressed() {
        let line = instruction.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        instruction.stringValue = ""
        onRevise?(line)
    }
}

extension StudioGoButton: KeyPieced {
    var keyPieces: [KeyPiece] {
        guard isEnabled else { return [] }
        let main = KeyPiece(frame: mainRect, words: mode == .stop ? ImageGenWords.stopTitle : title)
        return showsSeveral ? [main, KeyPiece(frame: severalRect, words: ImageGenJobWords.severalTitle)] : [main]
    }
}

extension StudioEnhanceControl: KeyPieced {
    var keyPieces: [KeyPiece] {
        guard state != .disabled else { return [] }
        let edge = bounds.width - Self.chevronWidth
        let list = KeyPiece(
            frame: NSRect(x: edge, y: 0, width: Self.chevronWidth, height: bounds.height),
            words: ImageGenWords.enhanceLookingTitle)
        guard state != .writing, state != .looking else { return [list] }
        return [KeyPiece(frame: NSRect(x: 0, y: 0, width: edge, height: bounds.height), words: title), list]
    }
}
