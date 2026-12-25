import MidgarCore
#if DEBUG
    import TailscodeCore
    import UIKit

    extension BrainChecks {
        /// A tablet's open Ironwit told in short on screen: the telling leads the account with
        /// every stage in the room there is, a stage opens its part with the list as its index, a
        /// step chosen from the telling opens the stage that holds it, a filter and a replay take
        /// the pane and give it back, and every way in has its way out.
        static func runDeskScreen(
            collection: UICollectionView, store: BrainStore, toggle: @escaping (String) -> Void
        ) async {
            guard let id = store.latestTurnID else { return }
            func cell() -> NeuralBrainCell? {
                collection.visibleCells.compactMap { $0 as? NeuralBrainCell }.first { $0.brainRow.turnID == id }
            }
            func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
            if !store.isOpen(id) { toggle(id) }
            await wait(1.8)
            guard let open = cell()?.brainRow.openView, !open.metrics.isPhone, let model = store.model(for: id),
                model.steps.count >= 10, model.turn.outcome != .running, let account = open.builtAccount
            else {
                let row = cell()?.brainRow
                let outcome = store.model(for: id).map { "\($0.turn.outcome)" } ?? "none"
                MidgarLog.info(
                    "brain-check desk screen skipped: no settled turn beside a head (row \(row != nil), open \(row?.openView != nil), phone \(row?.openView?.metrics.isPhone ?? false), outcome \(outcome))",
                    category: .ui)
                return
            }
            let steps = model.steps.count
            check("a turn nobody told keeps its account", account.telling == nil && !open.deskLeads)
            NeuralGistDesk.shared.place(longGist(for: model, title: "Desk check"), for: id, model: model)
            open.gistChanged()
            await wait(0.4)
            guard let pane = account.telling?.pane, open.deskLeads else {
                check("the telling leads a tablet's account", false)
                return
            }
            check("the telling leads a tablet's account", account.visibleText.contains(pane.now), account.visibleText)
            check("the story gives the telling its place", account.scroller.isHidden)
            check(
                "every step stands under a stage that has a row",
                pane.rows.map(\.stepCount).reduce(0, +) == steps, "\(pane.rows.map(\.stepCount)) of \(steps)")
            check(
                "the telling ends inside the account", account.tellingFrame.maxY <= account.bounds.height + 0.5,
                "\(account.tellingFrame) in \(account.bounds.height)")
            check(
                "the switch stands clear in the header",
                account.switchFrame.width > 0 && account.bounds.contains(account.switchFrame)
                    && !account.switchFrame.intersects(account.tellingFrame), "\(account.switchFrame)")

            let last = pane.rows.count - 1
            open.openStage(last)
            await wait(0.4)
            func listed() -> Int { store.model(for: id)?.stepList.filter.range?.count ?? 0 }
            check("a stage makes the list its index", listed() == pane.rows[last].stepCount, "\(listed())")
            check("a stage shows its part of the story", account.telling?.open == last && !account.scroller.isHidden)
            check("an opened stage chooses no step", store.model(for: id)?.pinnedStep == nil)
            check("a stage is left by one key", open.deskKey(.escape, []) && open.deskLeads && listed() == 0)

            open.walk(verb: "click", value: "1")
            await wait(0.4)
            check("a step chosen from the telling opens its stage", account.telling?.open == 0, "\(String(describing: account.telling?.open))")
            check("the chosen step keeps the cursor", store.model(for: id)?.pinnedStep == model.steps[0].id)
            open.walk(verb: "told", value: "0")
            await wait(0.2)
            check("the way back is one press and lets the step go", open.deskLeads && store.model(for: id)?.pinnedStep == nil)

            open.walk(verb: "told", value: "1")
            await wait(0.2)
            check("the whole account is one press away", !open.deskLeads && !account.scroller.isHidden && listed() == 0)
            open.walk(verb: "told", value: "0")
            open.walk(verb: "search", value: "e")
            await wait(0.3)
            check("a search takes the pane", !open.deskLeads)
            open.setGistTold(false)
            await wait(0.2)
            check("going back to the telling lets the search go", open.deskLeads)

            open.startReplay()
            await wait(0.2)
            check("a replay takes the pane", !open.deskLeads && open.reader == nil)
            store.mutate(id) { $0.stopReplay() }
            open.refreshAll(fromBrowse: true)
            await wait(0.2)
            check("a replay gives the pane back", open.deskLeads)
            NeuralGistDesk.shared.forget(id)
            open.gistChanged()
            await wait(0.2)
            check("a telling let go of leaves the account as it was", account.telling == nil && !account.scroller.isHidden)
            toggle(id)
            let failed = failures
            MidgarLog.info("brain-check desk screen done pass=\(total - failed) fail=\(failed)", category: .ui)
        }

        /// A turn told in as many stages as a telling may have.
        private static func longGist(for model: NeuralBrainModel, title: String) -> NeuralGist {
            let steps = model.steps.count
            let count = min(NeuralGistPolicy.mostStagesEver, steps)
            return NeuralGist(
                title: title, now: "It is told.",
                stages: (0..<count).map {
                    NeuralGist.Stage(
                        says: "Stage \($0 + 1)", from: $0 * steps / count + 1, to: ($0 + 1) * steps / count)
                },
                stepCount: steps, running: false, writer: NeuralGistDemo.writer, place: "",
                writtenAt: Date(timeIntervalSince1970: 1))
        }
    }
#endif
