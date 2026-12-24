import TailscodeCore
import UIKit

/// Whoever the lane belongs to: what a press on a slot does, what a hold on one offers, and room
/// for the lane when it grows.
@MainActor
protocol PartyLaneKeeper: AnyObject {
    func partyTake(slot: Int)
    func partyFill(slot: Int)
    func partyStep(slot: Int)
    func partyArrange(_ on: Bool)
    func partyCancelFill()
    func partyPress(_ line: ModelNewsLine, _ action: ModelNewsLine.Action)
    func partyMenu(for tile: PartyTileView) -> UIContextMenuConfiguration?
    func partyDropped(_ held: PartyHeldModel, on slot: Int)
    func partyGrew()
    func partyNaming(_ tile: PartyTileView)
}

/// A model on its way from the list to a slot, under a finger.
struct PartyHeldModel {
    let preset: ModelPreset
    let home: String
    let word: String
}

/// The six models a person carries, across the head of the full list: a row of tiles a thumb
/// slides along, three to a phone's width with the next one showing, all six side by side where
/// there is room.
///
/// *Edit* unfolds the same tiles into a grid where each is renamed, given another model or level,
/// carried onto another to swap, or let go; a slot being filled stands lit while the list under it
/// answers. The lane lays itself out by hand at the width it is told (`fit`), because it stands in
/// a list that has to know its height before it is on screen.
@MainActor
final class PartyLaneView: UIView {
    /// Everything the lane says, so being asked to say the same again costs the comparison alone.
    struct Reading: Equatable {
        var cards: [PartyCard]
        var news: [ModelNewsLine]
        var isBusy: Bool
        var follows: Bool

        var held: Int { cards.count { !$0.isHollow } }
    }

    enum Mode: Equatable {
        case standing
        case arranging
        case filling(Int)
    }

    weak var keeper: PartyLaneKeeper?
    var onFollow: (() -> Void)?

    private(set) var mode = Mode.standing
    private(set) var reading = Reading(cards: [], news: [], isBusy: false, follows: false)
    private(set) var tiles: [PartyTileView] = []
    /// Whether the screen is too short for a mark over its words.
    var isFlat = false {
        didSet { if isFlat != oldValue { pose() } }
    }

    private static let gap: CGFloat = 8
    private static let edge = Theme.Spacing.l
    /// How wide a tile reads best at the type size in force.
    private static var tileWidth: CGFloat { 118 * min(1.5, PartyType.font(16, .semibold).pointSize / 16) }

    private let column = UIStackView()
    private let heading = UILabel()
    private let edit = SlopButton(type: .custom)
    private let tray = UIScrollView()
    private let newsCard = PartyNewsCard()
    private let hint = UILabel()
    private let follow = SlopButton(type: .custom)
    private var trayHeight = NSLayoutConstraint()
    private var fitted: CGFloat = 0
    /// Whether the row still stands where the list opened it.
    private var followsUse = true
    private let pointer = PartyPointer()
    private var dragOrigin: CGPoint = .zero
    private weak var dragTarget: PartyTileView?

    init() {
        super.init(frame: .zero)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        heading.font = Theme.Ramp.font(.sectionLabel)
        heading.adjustsFontForContentSizeCategory = true
        heading.numberOfLines = 0
        heading.accessibilityTraits = .header
        var plain = UIButton.Configuration.plain()
        plain.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 4)
        edit.configuration = plain
        edit.setContentHuggingPriority(.required, for: .horizontal)
        edit.setContentCompressionResistancePriority(.required, for: .horizontal)
        edit.addAction(UIAction { [weak self] _ in self?.pressedEdit() }, for: .touchUpInside)
        let head = UIStackView(arrangedSubviews: [heading, edit])
        head.alignment = .center
        head.spacing = Theme.Spacing.s

        tray.showsHorizontalScrollIndicator = false
        tray.alwaysBounceHorizontal = false
        tray.panGestureRecognizer.addTarget(self, action: #selector(slid))
        tray.translatesAutoresizingMaskIntoConstraints = false
        trayHeight = tray.heightAnchor.constraint(equalToConstant: 0)
        trayHeight.isActive = true
        for slot in 0..<ModelParty.size {
            let tile = PartyTileView(slot: slot)
            wire(tile)
            tiles.append(tile)
            tray.addSubview(tile)
        }

        newsCard.isHidden = true
        newsCard.onPress = { [weak self] line, action in self?.keeper?.partyPress(line, action) }
        newsCard.onFold = { [weak self] in self?.newsFolded() }

        hint.numberOfLines = 0
        hint.font = Theme.Ramp.font(.panelFootnote)
        hint.adjustsFontForContentSizeCategory = true
        hint.textColor = Theme.Color.secondaryLabel
        hint.text = String(localized: "Tap a name, a model or a level to change it. Drag a tile by its top onto another to swap them.")

        var back = UIButton.Configuration.plain()
        back.title = String(localized: "Follow this server")
        back.image = UIImage(
            systemName: "arrow.uturn.backward",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        back.imagePadding = 6
        back.baseForegroundColor = Theme.Color.accent
        back.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)
        follow.configuration = back
        follow.contentHorizontalAlignment = .leading
        follow.addAction(UIAction { [weak self] _ in self?.onFollow?() }, for: .touchUpInside)

        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        for view in [
            Self.inset(head, by: Self.edge + 4, Self.edge), tray, Self.inset(hint, by: Self.edge + 4, Self.edge + 4),
            Self.inset(follow, by: Self.edge + 4, Self.edge), Self.inset(newsCard, by: Self.edge, Self.edge),
        ] { column.addArrangedSubview(view) }
        column.setCustomSpacing(2, after: column.arrangedSubviews[0])
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.xs),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        dress()
    }

    private static func inset(_ view: UIView, by leading: CGFloat, _ trailing: CGFloat) -> UIView {
        let host = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        let foot = view.bottomAnchor.constraint(equalTo: host.bottomAnchor)
        foot.priority = .defaultHigh
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: host.topAnchor), foot,
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: leading),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -trailing),
        ])
        return host
    }

    private func wire(_ tile: PartyTileView) {
        let slot = tile.slot
        tile.onTake = { [weak self] in self?.pressed(slot) }
        tile.onRelease = {
            Theme.Haptics.selection()
            ModelParty.release(slot: slot)
        }
        tile.onRename = { name in ModelParty.rename(slot: slot, to: name) }
        tile.onStep = { [weak self] in self?.keeper?.partyStep(slot: slot) }
        tile.onReplace = { [weak self] in self?.keeper?.partyFill(slot: slot) }
        tile.onMove = { delta in
            ModelParty.swap(slot, slot + delta)
            Theme.Haptics.selection()
        }
        tile.onStartRename = { [weak self] in self?.startRename(slot) }
        tile.onNameFocus = { [weak self, weak tile] focused in
            guard focused, let tile else { return }
            self?.keeper?.partyNaming(tile)
        }
        tile.onNameGrow = { [weak self] in self?.refit() }
        tile.onMenu = { [weak self] tile in self?.keeper?.partyMenu(for: tile) }
        tile.addInteraction(UIDropInteraction(delegate: self))
        tile.addInteraction(UIPointerInteraction(delegate: pointer))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        pan.delegate = self
        tile.addGestureRecognizer(pan)
    }

    /// Whether the list the lane leads is on screen: one that waits for its press holds still.
    func setOnStage(_ on: Bool) { tiles.forEach { $0.isOnStage = on } }

    private func pressed(_ slot: Int) {
        guard reading.cards.indices.contains(slot) else { return }
        guard !reading.cards[slot].isHollow else {
            keeper?.partyFill(slot: slot)
            return
        }
        guard mode != .arranging else { return }
        keeper?.partyTake(slot: slot)
    }

    private func pressedEdit() {
        tiles.forEach { $0.endNaming() }
        switch mode {
        case .standing: keeper?.partyArrange(true)
        case .arranging: keeper?.partyArrange(false)
        case .filling: keeper?.partyCancelFill()
        }
    }

    func startRename(_ slot: Int) {
        if mode != .arranging { keeper?.partyArrange(true) }
        tiles[slot].focusName()
    }

    func endNaming() { tiles.forEach { $0.endNaming() } }

    /// The lane as it opens: at the first tile, or as far along as it takes to show the slot in use
    /// whole, with one line of news.
    func rest() {
        endNaming()
        newsCard.fold()
        setMode(.standing)
        followsUse = true
        showInUse()
    }

    /// Slides the row to the slot in use, until a finger has moved it.
    private func showInUse() {
        guard followsUse, mode == .standing else { return }
        tray.contentOffset = .zero
        guard let slot = reading.cards.firstIndex(where: \.isInUse) else { return }
        showWhole(slot)
    }

    private func newsFolded() {
        guard !UIAccessibility.isReduceMotionEnabled else {
            keeper?.partyGrew()
            return
        }
        UIView.animate(
            withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
            options: [.allowUserInteraction]
        ) { self.keeper?.partyGrew() }
    }

    var isNaming: Bool { tiles.contains(where: \.isNameFocused) }

    /// Says what the party is now. Being told the same again draws nothing.
    @discardableResult
    func say(_ next: Reading) -> Bool {
        guard next != reading else { return false }
        reading = next
        newsCard.show(next.news)
        pose()
        return true
    }

    func setMode(_ next: Mode) {
        guard next != mode else { return }
        mode = next
        if next != .standing { followsUse = false }
        if next == .arranging { tray.contentOffset = .zero }
        pose()
        if case .filling(let slot) = next { showWhole(slot) }
    }

    @objc private func slid() { followsUse = false }

    /// Slides the row until the tile is whole on screen, once the tiles stand in a row.
    private func showWhole(_ slot: Int) {
        guard fitted > 0, tray.isScrollEnabled else { return }
        let tile = tiles[slot].frame
        let most = tray.contentSize.width - fitted
        tray.contentOffset.x = min(max(tray.contentOffset.x, tile.maxX + Self.edge - fitted), tile.minX - Self.edge, most)
    }

    private func pose() {
        let quiet = isFlat || (reading.held == 0 && mode == .standing)
        for (tile, card) in zip(tiles, reading.cards) {
            tile.wear(
                card,
                pose: PartyTileView.Pose(
                    isArranging: mode == .arranging, isFlat: quiet && mode != .arranging, isBusy: reading.isBusy,
                    isFilling: mode == .filling(tile.slot)))
        }
        dress()
        refit()
    }

    /// The words of the head, and which of the rows under the tiles stand.
    private func dress() {
        var words = AttributedString()
        var role = AttributeContainer()
        role.font = Theme.Ramp.font(.rowMeta)
        var strong = AttributeContainer()
        strong.font = PartyType.font(13, .semibold)
        strong.foregroundColor = Theme.Color.accent
        switch mode {
        case .standing:
            heading.text = String(localized: "Party").uppercased()
            heading.textColor = Theme.Color.secondaryLabel
            role.foregroundColor = Theme.Color.tertiaryLabel
            words = AttributedString(String(localized: "\(reading.held) of \(ModelParty.size)") + " · ", attributes: role)
            role.foregroundColor = Theme.Color.secondaryLabel
            words += AttributedString(String(localized: "Edit"), attributes: role)
            edit.accessibilityLabel = String(localized: "Edit party")
        case .arranging:
            heading.text = String(localized: "Party").uppercased()
            heading.textColor = Theme.Color.secondaryLabel
            words = AttributedString(String(localized: "Done"), attributes: strong)
            edit.accessibilityLabel = String(localized: "Done")
        case .filling(let slot):
            heading.text = String(localized: "Pick a model for slot \(slot + 1)")
            heading.textColor = Theme.Color.accent
            words = AttributedString(String(localized: "Cancel"), attributes: strong)
            edit.accessibilityLabel = String(localized: "Cancel")
        }
        edit.configuration?.attributedTitle = words
        column.setCustomSpacing(mode == .arranging ? Self.badgeRoom : 2, after: column.arrangedSubviews[0])
        stand(hint, mode == .arranging)
        stand(follow, reading.follows && mode == .standing)
        stand(newsCard, mode == .standing && !reading.news.isEmpty)
    }

    /// Room over the grid for the badges that let a slot go, which stand on their tiles' corners.
    private static let badgeRoom: CGFloat = 12

    /// Gives a row its place at once and fades it in there. A stack that takes a row in while it
    /// is animating measures it at nothing, and the lane was that much too short for its hint.
    private func stand(_ row: UIView, _ stands: Bool) {
        guard let host = row.superview, host.isHidden == stands else { return }
        UIView.performWithoutAnimation {
            host.isHidden = !stands
            if stands { row.alpha = 0 }
        }
        row.alpha = stands ? 1 : 0
    }

    private func refit() {
        guard fitted > 0 else { return }
        let width = fitted
        fitted = 0
        fit(width: width)
        keeper?.partyGrew()
    }

    /// Lays the tiles out for a width: a row that slides, all six in a line where they fit, and a
    /// grid while the party is being arranged.
    func fit(width: CGFloat) {
        guard width > 0, abs(width - fitted) > 0.5 else { return }
        fitted = width
        let side = Self.edge
        let room = width - 2 * side
        let best = isFlat && mode != .arranging ? Self.tileWidth * 1.35 : Self.tileWidth
        let fits = Int((room + Self.gap) / (best * 0.93 + Self.gap))
        let columns: Int
        let tile: CGFloat
        if mode == .arranging {
            columns = fits >= ModelParty.size ? ModelParty.size : max(2, min(3, Int((room + Self.gap) / (best * 0.8 + Self.gap))))
            tile = (room - CGFloat(columns - 1) * Self.gap) / CGFloat(columns)
        } else if fits >= ModelParty.size {
            columns = ModelParty.size
            tile = min(Self.tileWidth * 1.5, (room - CGFloat(columns - 1) * Self.gap) / CGFloat(columns))
        } else {
            columns = ModelParty.size
            let shown = max(1, ((width - side - Self.sliver) / (best + Self.gap)).rounded())
            tile = (width - side - Self.sliver) / shown - Self.gap
        }
        var top: CGFloat = 0
        for row in stride(from: 0, to: tiles.count, by: columns) {
            let line = tiles[row..<min(row + columns, tiles.count)]
            let height = line.map { $0.height(at: tile) }.max() ?? 0
            for (index, view) in line.enumerated() {
                let frame = CGRect(
                    x: side + CGFloat(index) * (tile + Self.gap), y: top, width: tile, height: height)
                view.bounds = CGRect(origin: .zero, size: frame.size)
                view.center = CGPoint(x: frame.midX, y: frame.midY)
                view.layoutIfNeeded()
            }
            top += height + Self.gap
        }
        let tall = max(0, top - Self.gap)
        trayHeight.constant = tall
        tray.contentSize = CGSize(
            width: CGFloat(columns) * (tile + Self.gap) - Self.gap + 2 * side, height: tall)
        tray.isScrollEnabled = tray.contentSize.width > width + 0.5
        tray.clipsToBounds = mode != .arranging
        hint.preferredMaxLayoutWidth = width - 2 * (Self.edge + 4)
        if !tray.isScrollEnabled { tray.contentOffset = .zero }
        showInUse()
    }

    /// How much of the tile past the last whole one shows, which is what says the row slides.
    private static let sliver: CGFloat = 14
}

extension PartyLaneView: UIGestureRecognizerDelegate {
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let tile = pan.view as? PartyTileView
        else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let start = pan.location(in: tile) - pan.translation(in: tile)
        return mode == .arranging && !tile.card.isHollow && !tile.isNameFocused && tile.handle.contains(start)
    }

    /// The list the lane stands in waits for a tile's own pan, which says at once whether the
    /// finger is on a handle.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        mode == .arranging && other is UIPanGestureRecognizer && other.view is UIScrollView
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        guard let tile = pan.view as? PartyTileView else { return }
        switch pan.state {
        case .began:
            dragOrigin = tile.center
            tray.bringSubviewToFront(tile)
            Theme.Haptics.selection()
            UIView.animate(withDuration: 0.15) { tile.lift(by: .zero) }
        case .changed:
            tile.lift(by: pan.translation(in: tray))
            retarget(at: pan.location(in: tray), excluding: tile)
        case .ended:
            drop(tile)
        default:
            reset(tile)
        }
    }

    private func retarget(at point: CGPoint, excluding tile: PartyTileView) {
        let hit = tiles.first { $0 !== tile && $0.frame.contains(point) }
        guard hit !== dragTarget else { return }
        dragTarget?.setTargeted(false)
        dragTarget = hit
        hit?.setTargeted(true)
        if hit != nil { Theme.Haptics.notch() }
    }

    private func drop(_ tile: PartyTileView) {
        guard let target = dragTarget else { return reset(tile) }
        dragTarget = nil
        let delta = target.center - dragOrigin
        UIView.animate(
            withDuration: 0.18, delay: 0, options: .curveEaseOut, animations: { tile.lift(by: delta) },
            completion: { _ in
                target.setTargeted(false)
                tile.settle()
                ModelParty.swap(tile.slot, target.slot)
                Theme.Haptics.success()
            })
    }

    private func reset(_ tile: PartyTileView) {
        dragTarget?.setTargeted(false)
        dragTarget = nil
        UIView.animate(
            withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: [],
            animations: { tile.settle() })
    }
}

extension CGPoint {
    fileprivate static func - (left: CGPoint, right: CGPoint) -> CGPoint {
        CGPoint(x: left.x - right.x, y: left.y - right.y)
    }
}

extension PartyLaneView: UIDropInteractionDelegate {
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        Self.held(in: session) != nil
    }

    func dropInteraction(
        _ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession
    ) -> UIDropProposal {
        UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
        (interaction.view as? PartyTileView)?.setTargeted(true)
        Theme.Haptics.notch()
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
        (interaction.view as? PartyTileView)?.setTargeted(false)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
        (interaction.view as? PartyTileView)?.setTargeted(false)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        guard let tile = interaction.view as? PartyTileView, let held = Self.held(in: session) else { return }
        keeper?.partyDropped(held, on: tile.slot)
    }

    private static func held(in session: UIDropSession) -> PartyHeldModel? {
        session.localDragSession?.items.lazy.compactMap { $0.localObject as? PartyHeldModel }.first
    }
}
