import TailscodeCore
import UIKit

/// The turn in short in a tablet's open Ironwit. The telling leads the account beside the head;
/// a stage pressed there, or a step chosen anywhere, opens that stage's part of the account with
/// the list beside it as the index of its steps, and the way back is one press. A phone has no
/// account beside its head and keeps its telling where the list stands (`showsShort`).
extension BrainOpenView {
    private var interaction: BrainInteraction? { store?.interaction(for: turnID) }

    /// The telling stands in the story's place.
    var deskLeads: Bool {
        guard !metrics.isPhone, let pane = gistPane, let model = browseModel, let interaction else { return false }
        return pane.leads(
            told: interaction.gistTold, scope: interaction.gistScope, list: model.stepList,
            searchOpen: model.browseState.searchOpen, busy: deskIsBusy)
    }

    /// The steps of the stage that is open; nil on a phone, whose stages open in a sheet, and while
    /// a replay or a dive has the pane.
    var deskScope: ClosedRange<Int>? {
        metrics.isPhone || gistPane == nil || deskIsBusy ? nil : interaction?.gistScope
    }

    private var deskIsBusy: Bool { browseModel?.isReplaying == true || stage.isDived }

    /// Holds the open stage to the stages the telling has now: a newer telling, or one folded for
    /// a smaller window, may have drawn them elsewhere.
    func deskRemapScope() {
        guard let interaction, let scope = interaction.gistScope else { return }
        interaction.gistScope = gistPane?.row(containing: scope.lowerBound)?.numbers
    }

    /// Makes the list the index of the open stage, or of the whole turn when none is.
    func deskSyncRange() {
        let range = deskScope
        guard let store, let model = browseModel, model.stepList.filter.range != range else { return }
        store.mutate(turnID) { _ = $0.browse(.scope(range)) }
    }

    /// Hands the account the telling as it stands.
    func deskShowTelling() {
        guard !metrics.isPhone, let account = builtAccount else { return }
        let scope = deskScope
        account.scope = scope
        account.show(
            telling: gistPane.map { pane in
                BrainAccountView.Telling(
                    pane: pane, leads: deskLeads, open: scope.flatMap { pane.row(containing: $0.lowerBound)?.index },
                    cursor: deskLeads ? gistCursor : nil)
            })
    }

    /// The account has room for another number of stages than the telling was folded to: the
    /// telling folded for it, or nil when it stays as it is.
    func deskFold(rows: Int) -> NeuralGistPane? {
        guard rows != gistRoom, let model = browseModel else { return nil }
        gistRoom = rows
        gistPane = NeuralGistDesk.shared.pane(for: turnID, model: model, most: rows)
        return gistPane
    }

    /// A step chosen while the telling leads, or from another stage than the one open, opens the
    /// stage that holds it: a press on a row or a node asks about that step, and the telling
    /// lists none.
    func deskFollow(from before: String?) {
        guard !metrics.isPhone, let pane = gistPane, !pane.isWriting, let model = browseModel, let interaction,
            let chosen = model.pinnedStep, chosen != before, interaction.gistScope != nil || deskLeads,
            let row = pane.row(holding: chosen, in: model.stepList), row.numbers != interaction.gistScope
        else { return }
        gistCursor = row.index
        interaction.gistScope = row.numbers
        deskSyncRange()
    }

    /// Opens a stage from its beginning. No step is chosen for the person: a cursor would open
    /// one step's whole detail, which is the far end of the stage.
    func deskOpenStage(_ index: Int) {
        guard let pane = gistPane, pane.rows.indices.contains(index), let interaction else { return }
        gistCursor = index
        interaction.gistScope = pane.rows[index].numbers
        store?.mutate(turnID) { $0.clearSelection() }
        deskChanged()
    }

    /// Switches between the telling and the whole account. Going to the telling lets go of a
    /// filter, a search and the chosen step, which it would otherwise stand behind.
    func deskShow(short: Bool) {
        guard gistPane != nil, let interaction else { return }
        interaction.gistTold = !short
        interaction.gistScope = nil
        if short {
            store?.mutate(turnID) { model in
                var presses = 0
                while model.stepList.isNarrowed || model.browseState.searchOpen, presses < 4 {
                    _ = model.browse(.key(.escape))
                    presses += 1
                }
                model.clearSelection()
            }
        }
        deskChanged()
    }

    private func deskChanged() {
        _ = becomeFirstResponder()
        lastFilterKey = ""
        refreshAll(fromBrowse: true)
        builtAccount?.scrollToStart(animated: false)
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    /// What a hardware key does to the telling before the steps see it; false for a key that is
    /// theirs. `i` switches anywhere, Escape leaves an open stage once nothing else is held, the
    /// arrows and Return walk the stages, and the brackets go to the stage beside the open one.
    func deskKey(_ key: NeuralBrowse.Key, _ modifiers: NeuralBrowse.Modifiers) -> Bool {
        guard !metrics.isPhone, modifiers.isEmpty, let pane = gistPane, let model = browseModel,
            !model.browseState.searchOpen, !model.browseState.legend
        else { return false }
        if key == .character("i") {
            deskShow(short: !deskLeads)
            return true
        }
        if let scope = deskScope, let open = pane.row(containing: scope.lowerBound) {
            switch key {
            case .escape where !model.stepList.isNarrowed && model.pinnedStep == nil: deskShow(short: true)
            case .character("["), .character("]"):
                let next = pane.index(moving: key == .character("]") ? 1 : -1, from: open.index)
                if let next, next != open.index { deskOpenStage(next) }
            default: return false
            }
            return true
        }
        guard deskLeads, !pane.rows.isEmpty else { return false }
        switch key {
        case .up, .character("k"): gistCursor = pane.index(moving: -1, from: gistCursor)
        case .down, .character("j"): gistCursor = pane.index(moving: 1, from: gistCursor)
        case .home: gistCursor = 0
        case .end: gistCursor = pane.rows.count - 1
        case .enter, .right:
            deskOpenStage(min(gistCursor ?? pane.rows.count - 1, pane.rows.count - 1))
            return true
        default: return false
        }
        deskShowTelling()
        return true
    }
}
