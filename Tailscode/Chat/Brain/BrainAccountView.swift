import TailscodeCore
import UIKit

/// The right side of an open brain, and on a phone its whole body: the agent talking to you. The
/// entity's header, whatever it is waiting on you for and the step it is on now stay pinned above a
/// scrolling story of what it was asked, its plan, what it said, what it thought, the work between
/// two utterances folded to a line, and what came of the turn. The step under the cursor is opened
/// inside the story, or, from an account wide enough for two columns, beside it.
///
/// The story is a list that exists only near the viewport, so a turn of two thousand steps costs a
/// screenful, and it follows a running turn until the reader scrolls away.
@MainActor
final class BrainAccountView: UIView, UICollectionViewDelegate {
    let env: BrainAccountEnv

    let header = BrainAccountHeaderView()
    private let askCard = BrainAskCardView()
    private let nowView = BrainNowView()
    private let rule = UIView()
    var collection: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!
    private let detailScroll = UIScrollView()
    private let detailEmpty = UILabel()
    private var detailCard: BrainStepCard?
    let pill = UIButton(type: .system)

    /// The turn drawn by the chat's own cells, which stands in the story's place in a phone's
    /// sheet.
    var feed: TurnFeedView? {
        didSet {
            guard feed !== oldValue else { return }
            oldValue?.removeFromSuperview()
            collection.isHidden = feed != nil
            if let feed {
                insertSubview(feed, aboveSubview: collection)
                feed.onUserScroll = { [weak self] in self?.handScrolled() }
            }
            setNeedsLayout()
        }
    }

    private var items: [BrainAccountItem] = []
    private var index: [String: Int] = [:]
    private var keys: [String: Int] = [:]
    private var pools: [String: String] = [:]
    private var heldRefresh: (prompt: String?, answer: String)?
    private var heldRestyle = false
    private var saidScrolled = false
    private var account: NeuralAccount?
    private var arrivals: [String: CFTimeInterval] = [:]
    private var knownIDs = Set<String>()
    private var seeded = false
    private var userDragging = false
    private var lastCursor: String?
    /// A press inside the account is being answered: the cursor may move, the page may not.
    private var isPressing = false
    /// The room a page keeps at the right end of its header for its own buttons.
    var pageButtons = CGSize.zero {
        didSet { if pageButtons != oldValue { header.accessorySize = pageButtons } }
    }
    /// The filters of a page, which stand between who worked and the story.
    var pageBar: BrainListHeader? {
        didSet { if pageBar !== oldValue { setNeedsLayout() } }
    }
    /// The room under the story that belongs to the bottom of the screen: it scrolls through it.
    var pageInset: CGFloat = 0 {
        didSet { if pageInset != oldValue { setNeedsLayout() } }
    }
    /// Whether who worked and what it came to stands above the story; a stage's page has a title
    /// of its own there.
    var showsHeader = true {
        didSet { if showsHeader != oldValue { setNeedsLayout() } }
    }
    private var lastWidth: CGFloat = 0
    private var layoutPass = 0
    private var twoColumns = false
    private var detailStep: String?
    private var detailKey = ""
    private(set) var storyWidth: CGFloat = 0
    private var readerWasOpen = false
    private var readerLeftFrom: (offset: CGPoint, cursor: String?)?
    private(set) var refreshes = 0
    /// The stage of the turn in short whose part of the account is shown, one-based steps; nil is
    /// the whole account.
    var scope: ClosedRange<Int>?
    private(set) var snapshots = 0

    /// The turn in short as a tablet's account shows it: in the story's place while it leads, as
    /// the way back over the story while a stage is open, and otherwise only the header's switch.
    struct Telling: Equatable {
        var pane: NeuralGistPane
        var leads: Bool
        var open: Int?
        var cursor: Int?
    }
    private(set) var telling: Telling?
    private let gist = BrainDeskGistView()
    private let gistSwitch = BrainGistSwitch()
    private var whole: NeuralAccount?
    var onStage: ((Int) -> Void)?
    /// Something was opened or folded.
    var onFolds: (() -> Void)?
    var onShort: ((Bool) -> Void)?
    /// Asks for the telling folded to so many stages; nil when it stays as it is.
    var foldTelling: ((Int) -> NeuralGistPane?)?

    init(env newEnv: BrainAccountEnv) {
        env = newEnv
        super.init(frame: .zero)
        var config = UICollectionLayoutListConfiguration(appearance: .plain)
        config.showsSeparators = false
        config.backgroundColor = .clear
        let layout = UICollectionViewCompositionalLayout { [weak newEnv] _, environment in
            let section = NSCollectionLayoutSection.list(using: config, layoutEnvironment: environment)
            if newEnv?.isPage == true {
                section.interGroupSpacing = 10
                section.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 0, trailing: 12)
            }
            return section
        }
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.delegate = self
        collection.alwaysBounceVertical = true
        collection.contentInsetAdjustmentBehavior = .never
        collection.allowsSelection = false
        collection.selfSizingInvalidation = .disabled
        for kind in ["asked", "plan", "said", "thought", "work", Self.openWorkPool, "result"] {
            collection.register(BrainItemCell.self, forCellWithReuseIdentifier: kind)
        }
        dataSource = UICollectionViewDiffableDataSource<Int, String>(collectionView: collection) {
            [weak self] collection, indexPath, id in
            self?.cell(collection, indexPath: indexPath, id: id)
        }
        rule.backgroundColor = BrainCanvas.rule
        addSubview(collection)
        addSubview(detailScroll)
        addSubview(header)
        addSubview(askCard)
        addSubview(nowView)
        addSubview(gist)
        addSubview(gistSwitch)
        gist.isHidden = true
        gist.clipsToBounds = true
        gistSwitch.isHidden = true
        gist.onOpen = { [weak self] index in self?.onStage?(index) }
        gist.onBack = { [weak self] in self?.onShort?(true) }
        gistSwitch.onChoose = { [weak self] short in self?.onShort?(short) }
        detailScroll.addSubview(detailEmpty)
        detailScroll.alwaysBounceVertical = true
        detailScroll.contentInsetAdjustmentBehavior = .never
        detailEmpty.numberOfLines = 0
        detailEmpty.textAlignment = .left
        askCard.isHidden = true
        nowView.isHidden = true
        var pillConfig = UIButton.Configuration.plain()
        pillConfig.background.backgroundColor = Theme.Color.secondaryBackground
        pillConfig.background.strokeColor = Theme.Color.accent
        pillConfig.background.strokeWidth = 1
        pillConfig.background.cornerRadius = 14
        pillConfig.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12)
        pillConfig.attributedTitle = AttributedString(
            NSAttributedString(
                string: Localized.text("Following paused: jump to latest"),
                attributes: BrainType.attributes(traitCollection, .control, color: Theme.Color.label)))
        pill.configuration = pillConfig
        pill.isHidden = true
        pill.addAction(
            UIAction { [weak self] _ in
                self?.env.jumpToLatest()
            }, for: .touchUpInside)
        addSubview(pill)
        addSubview(rule)
        isAccessibilityElement = false
        collection.accessibilityLabel = Localized.text("The agent's account of this turn")
        askCard.onGo = { [weak self] in self?.env.goToAsk() }
        askCard.onShow = { [weak self] id in self?.env.chooseStep(id, false) }
        nowView.onTap = { [weak self] id in self?.env.chooseStep(id, false) }
        env.itemChanged = { [weak self] id in self?.restyle(holding: id, moves: true) }
        env.cardChanged = { [weak self] id in self?.remeasure(id) }
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitPreferredContentSizeCategory.self,
            BrainTypeScale.self,
        ]) { (view: BrainAccountView, _) in
            guard !view.items.isEmpty else { return }
            view.redrawEverything()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static let openWorkPool = "work.open"

    /// The cells an item is drawn in. A work line that is unfolded holds a row for each of its
    /// steps and the open step's card, and takes its cells from a pool of its own: handed to a
    /// folded line and back, a cell made forty rows again every time the unfolded line came on
    /// screen, twenty milliseconds of a phone's main thread.
    private func pool(for item: BrainAccountItem) -> String {
        if case .work = item.kind, env.isOpen(item.id) { return Self.openWorkPool }
        return item.reuseID
    }

    private func cell(_ collection: UICollectionView, indexPath: IndexPath, id: String) -> UICollectionViewCell? {
        guard let at = index[id], at < items.count else { return nil }
        let item = items[at]
        let pool = pools[id] ?? pool(for: item)
        let cell = collection.dequeueReusableCell(withReuseIdentifier: pool, for: indexPath) as! BrainItemCell
        let key = keys[id] ?? 0
        if cell.shows(id, key: key) { return cell }
        ScrollCost.time("account.\(pool).configure") { fill(cell, with: item) }
        cell.note(id, key: key, env: env)
        return cell
    }

    private func fill(_ cell: BrainItemCell, with item: BrainAccountItem) {
        switch item.kind {
        case .said(let said):
            let view = (cell.content as? BrainSaidView) ?? BrainSaidView()
            if cell.content !== view { cell.install(view) }
            view.configure(item: item, said: said, env: env)
        case .thought(let thought):
            let view = (cell.content as? BrainThoughtView) ?? BrainThoughtView()
            if cell.content !== view { cell.install(view) }
            view.configure(item: item, thought: thought, env: env)
        case .work(let work):
            let view = (cell.content as? BrainWorkView) ?? BrainWorkView()
            if cell.content !== view { cell.install(view) }
            view.configure(item: item, work: work, env: env)
        case .asked(let asked):
            let view = (cell.content as? BrainAskedView) ?? BrainAskedView()
            if cell.content !== view { cell.install(view) }
            view.configure(asked: asked, env: env)
        case .plan(let plan):
            let view = (cell.content as? BrainPlanView) ?? BrainPlanView()
            if cell.content !== view { cell.install(view) }
            view.configure(plan: plan, env: env)
        case .result(let result):
            let view = (cell.content as? BrainResultView) ?? BrainResultView()
            if cell.content !== view { cell.install(view) }
            view.configure(result: result, env: env)
        }
    }

    func collectionView(
        _ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell,
        forItemAt indexPath: IndexPath
    ) {
        pin(cell)
        guard let id = dataSource.itemIdentifier(for: indexPath), let start = arrivals[id],
            !UIAccessibility.isReduceMotionEnabled
        else { return }
        arrivals[id] = nil
        guard CACurrentMediaTime() - start < 0.5 else { return }
        cell.contentView.alpha = 0.55
        cell.contentView.transform = CGAffineTransform(translationX: 0, y: 12)
        UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseOut]) {
            cell.contentView.alpha = 1
            cell.contentView.transform = .identity
        }
    }

    /// Whether the story is moving under a finger. What the turn does meanwhile is kept for the
    /// moment the story comes to rest: bringing the story to the turn sets every item's key again
    /// and hands the list a new snapshot, and a page a person is reading moves with the finger
    /// alone. The header and the line of the step in flight are outside the story and stay live.
    private var isScrollHeld: Bool {
        if collection.isDragging || collection.isDecelerating { return true }
        #if DEBUG
            return ScrollDrive.isDriving && seeded
        #else
            return false
        #endif
    }

    /// Brings the story to what was kept from it while it moved.
    private func settleHeld() {
        guard !isScrollHeld else { return }
        if let held = heldRefresh {
            heldRefresh = nil
            heldRestyle = false
            refresh(prompt: held.prompt, answer: held.answer)
        } else if heldRestyle {
            heldRestyle = false
            restyle()
        }
    }

    /// Works out what every item is made for now, and names the items whose answer changed.
    private func rekey(_ list: [BrainAccountItem]) -> [String] {
        var changed: [String] = []
        var next: [String: Int] = [:]
        next.reserveCapacity(list.count)
        for item in list {
            let value = key(for: item)
            next[item.id] = value
            if let old = keys[item.id], old != value { changed.append(item.id) }
        }
        keys = next
        env.itemKeys = next
        return changed
    }

    /// Marks the changed items of a snapshot for drawing again: in the cell they have, or in a
    /// cell of another pool when a work line was folded or unfolded.
    private func mark(_ changed: [String], in snapshot: inout NSDiffableDataSourceSnapshot<Int, String>, present: Set<String>) {
        var redraw: [String] = []
        var replace: [String] = []
        for id in changed where present.contains(id) {
            guard let at = index[id] else { continue }
            let pool = pool(for: items[at])
            if let old = pools[id], old != pool { replace.append(id) } else { redraw.append(id) }
        }
        for item in items { pools[item.id] = pool(for: item) }
        if !redraw.isEmpty { snapshot.reconfigureItems(redraw) }
        if !replace.isEmpty { snapshot.reloadItems(replace) }
    }

    /// Reads the model again and brings what is on screen to it.
    func refresh(prompt: String?, answer: String, animated: Bool = true) {
        refreshes += 1
        let model = env.model
        let whole = model.account(answer: answer.isEmpty ? nil : answer, prompt: prompt)
        self.whole = whole
        let next = scope.map { whole.scoped(to: $0) } ?? whole
        account = next
        if let feed {
            refreshFeed(feed, account: next)
            return
        }
        if isScrollHeld {
            heldRefresh = (prompt, answer)
            env.now = BrainDebug.now
            refreshPinned()
            return
        }
        heldRefresh = nil
        heldRestyle = false
        let list = model.stepList
        let made = BrainAccountItems.make(model: model, account: next, list: list)
        let live = model.turn.outcome == .running
        let fresh = made.filter { !knownIDs.contains($0.id) }
        if seeded, live, list.isFollowing, !UIAccessibility.isReduceMotionEnabled {
            for item in fresh {
                arrivals[item.id] = CACurrentMediaTime()
                if item.isSaid { env.justNow.insert(item.id) }
            }
            scheduleJustNowExpiry()
        }
        knownIDs.formUnion(made.map(\.id))
        seeded = true
        items = made
        index = Dictionary(made.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        env.now = BrainDebug.now
        visitCursor()
        let held = heldPlace()
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(made.map(\.id), toSection: 0)
        let changed = rekey(made)
        let present = Set(dataSource.snapshot().itemIdentifiers)
        pools = pools.filter { index[$0.key] != nil }
        mark(changed, in: &snapshot, present: present)
        env.memo.keep(only: Set(index.keys))
        snapshots += 1
        let wasAtEnd = isAtEnd
        dataSource.apply(snapshot, animatingDifferences: false)
        remeasure(changed)
        restore(held)
        afterApply(wasAtEnd: wasAtEnd, live: live)
        refreshPinned()
        refreshDetail()
        onFolds?()
        header.isHidden = !showsHeader
    }

    private func afterApply(wasAtEnd: Bool, live: Bool) {
        followCursor()
        if live, env.list.isFollowing, followsEnd { scrollToEnd(animated: seeded && !UIAccessibility.isReduceMotionEnabled && !wasAtEnd == false) }
    }

    private var isAtEnd: Bool {
        collection.contentOffset.y >= collection.contentSize.height - collection.bounds.height - 4
    }

    private var justNowTicket = 0

    private func scheduleJustNowExpiry() {
        justNowTicket += 1
        let ticket = justNowTicket
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.justNowTicket == ticket, !self.env.justNow.isEmpty else { return }
                self.env.justNow = []
                self.restyle()
            }
        }
    }

    /// The cursor, the pointer or something unfolded changed without the story's words changing:
    /// what shows it is drawn again.
    func restyle() { restyle(holding: nil, moves: false) }

    /// Draws again what changed and keeps the page where the reader has it: the top of `held`, or
    /// of the first item in view, stands where it stood. `moves` slides what is under a pressed
    /// item to its new place instead of putting it there.
    func restyle(holding held: String?, moves: Bool) {
        if let feed {
            feed.refresh()
            followCursor()
            pill.isHidden = !env.list.showsFollowPill || telling?.leads == true
            onFolds?()
            return
        }
        if isScrollHeld, held == nil {
            heldRestyle = true
            return
        }
        visitCursor()
        let changed = rekey(items)
        let outputChanged = !env.isPage && env.outputExpanded != readerWasOpen
        if outputChanged {
            readerWasOpen = env.outputExpanded
            env.interaction.readerOffsets = [:]
        }
        if !changed.isEmpty {
            let place = heldPlace(of: held)
            let before = held.flatMap { frame(of: $0)?.height }
            var snapshot = dataSource.snapshot()
            mark(changed, in: &snapshot, present: Set(snapshot.itemIdentifiers))
            dataSource.apply(snapshot, animatingDifferences: false)
            remeasure(changed)
            restore(place)
            if moves, let held, let before { settle(under: held, from: before) }
        }
        followCursor()
        refreshDetail()
        if outputChanged { settleReader() }
        pill.isHidden = !env.list.showsFollowPill || telling?.leads == true
        onFolds?()
    }

    /// An item grew or shrank with nothing it was made for changing (a card showed the rest of a
    /// command): it is measured again as it stands.
    private func remeasure(_ id: String) {
        guard index[id] != nil else { return }
        let place = heldPlace(of: id)
        env.memo.forget(id)
        cell(of: id)?.content?.setNeedsLayout()
        remeasure([id])
        restore(place)
    }

    /// Has the list ask these items how tall they are, and only these: a layout thrown away whole
    /// goes back to guessing every item above the page, which moved the page.
    private func remeasure(_ ids: [String]) {
        let paths = ids.compactMap { dataSource.indexPath(for: $0) }
        guard !paths.isEmpty else { return }
        let context = UICollectionViewLayoutInvalidationContext()
        context.invalidateItems(at: paths)
        collection.collectionViewLayout.invalidateLayout(with: context)
    }

    /// An item and how far under the top of the page its own top is.
    private struct Place {
        let id: String
        let top: CGFloat
    }

    /// Where the page is to be found again after its items are drawn anew: by the item that was
    /// pressed, else by the first one in view. An item whose top is above the page is held at the
    /// page's top when it was pressed, so a long line folds under the thumb that folded it.
    private func heldPlace(of pressed: String? = nil) -> Place? {
        let offset = collection.contentOffset.y
        if let pressed, let frame = frame(of: pressed) {
            return Place(id: pressed, top: max(frame.minY - offset, 0))
        }
        let first = collection.indexPathsForVisibleItems.min()
        guard let first, let id = dataSource.itemIdentifier(for: first), let frame = frame(of: id) else { return nil }
        return Place(id: id, top: frame.minY - offset)
    }

    private func restore(_ place: Place?) {
        collection.layoutIfNeeded()
        guard let place, offset > -collection.adjustedContentInset.top + 0.5 else { return }
        for _ in 0..<2 {
            guard let frame = frame(of: place.id) else { return }
            let lowest = max(-collection.adjustedContentInset.top, collection.contentSize.height + collection.adjustedContentInset.bottom - collection.bounds.height)
            let target = min(max(frame.minY - place.top, -collection.adjustedContentInset.top), lowest)
            guard abs(target - offset) > 0.5 else { return }
            collection.contentOffset.y = target
            collection.layoutIfNeeded()
        }
    }

    private func frame(of id: String) -> CGRect? {
        dataSource.indexPath(for: id).flatMap { collection.layoutAttributesForItem(at: $0)?.frame }
    }

    private func cell(of id: String) -> BrainItemCell? {
        dataSource.indexPath(for: id).flatMap { collection.cellForItem(at: $0) as? BrainItemCell }
    }

    /// Moves what a press moved: the items under the pressed one slide by as much as it grew or
    /// shrank, and it is uncovered as they do.
    private func settle(under id: String, from height: CGFloat) {
        guard window != nil, !UIAccessibility.isReduceMotionEnabled, let pressed = dataSource.indexPath(for: id),
            let now = frame(of: id)?.height, abs(now - height) > 0.5
        else { return }
        let motion = BrainAccountMotion()
        for path in collection.indexPathsForVisibleItems where path > pressed {
            guard let cell = collection.cellForItem(at: path) else { continue }
            motion.slide(cell.contentView, from: height - now)
        }
        guard let cell = cell(of: id) else { return }
        cell.uncover(from: height, motion: motion)
        (cell.content as? BrainWorkView)?.settle(motion)
    }

    /// The steps a work line stands for, as it is shown.
    func steps(of id: String) -> [String] { index[id].map { items[$0].stepIDs } ?? [] }

    /// The item a step is shown in.
    func item(holding step: String) -> String? { items.first { $0.stepIDs.contains(step) }?.id }

    /// The work lines the account shows, in order.
    var lineIDs: [String] { items.filter(\.isWork).map(\.id) }

    /// Answers a press inside the account: whatever the model does with it, the page does not
    /// scroll and no other line opens, because what was pressed is under the finger already.
    func pressing(_ answer: () -> Void) {
        let outer = isPressing
        isPressing = true
        answer()
        isPressing = outer
    }

    /// Follows a cursor that came from outside the account: the line it is in opens, and stays open.
    private func visitCursor() {
        guard env.cursor != env.interaction.followedCursor else { return }
        env.interaction.followedCursor = env.cursor
        guard !isPressing else { return }
        let line = env.cursor.flatMap { step in items.first { $0.isWork && $0.stepIDs.contains(step) }?.id }
        env.interaction.folds.visit(step: env.cursor, line: line)
    }

    /// Opens the line `step` is in and the step's card, for a page that begins at it.
    func visit(_ step: String) {
        if let feed {
            feed.open(step: step)
            return
        }
        env.interaction.folds.visit(step: step, line: items.first { $0.isWork && $0.stepIDs.contains(step) }?.id)
        restyle()
        layoutIfNeeded()
    }

    /// Opening the whole of a file scrolls the account, or the card beside it, until the reader
    /// leads; closing it puts the account back where it was.
    func settleReader() {
        layoutIfNeeded()
        collection.layoutIfNeeded()
        let scroller: UIScrollView = twoColumns ? detailScroll : collection
        if env.outputExpanded {
            guard let reader = openReader(in: scroller) else { return }
            readerLeftFrom = (scroller.contentOffset, env.cursor)
            let frame = reader.convert(reader.bounds, to: scroller)
            let lowest = max(0, scroller.contentSize.height - scroller.bounds.height)
            let target = min(max(0, frame.minY - (env.isPage ? Self.pageReaderLead : Self.readerLead)), lowest)
            scroller.setContentOffset(
                CGPoint(x: 0, y: target), animated: !UIAccessibility.isReduceMotionEnabled)
        } else if let left = readerLeftFrom {
            readerLeftFrom = nil
            guard left.cursor == env.cursor else { return }
            scroller.setContentOffset(left.offset, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    private static let readerLead: CGFloat = 30
    /// A page keeps the line the reader is in at its top, so the reader starts under it.
    private static let pageReaderLead: CGFloat = 68

    private func openReader(in scroller: UIScrollView) -> BrainDiffReaderView? {
        func find(_ view: UIView) -> BrainDiffReaderView? {
            if let reader = view as? BrainDiffReaderView { return reader }
            if env.isPage, let card = view as? BrainStepCard, card.stepID != env.cursor { return nil }
            for child in view.subviews { if let found = find(child) { return found } }
            return nil
        }
        return find(scroller)
    }

    private func redrawEverything() {
        env.epoch &+= 1
        env.memo.removeAll()
        let changed = rekey(items)
        guard !changed.isEmpty else { return }
        var snapshot = dataSource.snapshot()
        mark(changed, in: &snapshot, present: Set(snapshot.itemIdentifiers))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    func followCursor() {
        let cursor = env.cursor
        defer { lastCursor = cursor }
        guard let cursor, cursor != lastCursor else { return }
        guard !isPressing else { return }
        reveal(step: cursor)
    }

    /// Brings a step into view: the note that came before its work at the top, so what was said is
    /// read with what was done, or the step's own row where that is too far down its line to be
    /// seen from there. A step in view already moves nothing.
    func reveal(step id: String, animated: Bool = true) {
        if let feed {
            if !isPressing { feed.reveal(step: id, animated: animated) }
            return
        }
        guard !isPressing, let account, let item = account.item(containing: id), let at = index[item.id] else { return }
        collection.layoutIfNeeded()
        if let row = rowFrame(of: id, in: item.id), env.isPage || env.inlineCards,
            row.minY >= offset, row.maxY <= offset + collection.bounds.height * 0.7
        {
            return
        }
        let start = collection.contentOffset
        let lead = items[at].isWork && at > 0 && items[at - 1].isSaid ? at - 1 : at
        collection.scrollToItem(at: IndexPath(item: lead, section: 0), at: .top, animated: false)
        collection.layoutIfNeeded()
        if let row = rowFrame(of: id, in: item.id) ?? farRow(of: id, in: item.id),
            row.maxY > offset + collection.bounds.height * 0.6
        {
            let lowest = max(0, collection.contentSize.height + collection.contentInset.bottom - collection.bounds.height)
            collection.contentOffset.y = min(row.minY - collection.bounds.height * 0.3, lowest)
            collection.layoutIfNeeded()
        }
        let target = collection.contentOffset
        guard animated, window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        collection.contentOffset = start
        collection.setContentOffset(target, animated: true)
    }

    /// A step's row on the page, where its line is on screen.
    private func rowFrame(of step: String, in id: String) -> CGRect? {
        guard let cell = cell(of: id), let work = cell.content as? BrainWorkView, let row = work.rowFrame(of: step)
        else { return nil }
        return row.offsetBy(dx: 0, dy: cell.frame.minY)
    }

    /// The same for a line that is still under the page: brought up first, so it can be asked.
    private func farRow(of step: String, in id: String) -> CGRect? {
        guard items[index[id] ?? 0].isWork, let path = dataSource.indexPath(for: id) else { return nil }
        collection.scrollToItem(at: path, at: .top, animated: false)
        collection.layoutIfNeeded()
        return rowFrame(of: step, in: id)
    }

    func scrollToEnd(animated: Bool) {
        if let feed {
            feed.scrollToEnd(animated: animated)
            return
        }
        collection.layoutIfNeeded()
        let target = max(0, collection.contentSize.height - collection.bounds.height)
        collection.setContentOffset(
            CGPoint(x: 0, y: target), animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    func scrollToStart(animated: Bool = true) {
        if let feed {
            feed.scrollToStart(animated: animated)
            return
        }
        collection.setContentOffset(.zero, animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    /// Whether a running turn's story is kept at its end: always, save in a stage that is over,
    /// where nothing arrives.
    var followsEnd: Bool { scope.map { $0.upperBound >= env.model.steps.count } ?? true }

    /// Takes the telling as it stands, or lets go of it.
    func show(telling next: Telling?) {
        guard next != telling else { return }
        telling = next
        refreshPinned()
    }

    func scroll(by points: CGFloat) {
        let target = min(
            max(0, collection.contentOffset.y + points),
            max(0, collection.contentSize.height - collection.bounds.height))
        collection.setContentOffset(CGPoint(x: 0, y: target), animated: false)
    }

    func refreshPinned() {
        guard let account else { return }
        let model = env.model
        let vitals = account.vitals(now: env.now, lastActivity: env.lastActivity)
        header.configure(header: account.header, vitals: vitals)
        if let ask = account.askItem {
            askCard.configure(ask: ask, step: model.step(id: ask.stepID))
            askCard.isHidden = false
        } else {
            askCard.isHidden = true
        }
        if let live = account.live, account.askItem == nil, telling?.leads != true {
            nowView.configure(live: live, vitals: vitals, face: model.face)
            nowView.isHidden = false
        } else {
            nowView.isHidden = true
        }
        refreshTelling(vitals: vitals)
        pill.isHidden = !env.list.showsFollowPill || telling?.leads == true
        setNeedsLayout()
    }

    /// Makes the telling and the switch say what there is to say now.
    private func refreshTelling(vitals: NeuralAccount.Vitals) {
        guard let telling, let whole, let shown = account else {
            gist.isHidden = true
            gistSwitch.isHidden = true
            header.accessorySize = pageButtons
            return
        }
        let pane = telling.pane
        let total = whole.utteranceCount
        gistSwitch.isHidden = false
        gistSwitch.show(
            BrainGistSwitch.Content(
                short: pane.isModelWritten ? "\(NeuralGistWords.mark) \(NeuralGistWords.title)" : NeuralGistWords.title,
                told: telling.open == nil
                    ? NeuralGistWords.told(total) : NeuralGistWords.told(shown.utteranceCount, of: total),
                showsShort: telling.leads, isModelWritten: pane.isModelWritten, hint: pane.provenance))
        header.accessorySize = gistSwitch.fittedSize
        gist.isHidden = !telling.leads && telling.open == nil
        guard !gist.isHidden else { return }
        var content = BrainDeskGistView.Content(pane: pane, open: telling.open, cursor: telling.cursor)
        if telling.leads {
            content.fallback = vitals.counts
            content.result = pane.isWriting ? "" : NeuralGistWords.result(of: whole)
            if whole.askItem == nil, let live = whole.live {
                content.liveTitle = live.title
                content.liveArgument = live.argument
                content.liveSilent = vitals.isSilent
                content.liveSince = vitals.isSilent ? vitals.silentWords : vitals.lastOutputWords
            }
        }
        gist.show(content)
    }

    /// Lays the telling out in `room` and answers with its height. A turn that ran for hours is
    /// folded into the stages that have a row there, so it stands whole in a low window: nothing
    /// scrolls the telling. A running turn keeps the step in flight its line between two steps,
    /// so a stage does not come and go with it.
    private func fitTelling(width: CGFloat, room: CGFloat) -> CGFloat {
        guard var shown = telling else { return 0 }
        guard shown.leads, !shown.pane.isWriting, room > BrainDeskGistView.rowHeight else { return gist.fit(width: width) }
        let live: CGFloat = shown.pane.isRunning && askCard.isHidden && !gist.showsLive ? 30 : 0
        let rows = NeuralGistPane.rowsFitting(
            height: Double(room - gist.heightAroundRows(width: width) - live),
            rowHeight: Double(BrainDeskGistView.rowHeight))
        if let folded = foldTelling?(rows), folded != shown.pane {
            shown.pane = folded
            if let cursor = shown.cursor { shown.cursor = min(cursor, folded.rows.count - 1) }
            telling = shown
            refreshTelling(
                vitals: (account ?? whole)?.vitals(now: env.now, lastActivity: env.lastActivity)
                    ?? env.model.account().vitals(now: env.now))
        }
        return gist.fit(width: width)
    }

    /// The clock moved: the header's and the Now line's words that depend on it are written again.
    func tick() {
        guard account != nil else { return }
        env.now = BrainDebug.now
        refreshPinned()
        settleHeld()
    }

    private func refreshDetail() {
        guard twoColumns else {
            detailScroll.isHidden = true
            return
        }
        detailScroll.isHidden = false
        let model = env.model
        let step = model.previewedStep
        let key = "\(step ?? "-")|\(model.revision)|\(env.outputExpanded)|\(Int(detailScroll.bounds.width))|\(model.turn.outcome == .running ? env.model.steps.last?.outputLines.count ?? 0 : 0)"
        guard key != detailKey else { return }
        detailKey = key
        detailCard?.removeFromSuperview()
        detailCard = nil
        detailEmpty.isHidden = step != nil
        guard let step else {
            detailEmpty.attributedText = NSAttributedString(
                string: Localized.text("Select a step to read it here."),
                attributes: BrainType.attributes(traitCollection, .cardBody, color: Theme.Color.secondaryLabel))
            setNeedsLayout()
            return
        }
        let running = env.isRunningStep(step)
        let spec = BrainAccountEnv.CardSpec(stepID: step, preview: model.browseState.hovered == step && model.pinnedStep != step, live: running)
        guard let card = env.makeCard(for: spec) else { return }
        card.layer.borderWidth = 0
        card.onLayoutChange = { [weak self] in
            self?.detailKey = ""
            self?.refreshDetail()
        }
        detailScroll.addSubview(card)
        detailCard = card
        setNeedsLayout()
    }

    /// Sets the account's parts for the rect Core's metrics gave it.
    func configure(metrics: NeuralStageMetrics) {
        env.metrics = metrics
        twoColumns = metrics.arrangement == .split && metrics.accountLayout == .split
        env.inlineCards = !twoColumns
        storyWidth = CGFloat(metrics.story.width)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let metrics = env.metrics
        let split = metrics.arrangement == .split
        let story = twoColumns ? CGFloat(metrics.story.width) : width
        storyWidth = story
        var y: CGFloat = 0
        header.isHidden = !showsHeader
        let headerHeight = showsHeader ? header.height(forWidth: story) : 0
        header.frame = CGRect(x: 0, y: y, width: story, height: headerHeight)
        y += headerHeight
        if !askCard.isHidden {
            let inset: CGFloat = split ? 20 : 12
            let askWidth = story - inset - 12
            let height = askCard.height(forWidth: askWidth)
            askCard.frame = CGRect(x: inset, y: y + 6, width: askWidth, height: height)
            y += height + 12
        }
        if !nowView.isHidden {
            let height = nowView.height(forWidth: story)
            nowView.frame = CGRect(x: 0, y: y, width: story, height: height)
            y += height
        }
        if telling != nil {
            gistSwitch.frame = header.accessoryRect(forWidth: story)
        }
        if let bar = pageBar, let holder = superview, env.isPage {
            bar.frame = CGRect(x: frame.minX + 8, y: frame.minY + y, width: width - 16, height: 44)
            if bar.superview !== holder { holder.addSubview(bar) }
            holder.bringSubviewToFront(bar)
            y += 44
        }
        let leads = telling?.leads == true
        if !gist.isHidden {
            let width = min(story, CGFloat(NeuralStageMetrics.storyMax))
            let room = max(0, bounds.height - y)
            let height = min(fitTelling(width: width, room: room), room)
            gist.frame = CGRect(x: 0, y: y, width: width, height: height)
            y += height
        }
        collection.isHidden = leads || feed != nil
        feed?.isHidden = leads
        env.viewportHeight = twoColumns ? bounds.height : max(0, bounds.height - y - (env.isPage ? Self.pageReaderLead + pageInset : 0))
        let collectionWidth = twoColumns ? story : min(width, split ? CGFloat(NeuralStageMetrics.storyMax) : width)
        collection.frame = CGRect(x: 0, y: y, width: collectionWidth, height: max(0, bounds.height - y))
        feed?.frame = collection.frame
        feed?.bottomInset = 12 + pageInset
        collection.contentInset = UIEdgeInsets(top: env.isPage ? 0 : 4, left: 0, bottom: 12 + pageInset, right: 0)
        if twoColumns, let detail = metrics.detail {
            let x = CGFloat(detail.x - metrics.account.x)
            detailScroll.frame = CGRect(x: x, y: 0, width: CGFloat(detail.width), height: bounds.height)
            detailEmpty.frame = CGRect(x: 4, y: 20, width: detailScroll.bounds.width - 20, height: 40)
            if let card = detailCard {
                let cardWidth = detailScroll.bounds.width - 16
                let height = card.fittedHeight(width: cardWidth)
                card.frame = CGRect(x: 0, y: 8, width: cardWidth, height: height)
                detailScroll.contentSize = CGSize(width: detailScroll.bounds.width, height: height + 24)
            }
            rule.isHidden = true
        } else {
            detailScroll.isHidden = true
            rule.isHidden = true
        }
        let size = pill.sizeThatFits(CGSize(width: bounds.width, height: 30))
        pill.frame = CGRect(
            x: (collection.frame.width - size.width) / 2, y: collection.frame.maxY - size.height - 12 - pageInset,
            width: size.width, height: size.height)
        if abs(lastWidth - collection.frame.width) > 0.5 {
            lastWidth = collection.frame.width
            collection.collectionViewLayout.invalidateLayout()
            if !items.isEmpty { redrawEverything() }
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        userDragging = true
        saidScrolled = false
    }

    /// Whether the story is being moved by a person, or by a harness standing in for one.
    private var movesByHand: Bool {
        #if DEBUG
            if ScrollDrive.isDriving { return true }
        #endif
        return userDragging
    }

    /// A hand on a running turn's story stops the story following the turn, and says so once: the
    /// answer to it brings every part of the open Ironwit to the model, which a drag asked for on
    /// each of its frames.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        pinLines()
        guard scrollView === collection, movesByHand, !saidScrolled, env.model.scrollStopsFollowing
        else { return }
        saidScrolled = true
        env.scrolledByHand()
    }

    /// Keeps the line of an open run of steps at the top of the page for as long as its steps are
    /// under it, so what they belong to can be read, and folded, from anywhere in them.
    private func pinLines() {
        for cell in collection.visibleCells { pin(cell) }
    }

    /// Pins one line. A line that comes on screen already scrolled into its steps, after a jump,
    /// is laid out first, because where it may be held depends on how tall it is.
    private func pin(_ cell: UICollectionViewCell) {
        guard let work = (cell as? BrainItemCell)?.content as? BrainWorkView else { return }
        let depth = collection.contentOffset.y - cell.frame.minY
        if depth > 0 { cell.layoutIfNeeded() }
        work.pin(at: depth)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard !decelerate else { return }
        userDragging = false
        settleHeld()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        userDragging = false
        settleHeld()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { settleHeld() }

    #if DEBUG
        /// Scrolls the open reader of a whole file to `y` points, or `y,x`, for a debug walk.
        func walkReader(offset: String) {
            let parts = offset.split(separator: ",").compactMap { Double($0) }
            guard let y = parts.first, let reader = openReader(in: twoColumns ? detailScroll : collection)
            else { return }
            reader.contentOffset = CGPoint(x: parts.count > 1 ? parts[1] : 0, y: y)
        }

        /// Unfolds the nth work line, for a debug walk.
        func walkUnfold(_ number: Int) {
            let works = items.filter { $0.isWork }
            guard works.indices.contains(number - 1) else { return }
            env.toggleWork(works[number - 1].id)
        }
    #endif

    var scroller: UIScrollView { feed?.list ?? collection }
    var tellingFrame: CGRect { gist.isHidden ? .zero : gist.frame }
    var switchFrame: CGRect { gistSwitch.isHidden ? .zero : gistSwitch.frame }
    var itemCount: Int { items.count }
    var realizedCells: Int { collection.visibleCells.count }
    var contentHeight: CGFloat { collection.contentSize.height }
    var offset: CGFloat { collection.contentOffset.y }
    var visibleText: String {
        var words: [String] = []
        func walk(_ view: UIView) {
            if let label = view as? UILabel, let text = label.attributedText?.string, !text.isEmpty {
                words.append(text)
            }
            for child in view.subviews { walk(child) }
        }
        for view in [header, askCard, nowView] where !view.isHidden { walk(view) }
        if !gist.isHidden { words.append(gist.spokenWords) }
        guard !collection.isHidden else { return words.joined(separator: "\n") }
        for cell in collection.visibleCells { walk(cell) }
        return words.joined(separator: "\n")
    }
    var pinnedFrames: (header: CGRect, ask: CGRect?, now: CGRect?, collection: CGRect, detail: CGRect?) {
        (
            header.frame, askCard.isHidden ? nil : askCard.frame, nowView.isHidden ? nil : nowView.frame,
            collection.frame, detailScroll.isHidden ? nil : detailScroll.frame
        )
    }
}
