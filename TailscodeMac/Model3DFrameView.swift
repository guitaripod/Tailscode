import AppKit
import CodingAgentKit
import TailscodeCore

/// A 3D model under a pointer: what a drag, a scroll and a press do to it, the name of the part the
/// pointer is on, and the words it says at its foot.
///
/// It answers the hands Blender taught: a drag turns it, shift slides it, two fingers spread bring it
/// near. In a card a scroll is the page's; open at full size it turns the model and a wheel brings it
/// near. It never takes the keyboard from the message somebody is writing.
@MainActor
final class Model3DFrameView: NSView {
    let surface = Model3DSurface(frame: .zero)
    let isLarge: Bool
    /// A part was pressed.
    var onPart: ((String) -> Void)?
    var onOpen: (() -> Void)?
    var onMenu: (() -> NSMenu?)?
    /// Something its buttons show has changed.
    var onChange: (() -> Void)?
    /// It left the window it was in.
    var onLeave: ((Model3DFrameView) -> Void)?

    private let chip = Chip()
    private var saying: Task<Void, Never>?
    private var pressedAt: NSPoint?
    private var isDragging = false
    private var lit: String?
    private var foot: NSLayoutConstraint!
    private static var hasShownHint = false
    /// How far over the foot of the frame it speaks, for whoever lays buttons there.
    var chipLift: CGFloat {
        get { -foot.constant }
        set { foot.constant = -newValue }
    }

    init(isLarge: Bool) {
        self.isLarge = isLarge
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = true
        for view in [surface, chip] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let edge = isLarge ? MacTheme.Spacing.l : MacTheme.Spacing.s
        foot = chip.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -edge)
        NSLayoutConstraint.activate([
            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor),
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            isLarge
                ? chip.centerXAnchor.constraint(equalTo: centerXAnchor)
                : chip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: edge),
            chip.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: edge),
            chip.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: isLarge ? -edge : -44),
            foot,
        ])
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInActiveApp, .inVisibleRect],
                owner: self, userInfo: nil))
        wearTheme()
        surface.onLit = { [weak self] in self?.light($0) }
        surface.onTrouble = { [weak self] in self?.say($0, isDone: false) }
        surface.onPlaying = { [weak self] in self?.onChange?() }
        surface.onMoved = { [weak self] in self?.onChange?() }
        surface.onSleep = { [weak self] in
            self?.hush()
            self?.onChange?()
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityHelp(Model3DReading.turnHint)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        wearTheme()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { onLeave?(self) }
    }

    private func wearTheme() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.canvasRaised.cgColor
            guard let accent = MacTheme.Color.accent.usingColorSpace(.sRGB) else { return }
            surface.accent = SIMD3(
                Float(accent.redComponent), Float(accent.greenComponent), Float(accent.blueComponent))
        }
        chip.repaint()
    }

    /// Says what it shows, for whoever cannot see it.
    func relabel() {
        guard let file = surface.file else { return }
        setAccessibilityLabel(
            Model3DReading.spoken(name: MediaTileReading.name(of: file), facts: surface.held?.facts))
    }

    /// The live model stands: the first one of a run says what it answers to.
    func cameToLife() {
        onChange?()
        guard !Self.hasShownHint else { return }
        Self.hasShownHint = true
        say(Model3DReading.turnHint, for: 3.5)
    }

    func say(_ words: String, isDone: Bool) {
        say(words, for: isDone ? 1.6 : 4)
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Words over the foot of the frame for a while.
    private func say(_ words: String, for seconds: Double) {
        chip.show(words, isPart: false)
        saying?.cancel()
        saying = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled else { return }
            self.saying = nil
            if let lit = self.lit { self.chip.show(lit, isPart: true) } else { self.hush() }
        }
    }

    private func hush() {
        saying?.cancel()
        saying = nil
        chip.hide()
    }

    /// The part under the pointer is named beside it being lit. What was just done to one is read out
    /// first: the pointer is still on the part that was pressed.
    private func light(_ part: String?) {
        guard part != lit else { return }
        let isSamePlace = part == nil || lit == nil
        lit = part
        pointAtPart()
        guard let part else {
            if saying == nil { hush() }
            return
        }
        if isSamePlace, saying != nil, pressedAt != nil { return }
        saying?.cancel()
        saying = nil
        chip.show(part, isPart: true)
    }
}

extension Model3DFrameView {
    /// How far a held button moves before it is a drag and no longer a press.
    private static let slack: CGFloat = 3

    private func place(_ event: NSEvent) -> NSPoint { surface.convert(event.locationInWindow, from: nil) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { bounds.fill() }

    override func mouseDown(with event: NSEvent) {
        pressedAt = event.locationInWindow
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressedAt else { return }
        let now = event.locationInWindow
        if !isDragging {
            guard hypot(now.x - pressedAt.x, now.y - pressedAt.y) >= Self.slack else { return }
            isDragging = true
            NSCursor.closedHand.set()
        }
        let step = CGSize(width: event.deltaX, height: event.deltaY)
        if event.modifierFlags.contains(.shift) { surface.slide(by: step) } else { surface.drag(by: step) }
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressedAt = nil }
        guard pressedAt != nil else { return }
        guard !isDragging else {
            isDragging = false
            surface.letGo()
            surface.hover(at: bounds.contains(convert(event.locationInWindow, from: nil)) ? place(event) : nil)
            return pointAtPart()
        }
        press(at: place(event), isSecond: event.clickCount > 1)
    }

    override func otherMouseDragged(with event: NSEvent) {
        surface.slide(by: CGSize(width: event.deltaX, height: event.deltaY))
    }

    override func otherMouseUp(with event: NSEvent) { surface.letGo() }

    /// A press on the picture brings the model to life, one on a part names it, and two beside the model
    /// turn it back to how it opened. The second of two on a part does nothing: it would take out the
    /// name the first put in.
    private func press(at point: NSPoint, isSecond: Bool) {
        guard surface.isLive else { return surface.wake() }
        if let part = surface.part(at: point) {
            if !isSecond { onPart?(part) }
        } else if isSecond, surface.isMoved {
            surface.goHome()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard isLarge else { return super.scrollWheel(with: event) }
        guard event.momentumPhase == [] else { return }
        let step = CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY)
        let brings = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control)
        guard event.hasPreciseScrollingDeltas, !brings else {
            let notch = event.hasPreciseScrollingDeltas ? Double(step.height) / 160 : Double(step.height) / 8
            if notch != 0 { surface.zoom(by: exp(notch)) }
            return
        }
        if step != .zero {
            if event.modifierFlags.contains(.shift) { surface.slide(by: step) } else { surface.drag(by: step) }
        }
        if !event.phase.isDisjoint(with: [.ended, .cancelled]) { surface.letGo() }
    }

    override func magnify(with event: NSEvent) {
        if event.magnification != 0 { surface.pinch(by: 1 + Double(event.magnification)) }
        if !event.phase.isDisjoint(with: [.ended, .cancelled]) { surface.letGo() }
    }

    override func smartMagnify(with event: NSEvent) { surface.goHome() }

    override func mouseEntered(with event: NSEvent) { surface.hover(at: place(event)) }
    override func mouseMoved(with event: NSEvent) { surface.hover(at: place(event)) }
    override func mouseExited(with event: NSEvent) { surface.hover(at: nil) }
    override func cursorUpdate(with event: NSEvent) { pointAtPart() }

    private func pointAtPart() {
        guard let window, !isDragging else { return }
        guard bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
        (lit == nil ? NSCursor.openHand : .pointingHand).set()
    }

    override func menu(for event: NSEvent) -> NSMenu? { onMenu?() }

    override func keyDown(with event: NSEvent) {
        let step = 0.08
        switch event.keyCode {
        case 123: surface.nudge(across: step, down: 0)
        case 124: surface.nudge(across: -step, down: 0)
        case 126: surface.nudge(across: 0, down: step)
        case 125: surface.nudge(across: 0, down: -step)
        case 36, 49: _ = accessibilityPerformPress()
        default:
            switch event.charactersIgnoringModifiers {
            case "+", "=": surface.zoom(by: 1.2)
            case "-": surface.zoom(by: 1 / 1.2)
            case "0": surface.goHome()
            default: super.keyDown(with: event)
            }
        }
    }

    override func accessibilityPerformPress() -> Bool {
        if !surface.isLive { surface.wake() } else { onOpen?() }
        return true
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        var actions: [NSAccessibilityCustomAction] = []
        if let onOpen, !isLarge { actions.append(RowKit.verb(Model3DReading.openTitle, run: onOpen)) }
        if surface.canPlay {
            let title = surface.isPlaying ? Model3DReading.pauseTitle : Model3DReading.playTitle
            actions.append(RowKit.verb(title) { [weak self] in
                self.map { $0.surface.play(!$0.surface.isPlaying) }
            })
        }
        return actions
            + surface.partNames.prefix(Self.mostSpokenParts).map { part in
                RowKit.verb(part) { [weak self] in self?.onPart?(part) }
            }
    }

    /// The parts a screen reader is offered by name: more than this is a list nobody listens to.
    private static let mostSpokenParts = 24
}

extension Model3DFrameView {
    /// A few words on a ground of their own, readable over any picture.
    private final class Chip: NSView {
        private let label = NSTextField(labelWithString: "")
        private var isPart = false

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.cornerRadius = 7
            layer?.cornerCurve = .continuous
            alphaValue = 0
            label.lineBreakMode = .byWordWrapping
            label.maximumNumberOfLines = 2
            label.translatesAutoresizingMaskIntoConstraints = false
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
                label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
                label.topAnchor.constraint(equalTo: topAnchor, constant: 4),
                label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            ])
            setAccessibilityElement(false)
            label.setAccessibilityElement(false)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ words: String, isPart: Bool) {
            self.isPart = isPart
            label.stringValue = words
            let face = MacTheme.Ramp.font(.panelFootnote)
            label.font = isPart ? .monospacedSystemFont(ofSize: face.pointSize, weight: .medium) : face
            repaint()
            layer?.removeAllAnimations()
            alphaValue = 1
        }

        func hide() {
            guard alphaValue > 0 else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                animator().alphaValue = 0
            }
        }

        func repaint() {
            label.textColor = isPart ? MacTheme.Color.onAccent : MacTheme.Color.label
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.backgroundColor =
                    (isPart ? MacTheme.Color.accent : MacTheme.Color.canvas.withAlphaComponent(0.88)).cgColor
            }
        }
    }
}
