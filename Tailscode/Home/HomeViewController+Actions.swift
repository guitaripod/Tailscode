import CodingAgentKit
import CodingAgentKitApple
import MidgarCore
import TailscodeCore
import UIKit

/// The desktop's quick ask actions on the phone: summoned over the box, never strewn above it.
extension HomeViewController {
    /// The bolt on the bar and ⌘K: the box is put in the ask lane, since an action is a question,
    /// and the sheet comes up on the list in hand while the desktop is asked for a newer one.
    func presentActions() {
        guard presentedViewController == nil else { return }
        if askLane != .ask {
            guard !viewModel.servers.isEmpty else { return presentServerSetup() }
            setLane(.ask, animated: true)
        }
        Theme.Haptics.tap()
        let sheet = QuickAskActionsSheet { [weak self] in
            self?.actionsReading()
                ?? QuickAskActionsSheet.Reading(
                    abilities: .words, typed: "", recents: [], entries: [], aimWords: { _ in nil })
        }
        sheet.onPick = { [weak self] pick in self?.runAction(pick) }
        sheet.onRecent = { [weak self] entry in self?.openChat(for: entry) }
        sheet.onRefresh = { [weak self] in await self?.mirrorActions(force: false) }
        present(sheet, animated: true)
    }

    private func actionsReading() -> QuickAskActionsSheet.Reading {
        let recents = composerAim.map {
            QuickAskRecents.asks(among: viewModel.entries, profileID: $0.profile.id)
        } ?? []
        return QuickAskActionsSheet.Reading(
            abilities: abilities, typed: composerBar.currentText, recents: recents,
            entries: viewModel.entries,
            aimWords: { [weak self] aim in self?.actionAimWords(aim) })
    }

    /// Where an action asks, said on its row: the model, and the machine when it is not the one
    /// the box is aimed at.
    private func actionAimWords(_ aim: QuickAskActionAim) -> String? {
        let profiles = viewModel.servers
        let id = aim.profileID(among: profiles)
        let model = aim.selection.map {
            ModelBadge.word(for: $0, in: ModelCatalog.cached(for: id ?? ""))
        }
        let machine = id.flatMap { id in
            id == composerAim?.profile.id ? nil : profiles.first { $0.id == id }?.name
        }
        let words = [model, aim.effort, machine].compactMap { $0 }.joined(separator: " · ")
        return words.isEmpty ? nil : words
    }

    /// Reads the desktop's list through the bridges already held, at most once a freshness window
    /// unless asked outright. A machine that cannot say is passed over in silence.
    func mirrorActions(force: Bool) async {
        guard force || QuickAskActionsMirror.isStale() else { return }
        let machines = viewModel.servers.compactMap { profile -> QuickAskActionsMirror.Machine? in
            guard viewModel.backend(forProfileID: profile.id) is any FileBrowsingBackend else {
                return nil
            }
            return QuickAskActionsMirror.Machine(profileID: profile.id, name: profile.name)
        }
        guard !machines.isEmpty else { return }
        let readers = Dictionary(
            machines.compactMap { machine in
                (viewModel.backend(forProfileID: machine.profileID) as? any FileBrowsingBackend)
                    .map { (machine.profileID, ActionsReader(backend: $0)) }
            }, uniquingKeysWith: { first, _ in first })
        let found = await QuickAskActionsMirror.pull(machines: machines) { id, path in
            await readers[id]?.text(at: path)
        }
        if let found {
            MidgarLog.info(
                "quick ask actions mirrored from \(found.machine) (\(found.path))", category: .ui)
        }
        updateSuggestions()
    }

    /// An action, picked: its aim first, because moving the machine hands back that machine's own
    /// draft, then the words with whatever the sheet gathered, then the picker its template asks
    /// for. An action the person wrote to send at once goes as soon as nothing is left to fetch.
    private func runAction(_ pick: QuickAskActionsSheet.Pick) {
        let action = pick.action
        var fill = pick.fill
        if fill.typed != nil, let scope = composerAim?.draftScope { DraftStore.clear(scope) }
        let hold = applyAim(of: action)
        if let copied = pick.copied {
            let plan = PasteIntake.plan(
                for: copied.offer, abilities: abilities, alreadyNamed: pastedImageCount)
            pastedImageCount = plan.named
            fill.clipboard = plan.text
            if !plan.attachments.isEmpty {
                attachments.append(contentsOf: plan.attachments)
                refreshAttachments()
            }
            if let notice = (copied.notices + plan.notices).first { toast(notice) }
            copied.release()
        } else if action.offer == .always {
            QuickAskStarterRecents.record(action.id)
        }
        let composed = QuickAskTemplate.compose(
            action, fill: fill, latest: QuickAskTemplate.newest(in:))
        composerBar.setDraft(composed.text, caret: composed.caret, focus: true)
        actionHold = hold
        let opens = QuickAskStarter(action: action).opens
        sendsAfterAttach = action.sends && opens != .none
        switch opens {
        case .none:
            if action.sends { sendHeldAction() }
        case .photos: presentPhotoPicker()
        case .camera: presentCamera()
        case .files: presentDocumentPicker()
        }
    }

    /// Sends what an action that sends at once left in the box, once there is something to send.
    func sendHeldAction() {
        sendsAfterAttach = false
        let text = composerBar.currentText
        guard QuickAskComposition.canSend(text: text, attachments: attachments.count) else {
            return
        }
        Theme.Haptics.send()
        composerSend(text)
    }

    /// The action's machine, model and level, held for this one question: the person's aim is read
    /// before anything moves and handed back after the question leaves.
    private func applyAim(of action: QuickAskAction) -> QuickAskAimHold? {
        releaseActionHold()
        guard let aim = action.aim, let current = composerAim else { return nil }
        let profileID = aim.profileID(among: viewModel.servers) ?? current.profile.id
        var hold = QuickAskAimHold.begin(profileIDs: [current.profile.id, profileID])
        if profileID != current.profile.id { aimAsk(at: profileID) }
        guard let target = composerAim else { return nil }
        if let selection = aim.selection { setComposeModel(selection, for: target, announces: false, transforms: false) }
        if let effort = aim.effort { setComposeEffort(effort, for: target, quiet: true, transforms: false) }
        QuickAskDefaults.record(profileID: profileID)
        hold.settle()
        return hold
    }

    /// Hands the person's own aim back once the action's question has left or been set aside,
    /// unless they moved it by hand in between.
    func releaseActionHold() {
        guard let hold = actionHold else { return }
        actionHold = nil
        sendsAfterAttach = false
        let untouched = hold.isUntouched
        hold.release()
        guard untouched else { return }
        for profile in viewModel.servers {
            modelChoices[QuickAskDefaults.contextID(forProfileID: profile.id)] = nil
        }
        appliedComposerState = nil
        updateComposer()
    }

    /// Emptying the box is setting the action aside, so its aim goes with its words.
    func releaseActionHoldIfEmptied() {
        guard actionHold != nil, !sendsAfterAttach, composerBar.currentText.isEmpty,
            attachments.isEmpty
        else { return }
        releaseActionHold()
    }
}

/// One machine's file reader, carried into the mirror's walk without the view controller.
private struct ActionsReader: @unchecked Sendable {
    let backend: any FileBrowsingBackend

    func text(at path: String) async -> String? {
        try? await backend.fileContent(path: path)
    }
}
