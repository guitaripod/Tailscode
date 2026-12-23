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
    private var shown: [String: ColosseumButton] = [:]

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Colosseum")
        heading.setAccessibilityElement(true)
        heading.setAccessibilityRole(.staticText)
        addSubview(heading)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Lays a button over each of `controls`, keeping the ones that are already there.
    func show(_ controls: [ColosseumControl]) {
        let fresh = Set(controls.map(\.id))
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

    /// The agents as they stand, a row at a time.
    var agents: [ColosseumControl] {
        order.compactMap(\.control).filter { $0.kind == .agent }.sorted { ($0.rect.y, $0.rect.x) < ($1.rect.y, $1.rect.x) }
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
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        focusRingType = .none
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
    }

    /// Whether an approval is being held on it.
    var isBeingHeld: Bool { hold != nil }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// A pointer that presses one leaves the keyboard where it was.
    override var acceptsFirstResponder: Bool { NSApp.currentEvent?.type != .leftMouseDown }
    override var canBecomeKeyView: Bool { window != nil && !isHiddenOrHasHiddenAncestor }

    override func becomeFirstResponder() -> Bool {
        owner?.handlers.hover(control?.id)
        return true
    }

    override func resignFirstResponder() -> Bool {
        letGo()
        owner?.handlers.hover(nil)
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
