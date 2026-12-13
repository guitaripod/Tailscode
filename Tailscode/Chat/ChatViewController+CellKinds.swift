import MidgarCore
import UIKit

extension ChatViewController {
    /// Remembers which cell a row was drawn by, and says so loudly when the plan read before the
    /// dequeue named another, because the reload guard trusts that plan.
    func noteCellKind(_ cell: UICollectionViewCell, for id: String, planned: String) {
        drawnCellKinds[id] = cell.reuseIdentifier
        guard cell.reuseIdentifier != planned else { return }
        MidgarLog.error(
            "cell plan for \(id) named \(planned) but drew \(cell.reuseIdentifier ?? "none")",
            category: .chat)
        assertionFailure("TranscriptCellPlan.reuseID disagrees with the cell the provider drew")
    }

    /// Every transcript snapshot goes through here, so a reconfigured row whose cell kind changed
    /// is reloaded instead: UIKit aborts a reconfigure that dequeues another reuse identifier, on
    /// a prefetched cell off screen as much as on a visible one.
    func applyTranscript(
        _ snapshot: NSDiffableDataSourceSnapshot<Section, String>, animatingDifferences: Bool,
        completion: (() -> Void)? = nil
    ) {
        dataSource.apply(
            kindSafe(snapshot), animatingDifferences: animatingDifferences, completion: completion)
    }

    func kindSafe(
        _ snapshot: NSDiffableDataSourceSnapshot<Section, String>
    ) -> NSDiffableDataSourceSnapshot<Section, String> {
        let reconfigured = snapshot.reconfiguredItemIdentifiers
        guard !reconfigured.isEmpty else { return snapshot }
        let turned = Set(
            reconfigured.filter { id in
                drawnCellKinds[id].map { $0 != cellPlan(for: id).reuseID } ?? false
            })
        guard !turned.isEmpty else { return snapshot }
        MidgarLog.info("rows changed cell kind, reloading \(turned.count)", category: .chat)
        var safe = NSDiffableDataSourceSnapshot<Section, String>()
        safe.appendSections(snapshot.sectionIdentifiers)
        for section in snapshot.sectionIdentifiers {
            safe.appendItems(snapshot.itemIdentifiers(inSection: section), toSection: section)
        }
        let kept = reconfigured.filter { !turned.contains($0) }
        if !kept.isEmpty { safe.reconfigureItems(kept) }
        let reloaded = snapshot.reloadedItemIdentifiers
        safe.reloadItems(reloaded + turned.filter { !reloaded.contains($0) })
        return safe
    }
}
