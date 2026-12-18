import QuartzCore
import TailscodeCore
import UIKit

/// The order an ask arrives in, by Core's `AskCurtain`: the card waits for the words before it,
/// then drops in on a spring while the page glides up to meet it, and the needs-you tap lands
/// with it rather than before it.
extension ChatViewController {
    /// The rows that wait on the person: the question and the approval the agent is asking for now.
    var askRowIDs: [String] {
        [
            pendingQuestion.map { "question:\($0.id)" },
            pendingPermission.map { "permission:\($0.id)" },
        ].compactMap { $0 }
    }

    var heldAsks: Set<String> { askCurtain.held }

    /// Decides which asks stay off the page for this pass, and comes back when one may come.
    func closeAskCurtain() {
        let pass = askCurtain.pass(
            asks: askRowIDs, shown: lastRenderedIDs, opened: hasRevealed,
            writing: cascade.key != nil && cascade.owes, at: CACurrentMediaTime())
        askCurtainWake?.cancel()
        askCurtainWake = nil
        guard let wakeAt = pass.wakeAt else { return }
        let wait = max(0, wakeAt - CACurrentMediaTime())
        askCurtainWake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, !Task.isCancelled else { return }
            self.askCurtainWake = nil
            self.render(self.viewModel.state)
        }
    }

    /// Called on every frame of the hand and when it gives up: the moment it has nothing left to
    /// write starts the beat before the held asks come.
    func liftAskCurtainIfWritten() {
        guard askCurtain.isWaitingOnWords, !(cascade.key != nil && cascade.owes) else { return }
        closeAskCurtain()
    }

    /// The needs-you tap and what VoiceOver says, kept for the moment the card lands when this
    /// pass is dropping one in, and given at once otherwise.
    func feelAsk(_ feedback: @escaping () -> Void) {
        if askDropPlanned {
            askLandingFeedback.append(feedback)
        } else {
            feedback()
        }
    }

    /// Drops the arriving asks in from just below where they rest, a touch small and clear, on a
    /// spring that settles them into place; the tap is given as the card first reaches its place.
    /// A reader at the end of the conversation is carried down to the card on the same spring, so
    /// the words above glide up to make room instead of jumping.
    func dropInAsks(_ ids: [String], following: Bool) {
        let follows =
            following && canvasPromptIDs.isEmpty && !userScrolledUp && !isFingerDown
        guard !UIAccessibility.isReduceMotionEnabled else {
            if follows { scrollToBottom(animated: false) }
            DispatchQueue.main.async { [weak self] in self?.feelAskLanding() }
            return
        }
        collectionView.layoutIfNeeded()
        let end = askFloorOffset()
        if follows, end > collectionView.contentOffset.y + 0.5 {
            UIView.animate(
                withDuration: AskCurtain.fall, delay: 0, usingSpringWithDamping: 1,
                initialSpringVelocity: 0, options: [.allowUserInteraction]
            ) {
                self.collectionView.contentOffset.y = end
                self.collectionView.layoutIfNeeded()
            }
        }
        let snapshot = dataSource.snapshot()
        let contents = ids.compactMap { id -> UIView? in
            guard let index = snapshot.indexOfItem(id) else { return nil }
            return collectionView.cellForItem(at: IndexPath(item: index, section: 0))?.contentView
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (contents.isEmpty ? 0 : AskCurtain.landing)) {
            [weak self] in self?.feelAskLanding()
        }
        let shrink = CGFloat(AskCurtain.shrink)
        for content in contents {
            content.alpha = 0
            content.transform = CGAffineTransform(translationX: 0, y: CGFloat(AskCurtain.rise))
                .scaledBy(x: shrink, y: shrink)
        }
        UIView.animate(
            withDuration: AskCurtain.fall, delay: 0,
            usingSpringWithDamping: CGFloat(AskCurtain.damping),
            initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            for content in contents {
                content.alpha = 1
                content.transform = .identity
            }
        }
    }

    /// Where the transcript rests with its last row on the floor above the box.
    private func askFloorOffset() -> CGFloat {
        let insets = collectionView.adjustedContentInset
        let floor = collectionView.contentSize.height + insets.bottom - collectionView.bounds.height
        return max(-insets.top, floor)
    }

    private func feelAskLanding() {
        askDropPlanned = false
        let feedback = askLandingFeedback
        askLandingFeedback = []
        feedback.forEach { $0() }
    }
}
