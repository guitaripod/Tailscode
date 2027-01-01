import UIKit
import UIKit.UIGestureRecognizerSubclass

/// One finger taking hold of a page that is still moving. It begins the moment the finger touches the
/// glass, as a hand stops a drawer, and not after the few points a pan waits to be sure; it stands in the
/// window only while a `DepthSlide` is under way, where UIKit holds every touch back from the screens
/// themselves.
@MainActor
final class DepthSlideCatch: UIGestureRecognizer {
    /// How far the finger has gone sideways since it took hold, and how fast it is going, in the window.
    private(set) var travelled: CGFloat = 0
    var speed: CGFloat {
        guard let first = recent.first, let last = recent.last, last.time - first.time > 0.004 else { return 0 }
        return (last.x - first.x) / CGFloat(last.time - first.time)
    }

    private var finger: UITouch?
    private var start: CGFloat = 0
    private var recent: [(x: CGFloat, time: TimeInterval)] = []

    /// How long a stretch of the finger's way its speed is read from.
    private static let window: TimeInterval = 0.07

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard finger == nil, let touch = touches.first else {
            for touch in touches { ignore(touch, for: event) }
            return
        }
        finger = touch
        start = touch.location(in: nil).x
        travelled = 0
        recent = [(start, touch.timestamp)]
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        note(finger, at: finger.timestamp)
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        note(finger, at: finger.timestamp)
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        state = .cancelled
    }

    override func reset() {
        super.reset()
        finger = nil
        recent = []
    }

    private func note(_ touch: UITouch, at time: TimeInterval) {
        let x = touch.location(in: nil).x
        travelled = x - start
        recent.append((x, time))
        recent.removeAll { time - $0.time > Self.window }
    }
}
