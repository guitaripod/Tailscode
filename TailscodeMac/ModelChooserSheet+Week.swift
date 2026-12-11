import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

/// OpenRouter's week on the sheet: the suggestion taken or turned down, the week opened from its
/// button or the menu, and a route reached from it.
extension ModelChooserSheet {
    /// The suggestion turned down from its menu: the same as folding its heading.
    @objc func skipSuggestion() {
        guard chooser.suggestion != nil else { return }
        chooser.skipSuggestion()
        rebuildKeepingScroll()
    }

    @objc func pressWeek(_ sender: NSButton) {
        openWeek(from: sender)
    }

    @objc func openWeekFromMenu() {
        let row = table.selectedRow >= 0 ? table.selectedRow : 0
        guard table.numberOfRows > 0 else {
            openWeek(from: inspector)
            return
        }
        openWeek(from: table.rowView(atRow: row, makeIfNecessary: false) ?? table)
    }

    /// The week on OpenRouter for this fleet, beside what asked for it. A press on a model a
    /// machine runs closes it and moves the list onto that model, so the board is a way into the
    /// catalog, never around it.
    func openWeek(from anchor: NSView) {
        weekPopover?.close()
        let chooser = chooser
        let board = ModelIntelBoardController(read: { chooser.intelBoard(order: $0) }) { [weak self] route in
            self?.reach(route)
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.ground(board)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: anchor is NSButton ? .maxY : .minX)
        weekPopover = popover
        shownWeek = board
    }

    func reach(_ route: ModelRoute) {
        weekPopover?.close()
        weekPopover = nil
        shownWeek = nil
        reveal(route)
        field.window?.makeFirstResponder(field)
    }

    /// The week's board, opened for a harness from the inspector, and a press on one of its rows.
    func demonstrateWeek() { openWeek(from: inspector) }
    func demonstrateReach(_ route: ModelRoute) -> Bool {
        guard shownWeek?.board.reachable.contains(where: { $0.route == route }) == true else { return false }
        reach(route)
        return true
    }
}
