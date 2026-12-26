import MidgarCore
import TailscodeCore
import UIKit

/// The picture's own control surface: a press is a tap, a drag is a swipe, and a ring opens where
/// the finger landed so a person sees the touch before the Mac has answered. It sits exactly over
/// the picture, so fractions are the picture's own.
@MainActor
final class PreviewTouchOverlay: UIView {
    var onGesture: ((PreviewTouchGesture) -> Void)?
    var pictureSize = CGSize.zero

    private var startedAt: CFTimeInterval = 0
    private var startPoint: CGPoint?
    private var ring: CAShapeLayer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        startPoint = touch.location(in: self)
        startedAt = CACurrentMediaTime()
        openRing(at: touch.location(in: self))
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        closeRing()
        startPoint = nil
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        defer {
            closeRing()
            startPoint = nil
        }
        guard let startPoint, let touch = touches.first else { return }
        let end = touch.location(in: self)
        let seconds = min(2, max(0.12, CACurrentMediaTime() - startedAt))
        let moved = hypot(end.x - startPoint.x, end.y - startPoint.y)
        if moved < PreviewTouchReading.movementThreshold {
            if let point = fraction(startPoint) { onGesture?(.tap(point)) }
        } else if let from = fraction(startPoint), let to = fraction(end) {
            onGesture?(.swipe(from: from, to: to, seconds: seconds))
        }
    }

    private func fraction(_ point: CGPoint) -> PreviewTouchPoint? {
        let size = pictureSize == .zero ? bounds.size : pictureSize
        return PreviewTouchReading.clampedFraction(
            x: point.x, y: point.y, container: touchSize(bounds.size), picture: touchSize(size))
    }

    private func touchSize(_ size: CGSize) -> PreviewTouchSize {
        PreviewTouchSize(width: Double(size.width), height: Double(size.height))
    }

    private func openRing(at point: CGPoint) {
        closeRing()
        let ring = CAShapeLayer()
        ring.path = UIBezierPath(ovalIn: CGRect(x: -19, y: -19, width: 38, height: 38)).cgPath
        ring.position = point
        ring.fillColor = UIColor.clear.cgColor
        ring.strokeColor = Theme.Color.accent.withAlphaComponent(0.9).cgColor
        ring.lineWidth = 2
        layer.addSublayer(ring)
        self.ring = ring

        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.55
        scale.toValue = 1.35
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let group = CAAnimationGroup()
        group.preferredFrameRateRange = MidgarFrameRate.motion.range()
        group.animations = [scale, fade]
        group.duration = 0.42
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        ring.add(group, forKey: "ripple")
    }

    private func closeRing() {
        ring?.removeFromSuperlayer()
        ring = nil
    }
}
