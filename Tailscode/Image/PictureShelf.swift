import TailscodeCore
import UIKit

/// The shelf: every picture the machine keeps and every one on its way, the newest first.
///
/// Where its tiles stand is the rack's. It decides nothing about them either: which tile is on the
/// stage, what a press does and what a tile can be asked are its owner's.
@MainActor
final class PictureShelf: NSObject {
    enum Item: Hashable {
        case tile(String)
        case note
        /// The way out of what was hidden, first in line while that is what the shelf shows.
        case back
    }

    let rack = StudioRack(name: ImageGenLibraryWords.title)
    var onPick: ((String) -> Void)?
    /// A tile came into view.
    var onShow: ((String) -> Void)?
    var onRefresh: (() -> Void)?
    var onLeaveHidden: (() -> Void)?
    var menu: ((String) -> UIContextMenuConfiguration?)?
    /// The menu's own picture of the tile was pressed.
    var onOpen: ((String) -> Void)?
    var drag: ((String) -> [UIDragItem])?

    private let studio: ImageStudio
    private var grid: UICollectionView { rack.grid }
    private var source: UICollectionViewDiffableDataSource<Int, Item>!
    private var stamps: [Item: Stamp] = [:]
    private var selected: String?

    /// What a tile's look depends on beyond its own picture, so only the ones that changed are drawn
    /// again.
    private struct Stamp: Equatable {
        let isJob: Bool
        let isOut: Bool
        let hasItem: Bool
        let isUnseen: Bool
        let isSelected: Bool
    }

    /// Nothing is on it, and the machine has been asked: all there is to say is that it is empty.
    var isBare: Bool { studio.entries.isEmpty && !studio.desk.showsHidden && studio.library.state == .loaded }

    init(studio: ImageStudio) {
        self.studio = studio
        super.init()
        grid.delegate = self
        grid.dragDelegate = self
        grid.dragInteractionEnabled = true
        rack.onRefresh = { [weak self] in self?.onRefresh?() }
        rack.onRest = { [weak self] in self?.showAll() }
        rack.marked = { [weak self] in
            self?.selected.flatMap { self?.source.indexPath(for: .tile($0)) }
        }
        configureSource()
    }

    private func configureSource() {
        let tile = UICollectionView.CellRegistration<StudioTileCell, Item> { [weak self] cell, _, item in
            guard let self, case .tile(let id) = item else { return }
            self.draw(id, in: cell)
        }
        let note = UICollectionView.CellRegistration<ImageStripNoteCell, Item> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.apply(self.studio.library.state, machine: self.studio.library.machine)
        }
        let back = UICollectionView.CellRegistration<StudioBackCell, Item> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.apply(ImageGenLibraryWords.hiddenHeading(self.studio.desk.hiddenCount))
        }
        source = UICollectionViewDiffableDataSource<Int, Item>(collectionView: grid) {
            view, indexPath, item in
            switch item {
            case .tile: return view.dequeueConfiguredReusableCell(using: tile, for: indexPath, item: item)
            case .note: return view.dequeueConfiguredReusableCell(using: note, for: indexPath, item: item)
            case .back: return view.dequeueConfiguredReusableCell(using: back, for: indexPath, item: item)
            }
        }
    }

    private func draw(_ id: String, in cell: StudioTileCell) {
        guard let entry = studio.entry(id) else { return }
        defer { cell.telling = telling }
        cell.apply(.init(entry, in: studio, selected: selected), library: studio.library)
    }

    /// The rack stands somewhere else, where a tile is drawn at another size.
    func rackMoved() {
        redraw(source.snapshot().itemIdentifiers)
        revealSelected(animated: false)
    }

    /// Takes in the shelf as it now stands.
    func apply(animated: Bool) {
        telling += 1
        let entries = studio.entries
        let previous = selected
        selected = StudioShelf.selection(in: entries, desk: studio.desk)
        var next: [Item: Stamp] = [:]
        for entry in entries {
            next[.tile(entry.id)] = Stamp(
                isJob: entry.job != nil, isOut: entry.isInFlight, hasItem: entry.item != nil,
                isUnseen: entry.isUnseen, isSelected: entry.id == selected)
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, Item>()
        snapshot.appendSections([0])
        let showsHidden = studio.desk.showsHidden
        if showsHidden { snapshot.appendItems([.back]) }
        if !entries.isEmpty {
            snapshot.appendItems(entries.map { .tile($0.id) })
        } else if !showsHidden {
            snapshot.appendItems([.note])
        }
        let changed = next.compactMap { item, stamp in
            stamps[item].map { $0 != stamp } ?? false ? item : nil
        }
        snapshot.reconfigureItems((changed + [.note, .back]).filter { snapshot.indexOfItem($0) != nil })
        stamps = next
        rack.holdsNote = entries.isEmpty && !showsHidden
        source.apply(snapshot, animatingDifferences: animated && rack.window != nil && !rack.mover.isMoving)
        grid.accessibilityValue = studio.library.line
        title()
        if selected != previous { revealSelected(animated: animated) }
    }

    private func title() {
        let desk = studio.desk
        rack.title(
            desk.showsHidden
                ? ImageGenLibraryWords.hiddenHeading(desk.hiddenCount)
                : ImageGenLibraryWords.heading(machine: studio.library.machine),
            count: desk.showsHidden ? nil : ImageGenLibraryWords.count(studio.entries.count))
    }

    /// How many times the shelf has had something new to say. A tile that was made ready ahead of being seen
    /// is drawn again as it comes only when that has moved on since.
    private var telling = 0

    /// The tiles of the renders alone, which is all that a step or a sketch changes.
    func refreshRenders() {
        for (item, stamp) in stamps where stamp.isJob {
            if case .tile(let id) = item { refresh(id) }
        }
    }

    /// Draws one tile again if it is on the screen. One that is not is drawn as it comes, so a long shelf
    /// being read about picture by picture never has all of its tiles gone through for each.
    func refresh(_ id: String) {
        telling += 1
        guard let path = source.indexPath(for: .tile(id)),
            let cell = grid.cellForItem(at: path) as? StudioTileCell
        else { return }
        draw(id, in: cell)
    }

    private func redraw(_ items: [Item]) {
        var snapshot = source.snapshot()
        let held = items.filter { snapshot.indexOfItem($0) != nil }
        guard !held.isEmpty else { return }
        snapshot.reconfigureItems(held)
        source.apply(snapshot, animatingDifferences: false)
    }

    /// Brings the tile of what is on the stage into view.
    private func revealSelected(animated: Bool) {
        guard let selected, let path = source.indexPath(for: .tile(selected)) else { return }
        rack.reveal(path, animated: animated)
    }

    /// Where a picture's tile stands, for a viewer that opens it out of there.
    func home(of id: String) -> PictureHome? {
        guard rack.placement != .away, let path = source.indexPath(for: .tile(id)),
            let cell = grid.cellForItem(at: path) as? StudioTileCell, let image = cell.standing
        else { return nil }
        return PictureHome(view: cell.contentView, pixels: cell.contentView.bounds, cornerRadius: 7, image: image)
    }

    #if DEBUG
        func scrollToEnd() {
            guard let last = source.snapshot().itemIdentifiers.last, let path = source.indexPath(for: last)
            else { return }
            grid.scrollToItem(at: path, at: rack.placement == .rail || rack.isOpen ? .bottom : .right, animated: true)
        }
    #endif
}

extension PictureShelf: UICollectionViewDelegate {
    private func tileID(at path: IndexPath) -> String? {
        guard case .tile(let id) = source.itemIdentifier(for: path) else { return nil }
        return id
    }

    private func isPressable(_ path: IndexPath) -> Bool {
        source.itemIdentifier(for: path).map { $0 != .note } ?? false
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt path: IndexPath) -> Bool {
        isPressable(path)
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt path: IndexPath) -> Bool {
        isPressable(path)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        collectionView.deselectItem(at: path, animated: false)
        switch source.itemIdentifier(for: path) {
        case .tile(let id): onPick?(id)
        case .back: onLeaveHidden?()
        case .note, nil: break
        }
    }

    func collectionView(
        _ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt path: IndexPath
    ) {
        guard let id = tileID(at: path) else { return }
        if !isRushing { onShow?(id) }
        if let tile = cell as? StudioTileCell, tile.telling != telling { draw(id, in: tile) }
    }

    /// The machine is not asked for a picture nobody stayed to see.
    func collectionView(
        _ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell,
        forItemAt path: IndexPath
    ) { (cell as? StudioTileCell)?.leave(studio.library) }

    /// Whether the tiles go by too fast to be looked at one by one.
    private var isRushing: Bool { rack.mover.isMoving || grid.isDecelerating }

    /// What the tiles in sight have to say about themselves, once they stay there.
    private func showAll() {
        for path in grid.indexPathsForVisibleItems { tileID(at: path).map { onShow?($0) } }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { showAll() }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        paths.first.flatMap(tileID).flatMap { menu?($0) }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: any UIContextMenuInteractionCommitAnimating
    ) {
        guard let id = configuration.identifier as? String else { return }
        animator.preferredCommitStyle = .dismiss
        animator.addCompletion { [weak self] in self?.onOpen?(id) }
    }
}

extension PictureShelf: UICollectionViewDragDelegate {
    /// A picture lifted out of the gallery is on its way somewhere the gallery covers.
    func collectionView(_ collectionView: UICollectionView, dragSessionWillBegin session: any UIDragSession) {
        rack.setOpen(false)
    }

    func collectionView(
        _ collectionView: UICollectionView, itemsForBeginning session: any UIDragSession,
        at path: IndexPath
    ) -> [UIDragItem] { tileID(at: path).flatMap { drag?($0) } ?? [] }

    func collectionView(
        _ collectionView: UICollectionView, itemsForAddingTo session: any UIDragSession,
        at path: IndexPath, point: CGPoint
    ) -> [UIDragItem] { tileID(at: path).flatMap { drag?($0) } ?? [] }

    func collectionView(_ collectionView: UICollectionView, dragPreviewParametersForItemAt path: IndexPath)
        -> UIDragPreviewParameters?
    {
        guard let cell = collectionView.cellForItem(at: path) else { return nil }
        let parameters = UIDragPreviewParameters()
        parameters.visiblePath = UIBezierPath(roundedRect: cell.bounds, cornerRadius: 7)
        return parameters
    }
}
