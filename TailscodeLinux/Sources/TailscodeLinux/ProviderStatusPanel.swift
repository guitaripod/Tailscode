import CAdw
import Foundation
import TailscodeCore

/// What the chat's provider says on its own status page: the company's headline in a card toned
/// by how bad it is, the parts of the page this chat runs through with their states, and the
/// company's newest updates in its own words, with the page itself one press away. Trying again
/// is the failed turn's own card, in the transcript, so the panel only tells.
///
/// Every word and state comes from ``ProviderOutage``; this file only lays it out.
enum ProviderStatusPanel {
    private static let shownUpdates = 4

    static func present(parent: UnsafeMutablePointer<GtkWidget>?, outage: ProviderOutage) {
        let (window, content) = Dialogs.window(
            title: Localized.text("%@ status", outage.page.company), parent: parent, width: 460)
        Gtk.addClass(window, "tailscode-provider-status")

        gtk_box_append(ptr(content), hero(outage))
        if !outage.parts.isEmpty { gtk_box_append(ptr(content), parts(outage)) }
        if let incident = outage.incident, !incident.updates.isEmpty {
            gtk_box_append(ptr(content), timeline(incident, company: outage.page.company, tone: outage.tone))
        }
        gtk_box_append(ptr(content), buttons(window: window, outage: outage))
        gtk_window_present(ptr(window))
    }

    private static func toneClass(_ tone: StatusTone) -> String {
        switch tone {
        case .fine: return "tone-fine"
        case .quiet: return "tone-quiet"
        case .attention: return "tone-attention"
        case .danger: return "tone-danger"
        }
    }

    private static func wrapped(_ text: String, css: String) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(text, css: css, selectable: false)
        gtk_label_set_wrap(op(label), 1)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_NONE)
        gtk_label_set_xalign(op(label), 0)
        gtk_widget_set_halign(label, GTK_ALIGN_FILL)
        return label
    }

    /// The company, the state as a chip, the headline, and when it began and last moved.
    private static func hero(_ outage: ProviderOutage) -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.addClass(card, "usage-card")
        Gtk.addClass(card, "outage-hero")
        Gtk.addClass(card, toneClass(outage.tone))

        let top = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let company = Gtk.label(outage.page.company.uppercased(), css: "outage-company", selectable: false)
        gtk_label_set_xalign(op(company), 0)
        gtk_widget_set_hexpand(company, 1)
        gtk_box_append(ptr(top), company)
        let chip = Gtk.label(outage.stateWords, css: "outage-chip", selectable: false)
        Gtk.addClass(chip, toneClass(outage.tone))
        gtk_label_set_ellipsize(op(chip), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_valign(chip, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(top), chip)
        gtk_box_append(ptr(card), top)

        gtk_box_append(ptr(card), wrapped(outage.headline, css: "outage-headline"))
        let stage = [outage.stageLine(), outage.sinceLine()].compactMap { $0 }.joined(separator: " · ")
        gtk_box_append(ptr(card), wrapped(stage, css: "outage-stage"))
        return card
    }

    /// The parts of the page this chat runs through, each with a dot in its own state's tone.
    private static func parts(_ outage: ProviderOutage) -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.addClass(card, "usage-card")
        let heading = Gtk.label(Localized.text("What this chat runs through"), css: "usage-provider", selectable: false)
        gtk_label_set_xalign(op(heading), 0)
        gtk_box_append(ptr(card), heading)
        for part in outage.parts {
            let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
            let dot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
            Gtk.addClass(dot, "outage-dot")
            Gtk.addClass(dot, toneClass(part.health.tone))
            gtk_widget_set_valign(dot, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(row), dot)
            let name = Gtk.label(part.name, css: "outage-part", selectable: false)
            gtk_label_set_xalign(op(name), 0)
            gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_END)
            gtk_widget_set_hexpand(name, 1)
            gtk_box_append(ptr(row), name)
            let state = Gtk.label(part.health.words, css: "outage-state", selectable: false)
            Gtk.addClass(state, toneClass(part.health.tone))
            gtk_label_set_ellipsize(op(state), PANGO_ELLIPSIZE_NONE)
            gtk_box_append(ptr(row), state)
            gtk_box_append(ptr(card), row)
        }
        return card
    }

    /// The company's own words, newest first, each under its stage and age, on a thin rail.
    private static func timeline(_ incident: StatusReport.Incident, company: String, tone: StatusTone)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
        Gtk.addClass(card, "usage-card")
        let heading = Gtk.label(Localized.text("From %@", company), css: "usage-provider", selectable: false)
        gtk_label_set_xalign(op(heading), 0)
        gtk_box_append(ptr(card), heading)
        for (index, update) in incident.updates.prefix(shownUpdates).enumerated() {
            let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
            let rail = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            Gtk.addClass(rail, "outage-step-rail")
            if index == 0 { Gtk.addClass(rail, toneClass(tone)) }
            gtk_box_append(ptr(row), rail)
            let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
            gtk_widget_set_hexpand(column, 1)
            let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            let phase = Gtk.label(
                ProviderOutage.phaseWords(update.phase) ?? Localized.text("Update"), css: "outage-step-phase",
                selectable: false)
            gtk_label_set_xalign(op(phase), 0)
            gtk_widget_set_hexpand(phase, 1)
            gtk_box_append(ptr(head), phase)
            let when = Gtk.label(ProviderOutage.ago(update.at), css: "outage-step-when", selectable: false)
            gtk_label_set_ellipsize(op(when), PANGO_ELLIPSIZE_NONE)
            gtk_box_append(ptr(head), when)
            gtk_box_append(ptr(column), head)
            gtk_box_append(ptr(column), wrapped(update.body, css: "outage-step-body"))
            gtk_box_append(ptr(row), column)
            gtk_box_append(ptr(card), row)
        }
        return card
    }

    private static func buttons(window: UnsafeMutablePointer<GtkWidget>, outage: ProviderOutage)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let windowBits = UInt(bitPattern: window)
        let close: @Sendable () -> Void = {
            guard let raw = UnsafeMutableRawPointer(bitPattern: windowBits) else { return }
            gtk_window_destroy(ptr(raw))
        }
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.margins(row, top: 4)
        let link = outage.link.absoluteString
        let open = Gtk.button(Localized.text("Open %@", outage.page.host) + " ↗", css: ["flat", "outage-link"]) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/xdg-open")
            process.arguments = [link]
            try? process.run()
        }
        gtk_widget_set_hexpand(open, 1)
        gtk_widget_set_halign(open, GTK_ALIGN_START)
        gtk_box_append(ptr(row), open)
        let dismiss = Gtk.button(Localized.text("Close"), css: ["suggested-action"]) { close() }
        gtk_box_append(ptr(row), dismiss)
        gtk_widget_grab_focus(dismiss)
        return row
    }
}
