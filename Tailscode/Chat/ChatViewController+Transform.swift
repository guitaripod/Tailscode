import TailscodeCore
import UIKit

extension ChatViewController {
    /// A rung a hold on the level reached: worn at once, the box crackling round with the form it
    /// climbed into; the agent powers up when a message goes out at it.
    func chargeRung(_ level: String?) {
        viewModel.setEffort(level)
        updateNavControls()
        composer.aura.flare(after: 0)
    }

    /// A message went out: the header's agent wears the power it was sent at, and when that climbed
    /// it is lifted out of the header and transforms from the form it left, once.
    func effortSent(_ up: SentEffort.PowerUp?) {
        if let up {
            let after = headerCrest
            let lift = TransformationLift.Face(
                view: headerFace, before: after.wearing(up.from), after: after,
                icon: headerFaceState.settled ? nil : headerFaceState.icon, seed: viewModel.session.id)
            TransformationStage.play(up.move, in: view.window, box: composer, aura: composer.aura, lift: lift, over: view)
        }
        showHeaderFace()
    }
}
