import CodingAgentKit
import TailscodeCore
import UIKit

/// The chat lending its rows and cells to a turn read in the account sheet (`TurnFeedView`), so
/// there is one way to build and draw a transcript and the sheet cannot fall behind it.
extension ChatViewController {
    /// The rows of one turn's messages as this chat would draw them, without the turn's brain and
    /// without cards that belong to other turns. Nothing is tidied: Clean folds away what the agent
    /// said along the way, which is what this page is opened to read.
    func feedRows(of messages: [ChatMessage]) -> [ChatRow] {
        let all = pictureSource?.messages ?? viewModel.state.messages
        let placed = subagentPlacement(for: all)
        var agents = SubagentPlacement(
            expandedGroups: placed.expandedGroups, openWorkflows: placed.openWorkflows)
        agents.byToolUse = placed.byToolUse
        let turnIsOpen = messages.last?.id == all.last?.id && viewModel.turnIsLive
        return ChatRowBuilder.makeRows(
            from: messages, agents: agents,
            runs: Dictionary(workflowRuns.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest }),
            turnOpen: turnIsOpen,
            modelName: { [contextID = viewModel.contextID] selection in
                ModelCatalog.cached(for: contextID).first { $0.selection == selection }?.name
            },
            clean: CleanContext(chat: nil, surface: .regular, isOn: false, staysHere: cleanContext.staysHere))
    }

    /// The cell the chat draws a row with, for the sheet's list. A link rail is the one row whose
    /// press the chat answers by moving its own list, so the sheet answers it itself.
    func feedCell(
        _ list: UICollectionView, _ indexPath: IndexPath, _ id: String, row: ChatRow, feed: TurnFeedView
    ) -> UICollectionViewCell {
        if case .linkRail(let run) = row.content {
            let cell = list.dequeueReusableCell(
                withReuseIdentifier: LinkRailCell.reuseID, for: indexPath) as! LinkRailCell
            cell.configure(
                run, opened: railExpansion.isOpen(row.id),
                onToggle: { [weak self, weak feed] in
                    _ = self?.railExpansion.toggle(row.id)
                    feed?.remeasure([row.id])
                },
                onOpen: { [weak self] url in self?.openWebLink(url) })
            return cell
        }
        return rowCell(list, indexPath, id, row: row)
    }

    /// Puts the sheet away with the cursor in the message box.
    func writeFromFeed() {
        dismiss(animated: true) { [weak self] in self?.composer.focus() }
    }

    /// A quote of the sheet's words goes to the composer once the sheet is away; nothing is sent.
    func replyFromFeed(_ words: String) {
        dismiss(animated: true) { [weak self] in
            self?.replyFromBrain(NeuralBrowse.replyQuote(words))
        }
    }

    /// Where a cell stands among the rows of whichever list drew it: the sheet's while it is up,
    /// else the chat's own.
    func pictureShelf(of cell: UICollectionViewCell?) -> (
        list: UICollectionView, ids: [String], rows: [String: ChatRow]
    ) {
        if let feed = turnFeed, feed.window != nil, cell.map({ $0.isDescendant(of: feed) }) ?? true {
            return (feed.list, feed.order, feed.rows)
        }
        return (collectionView, dataSource.snapshot().itemIdentifiers, rowsByID)
    }

    /// While the account sheet is up it is what stands in front, so a viewer, a sheet or a
    /// question raised by one of its rows is raised over it.
    override func present(
        _ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)? = nil
    ) {
        guard let reader = presentedViewController as? BrainReaderViewController,
            !(viewControllerToPresent is BrainReaderViewController)
        else {
            super.present(viewControllerToPresent, animated: flag, completion: completion)
            return
        }
        var front: UIViewController = reader
        while let next = front.presentedViewController { front = next }
        front.present(viewControllerToPresent, animated: flag, completion: completion)
    }
}
