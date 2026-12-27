import UIKit

/// A cell whose card is a pane over the transcript's sky.
@MainActor
protocol PaneCell: UICollectionViewCell {
    var pane: CardPaneView { get }
}

/// The transcript's list. Its cards are panes over a sky that holds still while they move, so each
/// time the page moves every pane on screen reads its place over that sky again.
final class TranscriptListView: UICollectionView, SkyHolding {
    weak var sky: SkyView? {
        didSet {
            oldValue?.onFrost = nil
            sky?.onFrost = { [weak self] in self?.settlePanes() }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        settlePanes()
    }

    private func settlePanes() {
        for case let cell as PaneCell in visibleCells { cell.pane.settle() }
    }
}
