import CAdw
import CGtkShim
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// General: what this copy is and how to keep it current. The machines it talks to have a page
/// of their own, Servers, right below.
enum SettingsGeneralPage {
    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        if DemoMode.isActive { addDemo(page, context) }
        addAbout(page, context)
    }

    private static func addDemo(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        let demo = SettingsRows.group(Localized.text("Demo"), on: page)
        let windowHold = context.window
        let onServersChanged = context.onServersChanged
        SettingsRows.add(
            SettingsRows.buttonRow(Localized.text("Leave the demo world")) {
                DemoMode.leave()
                Task {
                    await ServerDirectory.shared.reload()
                    Gtk.onMain {
                        onServersChanged()
                        if let held = windowHold.widget {
                            gtk_window_close(ptr(held))
                        }
                    }
                }
            }, to: demo)
    }

    private static func addAbout(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        let about = SettingsRows.group(Localized.text("About"), on: page)
        SettingsRows.add(
            SettingsRows.infoRow(Localized.text("Version"), value: TailscodeVersion.current),
            to: about)
        let onOpenUpdates = context.onOpenUpdates
        SettingsRows.add(
            SettingsRows.buttonRow(
                Localized.text("Update Center"),
                subtitle: Localized.text(
                    "This app and every server it talks to: what each runs and what it could run"),
                label: Localized.text("Open")
            ) { onOpenUpdates() }, to: about)
    }
}

extension SettingsRows {
    /// A sentence in a group where there is nothing to press and nothing to read off.
    static func noteRow(_ text: String) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_title(ptr(row), text)
        gtk_widget_add_css_class(row, "dim-label")
        gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 0)
        return row
    }
}
