import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore

/// One slot as the Model menu lists it.
struct PartyMenuRow {
    let slot: Int
    let title: String
    let isCurrent: Bool
}

extension ComposerView {
    /// A press on the model pill opens the party; with ⌥ held it opens the dial, the way to the
    /// effort ladder and the whole shortlist that the party replaced as the pill's first answer.
    func pressModelPill() {
        if NSEvent.modifierFlags.contains(.option) {
            openModelDial()
        } else {
            openModelParty()
        }
    }

    var isTurnRunning: Bool { lastState?.status == .running }

    /// What the party reads about this chat: every server the app knows as a place a model can
    /// be run, this one first, and the model and level the chat runs now.
    func partyInputs() -> PartyInputs {
        PartyInputs(
            sources: modelSources(), model: activeSelection, effort: displayedEffort(),
            agentOptions: backend?.reasoningEffortOptions ?? [])
    }

    func partyCards() -> [PartyCard] { partyInputs().cards }

    #if DEBUG
        /// The party opened over the demo fleet once each machine has said what it runs, so every card
        /// names its model by codename — `--open party` from the command line, after `DialTour` has
        /// filled the six slots, with two recent models for the footer.
        func openDemoParty() {
            RecentModelsStore.record(ModelSelection(providerID: "google", modelID: "gemini-3-pro"))
            RecentModelsStore.record(ModelSelection(providerID: "anthropic", modelID: "claude-haiku-4-5"))
            Task { @MainActor [weak self] in
                await DemoCatalogs.warm()
                self?.openModelParty()
            }
        }
    #endif

    private func partyModel() -> PartyPanelModel {
        PartyPanelModel(
            inputs: { [weak self] in
                self?.partyInputs()
                    ?? PartyInputs(sources: [], model: nil, effort: nil, agentOptions: [])
            },
            isRunning: { [weak self] in self?.isTurnRunning ?? false })
    }

    private func partyActions() -> PartyPanelActions {
        PartyPanelActions(
            take: { [weak self] card in self?.takePartyCard(card) },
            pick: { [weak self] pick in self?.handleModelPick(pick) },
            fresh: { [weak self] pick in self?.startFresh(pick) },
            setEffort: { [weak self] level in self?.setEffort(level) },
            browse: { [weak self] slot in
                if let slot {
                    self?.openPartyChooser(slot: slot)
                } else {
                    self?.openModelChooser()
                }
            },
            foresee: { [weak self] slot in self?.foreseeChooser(filling: slot, after: .zero) })
    }

    /// A new chat on the pick's server, running it at its own level when it has one, with nothing
    /// carried: what "New chat with it" means, as against a take, which brings the work along.
    func startFresh(_ pick: ModelPick) {
        ModelFleet.adopt(pick)
        switch pick.preset?.effort {
        case .level(let level)?:
            EffortPreferenceStore.recordPick(level, sessionKey: nil, contextID: pick.profileID)
        case .server?:
            EffortPreferenceStore.recordPick(nil, sessionKey: nil, contextID: pick.profileID)
        case .keep?, nil:
            break
        }
        onMoveToServer?(pick.profileID, nil)
    }

    /// The party opened on its own pill. Pressing the pill while it is open closes it, the way
    /// the dial does, and a press that arrives in the breath after a transient popover closed
    /// itself is the same press.
    func openModelParty() {
        if let partyPopover, partyPopover.isShown {
            partyPopover.close()
            return
        }
        if let partyClosedAt, Date().timeIntervalSince(partyClosedAt) < 0.3 { return }
        dialPopover?.close()
        readying?.cancel()
        let party = party()
        partyPopover = party
        party.open(from: pills.dialAnchor) { [weak self] in
            self?.partyPopover = nil
            self?.partyClosedAt = Date()
        }
        foreseeChooser()
    }

    private func party() -> PartyPopover {
        if let keptParty, keptParty.look == .current { return keptParty }
        let made = PartyPopover(model: partyModel(), actions: partyActions())
        keptParty = made
        return made
    }

    /// Has the party and the full list made for this chat before a press asks for one, once the
    /// pane has settled after whatever they say has changed.
    func readyPickers(after delay: Duration = .milliseconds(900)) {
        readying?.cancel()
        readying = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, self.entry != nil, self.window?.isVisible == true,
                self.partyPopover == nil
            else { return }
            self.party().standBy()
            self.foreseeChooser()
        }
    }

    private func awayNotice(_ card: PartyCard) -> String {
        card.machine.map { Localized.text("%@ is not answering", $0) } ?? card.subtitle
    }

    static func effortAsk(for preset: ModelPreset) -> EffortAsk {
        switch preset.effort {
        case .keep: return .unchanged
        case .server: return .set(nil)
        case .level(let level): return .set(level)
        }
    }

    /// A card pressed: on this machine it is the pinned pair taken, the same pick the chords make;
    /// on another it asks first and carries the conversation there, as Continue on… does.
    func takePartyCard(_ card: PartyCard) {
        partyPopover?.close()
        guard !card.isAway, let resolved = card.resolved else {
            onDialToast?(awayNotice(card))
            return
        }
        guard let machine = card.machine, let profileID = card.profileID else {
            applyPreset(resolved)
            return
        }
        let pick = ModelPick(
            profileID: profileID, selection: resolved.selection, isElsewhere: true,
            serverName: machine, modelName: card.modelWord, preset: resolved)
        handleModelPick(pick, effort: Self.effortAsk(for: resolved))
    }

    /// ⌃⌥n: slot n, and nothing else. A hollow slot and a slot that lives on another machine say
    /// so rather than quietly taking some other model.
    func takePartySlot(_ slot: Int) {
        let number = slot + 1
        guard let card = partyCards().first(where: { $0.slot == slot }), !card.isHollow else {
            onDialToast?(Localized.text("Slot %d is empty", number))
            return
        }
        if let machine = card.machine {
            onDialToast?(Localized.text("Slot %d lives on %@", number, machine))
        } else if card.isAway || card.resolved == nil {
            onDialToast?(awayNotice(card))
        } else if let resolved = card.resolved {
            applyPreset(resolved)
        }
    }

    /// The chooser in fill mode: every pick, on any machine, goes into slot `slot` and the party
    /// opens again to show it there.
    func openPartyChooser(slot: Int) {
        partyPopover?.close()
        guard let host = window else { return }
        modelSheet = ModelChooserSheet.present(fillOrder(slot: slot), on: host)
    }

    func fillOrder(slot: Int) -> ModelChooserOrder {
        ModelChooserOrder(
            sources: modelSources(), selected: chosenModel, quotas: quotasForModels?() ?? [],
            context: .party, aim: chooserAim()
        ) { [weak self] pick in
            self?.modelSheet = nil
            self?.fillParty(slot: slot, with: pick)
        }
    }

    private func fillParty(slot: Int, with pick: ModelPick) {
        guard let preset = partyInputs().preset(for: pick) else {
            onDialToast?(Localized.text("A slot holds a model, not the server's choice"))
            return
        }
        ModelParty.replace(slot: slot, with: preset, home: pick.profileID)
        onDialToast?(Localized.text("Added to slot %d", slot + 1))
        DispatchQueue.main.async { [weak self] in self?.openModelParty() }
    }

    /// "Add to party" on a model of the chooser: the first hollow slot, and the sentence that says
    /// which. With six full nothing moves, the chooser gives way and the party asks which one makes
    /// room; the nil answer tells the chooser there is nothing to say in its own line.
    func addToParty(_ pick: ModelPick) -> String? {
        guard let preset = partyInputs().preset(for: pick) else { return nil }
        let home = pick.profileID
        switch ModelParty.place(preset, home: home) {
        case .placed(let slot):
            return Localized.text("Added to slot %d", slot + 1)
        case .full:
            let title = pick.modelName.isEmpty ? preset.selection.modelID : pick.modelName
            modelSheet?.onEnded = { [weak self] in
                self?.modelSheet = nil
                self?.presentMakeRoom(for: preset, home: home, title: title)
            }
            modelSheet?.dismiss()
            return nil
        }
    }

    /// With six full, the six cards asked which one makes room: a press replaces that slot, on
    /// the server the model was picked on.
    func presentMakeRoom(for preset: ModelPreset, home: String?, title: String) {
        makeRoomPopover?.close()
        makeRoomPopover = PartyPopover.present(
            from: pills.dialAnchor, mode: .room(preset, home: home, title: title),
            model: partyModel(), actions: partyActions(),
            onClosed: { [weak self] in self?.makeRoomPopover = nil })
    }

    /// The six slots for the Model menu, each with the word it is said by. Empty while the party
    /// is, which leaves the menu listing the pins as it did before there was one.
    func partyMenuRows() -> [PartyMenuRow] {
        guard !ModelParty.presets().isEmpty else { return [] }
        return partyCards().map { card in
            guard !card.isHollow else {
                return PartyMenuRow(
                    slot: card.slot, title: Localized.text("Slot %d is empty", card.slot + 1),
                    isCurrent: false)
            }
            let said =
                card.title == card.modelWord ? card.subtitle : card.title + " · " + card.subtitle
            let title = card.machine.map { said + " · " + $0 } ?? said
            return PartyMenuRow(slot: card.slot, title: title, isCurrent: card.isInUse)
        }
    }
}
