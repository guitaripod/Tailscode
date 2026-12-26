import MidgarCore
import UIKit

/// What a shelf is pulled by: a bar that bends into an arrow once letting go would take the shelf that way,
/// and says by its colour that it has made up its mind. A tap does the whole of it.
final class StudioRackHandle: UIControl {
    enum Face {
        case flat
        case up
        case down
    }

    private let bar = CAShapeLayer()
    private var face = Face.flat
    private var isDecided = false

    private static let reach: CGFloat = 17
    private static let bend: CGFloat = 4.5

    /// How far under its own top the bar is drawn, whatever its height.
    static let barDepth: CGFloat = 8

    override init(frame: CGRect) {
        super.init(frame: frame)
        bar.fillColor = nil
        bar.lineWidth = 4.5
        bar.lineCap = .round
        bar.lineJoin = .round
        bar.path = Self.path(.flat)
        bar.actions = ["position": NSNull(), "bounds": NSNull()]
        layer.addSublayer(bar)
        isAccessibilityElement = true
        accessibilityTraits = .button
        repaintsLayers()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static func path(_ face: Face) -> CGPath {
        let lift: CGFloat = face == .flat ? 0 : face == .up ? -bend / 2 : bend / 2
        let path = CGMutablePath()
        path.addLines(between: [
            CGPoint(x: -reach, y: -lift), CGPoint(x: 0, y: lift), CGPoint(x: reach, y: -lift),
        ])
        return path
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        bar.position = CGPoint(x: bounds.midX, y: Self.barDepth)
        ink()
    }

    private func ink() {
        bar.strokeColor = (isDecided ? Theme.Color.accent : Theme.Color.tertiaryLabel).cgColor
    }

    func wear(_ next: Face, isDecided decided: Bool) {
        guard next != face || decided != isDecided else { return }
        let seen = bar.presentation() ?? bar
        let move = CASpringAnimation(perceptualDuration: 0.22, bounce: 0.3)
        move.keyPath = "path"
        move.fromValue = seen.path
        move.preferredFrameRateRange = MidgarFrameRate.motion.range()
        let tint = CABasicAnimation(keyPath: "strokeColor")
        tint.fromValue = seen.strokeColor
        tint.duration = 0.12
        tint.preferredFrameRateRange = MidgarFrameRate.motion.range()
        face = next
        isDecided = decided
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bar.path = Self.path(next)
        ink()
        CATransaction.commit()
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        bar.add(move, forKey: "path")
        bar.add(tint, forKey: "strokeColor")
    }
}
