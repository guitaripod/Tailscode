import TailscodeCore
import UIKit

extension VideoForgeViewController: UICollectionViewDelegate {
    /// Pressing a clip puts it on the stage, where it plays, and decides nothing about the next
    /// render: continuing it or using its settings is the verb's, pressed on purpose. A render that
    /// made no clip says why instead. While a render is out the stage is the render's, so the clip
    /// opens in the system player over it. Pressing the clip already on the stage does nothing —
    /// it would ask the machine for the file again and restart a loop that is playing.
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard case .clip(let id) = stripSource.itemIdentifier(for: indexPath),
            let entry = board.history.first(where: { $0.id == id })
        else { return }
        Theme.Haptics.selection()
        view.endEditing(true)
        defer { rack.setOpen(false) }
        if runner.isRendering { return peek(entry) }
        let settled = stageClip != nil || locating != nil || !entry.isPlayable
        if stageEntry?.id == entry.id, settled { return }
        showOnStage(entry)
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath)
        -> Bool
    {
        if case .clip = stripSource.itemIdentifier(for: indexPath) { return true }
        return false
    }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard case .clip(let id) = stripSource.itemIdentifier(for: indexPath),
            let entry = board.history.first(where: { $0.id == id })
        else { return nil }
        return UIContextMenuConfiguration.offering(identifier: id as NSString, previewProvider: nil) {
            [weak self] _ in
            var actions: [UIAction] = []
            if entry.isPlayable {
                actions.append(
                    UIAction(
                        title: ImageGenAction.save.phoneTitle,
                        image: UIImage(systemName: ImageGenAction.save.symbol)
                    ) { _ in self?.save(entry) })
                actions.append(
                    UIAction(
                        title: String(localized: "Share"),
                        image: UIImage(systemName: "square.and.arrow.up")
                    ) { _ in self?.share(entry) })
                if self?.runner.isRendering == false {
                    actions.append(
                        UIAction(
                            title: ForgeWords.extendTitle, subtitle: ForgeWords.extendHint,
                            image: UIImage(systemName: "forward.end.fill")
                        ) { _ in self?.continueIt(entry) })
                }
                actions.append(
                    UIAction(
                        title: ForgeWords.frameTitle, subtitle: StudioErrand.frame.hint,
                        image: UIImage(systemName: StudioErrand.frame.symbol)
                    ) { _ in self?.chooseFrame(of: entry) })
            }
            actions.append(
                UIAction(
                    title: ForgeWords.reuseTitle,
                    image: UIImage(systemName: "arrow.uturn.backward")
                ) { _ in self?.reuse(entry) })
            actions.append(
                UIAction(
                    title: ImageGenAction.discard.title,
                    image: UIImage(systemName: ImageGenAction.discard.symbol), attributes: .destructive
                ) { _ in self?.takeOff(entry) })
            return UIMenu(title: entry.title, children: actions)
        }
    }
}
