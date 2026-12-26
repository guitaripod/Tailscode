import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The welcome's table of avatars: a row for the app's own cast and one for every pack, a column for every level of
/// power, and in each place one of the set alive at that level, as it burns beside a chat. A press puts the set on, and
/// the check follows what is worn wherever it was chosen, because the welcome stands under an open Settings window. In a
/// pane too narrow for both, a row's avatars fold under its name.
final class WelcomeAvatarTable: @unchecked Sendable {
    private struct Row {
        let pack: AvatarPack?
        let title: String
        let button: UnsafeMutablePointer<GtkWidget>
        let check: UnsafeMutablePointer<GtkWidget>
    }

    private static let side = 62.0
    /// How wide the names are, and each level's column.
    private static let names: Int32 = 238, column: Int32 = 94

    let widget: UnsafeMutablePointer<GtkWidget>
    private var rows: [Row] = []
    private var observer: NSObjectProtocol?

    /// Nothing is sold here, so every set goes on at a press.
    private static var table: WelcomeAvatars { .reading { _ in true } }

    /// The table as a widget that keeps it.
    static func welcomeAvatarTable() -> UnsafeMutablePointer<GtkWidget> {
        let table = WelcomeAvatarTable()
        SettingsRows.keep(table, alive: table.widget)
        return table.widget
    }

    init() {
        let table = Self.table
        widget = Gtk.groupBox(GTK_ORIENTATION_VERTICAL, spacing: 8, spoken: table.title)
        Gtk.margins(widget, top: 14)
        gtk_box_append(ptr(widget), Self.head(table))
        for option in table.options {
            let row = Self.row(option)
            Gtk.connect(UnsafeMutableRawPointer(row.button), "clicked") {
                Gtk.onMain {
                    guard MarkLooks.current.pack != option.pack else { return }
                    MarkLookStore.update { $0.pack = option.pack }
                }
            }
            rows.append(row)
            gtk_box_append(ptr(widget), row.button)
        }
        let caption = Gtk.label(table.caption, css: "dim", wrap: true, selectable: false)
        gtk_label_set_justify(op(caption), GTK_JUSTIFY_CENTER)
        gtk_label_set_max_width_chars(op(caption), 58)
        gtk_label_set_xalign(op(caption), 0.5)
        gtk_box_append(ptr(widget), caption)
        refresh()
        observer = NotificationCenter.default.addObserver(forName: MarkLookStore.didChange, object: nil, queue: nil) { [weak self] _ in
            Gtk.onMain { [weak self] in self?.refresh() }
        }
    }

    deinit { observer.map(NotificationCenter.default.removeObserver) }

    /// What the table is, over the names, and what each level is called, in its own light over its column.
    private static func head(_ table: WelcomeAvatars) -> UnsafeMutablePointer<GtkWidget> {
        let title = Gtk.label(table.title, css: "welcome-set-title", selectable: false)
        gtk_label_set_xalign(op(title), 0)
        let isDark = MatrixTheme.palette.isDark
        let head = across(
            title,
            table.levels.map { level in
                let name = Gtk.label(level.title, css: "welcome-set-level", selectable: false)
                gtk_label_set_xalign(op(name), 0.5)
                let glow = PowerStyle.standard.tint(level.tier, dark: isDark), ink = Contrast.hex(red: glow.red, green: glow.green, blue: glow.blue)
                gtk_label_set_markup(op(name), "<span foreground=\"\(ink)\">\(BrainUI.escape(level.title))</span>")
                return name
            })
        Gtk.margins(head, leading: 16, trailing: 16)
        return head
    }

    /// The names' column beside the five levels', each as wide in every row as in the one above it.
    private static func across(
        _ names: UnsafeMutablePointer<GtkWidget>, _ levels: [UnsafeMutablePointer<GtkWidget>]
    ) -> UnsafeMutablePointer<GtkWidget> {
        gtk_widget_set_size_request(names, Self.names, -1)
        gtk_widget_set_valign(names, GTK_ALIGN_CENTER)
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_valign(line, GTK_ALIGN_CENTER)
        for level in levels {
            let place = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            gtk_widget_set_size_request(place, column, -1)
            gtk_widget_set_halign(level, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(place), level)
            gtk_box_append(ptr(line), place)
        }
        return Gtk.wrapRow([names, line], spacing: 0)
    }

    private static func row(_ option: WelcomeAvatars.Option) -> Row {
        let check = Gtk.label("", css: "welcome-set-check", selectable: false)
        tailscode_set_accessible_hidden(check, 1)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_valign(words, GTK_ALIGN_CENTER)
        for label in [
            Gtk.label(option.title, css: "welcome-set-name", selectable: false),
            Gtk.label(option.line, css: "welcome-set-line", wrap: true, selectable: false),
        ] {
            gtk_label_set_xalign(op(label), 0)
            gtk_label_set_max_width_chars(op(label), 24)
            gtk_box_append(ptr(words), label)
        }
        let names = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        for part in [check, words] { gtk_box_append(ptr(names), part) }
        let faces = option.stands.map { stand in
            let face = AgentsFace.held(size: .shown(side), power: AvatarBoard.power)
            face.show(
                .showing(stand.avatar, at: stand.tier), icon: nil, settled: false, seed: stand.avatar.rawValue, finishedAt: nil)
            return face.widget
        }
        let button = gtk_button_new()!
        Gtk.addClass(button, "welcome-set")
        gtk_button_set_child(ptr(button), across(names, faces))
        tailscode_set_accessible_label(button, option.spoken)
        return Row(pack: option.pack, title: option.title, button: button, check: check)
    }

    private func refresh() {
        let worn = MarkLooks.current.pack
        for row in rows {
            let isWorn = row.pack == worn
            gtk_label_set_text(op(row.check), isWorn ? "●" : "○")
            tailscode_set_accessible_pressed(row.button, isWorn ? 1 : 0)
            if isWorn { Gtk.addClass(row.button, "welcome-set-on") } else { Gtk.removeClass(row.button, "welcome-set-on") }
        }
    }
}
