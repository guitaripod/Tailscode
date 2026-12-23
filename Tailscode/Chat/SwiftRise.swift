import UIKit

/// The way up of a sheet that is opened often: the same rise from the foot of the screen as every sheet
/// has, in half the system's time.
///
/// The sheet stands where it rests from the first frame and only its picture travels, on the render
/// server, so nothing the app does meanwhile holds it up. Everything else is still the system's: it
/// darkens the page, slides a keyboard that is up away under the sheet and brings it back afterwards,
/// and the sheet leaves the way every sheet does.
@MainActor
final class SwiftRise: NSObject, UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning {
    fileprivate static let shared = SwiftRise()

    func animationController(
        forPresented presented: UIViewController, presenting: UIViewController, source: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? { self }

    func transitionDuration(using context: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0.26 }

    func animateTransition(using context: any UIViewControllerContextTransitioning) {
        guard let sheet = context.viewController(forKey: .to), let card = context.view(forKey: .to) else {
            context.completeTransition(!context.transitionWasCancelled)
            return
        }
        let stage = context.containerView
        card.frame = context.finalFrame(for: sheet)
        if card.superview == nil { stage.addSubview(card) }
        if UIAccessibility.isReduceMotionEnabled {
            card.layer.add(Self.settle("opacity", from: -1), forKey: "rise")
        } else {
            let travel = stage.bounds.maxY - card.frame.minY
            card.layer.add(Self.settle("transform.translation.y", from: travel), forKey: "rise")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + transitionDuration(using: context)) {
            context.completeTransition(!context.transitionWasCancelled)
        }
    }

    /// Brings a value from how far off it starts to nothing, over whatever the layer says itself.
    private static func settle(_ key: String, from start: CGFloat) -> CAAnimation {
        let spring = CASpringAnimation(perceptualDuration: 0.22, bounce: 0)
        spring.keyPath = key
        spring.fromValue = start
        spring.toValue = 0
        spring.isAdditive = true
        spring.initialVelocity = 6
        spring.duration = spring.settlingDuration
        spring.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        return spring
    }
}

extension UIViewController {
    /// Presents a sheet that rises the way every sheet does, only quicker.
    func presentSwiftly(_ sheet: UIViewController) {
        sheet.transitioningDelegate = SwiftRise.shared
        present(sheet, animated: true)
    }
}
