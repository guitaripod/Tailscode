import CodingAgentKit
import TailscodeCore
import UIKit

extension ChatViewController {
    /// What the party reads this chat as: the model and level its next send runs at, and whether
    /// a turn is running, which is the only time the slot in use breathes.
    private var partyAim: PartyAim {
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

    /// The sheet the model pill opens. A slot on this machine is taken as a pinned pair is; a slot
    /// or a recent on another goes through `apply(_:)`, which asks before it carries the chat.
    func presentParty(editing: Bool = false) {
        guard viewModel.supportsModelSelection, presentedViewController == nil else { return }
        Theme.Haptics.tap()
        partyShelf.open(for: viewModel.session.id, editing: editing, over: self) { makeParty() }
        foreseeChooser(after: .milliseconds(350))
    }

    private func makeParty() -> PartyViewController {
        PartyViewController(
            sources: { [weak self] in self?.partySources() ?? [] },
            aim: { [weak self] in
                self?.partyAim
                    ?? PartyAim(model: nil, effort: nil, agentOptions: [], isBusy: false)
            },
            actions: PartyViewController.Actions(
                take: { [weak self] preset in self?.choose(preset) },
                takeModel: { [weak self] selection in self?.chooseModel(selection) },
                takeElsewhere: { [weak self] pick in self?.apply(pick) },
                browseAll: { [weak self] in self?.presentModelPicker() },
                fill: { [weak self] party, onPick in
                    self?.presentChooser(context: .party, from: party, onSelect: onPick)
                }),
            editing: false)
    }

    /// Has the party and the full list made for this chat before a press asks for one. Every
    /// change to what they say comes through here, once the chat has settled after it.
    func readyPickers(after delay: Duration = .milliseconds(1400)) {
        guard viewModel.supportsModelSelection, viewIfLoaded?.window != nil else { return }
        partyShelf.ready(for: viewModel.session.id, after: delay, over: self) { [weak self] in
            self?.makeParty() ?? PartyViewController.empty()
        }
        foreseeChooser(after: delay + .milliseconds(250))
    }

    private func foreseeChooser(after delay: Duration) {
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
