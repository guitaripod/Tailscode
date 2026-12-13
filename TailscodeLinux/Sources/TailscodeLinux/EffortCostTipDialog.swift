import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The one-time word that a level just chosen costs clearly more, as a small window over the one
/// holding the control: OK keeps it for a later run, "Don't show again" ends it for good.
enum EffortCostTipDialog {
    static func offer(
        model: String?, from old: String?, to new: String?,
        parent: UnsafeMutablePointer<GtkWidget>?
    ) {
        guard let notice = EffortCostTip.notice(model: model, from: old, to: new) else { return }
        let (window, content) = Dialogs.window(title: notice.title, parent: parent)
        gtk_box_append(
            ptr(content), Gtk.label(notice.message, css: "agent-text", wrap: true, selectable: false))
        let windowBits = UInt(bitPattern: window)
        let close: @Sendable () -> Void = {
            guard let raw = UnsafeMutableRawPointer(bitPattern: windowBits) else { return }
            gtk_window_destroy(ptr(raw))
        }
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_halign(row, GTK_ALIGN_END)
        gtk_box_append(
            ptr(row),
            Gtk.button(EffortCostTip.Notice.silence) {
                EffortCostTip.silence()
                SettingsFile.capture()
                close()
            })
        let keep = Gtk.button(EffortCostTip.Notice.keep, css: ["suggested-action"]) { close() }
        gtk_box_append(ptr(row), keep)
        gtk_box_append(ptr(content), row)
        gtk_window_present(ptr(window))
        gtk_widget_grab_focus(keep)
    }
}
