import TailscodeCore
import UIKit

extension BrainOpenView {
    /// While a replay plays, the cursor is the step that is firing, so the ring, the leader, the
    /// list and the account all follow the playhead.
    private func followReplay(model: NeuralBrainModel, time: Double) {
        guard model.isReplaying, let at = model.replayTime(now: time),
            let index = model.timeline.activeStep(at: at), model.steps.indices.contains(index)
        else {
            followedReplayStep = nil
            return
        }
        let id = model.steps[index].id
        guard id != followedReplayStep else { return }
        followedReplayStep = id
        Theme.Haptics.step()
        let follow = { self.browse(.click(id, double: false), followsGist: false) }
        if let madeAccount { madeAccount.pressing(follow) } else { follow() }
    }

    func footerRead(model: NeuralBrainModel, time: Double) {
        guard let store else { return }
        followReplay(model: model, time: time)
        footer.show(
            model: model, answer: store.answerText(for: turnID), now: time,
            replaying: { if case .replaying = model.mode { return true } else { return false } }())
    }

    func toggleReplay() {
        guard let store, let model = store.model(for: turnID) else { return }
        Theme.Haptics.tap()
        let now = CACurrentMediaTime()
        switch model.mode {
        case .live:
            guard model.turn.outcome != .running else { return }
            store.mutate(turnID) { $0.startReplay(now: now) }
        case .replaying:
            let fraction = model.replayFraction(now: now) ?? 0
            store.mutate(turnID) { $0.scrub(to: fraction) }
        case .scrubbing(let fraction):
            let elapsed = model.timeline.time(forFraction: fraction)
            store.mutate(turnID) { $0.startReplay(now: now - elapsed) }
        }
        refreshAll(fromBrowse: true)
    }

    func startReplay() {
        guard let store, let model = store.model(for: turnID), model.turn.outcome != .running else { return }
        store.mutate(turnID) { $0.startReplay(now: CACurrentMediaTime()) }
        refreshAll(fromBrowse: true)
    }

    func scrubBegan() {
        guard let store, let model = store.model(for: turnID) else { return }
        let fraction = model.replayFraction(now: CACurrentMediaTime()) ?? 1
        store.mutate(turnID) { $0.scrub(to: fraction) }
    }

    func scrubbed(to fraction: Double) {
        store?.mutate(turnID) { $0.scrub(to: fraction) }
        stage.refresh()
        if let model = browseModel { footerRead(model: model, time: CACurrentMediaTime()) }
    }

    func scrubEnded() {
        store?.mutate(turnID) { $0.endScrub() }
        refreshAll(fromBrowse: true)
    }

    func toggleText(_ id: String) {
        env.interaction.expandedText.formSymmetricDifference([id])
        pauseFollowing()
        madeAccount?.restyle(holding: id, moves: true)
    }

    /// A press on a work line opens it or folds it, and changes nothing else.
    func toggleWork(_ id: String) {
        env.interaction.folds.toggle(line: id, steps: madeAccount?.steps(of: id) ?? [])
        pauseFollowing()
        madeAccount?.restyle(holding: id, moves: true)
    }

    /// A press on a step inside the account. Where cards open under their rows it opens or closes
    /// that one card; the cursor goes to a step that opened, and the page stays where it is.
    func pressStep(_ id: String, double: Bool) {
        guard env.inlineCards else {
            madeAccount?.pressing { browse(.click(id, double: double)) }
            return
        }
        let opened = env.interaction.folds.press(step: id)
        let line = madeAccount?.item(holding: id)
        pauseFollowing()
        madeAccount?.pressing {
            madeAccount?.restyle(holding: line, moves: true)
            if opened { browse(.click(id, double: false)) }
        }
    }

    /// Opens every work line, or folds them all and puts their cards away.
    func setAllLines(open: Bool) {
        guard let account = madeAccount else { return }
        if let feed = account.feed {
            feed.setAllLines(open: open)
            Theme.Haptics.selection()
            pauseFollowing()
            reader?.showFolds(anyOpen: feed.hasOpenLines)
            return
        }
        if open {
            env.interaction.folds.open(lines: account.lineIDs)
        } else {
            env.interaction.folds.foldAll()
        }
        Theme.Haptics.selection()
        pauseFollowing()
        account.restyle(holding: nil, moves: false)
    }

    /// Whether any work line is open: what the button that opens or folds them all offers.
    var hasOpenLines: Bool {
        madeAccount?.feed?.hasOpenLines
            ?? madeAccount?.lineIDs.contains { env.interaction.folds.isOpen(line: $0) } ?? false
    }

    /// Somebody is reading here, so a running turn stops carrying the page to its end.
    private func pauseFollowing() {
        guard browseModel?.scrollStopsFollowing == true else { return }
        browse(.scrolled(manual: true))
    }

    func moreRows(_ id: String) {
        let current = env.interaction.rowCaps[id] ?? 40
        env.interaction.rowCaps[id] = min(current + 40, 400)
        madeAccount?.restyle(holding: id, moves: false)
    }

    /// The whole of a long output was asked for or put away: on a page for that step alone, and
    /// beside the head for the step the cursor is on, which is brought to it first.
    func setWholeOutput(of step: String, _ expanded: Bool) {
        guard env.isPage else {
            if browseModel?.pinnedStep != step { madeAccount?.pressing { browse(.click(step, double: false)) } }
            setOutputExpanded(expanded)
            return
        }
        if expanded { env.interaction.wholeOutputs.insert(step) } else { env.interaction.wholeOutputs.remove(step) }
        madeAccount?.restyle(holding: madeAccount?.item(holding: step), moves: false)
    }

    /// Space or `o` on a page: the long output of the card the cursor is on opens whole and the page
    /// goes to it, or folds and the page goes back.
    func toggleWholeOutputAtCursor() {
        guard let step = browseModel?.pinnedStep, env.interaction.folds.showsCard(of: step) else { return }
        env.outputExpanded = !env.interaction.wholeOutputs.contains(step)
        setWholeOutput(of: step, env.outputExpanded)
        madeAccount?.settleReader()
    }

    func setOutputExpanded(_ expanded: Bool) {
        store?.mutate(turnID) { $0.setBrowseOutputExpanded(expanded) }
        env.outputExpanded = expanded
        madeAccount?.restyle()
    }

    func diveChanged(_ zone: NeuralZone?) {
        guard let model = browseModel else { return }
        if let zone {
            if model.stepList.filter.zones != [zone] { browse(.zoneChip(zone, solo: true)) }
        } else {
            let only = model.stepList.filter.zones
            if only.count == 1, let zone = only.first { browse(.zoneChip(zone, solo: true)) }
        }
    }

    func menu(for id: String) -> [UIMenuElement] {
        guard let model = browseModel, let row = model.stepList.row(id: id) else { return [] }
        return NeuralBrowse.menuSections(for: row, in: model.stepList).map { section in
            UIMenu(
                title: NeuralBrowse.title(of: section.group), options: .displayInline,
                children: section.items.map { item in
                    UIAction(title: NeuralBrowse.title(of: item)) { [weak self] _ in
                        self?.browse(.menu(item, id))
                    }
                })
        }
    }
}
