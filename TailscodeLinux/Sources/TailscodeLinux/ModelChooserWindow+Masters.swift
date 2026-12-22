import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The strips of chips above the list, and the Masters that stand over them.
extension ModelChooserWindow {
    /// A row of chips that wraps onto a second line rather than holding the window open: a fleet
    /// whose doors carry their brands' full names is wider than any window the chooser asks for,
    /// and a strip that cannot wrap made that width the window's minimum.
    static func chipStrip() -> UnsafeMutablePointer<GtkWidget> {
        let flow = gtk_flow_box_new()!
        gtk_flow_box_set_selection_mode(op(flow), GTK_SELECTION_NONE)
        gtk_flow_box_set_homogeneous(op(flow), 0)
        gtk_flow_box_set_max_children_per_line(op(flow), 64)
        gtk_flow_box_set_column_spacing(op(flow), 0)
        gtk_flow_box_set_row_spacing(op(flow), 0)
        gtk_widget_set_halign(flow, GTK_ALIGN_START)
        Gtk.addClass(flow, "model-chip-strip")
        return flow
    }

    /// The chip, not the cell the flow wraps it in, is what takes a press and the keyboard.
    static func appendChip(
        _ chip: UnsafeMutablePointer<GtkWidget>, to strip: UnsafeMutablePointer<GtkWidget>
    ) {
        gtk_flow_box_append(op(strip), chip)
        if let cell = gtk_widget_get_parent(chip) { gtk_widget_set_focusable(cell, 0) }
    }

    /// Masters above the models: picking one starts a new task with it rather than changing the
    /// model this chat answers with. From a chat with words in it, the note under them says that
    /// the conversation goes along as a brief and the chat stays as it is.
    func layMasters() {
        guard let column = gtk_widget_get_parent(strip) else { return }
        if let stale = masterSection { gtk_box_remove(ptr(column), stale) }
        masterSection = nil
        guard order.onMaster != nil, !order.masters.isEmpty else { return }
        let section = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        let heading = Gtk.label(MasterWords.mastersSection, css: "menu-heading", selectable: false)
        gtk_label_set_xalign(op(heading), 0)
        Gtk.margins(heading, leading: 4)
        gtk_box_append(ptr(section), heading)
        let flow = Self.chipStrip()
        for row in order.masters { Self.appendChip(masterChip(row), to: flow) }
        gtk_box_append(ptr(section), flow)
        if let note = order.note {
            let line = Gtk.label(note, css: "master-handover", wrap: true, selectable: false)
            gtk_label_set_xalign(op(line), 0)
            gtk_box_append(ptr(section), line)
        }
        Gtk.margins(section, bottom: 4)
        gtk_box_prepend(ptr(column), section)
        masterSection = section
    }

    private func masterChip(_ row: MasterRow) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "model-scope")
        let content = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(content), MasterMarks.mark(row.master))
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        let name = Gtk.label(row.master.name, css: "row-title", selectable: false)
        gtk_label_set_xalign(op(name), 0)
        gtk_box_append(ptr(words), name)
        let detail = Gtk.label(MasterWords.chooserDetail(row.machine), css: "row-detail", selectable: false)
        gtk_label_set_xalign(op(detail), 0)
        gtk_box_append(ptr(words), detail)
        gtk_box_append(ptr(content), words)
        gtk_button_set_child(ptr(button), content)
        Tip.set(button, row.master.purpose)
        tailscode_set_accessible_label(
            button, [row.master.name, MasterWords.chooserDetail(row.machine)].joined(separator: ", "))
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, let onMaster = self.order.onMaster else { return }
                self.close()
                onMaster(row)
            }
        }
        return button
    }
}
