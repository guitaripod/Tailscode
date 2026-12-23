import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The quick ask's shell: the same server-held terminal the window's pane shows, raised over the
/// list from the foot of the card. It is built the first time it is asked for, keeps a desk of its
/// own on the server so the window's pane and this one never fight over the shell's size, and lets
/// go of its connection when it goes back down — the shell keeps running for the next raise.
///
/// GTK's revealer does the slide and the clipping together: the pane is laid out at the height it
/// will have, and the revealer lifts it out of the card's foot without reflowing the shell. A desk
/// that reduces motion gets the drawer at once instead.
final class QuickAskTerminalDrawer: @unchecked Sendable {
    let revealer: UnsafeMutablePointer<GtkWidget>
    private let host: UnsafeMutablePointer<GtkWidget>
    private var pane: TerminalPane?
    private var shownProfileID: String?
    private(set) var isUp = false
    private var lowered = 0
    var onClose: (@Sendable () -> Void)?

    init() {
        revealer = gtk_revealer_new()!
        gtk_revealer_set_transition_type(op(revealer), GTK_REVEALER_TRANSITION_TYPE_SLIDE_UP)
        gtk_revealer_set_transition_duration(op(revealer), 160)
        gtk_revealer_set_reveal_child(op(revealer), 0)
        gtk_widget_set_halign(revealer, GTK_ALIGN_FILL)
        gtk_widget_set_valign(revealer, GTK_ALIGN_END)
        gtk_widget_set_visible(revealer, 0)
        host = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(host, "qa-term")
        gtk_revealer_set_child(op(revealer), host)
    }

    /// How tall the shell stands, before it is lifted into view.
    func fit(height: Int32) {
        gtk_widget_set_size_request(host, -1, max(1, height))
    }

    /// Makes the pane the first time the drawer is asked for, so a summon that never opens the
    /// shell pays nothing for the terminal view or its engine.
    func prepare() {
        guard pane == nil else { return }
        let pane = TerminalPane(client: "linux ask")
        self.pane = pane
        let overlay = gtk_overlay_new()!
        gtk_overlay_set_child(op(overlay), pane.widget)
        gtk_widget_set_hexpand(pane.widget, 1)
        gtk_widget_set_vexpand(pane.widget, 1)
        let drawer = self
        let close = Gtk.button("✕", css: ["flat", "qa-term-close"]) {
            Gtk.onMain { drawer.onClose?() }
        }
        Tip.set(close, QuickAskTerminal.close)
        close.wears("pane.terminal")
        overlay.isKeySurface()
        gtk_widget_set_halign(close, GTK_ALIGN_END)
        gtk_widget_set_valign(close, GTK_ALIGN_START)
        Gtk.margins(close, top: 4, trailing: 8)
        gtk_overlay_add_overlay(op(overlay), close)
        gtk_box_append(ptr(host), overlay)
        pane.setCaptionTrailing(30)
    }

    func raise() {
        prepare()
        guard !isUp else { return }
        isUp = true
        lowered += 1
        gtk_revealer_set_transition_duration(
            op(revealer), RepeatingMotion.allowed ? 160 : 0)
        gtk_widget_set_visible(revealer, 1)
        gtk_revealer_set_reveal_child(op(revealer), 1)
    }

    /// Puts the drawer away at once, for the card going with it.
    func lowerNow() {
        isUp = false
        lowered += 1
        gtk_revealer_set_transition_duration(op(revealer), 0)
        gtk_revealer_set_reveal_child(op(revealer), 0)
        gtk_widget_set_visible(revealer, 0)
        suspend()
    }

    /// Lets the slide finish, then lets go of the shell unless the drawer was raised again.
    func lower() {
        guard isUp else { return }
        isUp = false
        lowered += 1
        let token = lowered
        gtk_revealer_set_transition_duration(
            op(revealer), RepeatingMotion.allowed ? 160 : 0)
        gtk_revealer_set_reveal_child(op(revealer), 0)
        let after = RepeatingMotion.allowed ? 190 : 0
        let drawer = self
        Gtk.after(UInt32(after)) {
            Gtk.onMain {
                guard drawer.lowered == token, !drawer.isUp else { return }
                gtk_widget_set_visible(drawer.revealer, 0)
                drawer.suspend()
            }
        }
    }

    func show(profileID: String, server: String, backend: any CodingAgentBackend) {
        prepare()
        guard shownProfileID != profileID else { return }
        if shownProfileID != nil { pane?.suspend() }
        shownProfileID = profileID
        pane?.show(
            profileID: profileID, server: server, backend: backend, directory: nil, sessionID: nil)
    }

    func applyLook(palette: Palette, scale: Double) {
        pane?.applyPalette(palette)
        pane?.setFontScale(scale)
    }

    func suspend() {
        pane?.suspend()
        shownProfileID = nil
    }

    func takeFocus() {
        pane?.takeFocus()
    }

    func ownsFocus(in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        pane?.ownsFocus(in: window) == true
    }

    var diagnostics: String {
        let up = gtk_revealer_get_reveal_child(op(revealer)) != 0
        let height = gtk_widget_get_height(host)
        return "terminal=\(isUp) reveal=\(up) height=\(height) pane=\(pane != nil)"
    }

    /// The drawer's own height, for a check that has no eyes.
    var height: Int32 { gtk_widget_get_height(host) }
}
