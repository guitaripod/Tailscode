import AppKit
import TailscodeCore

extension BrainAccountChecks {
    /// Nothing in the account opens or folds unless it was pressed: a second card leaves the first
    /// one and everything above it where it was, a hover opens nothing, and one key opens every line.
    static func folds(_ account: BrainAccountView, _ check: (Bool, String) throws -> Void) throws {
        let before = account.folds
        let long = account.entries.first { $0.isWork && workValue($0).stepIDs.count >= 3 }
        guard let long else {
            try check(false, "the turn has a work line of three steps")
            return
        }
        let steps = workValue(long).stepIDs
        func pages() -> [String] { (account.cells[long.id] as? AccountWorkCell)?.openCards ?? [] }
        account.toggleAllLines()
        account.realize()
        try check(account.folds == NeuralFolds(), "folding every line puts every card away")
        account.toggleWork(long.id)
        account.pressStep(steps[0], double: false)
        account.realize()
        let card = (account.cells[long.id] as? AccountWorkCell)?.cursorPage
        let y = account.scroll.contentView.bounds.origin.y
        let top = account.entryIndex[long.id].map { account.offsets[$0] }
        account.pressStep(steps[2], double: false)
        account.realize()
        try check(pages() == [steps[0], steps[2]], "a second step's card opens and the first one stays (\(pages()))")
        try check(card?.superview === account.cells[long.id], "and it is the same card, with what was unfolded in it")
        try check(
            abs(account.scroll.contentView.bounds.origin.y - y) < 0.5
                && account.entryIndex[long.id].map { account.offsets[$0] } == top,
            "and the page does not move under the press")
        account.hover(steps[1])
        account.refresh(immediate: true)
        account.realize()
        try check(pages().count == 2, "a hover opens nothing")
        account.hover(nil)
        account.pressStep(steps[0], double: false)
        account.realize()
        try check(pages() == [steps[2]] && account.folds.isOpen(line: long.id), "a second press closes that card alone")
        account.toggleAllLines()
        account.toggleAllLines()
        try check(
            account.entries.filter(\.isWork).allSatisfy { account.folds.isOpen(line: $0.id) }, "one key opens every line")
        account.folds = before
        if let step = before.visited { account.choose(step, fromAccount: false) }
        account.realize()
    }
}
