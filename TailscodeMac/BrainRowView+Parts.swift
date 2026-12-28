import AppKit
import CodingAgentKit
import TailscodeCore

extension BrainRowView {
    /// Builds every part of the open brain, without showing them.
    func makeParts() {
        var rest = schedule ?? NeuralOpenSchedule()
        schedule = nil
        for part in rest.remaining() { build(part) }
    }

    /// Builds the parts the schedule says are due on this tick of the opening move.
    func buildDueParts(frame: Int, progress: Double) {
        guard var held = schedule else { return }
        let due = held.due(frame: frame, progress: progress)
        schedule = held.isComplete ? nil : held
        for part in due { build(part, paced: true) }
    }

    /// Builds the parts the opening move has not reached yet, for a move that ends first.
    func completeParts() {
        guard var held = schedule else { return }
        schedule = nil
        for part in held.remaining() { build(part) }
    }

    /// Brings what is built to what the setup shows: the parts of a panel that was taken away go,
    /// and the parts of one that is back are made, in an Ironwit that stays open.
    func syncParts() {
        let panels = currentMetrics.panels
        if !panels.shows(.head), let stage {
            keepFocus(from: stage)
            dismissLegend()
            updateModel {
                $0.setDiving(false)
                $0.setDive(zone: nil)
            }
            self.stage = nil
            leader.clear()
            bury([stage])
        }
        if !panels.shows(.steps), let list {
            keepFocus(from: list)
            bury([listPlace, chipsPlace].compactMap { $0 as NSView? })
            self.list = nil
            chips = nil
            listPlace = nil
            chipsPlace = nil
            clearFilters()
        }
        if !panels.shows(.controls), let footer {
            keepFocus(from: footer)
            if model.isReplaying { updateModel { $0.stopReplay() } }
            bury([footerPlace].compactMap { $0 as NSView? })
            self.footer = nil
            footerPlace = nil
        }
        for part in [NeuralOpenPart.head, .steps, .footer] { build(part) }
        stage?.beginOverlay()
        stage?.reveal = nil
        refreshAll()
    }

    /// The keyboard goes to the account when the panel that held it is taken away.
    private func keepFocus(from view: NSView) {
        guard let responder = window?.firstResponder as? NSView, responder === view || responder.isDescendant(of: view)
        else { return }
        window?.makeFirstResponder(account)
    }

    /// Without its list a turn has no chip to undo a filter with, so the filters go with the list.
    private func clearFilters() {
        guard model.stepList.filter.isChosen else { return }
        browse(.key(.character("0")), grabFocus: false)
    }

    private func build(_ part: NeuralOpenPart, paced: Bool = false) {
        isBuilt = true
        let panels = currentMetrics.panels
        switch part {
        case .head: if panels.shows(.head) { buildHead() }
        case .steps: if panels.shows(.steps) { buildSteps() }
        case .nodes: stage?.beginOverlay()
        case .account: buildAccount(paced: paced)
        case .story: account?.refresh(immediate: true)
        case .footer: if panels.shows(.controls) { buildFooter() }
        }
    }

    /// How many of the account's items are made on one frame of the move that opens it.
    private static let itemsPerFrame = 3

    private func buildHead() {
        guard stage == nil else { return }
        let made = BrainStageView(turnID: turnID, host: self)
        made.onActivity = { [weak self] in self?.stageActivity() }
        made.onDive = { [weak self] zone in self?.diveChanged(zone) }
        made.head.onReady = { [weak self] in self?.needsLayout = true }
        made.drawsOverlay = false
        carrier.addSubview(made)
        addSubview(wordmark, positioned: .above, relativeTo: nil)
        stage = made
        if !parkReasons.isEmpty { made.park() }
        made.refresh(force: true)
    }

    private func buildSteps() {
        guard list == nil else { return }
        let m = metrics(of: .steps)
        let chipView = BrainFilterChips(host: self)
        let listView = BrainListView(host: self)
        let chipsHeld = BrainPanelView(chipView)
        let listHeld = BrainPanelView(listView)
        addSubview(chipsHeld)
        addSubview(listHeld)
        chipsPlace = chipsHeld
        listPlace = listHeld
        chips = chipView
        list = listView
        chipView.configure(metrics: m)
        listView.configure(metrics: m)
        syncBrowse()
    }

    private func buildAccount(paced: Bool) {
        guard account == nil else { return }
        if currentMetrics.panels.shows(.steps), !updateModel({ $0.startList() }).isEmpty { syncBrowse() }
        let accountView = BrainAccountView(host: self)
        if paced { accountView.makeCap = Self.itemsPerFrame }
        let carrier = BrainCarrierView()
        let held = BrainPanelView(accountView)
        carrier.addSubview(held)
        addSubview(carrier)
        accountPlace = held
        slide = carrier
        account = accountView
    }

    private func buildFooter() {
        guard footer == nil else { return }
        let footerView = BrainFooterView(host: self)
        let held = BrainPanelView(footerView)
        addSubview(held)
        footerPlace = held
        footer = footerView
        footerView.onReplay = { [weak self] in self?.toggleReplay() }
        footerView.onScrub = { [weak self] fraction in self?.scrub(to: fraction) }
        footerView.onScrubEnd = { [weak self] in self?.endScrub() }
        footerView.onShare = { [weak self] in self?.presentShare() }
        footerView.onRows = { [weak self] in self?.toggleRows() }
        footerView.onClose = { [weak self] in self?.collapseBrain() }
        footerView.onChipHover = { [weak self] token in self?.pointAt(token: token, hold: false) }
        footerView.onChipPress = { [weak self] token in self?.pointAt(token: token, hold: true) }
        footerView.sync(now: BrainClock.now)
    }

    /// Lets the views go one to a turn: the account's items and the head's layers cost a few
    /// milliseconds each to take down, and a move that ends by taking all of them down in the turn
    /// it ends in dropped a frame at its last step. They are hidden at once and taken out later.
    private func bury(_ views: [NSView]) {
        for view in views { view.isHidden = true }
        graveyard += views
        scheduleBurial()
    }

    private func scheduleBurial() {
        guard !burialScheduled, !graveyard.isEmpty else { return }
        burialScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { [weak self] in
            guard let self else { return }
            self.burialScheduled = false
            if !self.graveyard.isEmpty { self.graveyard.removeFirst().removeFromSuperview() }
            self.scheduleBurial()
        }
    }

    func dropParts() {
        schedule = nil
        guard isBuilt else { return }
        isBuilt = false
        returnFocusFromBrain()
        dismissLegend()
        bury([slide, listPlace, chipsPlace, footerPlace, stage].compactMap { $0 as NSView? })
        chipsPlace = nil
        listPlace = nil
        accountPlace = nil
        footerPlace = nil
        stage = nil
        chips = nil
        list = nil
        account = nil
        slide = nil
        footer = nil
        hoverApplied = nil
        pendingHover = nil
        hoverFlush?.invalidate()
        hoverRest?.invalidate()
        hoverRest = nil
        graceTimerStore?.invalidate()
        leader.clear()
        updateModel {
            $0.clearSelection()
            $0.browse(.hoverLeft)
            $0.setBrowseFocus(.list)
            $0.setProvenance(token: nil)
            $0.setDiving(false)
            $0.setDive(zone: nil)
            if $0.isReplaying { $0.stopReplay() }
        }
        announcement = nil
    }
}
