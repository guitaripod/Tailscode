import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// What a surface is aiming with when it opens the list with the party at its head: the model and
/// level its next send runs at, the levels the agent offers where a model names none, and whether
/// a turn is running.
struct PartyAim: Equatable {
    var model: ModelSelection?
    var effort: String?
    var agentOptions: [String]
    var isBusy: Bool
}

/// Hears that the party, a catalog or the news changed, for as long as somebody holds it.
@MainActor
final class PartyWatch {
    private var tokens: [NSObjectProtocol] = []

    init(_ changed: @escaping @MainActor () -> Void) {
        let names = [ModelParty.didChange, ModelCatalog.didChange, ModelCatalogStore.didChange, ModelNews.didChange, MarkLookStore.didChange]
        tokens = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { changed() }
            }
        }
    }

    isolated deinit {
        for token in tokens { NotificationCenter.default.removeObserver(token) }
    }
}

/// The party at the head of the list: read, taken from, filled and arranged.
///
/// A slot is taken as any row is, through `commit`, so the screen that opened the list decides
/// what a model on another machine means. A slot is filled by the list itself: it stops choosing
/// for the chat and answers for the slot until something is picked or the person thinks better of
/// it, so nothing is ever opened over the list to choose from the same list again.
extension ModelPickerViewController {
    func configureParty() {
        partyLane.keeper = self
        partyLane.isHidden = true
        partyLane.onFollow = { [weak self] in
            guard let self, let follow = self.order.followServer else { return }
            Theme.Haptics.selection()
            self.dismiss(animated: true) { follow() }
        }
        above.insertArrangedSubview(partyLane, at: 0)
        partyWatch = PartyWatch { [weak self] in
            guard let self, self.isOut else { return }
            self.syncParty()
            self.wearIcons()
        }
        collectionView.dragDelegate = self
        collectionView.dragInteractionEnabled = true
    }

    /// The open list in the icons chosen now, where it stands: a row's own menu changes them over it.
    private func wearIcons() {
        guard drawnLooks != MarkLooks.current else { return }
        if dial?.mark != nil, let model = chooser.selected {
            dial?.mark = MarkLook.maker(of: model, in: order.sources.first(where: \.isCurrent)?.models ?? [])
        }
        dropRail()
        syncEffort()
        syncMachines()
        applySnapshot(keepingScroll: true)
    }

    /// The party as an order would have it said, at the level the sheet itself set last.
    func partyReading(for order: ModelPickerOrder, effort: String?) -> PartyLaneView.Reading? {
        guard let aim = order.party else { return nil }
        return PartyLaneView.Reading(
            cards: PartyReading.cards(
                slots: ModelParty.slots(), sources: order.sources, model: aim.model, effort: effort,
                agentOptions: aim.agentOptions, quotas: UsageWidgetStore.cachedQuotas()),
            news: PartyInputs(
                sources: order.sources, model: aim.model, effort: effort, agentOptions: aim.agentOptions
            ).news(), isBusy: aim.isBusy, follows: order.followServer != nil)
    }

    /// Whether the party on show is another than the one an order would have said.
    func saysAnotherParty(than next: ModelPickerOrder) -> Bool {
        partyReading(for: next, effort: next.dial?.effort ?? next.party?.effort) != shownParty
    }

    private var shownParty: PartyLaneView.Reading? { order.party == nil ? nil : partyLane.reading }

    /// Says the party as it is now, and stands it at the head of the list unless somebody is
    /// searching: then what was typed is answered right under the field. Answers whether anything
    /// changed.
    @discardableResult
    func syncParty() -> Bool {
        guard isViewLoaded else { return false }
        let reading = partyReading(for: order, effort: dial?.effort ?? order.party?.effort)
        let hides = reading == nil || isSearching
        var changed = false
        if let reading { changed = partyLane.say(reading) }
        if partyLane.isHidden != hides {
            partyLane.isHidden = hides
            changed = true
        }
        if changed { fitBand() }
        return changed
    }

    /// The lane as it opens: at rest, whatever it was left doing.
    func restParty() {
        filling = nil
        resumesArranging = false
        partyLane.rest()
        partyLane.isFlat = traitCollection.verticalSizeClass == .compact
        title = String(localized: "Model")
    }

    var isArranging: Bool { partyLane.mode == .arranging }

    var isSearching: Bool { search.isActive || !chooser.query.isEmpty }

    /// What the sheet owes the party once it is on screen: the news is read, and every server is
    /// asked whether it has any more.
    func partyAppeared() {
        guard order.party != nil else { return }
        MidgarSignals.noteScreen("party")
        partyLane.setOnStage(true)
        ModelNews.markSeen()
        let servers = ConnectionController.shared.profiles.compactMap { profile in
            MachineDesk.shared.backend(for: profile).map { (profileID: profile.id, backend: $0) }
        }
        Task { await ModelCatalogFollow.catchUp(servers) }
    }

    func say(_ message: String) {
        ToastView(message: message).flash(in: view, above: view.safeAreaLayoutGuide.bottomAnchor, duration: 2)
    }

    /// Turns the lane, and with it what else stands over the list: the level of the chat has
    /// nothing to say to a slot being filled or a party being arranged.
    private func turnParty(to mode: PartyLaneView.Mode) {
        let turn = {
            self.partyLane.setMode(mode)
            self.syncEffort()
            self.syncMachines()
            self.bandLift = 0
            self.collectionView.contentOffset.y = -self.collectionView.adjustedContentInset.top
            self.bandLastOffset = self.collectionView.contentOffset.y
            self.placeBand()
            self.view.layoutIfNeeded()
        }
        guard !UIAccessibility.isReduceMotionEnabled else { return turn() }
        UIView.animate(
            withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
            options: [.allowUserInteraction], animations: turn)
    }

    /// A model at the level the chat holds, carried onto that model's own levels, which is what a
    /// pick of it would run at; the server's own choice where the model has none.
    static func carried(
        _ selection: ModelSelection, profileID: String, sources: [ModelSource], aim: PartyAim
    ) -> ModelPreset {
        let source = sources.first { $0.profileID == profileID }
        let options = ModelEffort.ladder(
            models: source?.models ?? [], selection: selection, agent: source?.backend,
            agentOptions: aim.agentOptions)
        let level = ModelEffort.carry(aim.effort, options: options).level
        return ModelPreset(selection: selection, effort: level.map(PresetEffort.level) ?? .server)
    }

    /// The level after this one on the model's own ladder, wrapping through the server's own choice.
    static func nextLevel(after current: PresetEffort, options: [String]) -> PresetEffort? {
        let ladder = ModelDial.ascending(options: options)
        guard let first = ladder.first else { return nil }
        guard case .level(let level) = current,
            let spelled = ModelEffort.surviving(level, options: ladder),
            let index = ladder.firstIndex(of: spelled)
        else { return .level(first) }
        return index + 1 < ladder.count ? .level(ladder[index + 1]) : .server
    }

    /// The levels the model in a slot takes, on the server the slot runs on.
    func partyLevels(of slot: Int) -> [String] {
        guard let card = partyCard(slot), card.takesLevels, let resolved = card.resolved,
            let source = order.sources.first(where: { $0.profileID == card.profileID })
        else { return [] }
        return ModelEffort.ladder(
            models: source.models, selection: resolved.selection, agent: source.backend,
            agentOptions: order.party?.agentOptions ?? [])
    }

    func partyCard(_ slot: Int) -> PartyCard? {
        guard partyLane.reading.cards.indices.contains(slot) else { return nil }
        let card = partyLane.reading.cards[slot]
        return card.isHollow ? nil : card
    }

    /// Puts a pick in the slot that is being filled, and gives the list back to the chat.
    func place(_ pick: ModelPick, in slot: Int) {
        guard let selection = pick.selection else {
            Theme.Haptics.warning()
            say(String(localized: "A slot holds a model, not the server's own choice"))
            return
        }
        let aim = order.party ?? PartyAim(model: nil, effort: nil, agentOptions: [], isBusy: false)
        let preset =
            pick.preset
            ?? Self.carried(selection, profileID: pick.profileID, sources: order.sources, aim: aim)
        Theme.Haptics.success()
        endFilling()
        ModelParty.replace(slot: slot, with: preset, home: pick.profileID)
    }

    private func endFilling() {
        filling = nil
        title = String(localized: "Model")
        leaveSearch()
        turnParty(to: resumesArranging ? .arranging : .standing)
        resumesArranging = false
        applySnapshot()
    }
}

extension ModelPickerViewController: PartyLaneKeeper {
    func partyTake(slot: Int) {
        guard let card = partyCard(slot) else { return }
        guard !card.isAway, let resolved = card.resolved, let profileID = card.profileID else {
            Theme.Haptics.warning()
            say(card.machine.map { String(localized: "\($0) is not answering") } ?? card.subtitle)
            return
        }
        Theme.Haptics.success()
        commit(
            ModelPick(
                profileID: profileID, selection: resolved.selection, isElsewhere: card.machine != nil,
                serverName: card.machine ?? card.server ?? "", modelName: card.modelWord, preset: resolved))
    }

    /// Turns the list to a slot; the slot it already answers for lets it go again.
    func partyFill(slot: Int) {
        guard filling != slot else { return partyCancelFill() }
        Theme.Haptics.tap()
        if isArranging { resumesArranging = true }
        filling = slot
        title = String(localized: "Slot \(slot + 1)")
        turnParty(to: .filling(slot))
        applySnapshot()
        UIAccessibility.post(notification: .layoutChanged, argument: partyLane)
    }

    func partyCancelFill() {
        guard filling != nil else { return }
        Theme.Haptics.selection()
        endFilling()
    }

    func partyArrange(_ on: Bool) {
        Theme.Haptics.selection()
        turnParty(to: on ? .arranging : .standing)
        UIAccessibility.post(notification: .layoutChanged, argument: partyLane)
    }

    func partyStep(slot: Int) {
        guard let held = ModelParty.slot(slot),
            let next = Self.nextLevel(after: held.preset.effort, options: partyLevels(of: slot))
        else { return }
        ModelParty.setEffort(slot: slot, next)
        Theme.Haptics.notch()
    }

    /// What a press on a news line does. A swap and a refill are dealt with once pressed, so the
    /// line goes; a take leaves it to the model being used, which retires it, so a move to another
    /// server that is cancelled keeps the news.
    func partyPress(_ line: ModelNewsLine, _ action: ModelNewsLine.Action) {
        switch action {
        case .take(let pick):
            Theme.Haptics.success()
            commit(pick)
        case .swap(let slot, _, _):
            action.applyToParty()
            ModelNews.dismiss(line.id)
            Theme.Haptics.success()
            say(Localized.text("%@ is in slot %lld", line.title, slot + 1))
        case .place(let preset, let home):
            ModelNews.dismiss(line.id)
            PartyAdding.add(
                preset, home: home, cards: { [weak self] in self?.partyLane.reading.cards ?? [] }, from: self,
                say: { [weak self] in self?.say($0) })
        case .refill(let slot):
            ModelNews.dismiss(line.id)
            partyFill(slot: slot)
        }
    }

    func partyDropped(_ held: PartyHeldModel, on slot: Int) {
        ModelParty.replace(slot: slot, with: held.preset, home: held.home)
        Theme.Haptics.success()
        say(String(localized: "\(held.word) is in slot \(slot + 1)"))
    }

    func partyGrew() { fitBand() }

    /// Scrolls the tile whose name is being typed clear of the keyboard, once it is up.
    func partyNaming(_ tile: PartyTileView) {
        Task { @MainActor [weak self, weak tile] in
            try? await Task.sleep(for: .milliseconds(380))
            guard let self, let tile, tile.isNameFocused else { return }
            let foot = tile.convert(CGPoint(x: 0, y: tile.handle.maxY + 44), to: self.view).y
            let covered = foot - self.view.keyboardLayoutGuide.layoutFrame.minY
            guard covered > 0 else { return }
            UIView.animate(withDuration: 0.25) { self.pushBand(by: covered) }
        }
    }
}

extension ModelPickerViewController: UICollectionViewDragDelegate {
    /// A model lifted off the list, for a slot to be dropped on.
    func collectionView(
        _ collectionView: UICollectionView, itemsForBeginning session: UIDragSession, at indexPath: IndexPath
    ) -> [UIDragItem] {
        guard order.party != nil, let id = dataSource.itemIdentifier(for: indexPath), let row = row(for: id),
            let preset = row.pinning.preset
        else { return [] }
        let item = UIDragItem(itemProvider: NSItemProvider(object: preset.selection.rawValue as NSString))
        item.localObject = PartyHeldModel(preset: preset, home: row.profileID, word: row.title)
        return [item]
    }

    func collectionView(
        _ collectionView: UICollectionView, dragSessionIsRestrictedToDraggingApplication session: UIDragSession
    ) -> Bool { true }
}
