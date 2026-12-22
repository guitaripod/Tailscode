import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The Colosseum as Settings shows it: Core's own list of what there is to choose, the same rows the
/// phone and the Mac show. A choice is stored at once and put on an open world at once.
enum SettingsColosseum {
    /// More choices than this fold into a list, where a strip of buttons would leave no room for words.
    private static let longestStrip = 4

    nonisolated(unsafe) private static var heading: Gtk.WeakWidget?
    nonisolated(unsafe) private static var first: Gtk.WeakWidget?

    @discardableResult
    static func add(to page: UnsafeMutablePointer<GtkWidget>) -> [UnsafeMutablePointer<GtkWidget>] {
        let group = SettingsRows.group(
            "Colosseum", on: page,
            description: Localized.text("Every agent at war with the others, each blow the work it is doing. Kept on this machine."))
        let style = Preferences.colosseumStyle
        let rows = ColosseumSetting.allCases.map { row(for: $0, in: style) }
        for row in rows { SettingsRows.add(row, to: group) }
        heading = Gtk.WeakWidget(group)
        first = rows.first.map { Gtk.WeakWidget($0) }
        return rows
    }

    private static func row(for setting: ColosseumSetting, in style: ColosseumStyle) -> UnsafeMutablePointer<GtkWidget> {
        let options = setting.choices, chosen = setting.chosen(in: style)
        let choose: @Sendable (Int) -> Void = { index in Gtk.onMain { choose(index, of: setting) } }
        if options.isEmpty {
            return SettingsRows.switchRow(title: setting.title, subtitle: setting.note, value: chosen == 1) { choose($0 ? 1 : 0) }
        }
        let make = options.count > longestStrip ? SettingsRows.comboRow : SettingsRows.segmentedRow
        return make(setting.title, setting.note, options, chosen, choose)
    }

    static func choose(_ index: Int, of setting: ColosseumSetting) {
        let was = Preferences.colosseumStyle, style = setting.choosing(index, in: was)
        guard style != was else { return }
        Preferences.setColosseumStyle(style)
        ColosseumDoor.shared?.restyle()
    }

    /// Brings the group to the top of the page once Settings is up, and gives its first row the focus.
    static func reveal() {
        Gtk.after(250) {
            Gtk.onMain {
                if let group = heading?.widget { scroll(to: group) }
                if let row = first?.widget { gtk_widget_grab_focus(row) }
            }
        }
    }

    /// Moves the page's scrolled window so the group's title is at its top edge.
    private static func scroll(to group: UnsafeMutablePointer<GtkWidget>) {
        guard let window = gtk_widget_get_ancestor(group, gtk_scrolled_window_get_type()),
            let viewport = gtk_scrolled_window_get_child(op(window)), let content = gtk_viewport_get_child(op(viewport)),
            let adjustment = gtk_scrolled_window_get_vadjustment(op(window))
        else { return }
        var x = 0.0
        var y = 0.0
        guard gtk_widget_translate_coordinates(group, content, 0, 0, &x, &y) != 0 else { return }
        gtk_adjustment_set_value(adjustment, max(0, y - 12))
    }
}
