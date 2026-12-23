import TailscodeCore
import UIKit

/// One turn's brain in the transcript: a card while it is collapsed, the open brain while it is
/// open, and the move that carries one into the other.
///
/// The move is one object. `NeuralTransition` owns every curve and every timing, this view reads its
/// frame off the display's clock for the length of the move and applies the numbers to the card, the
/// head that travels, the nodes, the list, the account, the footer and the row's own height, so
/// Core's arithmetic is the single truth and a press at any moment turns the move round from where
/// it is. A move that is not seen (a row scrolled away, a cell reused) is not run: the row simply
/// stands in the state it was asked to be in.
@MainActor
final class BrainRowView: UIView {
    enum Phase: Equatable {
        case closed
        case open
        case moving
    }

    let card = BrainCardView()
    private(set) var openView: BrainOpenView?
    private(set) var phase = Phase.closed
    private(set) var turnID = ""
    private(set) var row: BrainRow?

    /// The row's height changed: the cell asks its list to measure it again.
    var onHeightChange: (() -> Void)?

    private weak var store: BrainStore?
    private var actions: BrainActions?
    private var viewport: CGFloat = 800
    private var metrics: NeuralStageMetrics?
    private var cardMetrics: NeuralStageMetrics?

    /// How far the card stands in from each side of the row. Zero for an ordinary row; a row
    /// that spans a window wider than the transcript's readable column is as wide as the window,
    /// so its open brain can use the width, and its card stays where every other card is.
    var cardInset: CGFloat = 0 {
        didSet { if cardInset != oldValue { setNeedsLayout() } }
    }

    private var cardWidth: CGFloat { max(bounds.width - 2 * cardInset, 0) }
    private var transition: NeuralTransition?
    private var moveStart: CFTimeInterval = 0
    private var moveProgress = 0.0
    private var link: CADisplayLink?
    private var linkTarget: BrainMoveTarget?
    private var currentHeight: CGFloat = 0
    private var lastTextScale: CGFloat = 1
    private var cardIsStale = false
    private var wasAsking = false
    private var cardRevision = -1
    private var drawn: Drawn?

    /// Everything a configure reads, so a row that scrolls back into view as it left is not
    /// measured and worded again: the card's census of the turn, its words and the stage's metrics
    /// cost the main thread twenty to thirty milliseconds, a dropped frame at 120 Hz every time
    /// the card came on screen.
    private struct Drawn: Hashable {
        let row: BrainRow
        let store: ObjectIdentifier
        let needsOpenHeight: Bool
        let width: CGFloat
        let viewport: CGFloat
        let revision: Int
        let outcome: NeuralOutcome
        let steps: Int
        let telling: NeuralGistLine?
        let scale: CGFloat
        let density: ChatDensity
    }
    private var openedByMove = false
    private var wasConfigured = false
    private var liveRegistered = false

    /// What a move cost, for the debug log and the checks: how many frames it drew and the longest
    /// gap between two of them.
    private(set) var lastMove: (frames: Int, maxGap: Double, duration: Double, direction: String)?
    private var lastStamp: CFTimeInterval = 0
    private var tellingObserver: NSObjectProtocol?
    private var frames = 0
    private var maxGap = 0.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        addSubview(card)
        card.onOpen = { [weak self] in self?.toggleFromCard() }
        card.onReplay = { [weak self] in
            guard let self else { return }
            self.actions?.replay(self.turnID)
        }
        card.onRows = { [weak self] in
            guard let self else { return }
            self.actions?.rows(self.turnID)
        }
        card.onShare = { [weak self] in
            guard let self else { return }
            self.actions?.share(self.turnID)
        }
        card.onGoToAnswer = { [weak self] in
            guard let self else { return }
            self.actions?.goToAnswer(self.turnID)
        }
        card.onGoToAsk = { [weak self] in
            guard let self else { return }
            self.actions?.goToAsk(self.turnID)
        }
        card.onCopy = { text in
            UIPasteboard.general.string = text
            Theme.Haptics.tap()
            UIAccessibility.post(notification: .announcement, argument: Localized.text("Copied"))
        }
        card.onDive = { [weak self] zone in
            guard let self else { return }
            self.actions?.openDiving(self.turnID, zone)
        }
        card.onPrefetch = { [weak self] in self?.prefetch() }
        isAccessibilityElement = false
        tellingObserver = NotificationCenter.default.addObserver(
            forName: NeuralGistDesk.didChange, object: nil, queue: .main
        ) { [weak self] note in
            let changed = NeuralGistDesk.changedKey(note)
            MainActor.assumeIsolated {
                guard let self, changed == nil || changed == self.turnID else { return }
                if changed == nil { self.wantAgain() }
                self.tellingChanged()
            }
        }
    }

    /// Says the turn's card is on screen, which is when the desk outlines the turn and, where a
    /// model is filed, has it told. A row exists only while it is on screen or about to be, so a
    /// long chat costs the model only the turns somebody scrolled to. What the turn was asked
    /// and how it answered are read from the conversation once, when the desk lacks them.
    private func wantCardInShort(_ model: NeuralBrainModel, isOpen: Bool) {
        guard !isOpen, let store else { return }
        let desk = NeuralGistDesk.shared
        NeuralGistDemo.placeIfNeeded(key: turnID, model: model)
        guard desk.lacksWords(for: turnID, model: model) else {
            desk.want(key: turnID, model: model)
            return
        }
        let answer = store.answerText(for: turnID)
        desk.want(
            key: turnID, model: model, answer: answer.isEmpty ? nil : answer, prompt: store.promptText(for: turnID),
            bringsWords: true)
    }

    /// The model, the switch or the device's leave to write changed: a closed card that stands
    /// still on the screen asks again for its turn.
    private func wantAgain() {
        guard phase == .closed, window != nil, let model = store?.model(for: turnID) else { return }
        wantCardInShort(model, isOpen: false)
    }

    /// A telling arrived or went: a closed card says the turn in short from it.
    private func tellingChanged() {
        drawn = nil
        guard phase == .closed, window != nil, let model = store?.model(for: turnID) else { return }
        card.refresh(model: model)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        MainActor.assumeIsolated {
            if let tellingObserver { NotificationCenter.default.removeObserver(tellingObserver) }
            link?.invalidate()
            BrainLiveClock.shared.unregister(self)
        }
    }

    /// Draws a brain row. The model is read from the store, never copied here, so a cursor or a
    /// replay the person started survives the cell being configured again.
    func configure(
        row new: BrainRow, store newStore: BrainStore, actions newActions: BrainActions,
        viewport newViewport: CGFloat
    ) {
        let previous = row
        let sameTurn = previous?.turnID == new.turnID
        row = new
        store = newStore
        actions = newActions
        viewport = newViewport
        turnID = new.turnID
        guard let model = newStore.model(for: new.turnID) else { return }
        let width = bounds.width > 0 ? bounds.width : 360
        let signature = Drawn(
            row: new, store: ObjectIdentifier(newStore), needsOpenHeight: needsOpenHeight, width: width,
            viewport: newViewport,
            revision: model.revision, outcome: model.turn.outcome, steps: model.turn.steps.count,
            telling: NeuralGistDesk.shared.line(for: new.turnID),
            scale: Self.textScale(for: traitCollection), density: ChatDensitySetting.current)
        if sameTurn, wasConfigured, phase != .moving, signature == drawn {
            updateClock()
            return
        }
        drawn = signature
        if let known = newStore.drawing(for: new.turnID, signature: signature) {
            metrics = known.metrics
            cardMetrics = known.cardMetrics
        } else {
            let made = makeMetrics(width: width, model: model)
            metrics = made
            let madeCard = makeCardMetrics(model: model)
            cardMetrics = madeCard
            newStore.keep(
                BrainStore.Drawing(signature: signature, metrics: made, cardMetrics: madeCard),
                for: new.turnID)
        }
        if !sameTurn { resetState() }
        wantCardInShort(model, isOpen: new.isOpen)
        card.configure(
            model: model, row: new, memory: newStore.memory(for: new.turnID), metrics: cardMetrics!,
            store: newStore)
        cardRevision = model.revision
        let wantsOpen = new.isOpen
        switch (phase, wantsOpen) {
        case (.closed, true):
            if wasConfigured, sameTurn, canMove { startOpening() } else { showOpen() }
        case (.open, false):
            if wasConfigured, sameTurn, canMove { startClosing() } else { showClosed() }
        case (.moving, _):
            let opening = transition?.direction.isOpening ?? false
            if opening != wantsOpen { reverse() }
        case (.open, true):
            openView?.apply(metrics: metrics!)
            openView?.refreshAll()
        case (.closed, false):
            break
        }
        wasConfigured = true
        updateClock()
        setNeedsLayout()
    }

    /// The conversation moved without this row changing: the brain reads the model again.
    func refreshLive() {
        guard let store, let row, let model = store.model(for: row.turnID) else { return }
        switch phase {
        case .closed:
            guard model.turn.outcome == .running || model.revision != cardRevision else { return }
            cardRevision = model.revision
            wantCardInShort(model, isOpen: false)
            card.refresh(model: model)
        case .open:
            let asking = model.stepList.pendingAskID != nil
            if asking != wasAsking {
                wasAsking = asking
                card.refresh(model: model)
            } else {
                cardIsStale = true
            }
            openView?.conversationChanged()
        case .moving:
            card.refresh(model: model)
        }
        updateClock()
    }

    private func makeCardMetrics(model: NeuralBrainModel) -> NeuralStageMetrics {
        cardInset > 0 ? makeMetrics(width: cardWidth, model: model) : (metrics ?? makeMetrics(width: bounds.width, model: model))
    }

    /// Whether how tall the open Megatron stands matters: it is open, opening or closing. A closed
    /// card measures itself without it, because counting an open one's rows makes the whole step
    /// list, which for a turn of thousands of steps was a quarter of a second for each step that
    /// arrived with nobody looking at the list.
    private var needsOpenHeight: Bool { row?.isOpen == true || phase != .closed }

    private func makeMetrics(width: CGFloat, model: NeuralBrainModel) -> NeuralStageMetrics {
        let interaction = store?.interaction(for: model.turn.id)
        let scale = Self.textScale(for: traitCollection)
        let tablet = NeuralStageMetrics.isTablet(windowHeight: Double(window?.bounds.height ?? viewport))
        let splits = NeuralStageMetrics.splits(width: Double(width), input: .touch, tablet: tablet)
        var rows: Int?
        if !splits {
            rows = needsOpenHeight
                ? BrainOpenView.openSlots(
                    model: model, expanded: interaction?.listExpanded ?? false, told: interaction?.gistTold ?? false,
                    width: width, rowHeight: CGFloat((NeuralStageMetrics.phoneRowHeight * Double(scale)).rounded()))
                : NeuralStageMetrics.phoneRowSlots
        }
        return NeuralStageMetrics.make(
            width: Double(width), density: ChatDensitySetting.current, input: .touch, rows: rows,
            viewportHeight: Double(viewport), phone: true, tablet: tablet, textScale: Double(scale))
    }

    /// How much larger than the design's the reader's type is, for a phone's rows and bar.
    private static func textScale(for traits: UITraitCollection) -> CGFloat {
        min(
            max(UIFontMetrics(forTextStyle: .body).scaledValue(for: 1, compatibleWith: traits), 1),
            CGFloat(NeuralStageMetrics.phoneMaxTextScale))
    }

    /// The open stage's list wants another number of rows than it was laid out for: lay it out
    /// again, move the transcript's row to its new height, and draw the rows.
    private func slotsChanged() {
        drawn = nil
        guard phase == .open, let store, let model = store.model(for: turnID) else { return }
        metrics = makeMetrics(width: bounds.width, model: model)
        cardMetrics = makeCardMetrics(model: model)
        openView?.apply(metrics: metrics!)
        currentHeight = openView?.openHeight ?? currentHeight
        onHeightChange?()
        setNeedsLayout()
        openView?.refreshAll()
    }

    private func resetState() {
        finishNow(open: false)
        openView?.dismissReader()
        openView?.removeFromSuperview()
        openView = nil
        phase = .closed
        card.isHidden = false
        card.clearMove()
        wasConfigured = false
        drawn = nil
    }

    func prepareForReuse() {
        link?.invalidate()
        link = nil
        transition = nil
        shelve()
        phase = .closed
        card.isHidden = false
        card.clearMove()
        store = nil
        actions = nil
        row = nil
        wasConfigured = false
        BrainLiveClock.shared.unregister(self)
        liveRegistered = false
    }

    /// What a row is estimated at before its model is made: the card's height on a phone's narrow
    /// row, a wide card's everywhere else.
    private static func unmadeHeight(forWidth width: CGFloat) -> CGFloat {
        guard NeuralStageMetrics.cardLayout(width: Double(width)) == .narrow else { return 112 }
        let compact = ChatDensitySetting.current == .compact
        return CGFloat(
            compact ? NeuralStageMetrics.phoneCardHeightCompact : NeuralStageMetrics.phoneCardHeightComfortable)
    }

    /// The row's height for a width: the card's, the open brain's, or the move's own at this
    /// instant.
    func height(forWidth width: CGFloat) -> CGFloat {
        guard let store, let row, let model = store.model(for: row.turnID) else {
            return Self.unmadeHeight(forWidth: width)
        }
        switch phase {
        case .closed:
            return card.requiredHeight(width: max(width - 2 * cardInset, 0))
        case .open:
            let held = metrics.flatMap { $0.width == Double(width) ? $0 : nil }
            return CGFloat((held ?? makeMetrics(width: width, model: model)).openHeight)
        case .moving:
            return currentHeight
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, let store, let row, let model = store.model(for: row.turnID) else { return }
        let scale = Self.textScale(for: traitCollection)
        if metrics?.width != Double(bounds.width) || cardMetrics?.width != Double(cardWidth)
            || scale != lastTextScale
        {
            lastTextScale = scale
            metrics = makeMetrics(width: bounds.width, model: model)
            cardMetrics = makeCardMetrics(model: model)
            card.configure(model: model, row: row, memory: store.memory(for: row.turnID), metrics: cardMetrics!)
            if phase == .open || phase == .moving {
                openView?.apply(metrics: metrics!)
                openView?.refreshAll()
            }
            if phase == .moving { finishNow(open: transition?.direction.isOpening ?? false) }
        }
        let cardHeight = card.requiredHeight(width: cardWidth)
        card.frame = CGRect(x: cardInset, y: 0, width: cardWidth, height: cardHeight)
        if let openView {
            openView.frame = CGRect(
                x: 0, y: 0, width: bounds.width, height: openView.openHeight)
        }
    }

    private func toggleFromCard() {
        guard let actions else { return }
        actions.toggle(turnID)
    }

    private var canMove: Bool {
        window != nil && bounds.width > 8 && !isHiddenInHierarchyForMove && NeuralMetalContext.shared?.isSupported == true
    }

    private var isHiddenInHierarchyForMove: Bool {
        guard let collection = superview(of: UICollectionView.self) else { return false }
        let visible = collection.bounds.insetBy(dx: 0, dy: -40)
        let frame = convert(bounds, to: collection)
        return !visible.intersects(frame)
    }

    private func superview<T: UIView>(of type: T.Type) -> T? {
        var view = superview
        while let current = view {
            if let match = current as? T { return match }
            view = current.superview
        }
        return nil
    }

    /// Starts the textures loading and the picture being made while the finger is still on the card,
    /// so the move begins on the lift rather than after a build.
    private func prefetch() {
        guard let model = store?.model(for: turnID) else { return }
        let ink = BrainPalette.palette(for: traitCollection)
        let scale = max(1, window?.windowScene?.screen.scale ?? 2)
        let width = CGFloat(metrics?.stage.width ?? NeuralStageMetrics.headWidth(rowWidth: Double(bounds.width)))
            * CGFloat(NeuralDesign.width / NeuralStageMetrics.designWidth)
        BrainPictures.picture(
            frame: model.frame(time: 0, reduceMotion: true), palette: ink, face: model.face,
            width: width, scale: scale
        ) { _ in }
    }

    /// The row is leaving its turn for another: an open Megatron whose move has landed waits on
    /// the store's shelf for the row that shows the turn next, and anything else is let go.
    private func shelve() {
        guard let open = openView else { return }
        openView = nil
        if phase == .open, let store, store.isOpen(turnID) {
            store.shelf.keep(open, for: turnID)
        } else {
            open.dismissReader()
            open.removeFromSuperview()
        }
    }

    /// Takes back the open Megatron this turn's row left on the shelf, as it was: its parts are
    /// laid out again only for another width and read the model again only when the turn moved.
    private func adopt(_ open: BrainOpenView, metrics: NeuralStageMetrics, model: NeuralBrainModel) {
        open.actions = actions
        open.onSlotsChange = { [weak self] in self?.slotsChanged() }
        let stale = open.isStale(for: model)
        if open.metrics != metrics { open.apply(metrics: metrics) }
        addSubview(open)
        open.frame = CGRect(x: 0, y: 0, width: bounds.width, height: open.openHeight)
        if stale {
            open.refreshAll()
            let ink = BrainInk(palette: BrainPalette.palette(for: traitCollection), face: model.face)
            open.configureLights(card: model.brainCard(now: BrainDebug.now), ink: ink)
        }
        openView = open
    }

    private func makeOpen() -> BrainOpenView? {
        guard let store, let metrics, let model = store.model(for: turnID) else { return nil }
        if let openView { return openView }
        if let kept = store.shelf.take(for: turnID) {
            ScrollCost.time("brain.open.adopt") { adopt(kept, metrics: metrics, model: model) }
            return kept
        }
        let made = BrainOpenView(metrics: metrics)
        made.attach(store: store, turnID: turnID, actions: actions!)
        made.onSlotsChange = { [weak self] in self?.slotsChanged() }
        made.apply(metrics: metrics)
        addSubview(made)
        made.frame = CGRect(x: 0, y: 0, width: bounds.width, height: made.openHeight)
        made.refreshAll()
        let palette = BrainPalette.palette(for: traitCollection)
        let ink = BrainInk(palette: palette, face: model.face)
        made.configureLights(card: model.brainCard(now: BrainDebug.now), ink: ink)
        openView = made
        return made
    }

    /// Takes the open brain with no move.
    private func showOpen() {
        guard makeOpen() != nil else { return }
        phase = .open
        card.isHidden = true
        openView?.finishMove()
        currentHeight = openView?.openHeight ?? 0
        applyPendingDive()
        if store?.interaction(for: turnID).replayOnOpen == true {
            store?.interaction(for: turnID).replayOnOpen = false
            openView?.startReplay()
        }
        onHeightChange?()
        setNeedsLayout()
    }

    /// Takes the card with no move and lets the open parts go.
    private func showClosed() {
        refreshStaleCard()
        openView?.dismissReader()
        openView?.removeFromSuperview()
        openView = nil
        phase = .closed
        card.isHidden = false
        card.clearMove()
        currentHeight = card.requiredHeight(width: cardWidth)
        onHeightChange?()
        setNeedsLayout()
    }

    private func geometries(metrics m: NeuralStageMetrics, extra: CGFloat) -> (NeuralTransition.Geometry, NeuralTransition.Geometry) {
        var cardGeometry = (cardMetrics ?? m).cardGeometry
        cardGeometry.rowHeight = max(cardGeometry.rowHeight, Double(card.requiredHeight(width: cardWidth)))
        if cardInset > 0 { cardGeometry = Self.shifted(cardGeometry, dx: Double(cardInset)) }
        var stage = m.stageGeometry
        stage.rowHeight += Double(extra)
        stage.footer = stage.footer.offsetBy(dy: Double(extra))
        return (cardGeometry, stage)
    }

    private static func shifted(_ g: NeuralTransition.Geometry, dx: Double) -> NeuralTransition.Geometry {
        var out = g
        out.picture = g.picture.offsetBy(dx: dx)
        out.readout = g.readout.offsetBy(dx: dx)
        out.footer = g.footer.offsetBy(dx: dx)
        out.list = g.list.offsetBy(dx: dx)
        out.panel = g.panel.offsetBy(dx: dx)
        return out
    }

    private func makeTransition(direction: NeuralTransition.Direction) -> NeuralTransition? {
        guard let metrics, let model = store?.model(for: turnID) else { return nil }
        let extra = CGFloat(metrics.narrowExtra)
        let (cardGeometry, stageGeometry) = geometries(metrics: metrics, extra: extra)
        let opening = direction.isOpening
        return NeuralTransition(
            direction: direction, from: opening ? cardGeometry : stageGeometry,
            to: opening ? stageGeometry : cardGeometry, nodeCount: model.nodeCount,
            rowCount: metrics.rowsShown, reduceMotion: UIAccessibility.isReduceMotionEnabled,
            level: ProcessInfo.processInfo.isLowPowerModeEnabled ? .strained : .calm,
            live: model.turn.outcome == .running, feel: .touch)
    }

    /// The move starts on the press. Until the stage's own picture has its first frame the head
    /// that travels is the card's picture, the sharp one the press asked for when it is ready, so
    /// nothing waits on the stage and the card never stands without its head.
    private func startOpening() {
        guard let move = makeTransition(direction: .open), let open = makeOpen() else {
            showOpen()
            return
        }
        transition = move
        open.stage.setSuspended(false)
        if open.stage.head.isReady {
            open.releaseStandIn()
        } else {
            open.holdStandIn(card.picture.restContents)
            sharpenStandIn(open)
            open.stage.onReady = { [weak self, weak open] in
                open?.stage.onReady = nil
                guard let self, let open, self.openView === open else { return }
                open.stageArrived()
            }
        }
        phase = .moving
        currentHeight = CGFloat(move.from.rowHeight)
        applyFrame(move.frame(at: 0, clock: CACurrentMediaTime()), opening: true)
        startClock()
    }

    /// The stage-width picture the press asked for, when it is already made; a picture still
    /// being made replaces the card's own the moment it lands.
    private func sharpenStandIn(_ open: BrainOpenView) {
        guard let model = store?.model(for: turnID) else { return }
        let ink = BrainPalette.palette(for: traitCollection)
        let scale = max(1, window?.windowScene?.screen.scale ?? 2)
        let width = CGFloat(metrics?.stage.width ?? NeuralStageMetrics.headWidth(rowWidth: Double(bounds.width)))
            * CGFloat(NeuralDesign.width / NeuralStageMetrics.designWidth)
        BrainPictures.picture(
            frame: model.frame(time: 0, reduceMotion: true), palette: ink, face: model.face,
            width: width, scale: scale
        ) { [weak open] picture in
            guard let open, let picture, !open.standIn.isHidden else { return }
            open.standIn.contents = picture.image
        }
    }

    /// The card is not drawn while the brain is open, so it is not kept current for every token
    /// either: it reads the model again as it comes back.
    private func refreshStaleCard() {
        guard cardIsStale, let model = store?.model(for: turnID) else { return }
        cardIsStale = false
        card.refresh(model: model)
    }

    private func startClosing() {
        refreshStaleCard()
        guard openView != nil, let move = makeTransition(direction: .close) else {
            showClosed()
            return
        }
        transition = move
        phase = .moving
        card.isHidden = false
        currentHeight = CGFloat(move.from.rowHeight)
        applyFrame(move.frame(at: 0, clock: CACurrentMediaTime()), opening: false)
        startClock()
    }

    /// A press during the move turns it round where it is.
    private func reverse() {
        guard let move = transition else { return }
        let now = CACurrentMediaTime()
        let progress = min(max((now - moveStart) / max(move.duration * BrainDebug.slowMotion, 0.001), 0), 1)
        transition = move.reversed(from: progress)
        moveStart = now
    }

    private func startClock() {
        moveStart = CACurrentMediaTime()
        frames = 0
        maxGap = 0
        lastStamp = 0
        link?.invalidate()
        let target = BrainMoveTarget(self)
        linkTarget = target
        let display = CADisplayLink(target: target, selector: #selector(BrainMoveTarget.step(_:)))
        display.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        display.add(to: .main, forMode: .common)
        link = display
    }

    fileprivate func moveStep(_ display: CADisplayLink) {
        guard let move = transition else {
            link?.invalidate()
            link = nil
            return
        }
        let now = CACurrentMediaTime()
        if lastStamp > 0 { maxGap = max(maxGap, now - lastStamp) }
        lastStamp = now
        frames += 1
        let progress = min(max((now - moveStart) / max(move.duration * BrainDebug.slowMotion, 0.001), 0), 1)
        moveProgress = progress
        let frame = move.frame(at: progress, clock: now)
        applyFrame(frame, opening: move.direction.isOpening)
        if progress >= 1 { finishMoveLanded(move) }
    }

    /// Dives into the zone a card's chip asked for, now that the head is there to dive.
    private func applyPendingDive() {
        guard let zone = store?.interaction(for: turnID).pendingDive else { return }
        store?.interaction(for: turnID).pendingDive = nil
        openView?.stage.dive(to: zone)
    }

    private func finishMoveLanded(_ move: NeuralTransition) {
        link?.invalidate()
        link = nil
        clipsToBounds = false
        let opening = move.direction.isOpening
        lastMove = (frames, maxGap, move.duration, opening ? "open" : "close")
        BrainDebug.logMove(
            turn: turnID, direction: opening ? "open" : "close", frames: frames, maxGap: maxGap,
            duration: move.duration)
        transition = nil
        if opening {
            phase = .open
            card.isHidden = true
            card.clearMove()
            openView?.finishMove()
            Theme.Haptics.notch()
            currentHeight = openView?.openHeight ?? 0
            openView?.fadeInContent()
            applyPendingDive()
            if store?.interaction(for: turnID).replayOnOpen == true {
                store?.interaction(for: turnID).replayOnOpen = false
                openView?.startReplay()
            }
        } else {
            showClosed()
        }
        onHeightChange?()
        setNeedsLayout()
        if opening { actions?.landed(turnID) }
    }

    /// Lands a move at once, for a width that changed under it or a cell that was reused.
    private func finishNow(open: Bool) {
        link?.invalidate()
        link = nil
        clipsToBounds = false
        transition = nil
        if open { showOpen() } else if phase != .closed || openView != nil { showClosed() }
    }

    /// A frame of the move. The row clips to its own height while it moves, because the open
    /// brain is laid out at its full height and would otherwise show over the rows below a
    /// closing one.
    private func applyFrame(_ frame: NeuralTransitionFrame, opening: Bool) {
        clipsToBounds = true
        openView?.bandOrigin = card.frame
        currentHeight = CGFloat(frame.rowHeight)
        card.applyMove(frame: frame, opening: opening, originX: cardInset)
        if let metrics { openView?.apply(frame: frame, from: metrics, opening: opening, live: transition?.live ?? false) }
        onHeightChange?()
        actions?.moved(turnID, opening, frame.progress)
    }

    private func updateClock() {
        let live = phase == .open && store?.model(for: turnID)?.turn.outcome == .running && window != nil
        if live, !liveRegistered {
            liveRegistered = true
            BrainLiveClock.shared.register(self) { [weak self] in self?.openView?.tick() }
        } else if !live, liveRegistered {
            liveRegistered = false
            BrainLiveClock.shared.unregister(self)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            link?.invalidate()
            link = nil
            if phase == .moving { finishNow(open: transition?.direction.isOpening ?? false) }
            openView?.stage.setSuspended(true)
            updateClock()
        } else {
            openView?.stage.setSuspended(false)
            updateClock()
        }
    }

    /// Whether any display link exists for this row: a settled row owns none.
    var ownsDisplayLink: Bool { link != nil }

    var openHeight: CGFloat? { openView?.openHeight }
}

private final class BrainMoveTarget {
    weak var row: BrainRowView?
    init(_ row: BrainRowView) { self.row = row }

    @objc @MainActor func step(_ link: CADisplayLink) {
        guard let row else {
            link.invalidate()
            return
        }
        row.moveStep(link)
    }
}
