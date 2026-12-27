import MidgarCore
import UIKit

extension CALayer {
    /// Takes a value from where it is seen now to `end`, naming the screen's own rate: what moves over a
    /// surface that is drawn at 120 must not have the display settle for less.
    @MainActor
    func glide(_ key: String, to end: Any, in seconds: Double, curve: CAMediaTimingFunctionName = .easeOut) {
        let seen = (presentation() ?? self).value(forKeyPath: key)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setValue(end, forKeyPath: key)
        CATransaction.commit()
        guard seconds > 0 else { return removeAnimation(forKey: key) }
        let move = CABasicAnimation(keyPath: key)
        move.fromValue = seen
        move.toValue = end
        move.duration = seconds
        move.timingFunction = CAMediaTimingFunction(name: curve)
        move.preferredFrameRateRange = MidgarFrameRate.motion.range()
        add(move, forKey: key)
    }
}
