import UIKit

/// The chat's list layout, which can be told to leave the end of the page where it is while rows
/// are added above it.
///
/// A list that gains rows above what is on screen keeps its offset, so everything the reader was
/// looking at slides down by the height of what arrived, and the cells UIKit makes while it
/// applies the update are made for whatever now sits at the old offset: an opening transcript
/// made six cells nobody would see with every slice it added. The layout learns the new height in
/// `prepare(forCollectionViewUpdates:)`, before any cell is made, and moves the page the same
/// distance, so the update leaves the reader's end of the page exactly where it was.
final class TranscriptLayout: UICollectionViewCompositionalLayout {
    private var holdsEnd = false
    private var heightBefore: CGFloat = 0
    /// Whether the row at a path is the one being written, which only ever grows at its end.
    var isBeingWritten: @MainActor (IndexPath) -> Bool = { _ in false }
    /// Whether the page is moving under a finger, or on from one.
    var isPageMoving: @MainActor () -> Bool = { false }
    /// How tall the whole page was when the layout last settled, which tells what a row's own
    /// measure added to it.
    private var settledHeight: CGFloat = 0

    convenience init(config: UICollectionLayoutListConfiguration) {
        self.init { _, environment in
            UICollectionViewCompositionalLayout.readableSection(
                using: config, environment: environment)
        }
    }

    func holdingEnd(of height: CGFloat, during update: () -> Void) {
        holdsEnd = true
        heightBefore = height
        update()
        holdsEnd = false
    }

    /// A row being written keeps the page where it is when it grows. The list takes any row whose
    /// top is above the screen for one that grew above what the reader sees and moves the page by
    /// the growth, which is right for a row of history measuring itself but wrong for the answer:
    /// it grows at its end, under the reader, so each new line pushed every word on screen up by a
    /// line at once, on top of the follow easing toward the written end. An answer wholly above
    /// the screen, with the reader on rows below it, is still held the list's way.
    override func invalidateLayout(with context: UICollectionViewLayoutInvalidationContext) {
        if context.contentOffsetAdjustment != .zero, let items = context.invalidatedItemIndexPaths,
            !items.isEmpty, items.allSatisfy({ growsUnderReader($0) })
        {
            context.contentOffsetAdjustment = .zero
        }
        settleMeasuredRow(in: context)
        super.invalidateLayout(with: context)
    }

    override func prepare() {
        super.prepare()
        settledHeight = collectionViewContentSize.height
    }

    /// A row met on the way up settles upward. A row that comes onto the page is as high as a guess
    /// until its cell has measured itself, and the list holds the page for the difference only when
    /// the row's top is above the screen's: the first row of a chat, and any that came into view
    /// whole between two frames of a quick scroll, pushed everything the reader was looking at by
    /// as much as the guess was wrong.
    ///
    /// By the time the list says which row was measured the layout already stands at its new
    /// height, so what the row gained is what the whole page gained. The answer being written keeps
    /// growing at its end.
    private func settleMeasuredRow(in context: UICollectionViewLayoutInvalidationContext) {
        guard !context.invalidateEverything, !context.invalidateDataSourceCounts, let collectionView,
            let measured = context.invalidatedItemIndexPaths, let path = measured.first, measured.count == 1
        else { return }
        let height = collectionViewContentSize.height
        defer { settledHeight = height }
        guard context.contentOffsetAdjustment == .zero, isPageMoving(), !growsUnderReader(path),
            let top = layoutAttributesForItem(at: path)?.frame.minY
        else { return }
        context.contentOffsetAdjustment.y = Self.settling(
            rowAt: top, gained: height - settledHeight, middle: collectionView.bounds.midY)
    }

    /// How far the page moves so a row that measured itself while the page was moving leaves what
    /// is below it standing: by all it gained for a row in the upper half of the window, which a
    /// page only meets there on its way up, and not at all for one in the lower half, which grows
    /// downward, away from the reader.
    static func settling(rowAt top: CGFloat, gained: CGFloat, middle: CGFloat) -> CGFloat {
        top < middle ? gained : 0
    }

    /// Whether the row at a path is being written and reaches down past the top of the screen.
    private func growsUnderReader(_ path: IndexPath) -> Bool {
        guard isBeingWritten(path), let collectionView,
            let frame = layoutAttributesForItem(at: path)?.frame
        else { return false }
        return frame.maxY > collectionView.contentOffset.y + collectionView.adjustedContentInset.top
    }

    override func prepare(forCollectionViewUpdates updateItems: [UICollectionViewUpdateItem]) {
        super.prepare(forCollectionViewUpdates: updateItems)
        guard holdsEnd, let collectionView else { return }
        let inset = collectionView.adjustedContentInset
        let height = collectionViewContentSize.height
        let lowest = -inset.top
        let highest = max(lowest, height + inset.bottom - collectionView.bounds.height)
        let held = collectionView.contentOffset.y + height - heightBefore
        collectionView.contentOffset.y = min(max(held, lowest), highest)
    }
}
