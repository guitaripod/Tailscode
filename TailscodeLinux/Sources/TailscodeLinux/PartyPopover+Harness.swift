import CAdw
import CGtkShim
import TailscodeCore

/// What a harness reads of the open popover.
extension PartyPopover {
    var gridView: PartyGridView? { grid }

    var currentCards: [PartyCard] { cards }

    /// What the foot says right now, for a harness.
    var hintWords: String {
        hint.flatMap { gtk_label_get_text(op($0)) }.map { String(cString: $0) } ?? ""
    }

    /// Whether the list is showing in place of the six, for a harness.
    var showsList: Bool { showsResults }

    /// Whether the recent models take a press right now, for a harness: they stand back while
    /// the six are asked which of them makes room.
    var recentsTakePresses: Bool {
        recentBox.map { gtk_widget_get_sensitive($0) != 0 } ?? false
    }
}
