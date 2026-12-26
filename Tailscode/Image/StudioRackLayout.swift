import TailscodeCore
import UIKit

/// A shelf's tiles where Core's arithmetic puts them: standing in a row or in columns, or part of the way
/// from one to the other while a finger has hold of them.
///
/// On the way nothing scrolls. Both ends are already scrolled to where they begin and end, the tiles are
/// placed in what is on the screen, and only the ones in sight at either end are placed at all, so a frame
/// costs the same however long the shelf is.
final class StudioRackLayout: UICollectionViewLayout {
    /// How the tiles stand in a width.
    var tiles: ((CGFloat) -> StudioTiles)?
    /// The one item is a line of words, which has the whole width.
    var holdsNote = false
    var blend: StudioTileBlend?

    private var count = 0
    private var stand = StudioTiles(.row(side: 64), width: 0, gap: 8, margin: 12)

    private var bounds: CGRect { collectionView?.bounds ?? .zero }

    override func prepare() {
        super.prepare()
        guard let view = collectionView else { return }
        count = view.numberOfSections > 0 ? view.numberOfItems(inSection: 0) : 0
        if let next = tiles?(view.bounds.width) { stand = next }
    }

    override var collectionViewContentSize: CGSize {
        if blend != nil { return CGSize(width: bounds.maxX, height: bounds.maxY) }
        guard !holdsNote else { return CGSize(width: bounds.width, height: stand.top + noteHeight) }
        let length = stand.length(of: count)
        return stand.isRow
            ? CGSize(width: length, height: stand.top + stand.side + stand.bottom)
            : CGSize(width: bounds.width, height: length)
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        if let blend {
            return blend.indexes(of: count).map(place).filter { $0.frame.intersects(rect) && $0.alpha > 0 }
        }
        guard !holdsNote else { return count > 0 ? [place(0)] : [] }
        let found = stand.isRow
            ? stand.indexes(from: rect.minX, length: rect.width, count: count)
            : stand.indexes(from: rect.minY, length: rect.height, count: count)
        return found.map(place)
    }

    override func layoutAttributesForItem(at path: IndexPath) -> UICollectionViewLayoutAttributes? {
        path.item < count ? place(path.item) : nil
    }

    override func shouldInvalidateLayout(forBoundsChange next: CGRect) -> Bool { next.width != bounds.width }

    private var noteHeight: CGFloat { stand.isRow ? stand.side : 64 }

    private func place(_ index: Int) -> UICollectionViewLayoutAttributes {
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: index, section: 0))
        if holdsNote {
            attributes.frame = CGRect(
                x: stand.margin, y: stand.top, width: max(1, bounds.width - 2 * stand.margin), height: noteHeight)
            return attributes
        }
        let tile = blend?.tile(index, of: count) ?? stand.tile(index)
        attributes.frame = CGRect(x: tile.x, y: tile.y, width: tile.side, height: tile.side)
        if blend != nil {
            attributes.frame = attributes.frame.offsetBy(dx: bounds.minX, dy: bounds.minY)
            attributes.alpha = tile.alpha
            attributes.zIndex = tile.leads ? 1 : 0
        }
        return attributes
    }
}
