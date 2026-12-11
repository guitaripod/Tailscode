import UIKit
import UIKit.UIGestureRecognizerSubclass

extension UIView {
    /// Answers a resting pointer with the platform's own hover plate, shaped like this view's
    /// corners — low-strength system ink, never a palette colour, because a hover is neither
    /// motion nor affirmation and it lands on glass as often as on the canvas.
    func answersPointer(cornerRadius: CGFloat) {
        hoverStyle = UIHoverStyle(effect: .highlight, shape: .rect(cornerRadius: cornerRadius))
    }

    /// Sinks the view a little while `pressed` and springs it back when the finger lifts, so a
    /// card says it takes a press before it acts; Reduce Motion keeps it still.
    func showsPress(_ pressed: Bool) {
        let target =
            pressed && !UIAccessibility.isReduceMotionEnabled
            ? CGAffineTransform(scaleX: PressTracker.scale, y: PressTracker.scale) : .identity
        guard transform != target else { return }
        UIView.animate(
            withDuration: pressed ? 0.18 : 0.42, delay: 0,
            usingSpringWithDamping: pressed ? 1 : 0.55, initialSpringVelocity: 0,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.transform = target
        }
    }

    /// Puts the view on `rect` by its centre and size rather than its frame, which a press's
    /// transform leaves undefined, so a layout pass that lands mid-press puts it where it belongs.
    func setFrameKeepingTransform(_ rect: CGRect) {
        bounds.size = rect.size
        center = CGPoint(x: rect.midX, y: rect.midY)
    }

    /// Gives a view that answers a tap recognizer the press a control has: the view sinks while a
    /// finger holds it, or the part `part` names for the point the finger landed on, and nothing
    /// sinks where it names none. The view's own tap still fires, and a scroll that takes the
    /// touch lets go.
    func sinksWhenPressed(part: (@MainActor (CGPoint) -> UIView?)? = nil) {
        guard !(gestureRecognizers ?? []).contains(where: { $0 is PressTracker }) else { return }
        addGestureRecognizer(PressTracker(part: part))
    }
}

extension UIControl {
    /// Sinks `view` while this control is held, for a bare control laid over a surface it does
    /// not draw itself.
    func sinks(_ view: UIView) {
        addAction(
            UIAction { [weak view] _ in view?.showsPress(true) }, for: [.touchDown, .touchDragEnter])
        addAction(
            UIAction { [weak view] _ in view?.showsPress(false) },
            for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
    }

    /// A bare `UIControl` never sends `.primaryActionTriggered` on its own (only the system's
    /// buttons, switches and fields do), so a control whose callers listen for it sends it here
    /// when a finger lifts inside.
    func sendsPrimaryActionOnTap() {
        addAction(
            UIAction { [weak self] _ in self?.sendActions(for: .primaryActionTriggered) }, for: .touchUpInside)
    }
}

/// Sinks what a finger rests on without ever claiming the touch: it never recognizes, so the tap,
/// scroll, swipe or menu that wins the touch fails it, and failing springs the view back.
final class PressTracker: UIGestureRecognizer {
    /// How far a held surface shrinks.
    static let scale: CGFloat = 0.96
    /// How far a finger may wander outside the view before the press lets go, as a button allows.
    private static let slop: CGFloat = 24

    private let part: (@MainActor (CGPoint) -> UIView?)?
    private weak var held: UIView?

    init(part: (@MainActor (CGPoint) -> UIView?)?) {
        self.part = part
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard held == nil, let view, let touch = touches.first else { return }
        held = pressedView(at: touch.location(in: view), in: view)
        held?.showsPress(true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let view, let touch = touches.first else { return }
        let reach = view.bounds.insetBy(dx: -Self.slop, dy: -Self.slop)
        if !reach.contains(touch.location(in: view)) { state = .failed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = .failed
    }

    override func reset() {
        super.reset()
        held?.showsPress(false)
        held = nil
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    /// The view that sinks for a finger landing at `point`: the part named for it, else the
    /// whole view when no part is asked for.
    private func pressedView(at point: CGPoint, in view: UIView) -> UIView? {
        guard let part else { return view }
        return part(point)
    }
}
