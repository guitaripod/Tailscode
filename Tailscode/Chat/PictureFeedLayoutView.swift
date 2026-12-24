import TailscodeCore
import UIKit

/// Stands the feed's stretches of work where `PictureFeedFlow` puts them: what the agent said over the
/// squares that followed it, short stretches side by side where the width has room for it.
///
/// Every frame is worked out from the counts and the words alone, so the page has its whole height
/// before a picture has loaded and nothing moves when one lands.
final class PictureFeedCollectionLayout: UICollectionViewLayout {
    struct Stretch: Equatable {
        let count: Int
        let words: String?
    }

    static let margin: CGFloat = 16
    private static let between: CGFloat = 26
    private static let underWords: CGFloat = 8
    private static let most = 3

    var stretches: [Stretch] = [] {
        didSet { if stretches != oldValue { invalidateLayout() } }
    }
    var minimum = PictureFeedLayout.phone

    private struct Placed {
        let section: Int
        let words: CGRect
        let origin: CGPoint
        let layout: PictureFeedLayout
    }

    private var placed: [Placed] = []
    private var height: CGFloat = 0
    private var madeFor: (stretches: [Stretch], width: CGFloat, font: UIFont)?

    static func font(_ traits: UITraitCollection?) -> UIFont { Theme.Ramp.font(.rowDetail) }

    override func prepare() {
        super.prepare()
        guard let view = collectionView else { return }
        let width = view.bounds.width - view.safeAreaInsets.left - view.safeAreaInsets.right - 2 * Self.margin
        let font = Self.font(view.traitCollection)
        if let madeFor, madeFor.stretches == stretches, madeFor.width == width, madeFor.font == font { return }
        madeFor = (stretches, width, font)
        placed = []
        height = 0
        guard width > 0 else { return }
        let left = Self.margin + view.safeAreaInsets.left
        var top: CGFloat = Self.underWords
        for blocks in PictureFeedFlow(counts: stretches.map(\.count), width: width, minimum: minimum).rows {
            let heights = blocks.map { Self.height(of: stretches[$0.section].words, width: $0.width, font: font) }
            let words = heights.max() ?? 0
            let squares = top + (words > 0 ? words + Self.underWords : 0)
            var x = left
            for (block, own) in zip(blocks, heights) {
                placed.append(
                    Placed(
                        section: block.section,
                        words: CGRect(x: x, y: top + words - own, width: block.width, height: own),
                        origin: CGPoint(x: x, y: squares), layout: block.layout))
                x += block.width + PictureFeedFlow.gutter
            }
            top = squares + (blocks.map(\.layout.height).max() ?? 0) + Self.between
        }
        height = max(0, top - Self.between) + Self.margin
    }

    private static func height(of words: String?, width: CGFloat, font: UIFont) -> CGFloat {
        guard let words, !words.isEmpty else { return 0 }
        let box = (words as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin],
            attributes: [.font: font], context: nil)
        return ceil(min(box.height, font.lineHeight * CGFloat(most)))
    }

    override var collectionViewContentSize: CGSize {
        CGSize(width: collectionView?.bounds.width ?? 0, height: height)
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        placed.flatMap { place -> [UICollectionViewLayoutAttributes] in
            let bottom = place.origin.y + place.layout.height
            guard place.words.minY < rect.maxY, bottom > rect.minY else { return [] }
            var found = place.layout.tiles(from: rect.minY - place.origin.y, to: rect.maxY - place.origin.y)
                .map { tile($0, of: place) }
            if place.words.height > 0 { found.append(words(of: place)) }
            return found
        }
    }

    private func tile(_ index: Int, of place: Placed) -> UICollectionViewLayoutAttributes {
        let made = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: index, section: place.section))
        let at = place.layout.origin(of: index)
        made.frame = CGRect(
            x: place.origin.x + at.x, y: place.origin.y + at.y, width: place.layout.side, height: place.layout.side)
        return made
    }

    private func words(of place: Placed) -> UICollectionViewLayoutAttributes {
        let made = UICollectionViewLayoutAttributes(
            forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
            with: IndexPath(item: 0, section: place.section))
        made.frame = place.words
        return made
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        placed.first { $0.section == indexPath.section }.map { tile(indexPath.item, of: $0) }
    }

    override func layoutAttributesForSupplementaryView(
        ofKind elementKind: String, at indexPath: IndexPath
    ) -> UICollectionViewLayoutAttributes? {
        placed.first { $0.section == indexPath.section }.map(words)
    }
}
