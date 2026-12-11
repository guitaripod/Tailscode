import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension ModelChooserWindow {
    static var openContext: ChooserContext? { open?.context }

    static var openOffersParty: Bool { open?.onAddToParty != nil }

    static func choose(_ chosen: ModelPick) { open?.pick(chosen) }

    static func dismissOpen() { open?.close() }

    /// The chooser's own window, for a surface that has to step aside while it is up. Nil when
    /// it stands in the main window's sheet.
    static var openWindow: UnsafeMutablePointer<GtkWidget>? { open?.window }

    /// Whether the open chooser stands in the main window's sheet rather than a window.
    static var openInSheet: Bool { open?.layer != nil }

    /// The week's column of the open chooser, nil while the room is too narrow for it.
    static var openRail: ModelWeekRail? { open?.rail }

    /// The suggestion the open chooser makes on the shown machine, wherever it shows it.
    static var openSuggestion: ModelChooserRow? { open?.chooser.suggestion }

    /// The open chooser's list of rows, for a check that measures it.
    static var openList: UnsafeMutablePointer<GtkWidget>? { open?.list }

    /// The suggestion's card pressed, as its head would be, for a check.
    static func inspectSuggestionForCheck() { open?.inspectSuggestion() }

    /// The suggestion turned down from its card, for a check.
    static func skipSuggestionForCheck() { open?.skipSuggestion() }

    /// What the pane beside the list is showing, for a check that reads it.
    static var openInspector: ModelInspector? { open?.inspector.shownInspector }

    /// The server whose models the open list shows.
    static var openMachine: String? { open?.chooser.machine }

    /// The rows the open list shows, for a check.
    static var openRows: [ModelChooserRow] { open?.chooser.rows ?? [] }

    /// The open week's board, for a check.
    static var openWeekBoard: ModelIntelBoardPopover? { open?.week }

    /// Opens the week from the inspector, as its press would, for a check.
    static func openWeekForCheck() {
        guard let window = open else { return }
        window.openWeek(on: window.inspector.root, x: nil, y: nil)
    }

    /// A press on a row of the open board, for a check.
    static func reachForCheck(_ route: ModelRoute) -> Bool {
        guard let window = open, window.week?.board.reachable.contains(where: { $0.route == route }) == true
        else { return false }
        window.reach(route)
        return true
    }

    /// Puts the cursor on a row and reads it into the pane, for a check.
    static func focusForCheck(_ row: ModelChooserRow) -> Bool {
        guard let window = open, let index = window.chooser.rows.firstIndex(where: { $0.id == row.id }) else {
            return false
        }
        window.chooser.focus(index)
        window.syncInspector()
        return true
    }

    /// A key, as the window would hear it.
    @discardableResult
    static func pressOpen(keyval: UInt32, state: UInt32 = 0) -> Bool {
        open?.key(keyval: keyval, state: state) ?? false
    }
}
