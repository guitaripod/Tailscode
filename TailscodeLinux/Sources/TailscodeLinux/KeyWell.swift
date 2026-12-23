import CAdw
import CGtkShim
import TailscodeCore

/// The place in a window where a new key is pressed. While it has the keyboard every key is its own
/// before anything else reads it. Tab takes the keyboard on from it, as from any other control, and
/// from there the window is worked by keys like every window.
enum KeyWell {
    /// Builds it and hands it the keyboard once `window` is up. `hears` answers whether it kept a key.
    static func build(
        in window: UnsafeMutablePointer<GtkWidget>, hears: @escaping @Sendable (UInt32, UInt32) -> Bool
    ) -> UnsafeMutablePointer<GtkWidget> {
        let well = tailscode_key_well_new(8)!
        gtk_widget_add_css_class(well, "key-capture")
        gtk_widget_set_hexpand(well, 1)
        gtk_widget_set_vexpand(well, 0)
        gtk_widget_set_valign(well, GTK_ALIGN_START)
        gtk_widget_set_margin_top(well, 6)
        let hold = Gtk.WeakWidget(well)
        let hasTheKeyboard: @Sendable () -> Bool = { hold.widget.map { tailscode_key_is_on($0) != 0 } ?? false }
        let enter: @Sendable () -> Void = { _ = hold.widget.map { gtk_widget_grab_focus($0) } }
        Gtk.onPrimaryRelease(well, enter)
        KeyLayer.shared.spare(window, while: hasTheKeyboard)
        Gtk.onKey(window) { keyval, state in hasTheKeyboard() && hears(keyval, state) }
        Gtk.onMain(enter)
        return well
    }
}
