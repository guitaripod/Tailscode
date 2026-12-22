import UIKit

/// Sees every touch that lands in its view and takes none of them, so whoever waits for a quiet
/// moment knows somebody is still there.
final class TouchSpy: UIGestureRecognizer {
    private let seen: () -> Void

    init(_ seen: @escaping () -> Void) {
        self.seen = seen
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { seen() }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { seen() }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
}
