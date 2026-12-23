import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension PreviewPane {
    func buildAsk() -> UnsafeMutablePointer<GtkWidget> {
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_hexpand(scroller, 1)
        gtk_widget_set_vexpand(scroller, 1)
        gtk_widget_set_valign(askBox, GTK_ALIGN_CENTER)
        gtk_widget_set_halign(askBox, GTK_ALIGN_CENTER)
        gtk_widget_set_size_request(askBox, 460, -1)
        Gtk.margins(askBox, 24)

        let hero = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 20)
        gtk_widget_set_halign(hero, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(hero), welcomeDevice())
        let copy = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_widget_set_valign(copy, GTK_ALIGN_CENTER)
        gtk_widget_set_hexpand(copy, 1)
        let heading = Gtk.label(Localized.text("Preview"), css: "preview-welcome-title", selectable: false)
        let alpha = BetaBadge(feature: .device) { [weak self] in
            guard let self else { return [] }
            return [self.slot.state.line, self.slot.target?.address ?? "No Mac"]
        }
        let badgeRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_halign(badgeRow, GTK_ALIGN_START)
        gtk_box_append(ptr(badgeRow), alpha.widget)
        let subtitle = Gtk.label(
            Localized.text("The Mac's apps, and its iPhone Duo, on this screen."),
            css: "preview-welcome-sub", wrap: true, selectable: false)
        Self.capWidth(subtitle, 30)
        let note = Gtk.label(
            Localized.text("Real touch, real buttons. Over Tailscale."),
            css: "preview-welcome-note", wrap: true, selectable: false)
        Self.capWidth(note, 32)
        for child in [heading, badgeRow, subtitle, note] { gtk_box_append(ptr(copy), child) }
        gtk_box_append(ptr(hero), copy)

        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.addClass(card, "preview-welcome-card")
        let macLabel = Gtk.label(Localized.text("The Mac"), css: "preview-field-label", selectable: false)
        gtk_entry_set_placeholder_text(ptr(hostEntry), Localized.text("Mac address or Tailscale name"))
        gtk_entry_set_placeholder_text(ptr(folderEntry), Localized.text("Folder of an app on the Mac"))
        gtk_entry_set_visibility(ptr(passwordEntry), 0)
        gtk_entry_set_placeholder_text(ptr(passwordEntry), Localized.text("Password"))
        gtk_entry_set_icon_from_icon_name(ptr(hostEntry), GTK_ENTRY_ICON_PRIMARY, "network-wireless-symbolic")
        gtk_entry_set_icon_from_icon_name(ptr(folderEntry), GTK_ENTRY_ICON_PRIMARY, "folder-symbolic")
        gtk_entry_set_icon_from_icon_name(ptr(passwordEntry), GTK_ENTRY_ICON_PRIMARY, "changes-prevent-symbolic")
        (fixedHost == nil ? hostEntry : folderEntry).wears("composer.write")
        for field in [hostEntry, folderEntry, passwordEntry] {
            Gtk.addClass(field, "preview-entry")
            gtk_widget_set_hexpand(field, 1)
            Gtk.connect(UnsafeMutableRawPointer(field), "activate") { [weak self] in
                self?.submit()
            }
        }
        gtk_widget_set_visible(passwordEntry, 0)
        gtk_widget_set_visible(reasonLabel, 0)
        Self.capWidth(reasonLabel, 40)
        if let fixedHost {
            gtk_label_set_text(op(hostLabel), PreviewAccessStore.access(host: fixedHost)?.label ?? fixedHost)
            gtk_widget_set_visible(hostEntry, 0)
        } else {
            gtk_widget_set_visible(hostLabel, 0)
            let known = PreviewAccessStore.all()
            if known.count == 1, let only = known.first { gtk_editable_set_text(op(hostEntry), only.host) }
        }
        let folderLabel = Gtk.label(
            Localized.text("App folder (only for an app preview)"), css: "preview-field-label", selectable: false)
        for child in [macLabel, hostLabel, hostEntry, folderLabel, folderEntry, passwordEntry, reasonLabel] {
            gtk_box_append(ptr(card), child)
        }

        let buttons = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(
            ptr(buttons),
            actionButton(
                Localized.text("Open the iPhone Duo"), icon: "phone-symbolic", primary: true
            ) { [weak self] in self?.useDevice() })
        gtk_box_append(
            ptr(buttons),
            actionButton(
                Localized.text("Preview an app"), icon: "media-playback-start-symbolic", primary: false
            ) { [weak self] in self?.submit() })

        let features = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        gtk_widget_set_halign(features, GTK_ALIGN_CENTER)
        for (icon, word) in [
            ("go-home-symbolic", "Home"), ("view-grid-symbolic", "Switcher"),
            ("audio-volume-high-symbolic", "Volume"), ("object-rotate-left-symbolic", "Turn"),
            ("zoom-fit-best-symbolic", "Fold"),
        ] {
            gtk_box_append(ptr(features), welcomeFeature(icon, Localized.text(word)))
        }

        let hint = Gtk.label(
            Localized.text("Enter opens the Duo. The folder is only for an app preview."),
            css: "dim", wrap: true, selectable: false)
        Self.capWidth(hint, 44)
        for child in [hero, card, buttons, features, hint] { gtk_box_append(ptr(askBox), child) }
        gtk_scrolled_window_set_child(op(scroller), askBox)
        return scroller
    }

    /// The small Duo drawn beside the welcome words: a dark frame, a lit screen, a crease.
    func welcomeDevice() -> UnsafeMutablePointer<GtkWidget> {
        let frame = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(frame, "preview-welcome-device")
        gtk_widget_set_size_request(frame, 176, 136)
        let overlay = gtk_overlay_new()!
        let screen = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(screen, "preview-welcome-screen")
        gtk_widget_set_hexpand(screen, 1)
        gtk_widget_set_vexpand(screen, 1)
        let time = Gtk.label("9:41", css: "preview-welcome-time", selectable: false)
        gtk_widget_set_halign(time, GTK_ALIGN_END)
        gtk_widget_set_valign(time, GTK_ALIGN_START)
        Gtk.margins(time, top: 8, bottom: 0, leading: 0, trailing: 10)
        gtk_box_append(ptr(screen), time)
        let name = Gtk.label("iPhone Duo", css: "preview-welcome-device-name", selectable: false)
        gtk_widget_set_valign(name, GTK_ALIGN_CENTER)
        gtk_widget_set_halign(name, GTK_ALIGN_CENTER)
        gtk_widget_set_vexpand(name, 1)
        gtk_box_append(ptr(screen), name)
        let dots = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_widget_set_halign(dots, GTK_ALIGN_CENTER)
        Gtk.margins(dots, top: 0, bottom: 10)
        for _ in 0..<3 {
            let dot = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            Gtk.addClass(dot, "preview-welcome-dot")
            gtk_widget_set_size_request(dot, 12, 12)
            gtk_box_append(ptr(dots), dot)
        }
        gtk_box_append(ptr(screen), dots)
        let crease = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(crease, "preview-welcome-crease")
        gtk_widget_set_size_request(crease, 1, -1)
        gtk_widget_set_halign(crease, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(crease, GTK_ALIGN_FILL)
        gtk_overlay_set_child(op(overlay), screen)
        gtk_overlay_add_overlay(op(overlay), crease)
        gtk_box_append(ptr(frame), overlay)
        return frame
    }

    func welcomeFeature(
        _ icon: String, _ word: String
    ) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        gtk_widget_set_valign(row, GTK_ALIGN_CENTER)
        if let image = gtk_image_new_from_icon_name(icon) {
            Gtk.addClass(image, "preview-feature-icon")
            gtk_box_append(ptr(row), image)
        }
        let label = Gtk.label(word, css: "preview-feature-word", selectable: false)
        gtk_box_append(ptr(row), label)
        return row
    }

    func actionButton(
        _ title: String, icon: String, primary: Bool, action: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, primary ? "preview-primary" : "preview-secondary")
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 7)
        gtk_widget_set_halign(row, GTK_ALIGN_CENTER)
        if let image = gtk_image_new_from_icon_name(icon) {
            Gtk.addClass(image, "preview-action-icon")
            gtk_box_append(ptr(row), image)
        }
        let label = Gtk.label(title, css: "preview-action-label", selectable: false)
        gtk_box_append(ptr(row), label)
        gtk_button_set_child(UnsafeMutableRawPointer(button).assumingMemoryBound(to: GtkButton.self), row)
        tailscode_set_accessible_label(button, title)
        Tip.set(button, title)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { Gtk.onMain(action) }
        return button
    }

}
