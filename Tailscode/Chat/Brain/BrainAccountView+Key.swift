import TailscodeCore
import UIKit

extension BrainAccountView {
    /// What an item was made for: when this changes the item is drawn again, and while it does not
    /// the cell stays as it is.
    func key(for item: BrainAccountItem) -> Int {
        var hasher = Hasher()
        hasher.combine(env.epoch)
        hasher.combine(Int(storyWidth))
        hasher.combine(env.inlineCards)
        hasher.combine(env.input == .touch)
        switch item.kind {
        case .said(let said):
            hasher.combine(said.text.utf8.count)
            hasher.combine(said.showsSpeaker)
            hasher.combine(env.cursor == said.stepID && !env.isPage)
            hasher.combine(env.hovered == said.stepID)
            hasher.combine(env.interaction.expandedText.contains(item.id))
            hasher.combine(env.justNow.contains(item.id))
        case .thought(let thought):
            hasher.combine(thought.text.utf8.count)
            hasher.combine(env.cursor == thought.stepID && !env.isPage)
            hasher.combine(env.hovered == thought.stepID)
            hasher.combine(env.interaction.expandedText.contains(item.id))
        case .work(let work):
            hasher.combine(env.isOpen(item.id))
            if env.inlineCards {
                for step in env.interaction.folds.openCards(in: work.stepIDs) {
                    hasher.combine(step)
                    hasher.combine(env.showsWholeOutput(of: step))
                }
            }
            hasher.combine(work.stepIDs.count)
            hasher.combine(env.interaction.rowCaps[item.id])
            hasher.combine(env.list.filter.query)
            for id in work.stepIDs {
                guard let step = env.model.step(id: id) else { continue }
                hasher.combine(step.status)
                hasher.combine(step.outputLines.count)
                hasher.combine(step.call?.call.output?.utf8.count ?? 0)
            }
            if let cursor = env.cursor, work.stepIDs.contains(cursor) { hasher.combine(cursor) }
            if let hovered = env.hovered, work.stepIDs.contains(hovered) { hasher.combine(hovered) }
            hasher.combine(env.isRunning)
        case .asked(let asked):
            hasher.combine(asked.text.utf8.count)
            hasher.combine(env.interaction.askedExpanded)
        case .plan(let plan):
            hasher.combine(plan.done)
            hasher.combine(plan.total)
            hasher.combine(plan.items.map { $0.text.count + ($0.isCurrent ? 1 : 0) })
            hasher.combine(env.interaction.planExpanded)
        case .result(let result):
            hasher.combine(result.changes.count)
            hasher.combine(result.checks.count)
            hasher.combine(result.unfixed.count)
            hasher.combine(result.answer)
        }
        return hasher.finalize()
    }
}
