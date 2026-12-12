import CAdw
import CGtkShim
import Foundation

/// How a Settings page uses a wide window. Libadwaita holds a preferences page to one column of
/// 600 points, which is right for a phone-width window and leaves a maximised one an island in the
/// middle of an empty sky; here the page's sections stand in as many columns as the width holds
/// (`SettingsColumns.minimum` each, at most three), the shortest column taking the next one, and
/// fall back to the single column the moment the window is narrow again.
enum SettingsColumns {
    static let minimum: Int32 = 440
    static let maximum: Int32 = 620
    static let most: Int32 = 3
    static let gap: Int32 = 28

    /// The widest the page's clamp may grow: every column at its widest and the gaps between.
    static var reach: Int32 { most * maximum + (most - 1) * gap }

    /// Lifts the clamp libadwaita puts around a page and gives its box of sections the column flow.
    static func apply(to page: UnsafeMutablePointer<GtkWidget>) {
        guard let clamp = SettingsShell.find(adw_clamp_get_type(), in: page),
            let box = adw_clamp_get_child(op(UnsafeMutableRawPointer(clamp)))
        else { return }
        adw_clamp_set_maximum_size(op(UnsafeMutableRawPointer(clamp)), reach)
        adw_clamp_set_tightening_threshold(op(UnsafeMutableRawPointer(clamp)), reach - 1)
        tailscode_columns_attach(box, minimum, maximum, most, gap)
    }

    /// The columns the page's box last stood in; one when it has none of its own.
    static func count(of page: UnsafeMutablePointer<GtkWidget>) -> Int {
        guard let clamp = SettingsShell.find(adw_clamp_get_type(), in: page),
            let box = adw_clamp_get_child(op(UnsafeMutableRawPointer(clamp)))
        else { return 0 }
        return Int(tailscode_columns_count(box))
    }

    /// Gives a box of sections the same flow a page has, for a section that holds sections of its own.
    static func flow(_ box: UnsafeMutablePointer<GtkWidget>) {
        tailscode_columns_attach(box, minimum, maximum, most, gap)
    }

    /// Makes a section stand across every column, for a row of cards or a table that wants the width.
    static func span(_ group: UnsafeMutablePointer<GtkWidget>) {
        tailscode_columns_place(group, 1)
    }

    /// Keeps a section under the one before it, as the second half of the same thought.
    static func follow(_ group: UnsafeMutablePointer<GtkWidget>) {
        tailscode_columns_place(group, 2)
    }
}
