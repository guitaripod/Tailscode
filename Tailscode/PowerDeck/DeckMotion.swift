import QuartzCore
import UIKit

/// How things on the keyboard's row of levels move. Each move is handed to the compositor whole, with
/// its wait in it, so a level that lands while the message box is being laid out lands on time.
@MainActor
enum DeckMotion {
    /// A key popping up under a finger, and whatever follows the finger from one key to the next.
    static var pop: CASpringAnimation { CASpringAnimation(perceptualDuration: 0.27, bounce: 0.3) }
    static let popSeconds = 0.27

    static func ease(_ duration: Double, _ timing: CAMediaTimingFunction = leaving) -> CABasicAnimation {
        let ease = CABasicAnimation()
        ease.duration = duration
        ease.timingFunction = timing
        return ease
    }

    /// Away at once and slowing to a stop.
    static let leaving = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
    /// Falling: slowly off the top and fastest where it hits.
    static let falling = CAMediaTimingFunction(controlPoints: 0.55, 0, 0.9, 0.55)
    static let gliding = CAMediaTimingFunction(name: .easeInEaseOut)
}

extension CALayer {
    /// What `key` stands at on screen, which mid-move is not what the layer was told.
    func seen(_ key: String) -> Any? { (presentation() ?? self).value(forKeyPath: key) }

    /// Has `key` stand at `value`, brought there by `move` from `start` or else from what is on screen,
    /// or at once with no move. A move given a `delay` sets out so many seconds from now by the clock, as
    /// everything a landing does has to however late its frame is drawn, and one without sets out with the
    /// frame.
    func bring(_ key: String, to value: Any?, from start: Any? = nil, by move: CABasicAnimation?, after delay: Double? = nil) {
        let from = start ?? seen(key)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setValue(value, forKeyPath: key)
        CATransaction.commit()
        guard let move, !UIAccessibility.isReduceMotionEnabled || key == "opacity" else { return removeAnimation(forKey: key) }
        move.keyPath = key
        move.fromValue = from
        move.toValue = value
        if let spring = move as? CASpringAnimation { spring.duration = spring.settlingDuration }
        if let delay {
            move.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay
            move.fillMode = .backwards
        }
        add(move, forKey: key)
    }

    /// Plays `values` over `duration` seconds on top of wherever `key` stands, `delay` seconds from now.
    func shake(
        _ key: String, _ values: [Any], at times: [Double]? = nil, over duration: Double, after delay: Double, named name: String,
        additive: Bool = true
    ) {
        guard duration > 0, !UIAccessibility.isReduceMotionEnabled else { return }
        let play = CAKeyframeAnimation(keyPath: key)
        play.values = values
        play.keyTimes = times?.map { NSNumber(value: $0) }
        play.duration = duration
        play.isAdditive = additive
        play.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay
        add(play, forKey: name)
    }
}
