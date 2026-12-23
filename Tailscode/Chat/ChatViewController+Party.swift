import CodingAgentKit
import TailscodeCore
import UIKit

extension ChatViewController {
    /// What the party reads this chat as: the model and level its next send runs at, and whether
    /// a turn is running, which is the only time the slot in use breathes.
    var partyAim: PartyAim {
        PartyAim(
            model: viewModel.displayedModel, effort: viewModel.displayedEffort,
            agentOptions: viewModel.backend.reasoningEffortOptions, isBusy: viewModel.isBusy)
    }

    /// Every machine's catalog with this chat's server first, as the quick menu always read it.
    func partySources() -> [ModelSource] {
        ModelFleet.sources(
            profiles: ConnectionController.shared.profiles, current: viewModel.contextID,
            currentModels: viewModel.supportsModelSelection ? availableModels : [],
            allowsServerDefault: ChatModelResolver.honoursServerDefault(viewModel.backend),
            reachability: pickerReachability, engine: chatEngine)
    }

    /// Has the list of models made for this chat, the party at its head, before a press asks for
    /// it. Every change to what it says comes through here, once the chat has settled after it.
    func readyPickers(after delay: Duration = .milliseconds(1400)) {
        guard viewModel.supportsModelSelection, viewIfLoaded?.window != nil else { return }
        ModelPickerShelf.foresee(after: delay, over: self) { [weak self] in
            self?.chooserOrder(context: .chat) { [weak self] pick in self?.apply(pick) }
        }
    }

    /// The party's slots as this chat reads them.
    func partyCards() -> [PartyCard] {
        let aim = partyAim
        return PartyReading.cards(
            slots: ModelParty.slots(), sources: partySources(), model: aim.model,
            effort: aim.effort, agentOptions: aim.agentOptions)
    }

    /// A hardware chord for slot `number`: that slot's own model and level, and a word when the
    /// slot cannot be taken from here.
    func takePartySlot(_ number: Int) {
        let card = partyCards()[number - 1]
        if card.isHollow {
            presentToast(String(localized: "Slot \(number) is empty"))
        } else if let machine = card.machine {
            presentToast(String(localized: "Slot \(number) lives on \(machine)"))
        } else if let resolved = card.resolved, !card.isAway {
            applyPreset(resolved)
        } else {
            presentToast(card.subtitle)
        }
    }
}
