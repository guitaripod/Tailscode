import MidgarCore
import QuartzCore
import UIKit

/// How things on the keyboard's row of levels move. Each move is handed to the compositor whole, with
/// its wait in it, so a level that lands while the message box is being laid out lands on time.
@MainActor
enum DeckMotion {
    /// A key popping up under a finger, and whatever follows the finger from one key to the next.
    static var pop: CASpringAnimation {
        let pop = CASpringAnimation(perceptualDuration: 0.27, bounce: 0.3)
        pop.preferredFrameRateRange = quick
        return pop
    }
    /// How often what follows a finger, or lands from one, is drawn: as often as the display can.
    static let quick = MidgarFrameRate.motion.range()
    static let popSeconds = 0.27

    /// How long what a finger let go of takes to get to where it was going, out of the `wait` before it falls.
    static func arrives(within wait: Double) -> Double { min(0.16, wait * 0.6) }

    static func ease(_ duration: Double, _ timing: CAMediaTimingFunction = leaving) -> CABasicAnimation {
        let ease = CABasicAnimation()
        ease.preferredFrameRateRange = MidgarFrameRate.motion.range()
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

    /// Has `key` fall to `value` over `duration` seconds, `delay` seconds from now by the clock, once it has come
    /// from what is on screen to rest at `stood`.
    @MainActor func drop(_ key: String, from stood: Any, to value: Any, over duration: Double, after delay: Double) {
        guard delay > 0.01 else { return bring(key, to: value, by: DeckMotion.ease(duration, DeckMotion.falling), after: 0) }
        guard let seen = seen(key) else { return }
        let whole = delay + duration, drop = CAKeyframeAnimation(keyPath: key)
        drop.preferredFrameRateRange = MidgarFrameRate.motion.range()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        setValue(value, forKeyPath: key)
        CATransaction.commit()
        guard !UIAccessibility.isReduceMotionEnabled else { return removeAnimation(forKey: key) }
        drop.values = [seen, stood, stood, value]
        drop.keyTimes = [0, DeckMotion.arrives(within: delay), delay, whole].map { NSNumber(value: $0 / whole) }
        drop.timingFunctions = [DeckMotion.leaving, DeckMotion.gliding, DeckMotion.falling]
        drop.duration = whole
        drop.beginTime = convertTime(CACurrentMediaTime(), from: nil)
        add(drop, forKey: key)
    }

    /// Plays `values` over `duration` seconds on top of wherever `key` stands, `delay` seconds from now.
    @MainActor func shake(
        _ key: String, _ values: [Any], at times: [Double]? = nil, over duration: Double, after delay: Double, named name: String,
        additive: Bool = true
    ) {
        guard duration > 0, !UIAccessibility.isReduceMotionEnabled else { return }
        let play = CAKeyframeAnimation(keyPath: key)
        play.preferredFrameRateRange = MidgarFrameRate.motion.range()
        play.values = values
        play.keyTimes = times?.map { NSNumber(value: $0) }
        play.duration = duration
        play.isAdditive = additive
        play.beginTime = convertTime(CACurrentMediaTime(), from: nil) + delay
        add(play, forKey: name)
    }
}
