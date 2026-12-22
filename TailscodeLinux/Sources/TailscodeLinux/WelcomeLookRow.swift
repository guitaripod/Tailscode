import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// What the welcome says about how the app looks: the two themes that are places as previews a
/// press apart, why these two in a sentence, and that every other theme is in Settings.
enum WelcomeLookRow {
    /// Called when the row changed what the app wears, so the window repaints with it.
    nonisolated(unsafe) static var onChanged: (@Sendable () -> Void)?

    static func welcomeLookRow() -> UnsafeMutablePointer<GtkWidget> {
        let look = ThemeSelection.welcomeLook
        let column = Gtk.groupBox(GTK_ORIENTATION_VERTICAL, spacing: 8, spoken: look.title)
        Gtk.margins(column, top: 10)
        let cards = ThemePreviewCards(
            width: 184, selected: look.choices.first(where: \.isChosen)?.id ?? "")
        cards.onPick = { theme in
            Gtk.onMain {
                guard ThemeSelection.themeID != theme.id else { return }
                Preferences.setTheme(theme)
                MatrixTheme.install()
                onChanged?()
            }
        }
        SettingsRows.keep(cards, alive: column)
        gtk_widget_set_halign(cards.widget, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(column), cards.widget)
        let caption = Gtk.label(look.caption, css: "dim", wrap: true, selectable: false)
        gtk_label_set_justify(op(caption), GTK_JUSTIFY_CENTER)
        gtk_label_set_max_width_chars(op(caption), 64)
        gtk_label_set_xalign(op(caption), 0.5)
        gtk_box_append(ptr(column), caption)
        return column
    }
}
