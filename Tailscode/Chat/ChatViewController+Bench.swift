import CodingAgentKit
import QuartzCore
import TailscodeCore
import UIKit

#if DEBUG
    extension ChatViewController {
        var isOpenedForBench: Bool { hasRevealed && opening == nil }

        func renderRefetchedCopyForBench(_ messages: [ChatMessage]) -> Double {
            var state = lastRenderedState ?? viewModel.state
            state.messages = messages
            let started = CACurrentMediaTime()
            render(state)
            return (CACurrentMediaTime() - started) * 1000
        }

        var lastTextLengthForBench: Int {
            for id in orderedIDs.reversed() {
                if case .text(let words)? = rowsByID[id]?.content { return words.count }
            }
            return -1
        }

        func openLatestBrainForBench() {
            guard let turnID = viewModel.state.messages.last(where: { $0.role == .assistant })?.id,
                !brain.store.isOpen(turnID)
            else { return }
            brain.store.toggle(turnID)
            render(lastRenderedState ?? viewModel.state)
        }
    }
#endif
