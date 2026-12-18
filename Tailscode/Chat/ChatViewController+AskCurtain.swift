import TailscodeCore
import UIKit

/// The order an ask arrives in. An agent that writes a sentence and then asks sends both at once,
/// but the sentence is still being written on screen when the ask lands; a card that drops under
/// half a sentence reads as the app interrupting the agent. So the card waits for the hand to
/// reach the end of the words, gives the last of them a beat to settle, then drops in on a spring,
/// and the needs-you tap lands with it rather than before it.
extension ChatViewController {
    enum AskCurtain {
        static let beat: Duration = .milliseconds(220)
        static let patience: Duration = .seconds(6)
        static let fall: TimeInterval = 0.56
        static let damping: CGFloat = 0.74
        static let landing: TimeInterval = 0.17
        static let rise: CGFloat = 28
        static let shrink: CGFloat = 0.96
    }

    /// The rows that wait on the person: the question and the approval the agent is asking for now.
    var askRowIDs: [String] {
        [
            pendingQuestion.map { "question:\($0.id)" },
            pendingPermission.map { "permission:\($0.id)" },
        ].compactMap { $0 }
    }

    static func isAskRow(_ id: String) -> Bool {
        id.hasPrefix("question:") || id.hasPrefix("permission:")
    }

    /// Whether the hand still owes the reader words on the row it is writing.
    private var isWritingOwed: Bool { cascade.key != nil && cascade.owes }

    /// Decides which asks stay off the page for this pass. An ask already drawn is never taken
    /// back, one lifted is never held again, and an ask that arrived while nothing was being
    /// written drops in at once.
    func closeAskCurtain() {
        let fresh = Set(askRowIDs.filter { !lastRenderedIDs.contains($0) && !liftedAsks.contains($0) })
        guard hasRevealed, !fresh.isEmpty else {
            heldAsks = []
            askCurtainDeadline?.cancel()
            askCurtainDeadline = nil
            return
        }
        heldAsks = isWritingOwed ? fresh : fresh.intersection(heldAsks)
        guard !heldAsks.isEmpty else { return }
        if askCurtainDeadline == nil {
            askCurtainDeadline = Task { [weak self] in
                try? await Task.sleep(for: AskCurtain.patience)
                guard !Task.isCancelled else { return }
                self?.liftAskCurtain(after: .zero)
            }
        }
        if !isWritingOwed { liftAskCurtain(after: AskCurtain.beat) }
    }

    /// Called on every frame of the hand and when it gives up: the moment it has nothing left to
    /// write is the moment the held asks may come.
    func liftAskCurtainIfWritten() {
        guard !heldAsks.isEmpty, !isWritingOwed else { return }
        liftAskCurtain(after: AskCurtain.beat)
    }

    private func liftAskCurtain(after beat: Duration) {
        guard askCurtainLift == nil, !heldAsks.isEmpty else { return }
        askCurtainLift = Task { [weak self] in
            if beat > .zero { try? await Task.sleep(for: beat) }
            guard let self, !Task.isCancelled else { return }
            self.askCurtainLift = nil
            self.askCurtainDeadline?.cancel()
            self.askCurtainDeadline = nil
            self.liftedAsks.formUnion(self.heldAsks)
            self.heldAsks = []
            self.render(self.viewModel.state)
        }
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
        let glides = follows && end > collectionView.contentOffset.y + 0.5
        if glides {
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
        for content in contents {
            content.alpha = 0
            content.transform = CGAffineTransform(translationX: 0, y: AskCurtain.rise)
                .scaledBy(x: AskCurtain.shrink, y: AskCurtain.shrink)
        }
        UIView.animate(
            withDuration: AskCurtain.fall, delay: 0, usingSpringWithDamping: AskCurtain.damping,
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
