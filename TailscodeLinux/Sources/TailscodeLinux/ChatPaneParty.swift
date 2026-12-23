import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension ChatPane {
    /// What the party reads about this chat: its machines, the model and level it runs, and the
    /// levels its agent offers where a model names none.
    func partyInputs() -> PartyInputs {
        PartyInputs(
            sources: modelSources(), model: chosenModel ?? activeSelection,
            effort: resolvedEffort(), agentOptions: backend?.reasoningEffortOptions ?? [])
    }

    func makePartyPopover() -> PartyPopover {
        let hooks = PartyHooks()
        hooks.inputs = { [weak self] in
            self?.partyInputs()
                ?? PartyInputs(sources: [], model: nil, effort: nil, agentOptions: [])
        }
        hooks.take = { [weak self] card in self?.takeParty(card) }
        hooks.pick = { [weak self] pick in self?.apply(pick) }
        hooks.fresh = { [weak self] pick in self?.startFresh(pick) }
        hooks.setEffort = { [weak self] level in self?.setChosenEffort(level) }
        hooks.fill = { [weak self] slot in self?.openPartyFill(slot: slot) }
        hooks.foresee = { [weak self] slot in self?.foreseeChooser(filling: slot, after: 60) }
        hooks.catalog = { [weak self] in self?.openModelChooser() }
        return PartyPopover(hooks: hooks)
    }

    /// A new chat on the pick's server, running it at its own level when it has one, with nothing
    /// carried: what "New chat with it" means, as against a take, which brings the work along.
    func startFresh(_ pick: ModelPick) {
        adoptWithLevel(pick)
        SettingsFile.capture()
        host?.startChat(on: pick.profileID, into: self)
    }

    /// Makes a pick what its server starts the next chat with: the model, and the level it came
    /// with where it came with one, so a pair taken on another machine arrives as a pair.
    func adoptWithLevel(_ pick: ModelPick) {
        ModelFleet.adopt(pick)
        switch pick.preset?.effort {
        case .level(let level)?:
            EffortPreferenceStore.recordPick(level, sessionKey: nil, contextID: pick.profileID)
        case .server?:
            EffortPreferenceStore.recordPick(nil, sessionKey: nil, contextID: pick.profileID)
        case .keep?, nil:
            break
        }
    }

    /// A card pressed. A slot this machine runs is taken as a pinned pair is, a
    /// slot on another machine asks first and carries the conversation as any pick there does, and
    /// one that does not answer says so.
    func takeParty(_ card: PartyCard) {
        guard let resolved = card.resolved else {
            host?.toast(card.subtitle)
            return
        }
        guard !card.isAway else {
            host?.toast(Localized.text("%@ is not answering", card.machine ?? card.title))
            return
        }
        guard let machine = card.machine, let profileID = card.profileID else {
            take(resolved)
            return
        }
        apply(
            ModelPick(
                profileID: profileID, selection: resolved.selection, isElsewhere: true,
                serverName: machine, modelName: card.modelWord, preset: resolved))
    }

    /// ⌃⌥n for a slot: this machine's model at its level, or the reason it is not taken.
    func takeSlot(_ number: Int) {
        let card = partyInputs().cards[number - 1]
        guard !card.isHollow else {
            host?.flash(Localized.text("Slot %d is empty", number))
            return
        }
        if let machine = card.machine {
            host?.flash(Localized.text("Slot %d lives on %@", number, machine))
            return
        }
        takeParty(card)
    }

    /// The chooser, aimed at one slot: whatever is picked, on any machine, goes into it, at the
    /// level this chat holds carried onto that model unless the pick came with a level of its own.
    func openPartyFill(slot: Int) {
        ModelChooserWindow.present(partyFillOrder(slot: slot), over: host?.windowWidget ?? root)
    }

    func partyFillOrder(slot: Int) -> ModelChooserOrder {
        let sources = modelSources().map { source in
            ModelSource(
                profileID: source.profileID, name: source.name, backend: source.backend,
                models: source.models, isCurrent: source.isCurrent, allowsServerDefault: false,
                acceptsAnyModelID: source.acceptsAnyModelID, isReachable: source.isReachable)
        }
        return ModelChooserOrder(
            sources: sources, selected: chosenModel, quotas: modelQuotas(), context: .party,
            aim: chooserAim(), onRefresh: { [weak self] in self?.refreshModelCatalog() },
            onPick: { [weak self] pick in
                Gtk.onMain { [weak self] in self?.file(pick, inSlot: slot) }
            })
    }

    private func file(_ pick: ModelPick, inSlot slot: Int) {
        guard let preset = PartyEdits.preset(for: pick, inputs: partyInputs()) else { return }
        PartyEdits.replace(slot, with: preset, home: pick.profileID)
        let words = Localized.text("Added to slot %d", slot + 1)
        guard dial?.party != nil else {
            host?.toast(words)
            return
        }
        Gtk.after(320) { [weak self] in
            Gtk.onMain { [weak self] in self?.openParty(announcing: words) }
        }
    }

    /// A model offered to the party from the chooser, filed on the server it was picked on.
    func addToParty(
        _ preset: ModelPreset, home: String?, on anchor: UnsafeMutablePointer<GtkWidget>
    ) {
        PartyRoom.offer(preset, home: home, on: anchor, inputs: partyInputs()) { [weak self] words in
            Gtk.onMain { [weak self] in self?.host?.toast(words) }
        }
    }

    /// The pick of a chooser row, offered to the party at the level a pick of it would run at.
    func addToParty(_ pick: ModelPick, on anchor: UnsafeMutablePointer<GtkWidget>) {
        guard let preset = PartyEdits.preset(for: pick, inputs: partyInputs()) else { return }
        addToParty(preset, home: pick.profileID, on: anchor)
    }
}
