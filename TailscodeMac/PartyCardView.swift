import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore

/// Every number the party's popover is laid out from, scaled by the type size in force so a larger
/// scale widens the cards rather than crushing the words in them.
@MainActor
enum PartyMetrics {
    static var scale: CGFloat { MacTheme.UIScale.factor }
    static var width: CGFloat { 3 * cardWidth + 2 * gap + 2 * inset }
    static var inset: CGFloat { 14 * scale }
    static var gap: CGFloat { 8 * scale }
    static var cardWidth: CGFloat { ((684 * scale - 2 * inset - 2 * gap) / 3).rounded() }
    static var baseHeight: CGFloat { 100 * scale }
    static var pad: CGFloat { 11 * scale }
    static var radius: CGFloat { 14 * scale }
    static var mark: CGFloat { 30 * scale }
    static var hollowMark: CGFloat { 28 * scale }
    static var barWidth: CGFloat { 3 * scale }
    static var barGap: CGFloat { 2 * scale }
    static var barsSize: NSSize {
        NSSize(width: 5 * barWidth + 4 * barGap, height: 13 * scale)
    }
    static var textWidth: CGFloat { cardWidth - 2 * pad }

    static var titleFont: NSFont { .systemFont(ofSize: 14 * scale, weight: .semibold) }
    static var placeFont: NSFont { .systemFont(ofSize: 11 * scale) }
    static var levelFont: NSFont { .systemFont(ofSize: 11 * scale, weight: .medium) }
    static var noteFont: NSFont { .systemFont(ofSize: 10.5 * scale, weight: .semibold) }
    static var chipFont: NSFont { .systemFont(ofSize: 10.5 * scale, weight: .medium) }
    static var slotFont: NSFont { .systemFont(ofSize: 12.5 * scale) }
    static var headFont: NSFont { .systemFont(ofSize: 10 * scale, weight: .bold) }
    static var rowFont: NSFont { .systemFont(ofSize: 13 * scale, weight: .semibold) }

    static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }

    /// The height `text` takes in a label `width` wide in `font`, never more than `maxLines`
    /// lines: a name wraps rather than being cut, and the card is as tall as the longest of them
    /// needs. A label sets its words two points in from each edge, so the words are measured in
    /// the room they really have; measured at the label's own width, a line that only just fits
    /// was counted as one and drawn as two, with the second cut off.
    static func height(of text: String, font: NSFont, width: CGFloat, maxLines: Int) -> CGFloat {
        guard !text.isEmpty, width > 4 else { return 0 }
        let rect = (text as NSString).boundingRect(
            with: NSSize(width: width - 4, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
        let line = lineHeight(font)
        return min(max(ceil(rect.height), line), line * CGFloat(maxLines))
    }

    static func width(of text: String, font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The key that takes a slot while the party is open. The chord that takes it from the chat
    /// itself is longer and is the Model menu's to say; on the card it crowded the name.
    static func chordText(_ slot: Int) -> String { "⌘\(slot + 1)" }

    static func chordSize(_ slot: Int) -> NSSize {
        KeycapView([.cap(chordText(slot), .plain)]).intrinsicContentSize
    }

    /// The house colour of the model behind a card, or the quiet register for one that has none.
    static func hue(of card: PartyCard) -> NSColor {
        card.chip.map(MacTheme.Color.modelIdentity) ?? MacTheme.Color.secondaryLabel
    }

    /// What a card needs at the popover's width: the name beside the mark, the place under them
    /// across the whole card, and the level's line at the foot, each as tall as its words are
    /// when wrapped.
    struct Measure {
        let titleHeight: CGFloat
        let titleWidth: CGFloat
        let placeHeight: CGFloat
        let height: CGFloat
    }

    static var footHeight: CGFloat { max(barsSize.height, lineHeight(levelFont)) }

    static func measure(_ card: PartyCard) -> Measure {
        guard !card.isHollow else {
            return Measure(titleHeight: 0, titleWidth: 0, placeHeight: 0, height: baseHeight)
        }
        let titleWidth = textWidth - mark - 9 * scale - chordSize(card.slot).width - 8 * scale
        let title = height(of: card.title, font: titleFont, width: titleWidth + 4, maxLines: 2)
        let place = height(of: card.place, font: placeFont, width: textWidth + 4, maxLines: 3)
        let needed = pad + max(mark, title) + 5 * scale + place + 6 * scale + footHeight + pad - 2 * scale
        return Measure(
            titleHeight: title, titleWidth: titleWidth, placeHeight: place,
            height: max(baseHeight, ceil(needed)))
    }
}

/// The five bars that say how hard a model thinks, climbing left to right, the first `lit` in the
/// card's colour and the rest in the quiet register.
@MainActor
final class PartyBarsView: NSView {
    var lit = 0 {
        didSet { needsDisplay = true }
    }
    var hue: NSColor = MacTheme.Color.accent {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let heights: [CGFloat] = [5, 7, 9, 11, 13]
        let scale = PartyMetrics.scale
        for (index, base) in heights.enumerated() {
            let x = CGFloat(index) * (PartyMetrics.barWidth + PartyMetrics.barGap)
            let bar = NSRect(
                x: x, y: 0, width: PartyMetrics.barWidth, height: base * scale)
            (index < lit ? hue : MacTheme.Color.tertiaryLabel.withAlphaComponent(0.4)).setFill()
            NSBezierPath(roundedRect: bar, xRadius: 1 * scale, yRadius: 1 * scale).fill()
        }
    }
}

/// The card's own surface. Flipped so its parts are placed from the top down, the way the card is
/// read.
private final class PartyFace: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// What a card carried by hand reports to the grid that holds it.
enum PartyDrag {
    case began(NSPoint)
    case moved(NSPoint)
    case ended(NSPoint)
}

/// One slot of the party: the creature of the model's maker beside the name a person gave it or the
/// model's own word, the slot's chord in the corner, under them where it runs (the server, its
/// agent and the door), and at the foot the level with whatever would stop a take said opposite.
///
/// It is a control in the sense that matters: one focusable thing that takes a press, answers to
/// the arrows, Return and Space, and speaks `card.spoken`. There is no mode to turn on first: a
/// press takes it, a drag carries it to another slot, and everything else about it is on its
/// own menu, where its name is edited in place.
@MainActor
final class PartyCardView: NSView {
    private(set) var card: PartyCard
    /// Whether the six are being asked a question, which a press answers and a drag is no part of.
    private(set) var isAsking = false
    var onPress: ((PartyCardView) -> Void)?
    var onRename: ((PartyCardView, String) -> Void)?
    var onDrag: ((PartyCardView, PartyDrag) -> Void)?
    var onKey: ((PartyCardView, NSEvent) -> Bool)?
    var onFocus: ((PartyCardView) -> Void)?
    var onMenu: ((PartyCardView) -> NSMenu?)?

    private let face = PartyFace()
    private let mark = PartyMarkView()
    private var chord: KeycapView?
    private let titleField = NSTextField()
    private let placeLabel = NSTextField(wrappingLabelWithString: "")
    private let slotLabel = NSTextField(labelWithString: "")
    private let bars = PartyBarsView()
    private let levelLabel = NSTextField(labelWithString: "")
    private let noteLabel = NSTextField(labelWithString: "")
    private let dash = CAShapeLayer()
    private let underline = NSView()
    private var hovered = false
    private var pressed = false
    private var breathing = false
    /// Whether the in-use halo's animation is on the card now, so a redraw that asks for the same
    /// breath leaves the one already running instead of restarting it from the top.
    private var breathDrawn: Bool?
    /// Whether the card has been drawn at all, so the first reading is applied even when it is
    /// the hollow slot the view was built as.
    private var painted = false
    private var measured: PartyMetrics.Measure
    private var renameCancelled = false
    var isDropTarget = false {
        didSet { restyle() }
    }

    init(card: PartyCard) {
        self.card = card
        measured = PartyMetrics.measure(card)
        super.init(frame: .zero)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        wantsLayer = true
        addSubview(face)
        face.wantsLayer = true
        face.layer?.cornerCurve = .continuous
        face.layer?.masksToBounds = false
        dash.fillColor = nil
        dash.lineWidth = 1.5
        dash.lineDashPattern = [5, 4]
        face.layer?.addSublayer(dash)
        titleField.font = PartyMetrics.titleFont
        titleField.isBordered = false
        titleField.isBezeled = false
        titleField.drawsBackground = false
        titleField.focusRingType = .none
        titleField.lineBreakMode = .byWordWrapping
        titleField.cell?.wraps = true
        titleField.cell?.isScrollable = false
        titleField.cell?.usesSingleLineMode = false
        titleField.maximumNumberOfLines = 2
        titleField.isEditable = false
        titleField.isSelectable = false
        titleField.delegate = self
        placeLabel.isSelectable = false
        placeLabel.font = PartyMetrics.placeFont
        placeLabel.maximumNumberOfLines = 3
        placeLabel.textColor = MacTheme.Color.secondaryLabel
        levelLabel.font = PartyMetrics.levelFont
        levelLabel.textColor = MacTheme.Color.secondaryLabel
        levelLabel.lineBreakMode = .byClipping
        noteLabel.font = PartyMetrics.noteFont
        noteLabel.alignment = .right
        noteLabel.lineBreakMode = .byClipping
        slotLabel.font = PartyMetrics.slotFont
        slotLabel.alignment = .center
        slotLabel.textColor = MacTheme.Color.secondaryLabel
        underline.wantsLayer = true
        underline.layer?.cornerRadius = 1
        underline.isHidden = true
        for view in [
            mark, titleField, underline, placeLabel, slotLabel, bars, levelLabel, noteLabel,
        ] as [NSView] {
            face.addSubview(view)
        }
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil))
        focusRingType = .exterior
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        apply(card, asking: false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(
            roundedRect: bounds, xRadius: PartyMetrics.radius, yRadius: PartyMetrics.radius
        ).fill()
    }

    override func becomeFirstResponder() -> Bool {
        onFocus?(self)
        noteFocusRingMaskChanged()
        return true
    }

    override func resignFirstResponder() -> Bool {
        noteFocusRingMaskChanged()
        return true
    }

    var needed: CGFloat { measured.height }
    var isRenaming: Bool { titleField.currentEditor() != nil }

    /// What the card shows is always the reading's: a rename in flight is put back to the kept
    /// name the moment the party changes, so what is on screen is what was saved. A reading the
    /// card already wears is dropped here, because a streaming turn used to hand every card the
    /// same fifteen writes per frame.
    func apply(_ fresh: PartyCard, asking: Bool) {
        guard !painted || fresh != card || asking != isAsking else { return }
        painted = true
        card = fresh
        isAsking = asking
        measured = PartyMetrics.measure(fresh)
        let hue = PartyMetrics.hue(of: fresh)
        if fresh.isHollow { mark.showHollow() } else { mark.show(fresh.mark, away: fresh.isAway) }
        bars.hue = hue
        bars.lit = fresh.bars
        bars.isHidden = fresh.isHollow || !fresh.takesLevels
        showChord(fresh)
        titleField.isHidden = fresh.isHollow
        placeLabel.isHidden = fresh.isHollow
        slotLabel.isHidden = !fresh.isHollow
        if !isRenaming { titleField.stringValue = fresh.title }
        titleField.textColor = MacTheme.Color.label
        placeLabel.stringValue = fresh.place
        levelLabel.isHidden = fresh.isHollow || fresh.level == nil
        levelLabel.stringValue = fresh.level ?? ""
        let note = fresh.isInUse ? Localized.text("in use") : fresh.note
        noteLabel.isHidden = fresh.isHollow || note == nil
        noteLabel.stringValue = note ?? ""
        noteLabel.textColor =
            fresh.isInUse ? hue : fresh.isAway ? MacTheme.Color.secondaryLabel : MacTheme.Color.danger
        slotLabel.stringValue = Localized.text("Add to slot %d", fresh.slot + 1)
        setAccessibilityLabel(fresh.spoken)
        face.alphaValue = fresh.isAway ? 0.55 : 1
        needsLayout = true
        restyle()
        applyBreathing()
    }

    /// The slot's chord as a key, drawn once for the slot the card stands in: a card keeps its
    /// place for as long as it lives, so the key is made again only if that ever changes.
    private func showChord(_ fresh: PartyCard) {
        let wanted = fresh.isHollow ? nil : PartyMetrics.chordText(fresh.slot)
        guard wanted != chord?.accessibilityLabel() else { return }
        chord?.removeFromSuperview()
        chord = wanted.map { KeycapView([.cap($0, .plain)]) }
        if let chord {
            chord.alphaValue = 0.75
            face.addSubview(chord)
        }
    }

    /// The words the card shows, for a check that reads it as a person would.
    var shownWords: [String] {
        [titleField, placeLabel, levelLabel, noteLabel].filter { !$0.isHidden }.map(\.stringValue)
    }

    override func layout() {
        super.layout()
        face.frame = bounds
        let scale = PartyMetrics.scale
        let pad = PartyMetrics.pad
        let width = bounds.width
        if card.isHollow {
            let size = PartyMetrics.hollowMark
            let label = PartyMetrics.lineHeight(PartyMetrics.slotFont)
            let top = (bounds.height - size - 6 * scale - label) / 2
            mark.frame = NSRect(x: (width - size) / 2, y: top, width: size, height: size)
            slotLabel.frame = NSRect(
                x: pad, y: top + size + 6 * scale, width: width - 2 * pad, height: label)
        } else {
            let size = PartyMetrics.mark
            let head = max(size, measured.titleHeight)
            mark.frame = NSRect(x: pad, y: pad + (head - size) / 2, width: size, height: size)
            if let chord {
                let key = chord.intrinsicContentSize
                chord.frame = NSRect(
                    x: width - pad - key.width + 2 * scale, y: pad - 2 * scale, width: key.width,
                    height: key.height)
            }
            let titleX = pad + size + 9 * scale
            titleField.frame = NSRect(
                x: titleX - 2, y: pad + (head - measured.titleHeight) / 2,
                width: measured.titleWidth + 4, height: measured.titleHeight)
            underline.frame = NSRect(
                x: titleX, y: titleField.frame.maxY, width: measured.titleWidth, height: 1.5 * scale)
            placeLabel.frame = NSRect(
                x: pad - 2, y: pad + head + 5 * scale, width: PartyMetrics.textWidth + 4,
                height: measured.placeHeight)
            let foot = PartyMetrics.footHeight
            let footY = bounds.height - pad + 2 * scale - foot
            var x = pad
            if !bars.isHidden {
                bars.frame = NSRect(
                    x: x, y: footY + (foot - PartyMetrics.barsSize.height) / 2,
                    width: PartyMetrics.barsSize.width, height: PartyMetrics.barsSize.height)
                x += PartyMetrics.barsSize.width + 6 * scale
            }
            let line = PartyMetrics.lineHeight(PartyMetrics.levelFont)
            let note = noteLabel.isHidden
                ? 0 : PartyMetrics.width(of: noteLabel.stringValue, font: PartyMetrics.noteFont) + 4
            noteLabel.frame = NSRect(
                x: width - pad - note, y: footY + (foot - line) / 2, width: note, height: line)
            levelLabel.frame = NSRect(
                x: x, y: footY + (foot - line) / 2,
                width: max(0, width - pad - note - 6 * scale - x), height: line)
        }
        face.layer?.cornerRadius = PartyMetrics.radius
        dash.path = CGPath(
            roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), cornerWidth: PartyMetrics.radius,
            cornerHeight: PartyMetrics.radius, transform: nil)
        dash.frame = bounds
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func restyle() {
        guard let layer = face.layer else { return }
        let hue = PartyMetrics.hue(of: card)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dash.isHidden = !card.isHollow
            dash.strokeColor = MacTheme.Color.tertiaryLabel.cgColor
            underline.layer?.backgroundColor = hue.cgColor
            if card.isHollow {
                layer.backgroundColor = NSColor.clear.cgColor
                layer.borderWidth = 0
                layer.shadowOpacity = 0
            } else {
                let lift = hovered || pressed ? 0.09 : 0.05
                layer.backgroundColor = NSColor.labelColor.withAlphaComponent(lift).cgColor
                layer.borderWidth = card.isInUse || isDropTarget ? 2 * PartyMetrics.scale : 1
                layer.borderColor =
                    (isDropTarget
                        ? MacTheme.Color.accent : card.isInUse ? hue : MacTheme.Color.separator)
                    .cgColor
                layer.shadowColor = hue.cgColor
                layer.shadowRadius = 10 * PartyMetrics.scale
                layer.shadowOffset = .zero
                layer.shadowOpacity = card.isInUse && !lifted ? 0.45 : 0
            }
            CATransaction.commit()
        }
    }

    /// While a turn runs, the in-use card's halo swells and settles on the shared absolute clock,
    /// so two cards, or the same card after a redraw, are always at the same point of the breath.
    func setBreathing(_ on: Bool) {
        breathing = on
        applyBreathing()
    }

    /// Reduce Motion was turned on or off while the card stood: the breath is asked for again, so
    /// a halo that was pulsing holds still at once rather than at the party's next change.
    @objc private func motionPreferenceChanged() {
        applyBreathing()
    }

    private func applyBreathing() {
        guard let layer = face.layer else { return }
        let wanted = breathing && card.isInUse && EffortHeat.motionAllowed
        guard wanted != breathDrawn else { return }
        breathDrawn = wanted
        layer.removeAnimation(forKey: "breath")
        guard wanted else { return }
        let pulse = TailscodeCore.ActivityPulse(period: 2.6, floor: 0.35)
        let steps = 32
        let animation = CAKeyframeAnimation(keyPath: "shadowOpacity")
        animation.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        animation.values = (0...steps).map { step -> Float in
            Float(0.5 * pulse.intensity(at: Double(step) / Double(steps) * pulse.period))
        }
        animation.duration = pulse.period
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        let phase = pulse.phase(at: Date.timeIntervalSinceReferenceDate)
        animation.beginTime = CACurrentMediaTime() - phase * pulse.period
        layer.add(animation, forKey: "breath")
    }

    private(set) var lifted = false

    /// The card carried by hand: a little larger, a little askew, with a shadow under it. The
    /// transform rides on this view's sublayers because AppKit owns the view layer's own.
    func setLifted(_ on: Bool) {
        guard lifted != on else { return }
        lifted = on
        var transform = CATransform3DIdentity
        if on {
            transform = CATransform3DRotate(CATransform3DMakeScale(1.04, 1.04, 1), 0.03, 0, 0, 1)
        }
        let layer = self.layer
        layer?.sublayerTransform = transform
        face.layer?.shadowColor = on ? NSColor.black.cgColor : PartyMetrics.hue(of: card).cgColor
        face.layer?.shadowRadius = on ? 16 * PartyMetrics.scale : 10 * PartyMetrics.scale
        face.layer?.shadowOffset = on ? CGSize(width: 0, height: -8) : .zero
        face.layer?.shadowOpacity = on ? 0.4 : (card.isInUse ? 0.45 : 0)
        face.layer?.masksToBounds = false
    }

    /// The name becomes a field where it stands, selected, until Return keeps it or Escape
    /// puts the kept one back.
    func focusRename() {
        guard !card.isHollow, let window else { return }
        renameCancelled = false
        titleField.isEditable = true
        titleField.isSelectable = true
        underline.isHidden = false
        window.makeFirstResponder(titleField)
        titleField.currentEditor()?.selectAll(nil)
    }

    private func endRename() {
        titleField.isEditable = false
        titleField.isSelectable = false
        underline.isHidden = true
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
        guard bounds.contains(local) else { return nil }
        if isRenaming, titleField.frame.contains(local) { return titleField }
        return self
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onMenu?(self)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let window else { return }
        let start = event.locationInWindow
        let canDrag = !isAsking && !card.isHollow
        var carried = false
        pressed = true
        restyle()
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp {
                pressed = false
                restyle()
                let point = convert(next.locationInWindow, from: nil)
                if carried {
                    onDrag?(self, .ended(next.locationInWindow))
                } else if bounds.contains(point) {
                    pressUp(at: point)
                }
                return
            }
            let travelled = hypot(
                next.locationInWindow.x - start.x, next.locationInWindow.y - start.y)
            if canDrag, !carried, travelled > 4 {
                carried = true
                onDrag?(self, .began(start))
            }
            if carried { onDrag?(self, .moved(next.locationInWindow)) }
        }
        pressed = false
        restyle()
    }

    private func pressUp(at point: NSPoint) {
        onPress?(self)
    }

    override func keyDown(with event: NSEvent) {
        guard onKey?(self, event) == true else {
            super.keyDown(with: event)
            return
        }
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?(self)
        return true
    }
}

extension PartyCardView: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        let limit = ModelParty.nameLimit
        guard titleField.stringValue.count > limit else { return }
        titleField.stringValue = String(titleField.stringValue.prefix(limit))
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        defer { renameCancelled = false }
        endRename()
        guard !renameCancelled else {
            titleField.stringValue = card.title
            return
        }
        let typed = titleField.stringValue
        titleField.stringValue = card.title
        onRename?(self, typed)
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy selector: Selector
    ) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            window?.makeFirstResponder(self)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            renameCancelled = true
            window?.makeFirstResponder(self)
            return true
        default:
            return false
        }
    }
}
