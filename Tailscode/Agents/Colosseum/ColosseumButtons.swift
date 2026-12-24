import TailscodeCore
import TailscodeMetal
import UIKit

/// The world draws what there is to press, and this lays something to press over each: clear, at
/// least as large as a fingertip, and what VoiceOver, a pointer and a keyboard find in the picture.
/// Where nothing can be pressed a touch goes through.
@MainActor
final class ColosseumButtons: UIView {
    struct Handlers {
        var press: @MainActor (ColosseumControl) -> Void = { _ in }
        /// An approval was let go of before it was held long enough.
        var hint: @MainActor (ColosseumControl) -> Void = { _ in }
        /// The control a finger is on, and whether it is being held for an approval.
        var touch: @MainActor (String?, Bool) -> Void = { _, _ in }
        var hover: @MainActor (String?) -> Void = { _ in }
        var menu: @MainActor () -> UIMenu? = { nil }
    }

    var handlers = Handlers()
    /// What the world says of itself at its head, for VoiceOver.
    var headline = "" { didSet { if headline != oldValue { heading.accessibilityLabel = headline } } }
    private let heading = UIView()
    private var shown: [String: ColosseumButton] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        heading.isAccessibilityElement = true
        heading.accessibilityTraits = [.header, .updatesFrequently]
        heading.isUserInteractionEnabled = false
        addSubview(heading)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Lays a button over each of `controls`, keeping the ones that are already there.
    func show(_ controls: [ColosseumControl]) {
        let fresh = Set(controls.map(\.id))
        for (id, button) in shown where !fresh.contains(id) {
            button.letGo()
            button.removeFromSuperview()
            shown[id] = nil
        }
        for control in controls {
            let button = shown[control.id] ?? make(control)
            button.show(control)
        }
        let order = controls.sorted { Self.rank($0.kind) < Self.rank($1.kind) }.compactMap { shown[$0.id] }
        for button in order.reversed() where button.control?.kind != .agent { bringSubviewToFront(button) }
        accessibilityElements = [heading] + order
        heading.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 44)
    }

    /// Whether an approval is being held on one of them.
    /// Whether a finger is down on any of them.
    var isPressed: Bool { shown.values.contains(where: \.isTracking) }
    var isHolding: Bool { shown.values.contains(where: \.isBeingHeld) }

    /// Ends whatever is being pressed, for nothing: the world is going, or nobody can see it.
    func letGo() { shown.values.forEach { $0.letGo() } }

    private func make(_ control: ColosseumControl) -> ColosseumButton {
        let button = control.kind == .more ? ColosseumMenuButton(menu: { [weak self] in self?.handlers.menu() }) : ColosseumButton()
        button.owner = self
        shown[control.id] = button
        addSubview(button)
        return button
    }

    /// The agents first, then what they ask, then the stands and the corner: the order it is read in.
    private static func rank(_ kind: ColosseumControl.Kind) -> Int {
        switch kind {
        case .agent, .approve, .deny, .answer: return 0
        case .chip: return 1
        case .more, .close, .room, .sound: return 2
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// One clear button. An approval has to be held, and fires at the end of the hold rather than when
/// the finger is lifted.
class ColosseumButton: UIButton {
    private static let fingertip: CGFloat = 44

    weak var owner: ColosseumButtons?
    private(set) var control: ColosseumControl?
    private var hold: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        addTarget(self, action: #selector(down), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(up), for: .touchUpInside)
        addTarget(self, action: #selector(gone), for: [.touchUpOutside, .touchCancel, .touchDragExit])
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:))))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit { hold?.cancel() }

    func show(_ control: ColosseumControl) {
        guard control != self.control else { return }
        self.control = control
        frame = control.rect.rect
        padGround = control.kind == .approve ? .holdsItself : .plain
        accessibilityLabel = control.label
        accessibilityValue = control.value
        accessibilityTraits = control.kind == .agent ? [.button, .updatesFrequently] : .button
        accessibilityIdentifier = "colosseum." + control.id
    }

    /// Whether a finger is holding an approval on it.
    var isBeingHeld: Bool { hold != nil }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let slack = CGSize(width: max(0, Self.fingertip - bounds.width) / 2, height: max(0, Self.fingertip - bounds.height) / 2)
        return bounds.insetBy(dx: -slack.width, dy: -slack.height).contains(point)
    }

    @objc private func down() {
        guard let control, let owner else { return }
        let holds = control.kind == .approve
        owner.handlers.touch(control.id, holds)
        guard holds else { return }
        Theme.Haptics.hold()
        hold?.cancel()
        hold = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ColosseumWorld.holds))
            guard !Task.isCancelled, let self else { return }
            self.hold = nil
            self.cancelTracking(with: nil)
            self.owner?.handlers.touch(nil, false)
            self.owner?.handlers.press(control)
        }
    }

    @objc private func up() {
        guard let control, let owner else { return }
        let wasHeld = hold != nil
        gone()
        if wasHeld { owner.handlers.hint(control) } else if control.kind != .approve { owner.handlers.press(control) }
    }

    @objc private func gone() {
        hold?.cancel()
        hold = nil
        owner?.handlers.touch(nil, false)
    }

    /// Ends a press that is under way, for nothing.
    func letGo() {
        guard isTracking || hold != nil else { return }
        cancelTracking(with: nil)
        gone()
    }

    @objc private func hovered(_ hover: UIHoverGestureRecognizer) {
        switch hover.state {
        case .began, .changed: owner?.handlers.hover(control?.id)
        default: owner?.handlers.hover(nil)
        }
    }

    /// Whoever does not see the hold does not have to do it: the device still asks who it is.
    override func accessibilityActivate() -> Bool {
        guard let control else { return false }
        owner?.handlers.press(control)
        return true
    }
}

/// The corner's button that opens a menu.
final class ColosseumMenuButton: ColosseumButton {
    init(menu: @escaping @MainActor () -> UIMenu?) {
        super.init(frame: .zero)
        showsMenuAsPrimaryAction = true
        self.menu = UIMenu(children: [UIDeferredMenuElement.offered { done in done(menu()?.children ?? []) }])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func accessibilityActivate() -> Bool {
        performPrimaryAction()
        return true
    }
}
