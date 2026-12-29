import TailscodeCore
import UIKit

extension ChatViewController {
    /// A message went out: the header's agent wears the power it was sent at, and when that climbed
    /// it is lifted out of the header and transforms from the level it left, once. A chat that began
    /// with the message before it was on the screen sees its agent in when it is.
    func effortSent(_ up: SentEffort.PowerUp?) {
        if let up {
            if up.begins, awaitsPush || viewIfLoaded?.window == nil {
                hold(up)
            } else {
                transform(up, calledUp: false)
            }
        }
        showHeaderFace()
    }

    /// Keeps the agent of a chat that is still on its way to the screen out of its header, so it is
    /// first seen rising out of the box.
    private func hold(_ up: SentEffort.PowerUp) {
        heldArrival = up
        if up.move.lifts, !UIAccessibility.isReduceMotionEnabled { headerFace.alpha = 0 }
        guard awaitsPush else { return }
        whenPushShows { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.slideLead) { self?.playHeldArrival() }
        }
    }

    /// Sees in the agent of a chat that began before it was on the screen, now that it is there.
    func playHeldArrival() {
        guard let up = heldArrival, viewIfLoaded?.window != nil else { return }
        heldArrival = nil
        headerFace.alpha = 1
        transform(up, calledUp: true)
    }

    /// The chat is leaving the screen: its agent goes home at once, or is not seen in at all.
    func endTransformation() {
        TransformationLift.land(headerFace)
        guard heldArrival != nil else { return }
        heldArrival = nil
        headerFace.alpha = 1
    }

    private func transform(_ up: SentEffort.PowerUp, calledUp: Bool) {
        let after = headerCrest
        let lift = TransformationLift.Face(
            view: headerFace, before: after.wearing(up.from), after: after,
            icon: headerFaceState.settled ? nil : headerFaceState.icon, seed: viewModel.session.id, box: composer,
            begins: up.begins, calledUp: calledUp)
        TransformationStage.play(
            up.move, on: view.window.map(TransformationStage.Surface.init(window:)), box: composer, aura: composer.aura,
            lift: lift, over: view)
    }

    /// How long a chat has been sliding in when its agent sets out, by when the page is most of the way
    /// there and the box it rises out of is under it.
    private static let slideLead = 0.12
}
