import CodingAgentKit
import TailscodeCore
import UIKit

extension HomeViewController {
    private func partySources(for aim: ComposerAim, backend: any CodingAgentBackend) -> [ModelSource] {
        ModelFleet.sources(
            profiles: ConnectionController.shared.machines, current: aim.profile.id,
            currentModels: backend.capabilities.supportsModelSelection
                ? ModelCatalog.cached(for: aim.profile.id) : [],
            allowsServerDefault: ChatModelResolver.honoursServerDefault(backend),
            reachability: composeReachability)
    }

    func partyAim(for aim: ComposerAim, backend: any CodingAgentBackend) -> PartyAim {
        let choice = modelChoices[aim.memoryKey] ?? ModelChoice()
        return PartyAim(
            model: choice.model, effort: choice.effort, agentOptions: backend.reasoningEffortOptions,
            isBusy: false)
    }

    /// Has the list of models made for the message being written, the party at its head, before a
    /// press asks for it, once Home has settled after whatever changed what it says.
    func readyPickers(after delay: Duration = .milliseconds(1400)) {
        guard viewIfLoaded?.window != nil else { return }
        ModelPickerShelf.foresee(after: delay, over: self) { [weak self] in
            guard let self, let aim = self.composerAim,
                let backend = self.viewModel.backend(forProfileID: aim.profile.id)
            else { return nil }
            return self.composeChooserOrder(aim: aim, backend: backend)
        }
    }

    /// A hardware chord for slot `number`: that slot's own model and level aimed at this message,
    /// and a word when the slot cannot be taken here.
    func takeComposePartySlot(_ number: Int) {
        guard let aim = composerAim, let backend = viewModel.backend(forProfileID: aim.profile.id)
        else { return }
        let reading = partyAim(for: aim, backend: backend)
        let card = PartyReading.cards(
            slots: ModelParty.slots(), sources: partySources(for: aim, backend: backend),
            model: reading.model, effort: reading.effort, agentOptions: reading.agentOptions)[number - 1]
        if card.isHollow {
            toast(String(localized: "Slot \(number) is empty"))
        } else if let machine = card.machine {
            toast(String(localized: "Slot \(number) lives on \(machine)"))
        } else if let resolved = card.resolved, !card.isAway {
            setComposePreset(resolved, for: aim)
        } else {
            toast(card.subtitle)
        }
    }
}
