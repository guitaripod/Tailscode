import AppKit
import TailscodeCore
import TailscodeMetal

/// The world draws what there is to press, and this lays something to press over each: clear, and
/// what VoiceOver and a keyboard find in the picture. Where nothing can be pressed the pointer goes
/// through to the stage.
@MainActor
final class ColosseumButtons: NSView {
    struct Handlers {
        var press: @MainActor (ColosseumControl) -> Void = { _ in }
        /// An approval was let go of before it was held long enough.
        var hint: @MainActor (ColosseumControl) -> Void = { _ in }
        /// The control being pressed, and whether it is being held for an approval.
        var touch: @MainActor (String?, Bool) -> Void = { _, _ in }
        /// The control under the pointer or the keyboard.
        var hover: @MainActor (String?) -> Void = { _ in }
    }

    var handlers = Handlers()
    /// What the world says of itself at its head, for VoiceOver.
    var headline = "" { didSet { if headline != oldValue { heading.setAccessibilityValue(headline) } } }
    /// The controls in the order they are read in.
    private(set) var order: [ColosseumButton] = []
    private let heading = NSView()
    private let ring = KeyRing(radius: 14)
    /// The one the keyboard is on.
    private weak var ringed: ColosseumButton?
    private var shown: [String: ColosseumButton] = [:]
    /// The control the keyboard was on when everything it could go to had left.
    private var gone: ColosseumControl?

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Colosseum")
        heading.setAccessibilityElement(true)
        heading.setAccessibilityRole(.staticText)
        addSubview(heading)
        addSubview(ring)
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(drawRing), name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Lays a button over each of `controls`, keeping the ones that are already there.
    func show(_ controls: [ColosseumControl]) {
        let fresh = Set(controls.map(\.id))
        let held = focused ?? (window?.firstResponder === superview ? gone : nil)
        for (id, button) in shown where !fresh.contains(id) {
            button.letGo()
            if window?.firstResponder === button { window?.makeFirstResponder(superview) }
            button.removeFromSuperview()
            shown[id] = nil
        }
        order = controls.sorted { Self.rank($0.kind) < Self.rank($1.kind) }.map { control in
            let button = shown[control.id] ?? make(control)
            button.show(control)
            return button
        }
        setAccessibilityChildrenInNavigationOrder([heading] + order)
        heading.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 44)
        chain()
        keepFocus(from: held)
        drawRing()
    }

    /// The light the world puts on a control is enough beside a pointer. The keyboard has none, so what
    /// it is on is ringed as well.
    fileprivate func keyboardIs(on button: ColosseumButton?) {
        ringed = button
        handlers.hover(button?.control?.id)
        drawRing()
    }

    @objc private func drawRing() {
        ring.stand(around: window?.isKeyWindow == true ? ringed?.frame : nil)
    }

    /// Where the ring is, for a check.
    var ringPlace: NSRect? { ring.isHidden ? nil : ring.frame }

    /// Gives the keyboard back once the controls have been laid again without the one it was on.
    private func keepFocus(from was: ColosseumControl?) {
        gone = nil
        guard let was, focused == nil else { return }
        if let next = ColosseumWalk.instead(of: was, in: controls) { stand(on: next) } else { gone = was }
    }

    /// Tab goes through them in the order they are read in, and round again by way of the stage.
    private func chain() {
        guard let stage = superview else { return }
        var last: NSView = stage
        for button in order {
            last.nextKeyView = button
            last = button
        }
        last.nextKeyView = stage
    }

    private var controls: [ColosseumControl] { order.compactMap(\.control) }

    /// The control that has the keyboard.
    private var focused: ColosseumControl? { order.first { $0 === window?.firstResponder }?.control }

    /// The agents as they stand, a row at a time.
    var agents: [ColosseumControl] { ColosseumWalk.agents(controls) }

    /// The first nine agents, each with the digit that looks closer at it. One whose corner lies under a
    /// closer look at another has nowhere to show its own.
    var numbered: [(view: NSView, frame: NSRect, tag: KeyTag)] {
        let root = window.flatMap(KeyFinder.root)
        return agents.prefix(9).enumerated().compactMap { index, agent in
            guard let button = shown[agent.id], let key = SurfaceKey("\(index + 1)") else { return nil }
            let frame = button.convert(button.bounds, to: nil)
            guard root?.hitTest(NSPoint(x: frame.minX + 8, y: frame.maxY - 8)) === button else { return nil }
            return (button, frame, .key(key))
        }
    }

    /// Takes the keyboard to what stands that way, and leaves it where it is when nothing does.
    func walk(_ way: ColosseumWalk.Way) {
        if let next = ColosseumWalk.beside(focused?.id, way, in: controls) { stand(on: next) }
    }

    private func stand(on control: ColosseumControl) {
        if let button = shown[control.id] { window?.makeFirstResponder(button) }
    }

    /// Whether an approval is being held on one of them.
    var isHolding: Bool { order.contains(where: \.isBeingHeld) }

    /// Ends whatever is being pressed, for nothing: the world is going, or nobody can see it.
    func letGo() { order.forEach { $0.letGo() } }

    /// The one at `point`, the foremost first.
    func button(at point: NSPoint) -> ColosseumButton? {
        order.filter { $0.frame.contains(point) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    func button(_ kind: ColosseumControl.Kind, of agent: String = "") -> ColosseumButton? {
        order.first { $0.control?.kind == kind && $0.control?.agent == agent }
    }

    private func make(_ control: ColosseumControl) -> ColosseumButton {
        let button = ColosseumButton(owner: self)
        shown[control.id] = button
        addSubview(button)
        return button
    }

    /// The agents first, then what they ask, then the stands and the corner.
    private static func rank(_ kind: ColosseumControl.Kind) -> Int {
        switch kind {
        case .agent, .approve, .deny, .answer: return 0
        case .chip: return 1
        case .more, .close, .room, .sound: return 2
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        return button(at: convert(point, from: superview))
    }
}

/// One clear button. An approval has to be held, with the pointer or on the keyboard, and fires at the
/// end of the hold rather than when it is let go of.
@MainActor
final class ColosseumButton: NSControl {
    private(set) var control: ColosseumControl?
    private weak var owner: ColosseumButtons?
    private var hold: Task<Void, Never>?

    init(owner: ColosseumButtons) {
        self.owner = owner
        super.init(frame: .zero)
        focusRingType = .none
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit { hold?.cancel() }

    func show(_ control: ColosseumControl) {
        guard control != self.control else { return }
        self.control = control
        frame = control.rect.rect
        padGround = control.kind == .approve ? .holdsItself : .plain
        setAccessibilityLabel(control.label)
        setAccessibilityValue(control.value)
        setAccessibilityRole(control.kind == .more ? .menuButton : .button)
        setAccessibilityIdentifier("colosseum." + control.id)
        answers(to: control.key)
    }

    /// Whether an approval is being held on it.
    var isBeingHeld: Bool { hold != nil }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// A pointer that presses one leaves the keyboard where it was.
    override var acceptsFirstResponder: Bool { NSApp.currentEvent?.type != .leftMouseDown }
    override var canBecomeKeyView: Bool { window != nil && !isHiddenOrHasHiddenAncestor }

    override func becomeFirstResponder() -> Bool {
        owner?.keyboardIs(on: self)
        return true
    }

    override func resignFirstResponder() -> Bool {
        letGo()
        owner?.keyboardIs(on: nil)
        return true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }

    override func mouseDown(with event: NSEvent) {
        takeHold()
        if control?.kind == .more { finish(true) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        letGo()
    }

    override func mouseUp(with event: NSEvent) {
        guard control?.kind != .more else { return }
        finish(bounds.contains(convert(event.locationInWindow, from: nil)))
    }

    /// The button of a controller that presses is down on it.
    func padDown() { takeHold() }

    /// It came up, or was cut short.
    func padUp(isCut: Bool) { if isCut { letGo() } else { finish(true) } }

    override func keyDown(with event: NSEvent) {
        guard Self.presses(event) else { return super.keyDown(with: event) }
        guard !event.isARepeat else { return }
        if countsOnceHeld { KeyLayer.shared.grip(self, by: event.keyCode) }
        takeHold()
    }

    override func keyUp(with event: NSEvent) {
        guard Self.presses(event) else { return super.keyUp(with: event) }
        finish(true)
    }

    private static func presses(_ event: NSEvent) -> Bool {
        event.modifierFlags.isDisjoint(with: [.command, .control, .option]) && [" ", "\r", "\u{3}"].contains(event.charactersIgnoringModifiers)
    }

    private var isPressed = false

    private func takeHold() {
        guard let control, let owner, !isPressed else { return }
        isPressed = true
        let holds = control.kind == .approve
        owner.handlers.touch(control.id, holds)
        guard holds else { return }
        hold = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ColosseumWorld.holds))
            guard !Task.isCancelled, let self else { return }
            self.letGo()
            self.owner?.handlers.press(control)
        }
    }

    private func finish(_ isInside: Bool) {
        guard isPressed, let control, let owner else { return }
        let wasHeld = hold != nil
        letGo()
        if wasHeld { owner.handlers.hint(control) } else if isInside, control.kind != .approve { owner.handlers.press(control) }
    }

    /// Ends a press that is under way, for nothing.
    func letGo() {
        guard isPressed else { return }
        isPressed = false
        hold?.cancel()
        hold = nil
        owner?.handlers.touch(nil, false)
    }

    /// Whoever does not see the hold does not have to do it.
    override func accessibilityPerformPress() -> Bool {
        guard let control else { return false }
        owner?.handlers.press(control)
        return true
    }
}

extension ColosseumButton: KeyHeld {
    var countsOnceHeld: Bool { control?.kind == .approve }
    func keyTakesHold() { takeHold() }
    func keyLetsGo() { finish(true) }
}
