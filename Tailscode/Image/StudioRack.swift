import TailscodeCore
import UIKit

/// Where a shelf's tiles stand, on the pictures' screen and on the clips': one row over the brief, a
/// column of two beside everything on a screen wide enough to spare one, or a column of one on a phone
/// held sideways, which has width and no height.
///
/// It is the furniture and nothing else. Which tiles there are and what they do is their owner's.
final class StudioRack: UIView {
    let grid: UICollectionView
    var onRefresh: (() -> Void)?
    /// The tiles stand somewhere else, and have the room they will have there.
    var onStand: (() -> Void)?
    private(set) var placement = StudioShelfPlacement.strip
    private(set) var isSlim = false
    private let flow = UICollectionViewFlowLayout()
    private let heading = UILabel()
    private var headingHeight: NSLayoutConstraint!
    private var laidWidth: CGFloat = 0
    private var isMoving = false

    static let railWidth: CGFloat = 264
    static let slimWidth: CGFloat = 76
    private static let gap: CGFloat = 8

    /// A column of two, which has the room to say what it is over its tiles.
    private var isWide: Bool { placement == .rail && !isSlim }

    /// How tall a tile is in a row: larger where there is a tall screen to spend it on.
    private var tileSide: CGFloat {
        traitCollection.horizontalSizeClass == .regular && traitCollection.verticalSizeClass == .regular
            ? 92 : 64
    }

    /// What a row of tiles takes of the screen's height.
    var stripHeight: CGFloat { tileSide + 2 }

    init(name: String) {
        flow.minimumLineSpacing = Self.gap
        flow.minimumInteritemSpacing = Self.gap
        grid = UICollectionView(frame: .zero, collectionViewLayout: flow)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        grid.backgroundColor = .clear
        grid.showsHorizontalScrollIndicator = false
        grid.accessibilityLabel = name
        heading.numberOfLines = 1
        heading.lineBreakMode = .byTruncatingTail
        heading.accessibilityTraits = .header
        for view in [heading, grid] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        headingHeight = heading.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: topAnchor),
            heading.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.m),
            heading.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            headingHeight,
            grid.topAnchor.constraint(equalTo: heading.bottomAnchor),
            grid.leadingAnchor.constraint(equalTo: leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        place(.strip, isSlim: false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Lays the tiles out as a row or as a column, or puts them away.
    func place(_ next: StudioShelfPlacement, isSlim slim: Bool) {
        placement = next
        isSlim = slim
        isHidden = next == .away
        let isColumn = next == .rail
        let side = slim ? (Self.slimWidth - tileSide) / 2 : Theme.Spacing.m
        flow.scrollDirection = isColumn ? .vertical : .horizontal
        flow.sectionInset = UIEdgeInsets(
            top: 1, left: side, bottom: isColumn ? Theme.Spacing.l : 1, right: side)
        grid.showsVerticalScrollIndicator = isWide
        grid.alwaysBounceVertical = isColumn
        grid.alwaysBounceHorizontal = !isColumn
        headingHeight.constant = isWide ? 34 : 0
        heading.isHidden = !isWide
        if isColumn, grid.refreshControl == nil {
            let control = UIRefreshControl()
            control.addAction(
                UIAction { [weak self, weak control] _ in
                    self?.onRefresh?()
                    control?.endRefreshing()
                }, for: .valueChanged)
            grid.refreshControl = control
        } else if !isColumn {
            grid.refreshControl = nil
        }
        flow.invalidateLayout()
        isMoving = true
        setNeedsLayout()
    }

    /// A tile's size comes from the width there is, and the layout keeps the sizes it was told: when a
    /// screen is turned it asks while the grid is still as wide as before, so it is made to ask again
    /// once the new width is here.
    override func layoutSubviews() {
        super.layoutSubviews()
        if grid.bounds.width != laidWidth {
            laidWidth = grid.bounds.width
            flow.invalidateLayout()
        }
        guard isMoving else { return }
        isMoving = false
        onStand?()
    }

    /// What a column with the room for it says over its tiles.
    func title(_ words: String) {
        heading.attributedText = NSAttributedString(
            string: words,
            attributes: Theme.Ramp.attributes(.sectionLabel, color: Theme.Color.secondaryLabel))
    }

    /// A tile's size, or the size of the line that stands in for tiles when there are none.
    func size(isNote: Bool) -> CGSize {
        let room = max(tileSide, grid.bounds.width - flow.sectionInset.left - flow.sectionInset.right)
        if isNote { return CGSize(width: room, height: isSlim ? 1 : tileSide) }
        guard isWide else { return CGSize(width: tileSide, height: tileSide) }
        let side = ((room - Self.gap) / 2).rounded(.down)
        return CGSize(width: side, height: side)
    }

    /// Brings a tile into view, moving no further than it takes.
    func reveal(_ path: IndexPath, animated: Bool) {
        guard placement != .away, !grid.isDragging, grid.bounds.width > 0 else { return }
        grid.layoutIfNeeded()
        guard let frame = grid.layoutAttributesForItem(at: path)?.frame else { return }
        let room = frame.insetBy(dx: -Theme.Spacing.xl, dy: -Theme.Spacing.xl)
        let moves = animated && window != nil && !UIAccessibility.isReduceMotionEnabled
        grid.scrollRectToVisible(room, animated: moves)
    }
}
