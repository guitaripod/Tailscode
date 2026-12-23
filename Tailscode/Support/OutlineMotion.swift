import UIKit

extension UIView {
    /// The way this view was sent to its new size in this very pass, for an outline drawn round it to grow by:
    /// the system moves a view's bounds and leaves a path where it ends. The caller says from which path to
    /// which. Nothing when the size was set outright.
    var outlineMotion: CABasicAnimation? {
        guard UIView.inheritedAnimationDuration > 0,
            let latest = layer.animationKeys()?.last(where: { $0.hasPrefix("bounds.size") }),
            let motion = layer.animation(forKey: latest)?.copy() as? CABasicAnimation
        else { return nil }
        motion.keyPath = "path"
        motion.isAdditive = false
        motion.delegate = nil
        return motion
    }
}
