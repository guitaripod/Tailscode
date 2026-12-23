import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// What the next key can be, at the window's foot, for a hand that pressed the first key of a
/// sequence and stopped. One that goes on never sees it.
final class KeyContinuationCard: @unchecked Sendable {
    let widget = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)

    private var token: UInt = 0
    private(set) var isUp = false

    init() {
        Gtk.addClass(widget, "key-card")
        gtk_widget_set_halign(widget, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(widget, GTK_ALIGN_END)
        gtk_widget_set_can_target(widget, 0)
        gtk_widget_set_can_focus(widget, 0)
        gtk_widget_set_visible(widget, 0)
        Gtk.margins(widget, top: 0, bottom: 24, leading: 16, trailing: 16)
    }

    /// Follows a sequence: a first key brings the card up after a moment, and anything that ends the
    /// sequence takes it away at once.
    func follow(_ pending: [KeyChord], continuations: @escaping @Sendable () -> [KeyContinuation]) {
        token &+= 1
        guard !pending.isEmpty else { return leave() }
        let mine = token
        Gtk.after(UInt32(KeyPace.continuations * 1000)) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.token == mine else { return }
                self.show(pending, continuations())
            }
        }
    }

    private func leave() {
        guard isUp else { return }
        isUp = false
        gtk_widget_set_visible(widget, 0)
        Gtk.removeChildren(of: widget)
        KeyLayer.shared.refresh()
    }

    private func show(_ pending: [KeyChord], _ next: [KeyContinuation]) {
        guard !next.isEmpty else { return leave() }
        Gtk.removeChildren(of: widget)
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        for chord in pending { gtk_box_append(ptr(head), Keycaps.chord(chord)) }
        gtk_box_append(ptr(head), Gtk.label(Localized.text("then"), css: "key-card-note", selectable: false))
        gtk_box_append(ptr(widget), head)
        gtk_box_append(ptr(widget), columns(of: next))
        gtk_widget_set_visible(widget, 1)
        isUp = true
        KeyLayer.shared.refresh()
    }

    private func columns(of next: [KeyContinuation]) -> UnsafeMutablePointer<GtkWidget> {
        let apart: Int32 = 28
        let inside: Int32 = 10
        let lines = next.map(line)
        let room = (gtk_widget_get_parent(widget).map { gtk_widget_get_width($0) } ?? 0) - 72
        let widths = lines.map {
            KeyCardGrid.Line(
                keys: Double(ChatPane.naturalWidth($0.keys)), title: Double(ChatPane.naturalWidth($0.title)))
        }
        let grid = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: apart)
        for members in KeyCardGrid.columns(widths, in: Double(room), apart: Double(apart), inside: Double(inside)) {
            let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 3)
            let caps = gtk_size_group_new(GTK_SIZE_GROUP_HORIZONTAL)!
            for line in lines[members] {
                let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: inside)
                gtk_size_group_add_widget(caps, line.keys)
                gtk_box_append(ptr(row), line.keys)
                gtk_box_append(ptr(row), line.title)
                gtk_box_append(ptr(column), row)
            }
            g_object_unref(UnsafeMutableRawPointer(caps))
            gtk_box_append(ptr(grid), column)
        }
        return grid
    }

    private func line(
        _ item: KeyContinuation
    ) -> (keys: UnsafeMutablePointer<GtkWidget>, title: UnsafeMutablePointer<GtkWidget>) {
        let keys = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        for chord in item.chords.prefix(2) { gtk_box_append(ptr(keys), Keycaps.chord(chord)) }
        gtk_widget_set_halign(keys, GTK_ALIGN_END)
        let title = Gtk.label(item.title, css: "key-card-title", selectable: false)
        gtk_label_set_max_width_chars(op(title), 60)
        return (keys, title)
    }
}
