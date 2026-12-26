import MidgarCore
import UIKit

/// The screen's own ground coming up over the edge of a picture, so what is written there is read in light and
/// in dark whatever the picture is. It thickens along a curve rather than a line: a straight ramp is seen as
/// a bar where it begins.
final class StudioVeil: UIView {
    enum Side {
        case top
        case bottom
    }

    private let side: Side
    private static let stops = 9
    /// How much of the ground there is where it is thickest.
    private let most: CGFloat

    init(_ side: Side, most: CGFloat) {
        self.side = side
        self.most = most
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        alpha = 0
        ramp.startPoint = CGPoint(x: 0.5, y: side == .top ? 1 : 0)
        ramp.endPoint = CGPoint(x: 0.5, y: side == .top ? 0 : 1)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (veil: Self, _) in
            veil.paint()
        }
        paint()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override class var layerClass: AnyClass { CAGradientLayer.self }

    private var ramp: CAGradientLayer {
        // swiftlint:disable:next force_cast
        layer as! CAGradientLayer
    }

    private func paint() {
        let ground = Theme.Color.background.resolvedColor(with: traitCollection)
        let steps = (0..<Self.stops).map { CGFloat($0) / CGFloat(Self.stops - 1) }
        ramp.colors = steps.map { ground.withAlphaComponent(most * $0 * $0 * (3 - 2 * $0)).cgColor }
        spread()
    }

    /// How far from where it begins it is at its thickest, or nothing for most of the way.
    var reach: CGFloat? { didSet { if reach != oldValue { setNeedsLayout() } } }

    override func layoutSubviews() {
        super.layoutSubviews()
        spread()
    }

    private func spread() {
        let share = reach.map { bounds.height > 0 ? min(1, $0 / bounds.height) : 1 } ?? 0.72
        ramp.locations = (0..<Self.stops).map { NSNumber(value: Double($0) / Double(Self.stops - 1) * Double(share)) }
    }

    /// How much of it there is, from none to all, for what lies under it now.
    func show(_ share: CGFloat, animated: Bool) {
        layer.glide("opacity", to: Float(share), in: animated ? 0.36 : 0)
    }
}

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
