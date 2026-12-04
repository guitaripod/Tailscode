import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A model's levels as one row of words, coldest first, the held one lit in its own heat and the
/// server's choice last. One press picks a level, so the ladder is the control and the reading at
/// once: the party's bar and the inspector beside the full list draw the same one.
enum PartyLadder {
    /// - Parameter wraps: whether the rungs may take a second line, for a column too narrow to
    ///   hold six words side by side.
    static func make(
        _ rungs: [EffortRung], on held: String?, wraps: Bool = false,
        pick: @escaping @Sendable (String?) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let ladder: UnsafeMutablePointer<GtkWidget>
        if wraps {
            ladder = gtk_flow_box_new()!
            gtk_flow_box_set_selection_mode(op(ladder), GTK_SELECTION_NONE)
            gtk_flow_box_set_homogeneous(op(ladder), 0)
            gtk_flow_box_set_max_children_per_line(op(ladder), 8)
            gtk_flow_box_set_min_children_per_line(op(ladder), 2)
            gtk_flow_box_set_column_spacing(op(ladder), 0)
            gtk_flow_box_set_row_spacing(op(ladder), 0)
            gtk_widget_set_halign(ladder, GTK_ALIGN_START)
        } else {
            ladder = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        }
        Gtk.addClass(ladder, "party-ladder")
        for rung in rungs {
            let button = gtk_button_new()!
            Gtk.addClass(button, "party-rung")
            let on = rung.id == held
            if on {
                Gtk.addClass(button, "party-rung-on")
                if let level = rung.level, let tint = ModelTint.effortClass(level) {
                    Gtk.addClass(button, tint)
                }
            }
            let name = rung.isServer ? Localized.text("auto") : rung.title
            gtk_button_set_child(
                ptr(button), Gtk.word(name, css: "party-rung-word"))
            Tip.set(button, rung.isServer ? rung.title + ": " + rung.caption : rung.caption)
            tailscode_set_accessible_label(
                button, rung.title + (on ? ", " + Localized.text("selected") : ""))
            let level = rung.level
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { Gtk.onMain { pick(level) } }
            if wraps {
                gtk_flow_box_append(op(ladder), button)
                if let cell = gtk_widget_get_parent(button) { gtk_widget_set_focusable(cell, 0) }
            } else {
                gtk_box_append(ptr(ladder), button)
            }
        }
        return ladder
    }
}
