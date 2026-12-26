import MidgarCore
import TailscodeCore
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// What a hand does to the stage: opens what is on it, goes along the shelf with it, or stirs the light.
extension StudioStageView: UIGestureRecognizerDelegate {
    private static let commitShare: CGFloat = 0.26
    private static let commitVelocity: CGFloat = 620

    func takeGestures() {
        addGestureRecognizer(PressGesture(target: self, action: #selector(tapped)))
        let flick = UISwipeGestureRecognizer(target: self, action: #selector(flicked))
        flick.direction = .down
        addGestureRecognizer(flick)
        slide.delegate = self
        slide.isEnabled = false
        slide.maximumNumberOfTouches = 1
        addGestureRecognizer(slide)
        let stir = StirGesture()
        stir.onStir = { [weak self] point, velocity in self?.stir(point, velocity) }
        addGestureRecognizer(stir)
        sinksWhenPressed { [weak self] _ in
            guard let self, self.state.isOpenable, !self.show.isLanding else { return nil }
            return self.content
        }
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        if show.isLanding { return cutShort() }
        guard !state.isOpenable else { onOpen?(); return }
        if content.isHidden { portal?.strike(gesture.location(in: self)) }
        onPress?()
    }

    @objc private func flicked() { onAside?() }

    /// A finger on a stage with no picture goes through the light, and is felt doing it.
    private func stir(_ point: CGPoint?, _ velocity: CGPoint) {
        guard content.isHidden, !isCovered, !UIAccessibility.isReduceMotionEnabled else {
            portal?.touch(nil)
            return
        }
        portal?.touch(point, velocity: velocity)
        guard point != nil else { return show.stirred = 0 }
        show.stirred += StirGesture.reach
        guard show.stirred >= CGFloat(PortalTouch.stirReach) else { return }
        show.stirred = 0
        HapticEngine.shared.play(PortalTouch.stir(Double(hypot(velocity.x, velocity.y))), as: .notch)
    }

    private var canTurn: Bool { canStep?(1) == true || canStep?(-1) == true }

    /// VoiceOver goes along the shelf with a flick up or down, where a sideways one is already its own.
    override var accessibilityTraits: UIAccessibilityTraits {
        get { canTurn ? super.accessibilityTraits.union(.adjustable) : super.accessibilityTraits }
        set { super.accessibilityTraits = newValue }
    }

    override func accessibilityIncrement() { walk(1) }

    override func accessibilityDecrement() { walk(-1) }

    private func walk(_ step: Int) {
        guard canStep?(step) == true else { return }
        onStep?(step)
        UIAccessibility.post(notification: .layoutChanged, argument: self)
    }

    /// Only a drag that is plainly sideways is the shelf's; anything else is left to whatever else
    /// wants it.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture === slide else { return super.gestureRecognizerShouldBegin(gesture) }
        let moved = slide.velocity(in: self)
        return !show.isLanding && abs(moved.x) > abs(moved.y) * 1.4 && canTurn
    }

    @objc func slid(_ gesture: UIPanGestureRecognizer) {
        let along = gesture.translation(in: self).x
        let step = (along < 0 ? 1 : -1) * readingDirection
        let open = canStep?(step) == true
        switch gesture.state {
        case .changed:
            let reach = open ? along : along / (1 + abs(along) / 90)
            carrier.transform = CGAffineTransform(translationX: reach, y: 0)
            carrier.alpha = open ? 1 - min(0.45, abs(along) / max(bounds.width, 1) * 0.6) : 1
        case .ended:
            let speed = gesture.velocity(in: self).x
            let committed = open && speed * along >= 0
                && (abs(along) > bounds.width * Self.commitShare || abs(speed) > Self.commitVelocity)
            committed ? turn(step, leaving: along < 0 ? -1 : 1) : settle()
        case .cancelled, .failed: settle()
        default: break
        }
    }

    /// The shelf runs the way the language reads, so the next picture is always further on.
    private var readingDirection: Int {
        effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
    }

    private func settle() {
        carrier.layer.glide("opacity", to: Float(1), in: 0.2)
        let spring = CASpringAnimation(perceptualDuration: 0.32, bounce: 0.12)
        spring.keyPath = "transform"
        spring.fromValue = (carrier.layer.presentation() ?? carrier.layer).value(forKeyPath: "transform")
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.duration = spring.settlingDuration
        spring.preferredFrameRateRange = MidgarFrameRate.motion.range()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        carrier.transform = .identity
        CATransaction.commit()
        carrier.layer.add(spring, forKey: "transform")
    }

    /// The picture leaves the way it was pushed and the next one arrives from the other side.
    private func turn(_ step: Int, leaving side: CGFloat) {
        let away = bounds.width * 0.6
        carrier.layer.glide(
            "transform", to: NSValue(caTransform3D: CATransform3DMakeTranslation(side * away, 0, 0)), in: 0.13,
            curve: .easeIn)
        carrier.layer.glide("opacity", to: Float(0), in: 0.13, curve: .easeIn)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [weak self] in
            guard let self else { return }
            self.onStep?(step)
            self.layoutIfNeeded()
            self.carrier.layer.removeAllAnimations()
            self.carrier.transform = UIAccessibility.isReduceMotionEnabled
                ? .identity : CGAffineTransform(translationX: -side * away * 0.6, y: 0)
            CATransaction.flush()
            self.settle()
        }
    }
}

/// Follows a finger without ever taking it from anything: a tap, a menu or a swipe that wants the touch has
/// it, and this only watches.
final class StirGesture: UIGestureRecognizer {
    /// How far a finger goes between two times it is told of.
    static let reach: CGFloat = 4
    /// Where the finger is and how fast it goes, every so many points of its way, and nil once it is gone.
    var onStir: ((CGPoint?, CGPoint) -> Void)?

    private var last: (point: CGPoint, time: TimeInterval)?
    private var hasMoved = false

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard last == nil, let touch = touches.first else { return }
        last = (touch.location(in: view), touch.timestamp)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let from = last, let touch = touches.first else { return }
        let point = touch.location(in: view)
        let time = max(touch.timestamp - from.time, 1.0 / 240)
        let way = CGPoint(x: point.x - from.point.x, y: point.y - from.point.y)
        guard hypot(way.x, way.y) >= Self.reach else { return }
        last = (point, touch.timestamp)
        hasMoved = true
        onStir?(point, CGPoint(x: way.x / time, y: way.y / time))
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
        last = nil
        guard hasMoved else { return }
        hasMoved = false
        onStir?(nil, .zero)
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
