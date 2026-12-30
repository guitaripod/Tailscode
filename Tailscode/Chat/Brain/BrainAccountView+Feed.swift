import TailscodeCore
import UIKit

extension BrainAccountView {
    /// Brings the chat-drawn turn to the model, narrowed as the filters and the stage say.
    func refreshFeed(_ feed: TurnFeedView, account: NeuralAccount) {
        let model = env.model
        let list = model.stepList
        env.now = BrainDebug.now
        var shown: Set<String>?
        if account.isNarrowed(by: list) || scope != nil {
            shown = Set(
                model.steps.enumerated().filter { index, step in
                    (scope?.contains(index + 1) ?? true) && list.isVisible(step.id)
                }.map { $0.element.id })
        }
        let wasAtEnd = feed.isAtEnd
        feed.show(env: env, shownSteps: shown, result: account.result)
        followCursor()
        if model.turn.outcome == .running, list.isFollowing, followsEnd, wasAtEnd { feed.scrollToEnd(animated: false) }
        refreshPinned()
        header.isHidden = !showsHeader
        onFolds?()
    }

    func handScrolled() {
        guard env.model.scrollStopsFollowing else { return }
        env.scrolledByHand()
    }
}
