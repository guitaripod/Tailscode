import MidgarCore
import UIKit

/// How the account moves when a press opens or folds something: what was pressed holds still, what
/// is under it slides to where it now stands, and what was opened is uncovered at the same pace, so
/// nothing is ever drawn over anything else. The moves are the layers' own and leave the views
/// where the layout put them.
@MainActor
struct BrainAccountMotion {
    private static let duration: CFTimeInterval = 0.24
    private static let timing = CAMediaTimingFunction(controlPoints: 0.22, 0.8, 0.24, 1)

    /// Slides a view from `offset` points below where it stands.
    func slide(_ view: UIView, from offset: CGFloat) {
        guard abs(offset) > 0.5 else { return }
        let move = Self.make("transform.translation.y")
        move.fromValue = offset
        move.toValue = 0
        view.layer.add(move, forKey: "account.slide")
    }

    /// Uncovers a view from its top, from `height` points to all of it.
    func uncover(_ view: UIView, from height: CGFloat) {
        let full = view.bounds
        guard full.height > height else { return }
        let mask = CALayer()
        mask.backgroundColor = UIColor.black.cgColor
        mask.anchorPoint = .zero
        mask.frame = full
        view.layer.mask = mask
        let grow = Self.make("bounds.size.height")
        grow.fromValue = height
        grow.toValue = full.height
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak view, weak mask] in
            MainActor.assumeIsolated {
                guard let view, let mask, view.layer.mask === mask else { return }
                view.layer.mask = nil
            }
        }
        mask.add(grow, forKey: "account.uncover")
        CATransaction.commit()
    }

    private static func make(_ path: String) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: path)
        animation.duration = duration
        animation.timingFunction = timing
        animation.preferredFrameRateRange = MidgarFrameRate.motion.range()
        return animation
    }
}
