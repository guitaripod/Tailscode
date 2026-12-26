import MidgarCore
import TailscodeCore
import UIKit

/// Where a shelf's tiles stand, on the pictures' screen and on the clips': one row over the brief, a
/// column of two beside everything on a screen wide enough to spare one, or a column of one on a phone
/// held sideways, which has width and no height.
///
/// The row is the front of a drawer. Pulled up it grows over the stage into the whole gallery, its tiles
/// walking from the row to their places in it, and pulled down it is the row again. The room keeps only the
/// row's height for it, so nothing else on the screen is laid out while it moves.
///
/// It is the furniture and nothing else. Which tiles there are and what they do is their owner's.
final class StudioRack: UIView {
    let grid: UICollectionView
    var onRefresh: (() -> Void)?
    /// The tiles stand somewhere else, and have the room they will have there.
    var onStand: (() -> Void)?
    /// How much of the way the drawer is out, for whatever stands behind it.
    var onOpenness: ((CGFloat) -> Void)?
    /// The tile a closing drawer keeps in sight: the one on the stage.
    var marked: (() -> IndexPath?)?
    /// The drawer has stopped, one way or the other.
    var onRest: (() -> Void)?
    /// All there is on it is a line that says why.
    var holdsNote: Bool {
        get { layout.holdsNote }
        set {
            guard newValue != layout.holdsNote else { return }
            layout.holdsNote = newValue
            if newValue { stow() }
            handle.isHidden = !pulls
            layout.invalidateLayout()
            setNeedsLayout()
        }
    }
    private(set) var placement = StudioShelfPlacement.strip
    private(set) var isSlim = false
    let layout = StudioRackLayout()
    let handle = StudioRackHandle()
    lazy var mover = StudioRackMover(self)
    private let box = UIView()
    private let backdrop = UIView()
    private let heading = UILabel()
    private let tally = UILabel()
    private var laidWidth: CGFloat = 0
    private var isMoving = false
    private var openness: CGFloat = 0

    static let railWidth: CGFloat = 264
    static let slimWidth: CGFloat = 76
    private static let gap: CGFloat = 8
    private static let galleryGap: CGFloat = 4
    private static let handleHeight: CGFloat = 16
    private static let headingHeight: CGFloat = 34
    /// How far the box goes on under the brief, which floats over it: to the foot of the screen.
    private var tuck: CGFloat {
        guard placement == .strip, let host = superview else { return 0 }
        return max(0, host.bounds.maxY - frame.maxY)
    }
    /// How far out the drawer is when its own ground is all there. A row has none: its tiles float.
    private static let grounded: CGFloat = 0.3
    /// What the open gallery leaves of the screen over it.
    private static let headroom: CGFloat = 4

    /// A column of two, which has the room to say what it is over its tiles.
    private var isWide: Bool { placement == .rail && !isSlim }

    /// Whether it can be pulled at all: a row with something in it is the front of a drawer.
    private var pulls: Bool { placement == .strip && !holdsNote }

    /// How tall a tile is in a row: larger where there is a tall screen to spend it on.
    private var tileSide: CGFloat {
        traitCollection.horizontalSizeClass == .regular && traitCollection.verticalSizeClass == .regular
            ? 92 : 64
    }

    /// What a row of tiles takes of the screen's height.
    var stripHeight: CGFloat { Self.handleHeight + tileSide + 2 }

    /// Whether the gallery is out, or on its way there.
    var isOpen: Bool { mover.rest == .gallery }

    init(name: String) {
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        grid.backgroundColor = .clear
        grid.showsHorizontalScrollIndicator = false
        grid.contentInsetAdjustmentBehavior = .never
        grid.accessibilityLabel = name
        backdrop.backgroundColor = Theme.Color.groupedSurface
        backdrop.layer.cornerRadius = Theme.Radius.card
        backdrop.layer.cornerCurve = .continuous
        backdrop.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        backdrop.layer.borderWidth = 0.5
        backdrop.isUserInteractionEnabled = false
        heading.numberOfLines = 1
        heading.lineBreakMode = .byTruncatingTail
        heading.accessibilityTraits = .header
        tally.numberOfLines = 1
        tally.textAlignment = .right
        handle.accessibilityLabel = name
        handle.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                Theme.Haptics.selection()
                self.setOpen(!self.isOpen)
            }, for: .touchUpInside)
        addSubview(box)
        [backdrop, heading, tally, grid, handle].forEach(box.addSubview)
        layout.tiles = { [weak self] width in
            self?.tiles(open: self?.isOpen == true, width: width)
                ?? StudioTiles(.row(side: 64), width: Double(width), gap: 8, margin: 12)
        }
        mover.take(box)
        repaintsLayers()
        place(.strip, isSlim: false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Lays the tiles out as a row or as a column, or puts them away. An open gallery is left behind and
    /// sinks out of the way, because what changed the room is what somebody is looking at now.
    func place(_ next: StudioShelfPlacement, isSlim slim: Bool) {
        if isOpen || mover.isMoving, next != .strip { sink() }
        stow()
        placement = next
        isSlim = slim
        isHidden = next == .away
        let isColumn = next == .rail
        heading.isHidden = isSlim || next == .away
        handle.isHidden = !pulls
        backdrop.isHidden = next != .strip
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
        scrolls(down: isColumn)
        layout.invalidateLayout()
        isMoving = true
        setNeedsLayout()
    }

    private func scrolls(down: Bool) {
        grid.showsVerticalScrollIndicator = down && !isSlim
        grid.alwaysBounceVertical = down
        grid.alwaysBounceHorizontal = !down
        grid.verticalScrollIndicatorInsets.bottom = isOpen ? tuck : 0
    }

    /// A picture of the open gallery, going down under the brief and fading while the screen behind it is
    /// already the one that was asked for.
    private func sink() {
        guard window != nil, let host = superview, let left = box.snapshotView(afterScreenUpdates: false)
        else { return }
        left.frame = convert(box.frame, to: host)
        host.insertSubview(left, aboveSubview: self)
        UIView.animate(withDuration: 0.26, delay: 0, options: [.curveEaseIn]) {
            left.alpha = 0
            if !UIAccessibility.isReduceMotionEnabled { left.transform = CGAffineTransform(translationX: 0, y: 160) }
        } completion: { _ in left.removeFromSuperview() }
    }

    /// The drawer there is room for: from the row to just under the screen's bar.
    var drawer: StudioDrawer {
        guard let host = superview, placement == .strip else {
            return StudioDrawer(row: Double(bounds.height), gallery: Double(bounds.height))
        }
        let top = host.safeAreaInsets.top + Self.headroom
        return StudioDrawer(row: Double(bounds.height), gallery: Double(frame.maxY - top))
    }

    var canPull: Bool { pulls && drawer.opens && window != nil }

    /// A tile's size comes from the width there is, so whoever scrolls to one is told only once the new
    /// width is here.
    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != laidWidth {
            laidWidth = bounds.width
            mover.widthChanged()
        }
        mover.roomChanged()
        backdrop.layer.borderColor = Theme.Color.separator.cgColor
        guard isMoving else { return }
        isMoving = false
        grid.layoutIfNeeded()
        onStand?()
    }

    /// Puts everything in the box where it is when the box is this tall.
    func stand(at height: CGFloat) {
        let isStrip = placement == .strip
        let share = isStrip ? CGFloat(drawer.openness(Double(height))) : 0
        let tuck = tuck
        openness = share
        backdrop.alpha = min(share / Self.grounded, 1)
        box.frame = CGRect(x: 0, y: bounds.height - height, width: bounds.width, height: height + tuck)
        backdrop.frame = box.bounds
        handle.frame = CGRect(
            x: 0, y: 0, width: bounds.width, height: Self.handleHeight + Self.headingHeight * share)
        let shown = isStrip ? min(max((share - 0.35) / 0.4, 0), 1) : 1
        heading.alpha = shown
        tally.alpha = isStrip ? shown : 0
        let line = CGRect(
            x: Theme.Spacing.m, y: isStrip ? Self.handleHeight - 1 : 0,
            width: bounds.width - 2 * Theme.Spacing.m, height: isStrip ? Self.headingHeight - 6 : Self.headingHeight)
        let across = isStrip ? min(tally.intrinsicContentSize.width, line.width / 2) : 0
        tally.frame = CGRect(x: line.maxX - across, y: line.minY, width: across, height: line.height)
        heading.frame = CGRect(
            x: line.minX, y: line.minY, width: max(0, line.width - across - Theme.Spacing.s), height: line.height)
        let head = isStrip ? Self.handleHeight + Self.headingHeight * share : isWide ? Self.headingHeight : 0
        grid.frame = CGRect(
            x: 0, y: head, width: bounds.width, height: max(0, height - head + tuck * share))
        onOpenness?(share)
    }

    /// How much of the gallery is in sight once it is open.
    var galleryRoom: CGFloat {
        CGFloat(drawer.gallery) - Self.handleHeight - Self.headingHeight + tuck
    }

    /// Where the grid begins in the open gallery.
    var galleryHead: CGFloat { Self.handleHeight + Self.headingHeight }

    func tiles(open: Bool, width: CGFloat) -> StudioTiles {
        let across = Double(width)
        if open { return gallery(of: columns(in: width), width: width) }
        guard placement == .rail else {
            return StudioTiles(
                .row(side: Double(tileSide)), width: across, gap: Double(Self.gap), margin: Double(Theme.Spacing.m))
        }
        let margin = isSlim ? (Self.slimWidth - tileSide) / 2 : Theme.Spacing.m
        return StudioTiles(
            .columns(isSlim ? 1 : 2), width: across, gap: Double(Self.gap), margin: Double(margin),
            bottom: Double(Theme.Spacing.l))
    }

    func gallery(of columns: Int, width: CGFloat) -> StudioTiles {
        StudioTiles(
            .columns(columns), width: Double(width), gap: Double(Self.galleryGap), margin: Double(Theme.Spacing.m),
            bottom: Double(tuck + Theme.Spacing.s))
    }

    static let densityKey = "tailscode.studio.gallery.density"

    func columns(in width: CGFloat) -> Int {
        StudioDensity.columns(in: Double(width), choice: UserDefaults.standard.integer(forKey: Self.densityKey))
    }

    func keep(columns: Int) {
        UserDefaults.standard.set(
            StudioDensity.choice(of: columns, in: Double(bounds.width)), forKey: Self.densityKey)
    }

    /// The drawer has come to rest: the tiles scroll the way they stand now.
    func rested() {
        scrolls(down: isOpen || placement == .rail)
        handle.accessibilityExpandedStatus = isOpen ? .expanded : .collapsed
        handle.wear(isOpen ? .down : .flat, isDecided: false)
        onRest?()
        guard UIAccessibility.isVoiceOverRunning, window != nil else { return }
        UIAccessibility.post(notification: .layoutChanged, argument: isOpen ? handle : nil)
    }

    /// Pulls the gallery out or puts it back, as a finger would.
    func setOpen(_ open: Bool, animated: Bool = true) {
        guard open != isOpen, !open || canPull else { return }
        mover.go(to: open ? .gallery : .row, animated: animated)
    }

    /// Back to the row at once, with no finger and no spring.
    private func stow() { mover.stow() }

    override func accessibilityPerformEscape() -> Bool {
        guard isOpen else { return false }
        setOpen(false)
        return true
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { mover.finish() }
    }

    /// The box is taller than the place the room keeps for it once it is out, and takes no more than that place
    /// while it is not.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        !isHidden && (openness > 0 ? box.frame : bounds).contains(point)
    }

    /// What a shelf with the room for it says over its tiles, and how many there are.
    func title(_ words: String, count: String? = nil) {
        heading.attributedText = NSAttributedString(
            string: words, attributes: Theme.Ramp.attributes(.sectionLabel, color: Theme.Color.secondaryLabel))
        tally.attributedText = NSAttributedString(
            string: count ?? "", attributes: Theme.Ramp.attributes(.sectionLabel, color: Theme.Color.tertiaryLabel))
        handle.accessibilityValue = count
    }

    /// Brings a tile into view, moving no further than it takes.
    func reveal(_ path: IndexPath, animated: Bool) {
        guard placement != .away, !mover.isMoving, !grid.isDragging, grid.bounds.width > 0 else { return }
        grid.layoutIfNeeded()
        guard let frame = grid.layoutAttributesForItem(at: path)?.frame else { return }
        let room = frame.insetBy(dx: -Theme.Spacing.xl, dy: -Theme.Spacing.xl)
        let moves = animated && window != nil && !UIAccessibility.isReduceMotionEnabled
        grid.scrollRectToVisible(room, animated: moves)
    }
}
