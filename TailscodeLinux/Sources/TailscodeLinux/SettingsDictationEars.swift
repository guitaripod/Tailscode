import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Ears, from the settings row: the engine on this machine, or a transcription server on the
/// person's tailnet. The row's button says which one is chosen; the popover proves a server with a
/// spoken clip before it is used, and never takes the device away without a press.
final class SettingsDictationEars: @unchecked Sendable {
    static func row(onSaved: @escaping @Sendable (DictationServer?) -> Void) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_title(ptr(row), DictationEarsWords.title)
        adw_action_row_set_subtitle(
            ptr(row), DictationEarsWords.footer(device: Localized.text("computer")))
        let button = Gtk.button(DictationEarsWords.value(DictationPreferences.server), css: ["flat"]) {}
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        adw_action_row_add_suffix(ptr(row), button)
        let popover = DictationEarsPopover(button: button) { server in
            onSaved(server)
        }
        gtk_widget_set_parent(popover.popover, button)
        gtk_popover_set_position(ptr(popover.popover), GTK_POS_TOP)
        let held = Gtk.WeakWidget(popover.popover)
        Gtk.connect(UnsafeMutableRawPointer(button), "destroy") {
            if let popover = held.widget { gtk_widget_unparent(popover) }
        }
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") {
            Gtk.onMain { [popover] in popover.present() }
        }
        SettingsRows.keep(popover, alive: row)
        return row
    }
}

/// The popover a person proves a server in: address, Test, Use this server, Use this device.
final class DictationEarsPopover: @unchecked Sendable {
    let popover = gtk_popover_new()!
    private let button: UnsafeMutablePointer<GtkWidget>
    private let onSaved: @Sendable (DictationServer?) -> Void
    private let box = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
    private let entry = gtk_entry_new()!
    private let status = Gtk.label("", css: "row-detail", wrap: true, selectable: false)
    private let useButton: UnsafeMutablePointer<GtkWidget>
    private let deviceButton: UnsafeMutablePointer<GtkWidget>
    private var testing = false
    private var lookNumber = 0

    init(
        button: UnsafeMutablePointer<GtkWidget>,
        onSaved: @escaping @Sendable (DictationServer?) -> Void
    ) {
        self.button = button
        self.onSaved = onSaved
        gtk_widget_set_size_request(box, 380, -1)
        Gtk.margins(box, top: 10, bottom: 10, leading: 12, trailing: 12)
        gtk_popover_set_child(ptr(popover), box)
        gtk_box_append(ptr(box), Gtk.label(DictationEarsWords.serverTitle, css: "row-title", selectable: false))
        gtk_box_append(ptr(box), Gtk.label(DictationEarsWords.addressFooter, css: "row-detail", wrap: true, selectable: false))
        gtk_entry_set_placeholder_text(ptr(entry), "http://arch:8080")
        gtk_editable_set_text(op(entry), DictationPreferences.server?.address ?? "")
        gtk_box_append(ptr(box), entry)
        gtk_box_append(ptr(box), status)
        useButton = Gtk.button(DictationEarsWords.use, css: ["suggested-action"]) {}
        deviceButton = Gtk.button(DictationEarsWords.useDevice, css: []) {}
        let actions = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_halign(actions, GTK_ALIGN_END)
        gtk_box_append(ptr(actions), deviceButton)
        gtk_box_append(ptr(actions), useButton)
        gtk_box_append(ptr(box), actions)
        Gtk.connect(UnsafeMutableRawPointer(useButton), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.commit() }
        }
        Gtk.connect(UnsafeMutableRawPointer(deviceButton), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                DictationPreferences.ears = .device
                if let button = self?.button { gtk_button_set_label(ptr(button), DictationEarsWords.device) }
                self?.onSaved(nil)
                if let popover = self?.popover { gtk_popover_popdown(ptr(popover)) }
            }
        }
        Gtk.connect(UnsafeMutableRawPointer(popover), "closed") { [weak self] in
            Gtk.onMain { [weak self] in
                self?.testing = false
                self?.lookNumber += 1
            }
        }
        setDeviceShown(DictationPreferences.server != nil)
    }

    func present() {
        gtk_editable_set_text(op(entry), DictationPreferences.server?.address ?? "")
        setStatus("")
        setDeviceShown(DictationPreferences.server != nil)
        gtk_popover_popup(ptr(popover))
        look()
    }

    /// Fills the address in from the person's own machines, so that the one press left is Use. An
    /// address they began typing, or a press, wins over what the look comes back with.
    private func look() {
        lookNumber += 1
        guard DictationPreferences.server == nil else { return }
        let mine = lookNumber
        setStatus(DictationEarsWords.looking)
        Task {
            let places = YourModelSurvey.places(
                profiles: await ServerDirectory.shared.servers(),
                painting: ImageGenDoor.current().endpoint, thisDevice: true)
            let find = await DictationEarsFinder.find(places)
            Gtk.onMain { [weak self] in
                guard let self, self.lookNumber == mine, !self.testing else { return }
                let typed = gtk_editable_get_text(op(self.entry)).map { String(cString: $0) } ?? ""
                guard typed.isEmpty else { return self.setStatus("") }
                guard let find else { return self.setStatus(DictationEarsWords.nothingFound) }
                gtk_editable_set_text(op(self.entry), find.address)
                self.setStatus(DictationEarsWords.found(find))
            }
        }
    }

    private func setDeviceShown(_ shown: Bool) {
        gtk_widget_set_visible(deviceButton, shown ? 1 : 0)
    }

    private func setStatus(_ text: String, warning: Bool = false) {
        gtk_label_set_text(op(status), text)
        if warning {
            Gtk.addClass(status, "error")
        } else {
            gtk_widget_remove_css_class(status, "error")
        }
    }

    /// The one press that uses a server also proves it: an address that cannot transcribe a spoken
    /// clip is never saved, so the next take cannot quietly lose its second pass.
    private func commit() {
        guard !testing else { return }
        guard let typed = gtk_editable_get_text(op(entry)) else { return }
        let raw = String(cString: typed)
        testing = true
        lookNumber += 1
        setStatus(DictationEarsWords.testing)
        Task {
            do {
                let (server, answer) = try await DictationServerProbe.run(raw)
                Gtk.onMain { [weak self] in
                    guard let self, self.testing else { return }
                    self.testing = false
                    DictationPreferences.ears = .server(server)
                    gtk_button_set_label(ptr(self.button), DictationEarsWords.value(server))
                    self.onSaved(server)
                    self.setStatus(
                        DictationEarsWords.answered(
                            server.model.isEmpty ? server.label : server.model,
                            milliseconds: answer.milliseconds))
                    self.setDeviceShown(true)
                    Gtk.after(400) { Gtk.onMain { gtk_popover_popdown(ptr(self.popover)) } }
                }
            } catch {
                Gtk.onMain { [weak self] in
                    guard let self, self.testing else { return }
                    self.testing = false
                    self.setStatus(
                        DictationEarsWords.failed(error.localizedDescription), warning: true)
                }
            }
        }
    }
}
