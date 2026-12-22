import TailscodeCore
import UIKit

extension ChatViewController {
    /// A rung a hold on the level reached: worn at once, the box alone answering it, since the blow
    /// waits for the finger to lift (`ComposerAura.land`); the agent powers up when a message goes
    /// out at it.
    func chargeRung(_ level: String?) {
        setEffortFromDial(level)
    }

    /// A level picked while the agent works, answered: when the turn takes it in, in one toast
    /// that replaces the one before and is read out to VoiceOver. The face keeps the power its last
    /// message went out at; the box already answered the pick.
    func sayRunningEffort(_ words: String) {
        view.viewWithTag(Self.runningEffortToast)?.removeFromSuperview()
        presentToast(words).tag = Self.runningEffortToast
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: words)
    }

    private static let runningEffortToast = 0x5EFF

    /// A message went out: the header's agent wears the power it was sent at, and when that climbed
    /// it is lifted out of the header and transforms from the level it left, once.
    func effortSent(_ up: SentEffort.PowerUp?) {
        if let up {
            let after = headerCrest
            let lift = TransformationLift.Face(
                view: headerFace, before: after.wearing(up.from), after: after,
                icon: headerFaceState.settled ? nil : headerFaceState.icon, seed: viewModel.session.id)
            TransformationStage.play(
                up.move, on: view.window.map(TransformationStage.Surface.init(window:)), box: composer, aura: composer.aura,
                lift: lift, over: view)
        }
        showHeaderFace()
    }
}
