import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// Everything a person can change about one slot, on one panel beside its card: its name, the
/// level it asks for, which server runs it, where it sits among the six, and the two ways out.
///
/// There is no mode to turn on first. A slot is small enough that every choice about it fits on
/// one panel with nothing nested, so each is one press from the card: the levels are a row of
/// words with the held one lit, and the servers are a list with how much each has been used,
/// which is how a person tells OpenCode Go's model on opencode from the same model on another
/// agent that happens to offer it.
enum PartyCardMenu {
    struct Asks: Sendable {
        var take: @Sendable () -> Void = {}
        var fresh: @Sendable () -> Void = {}
        var replace: @Sendable () -> Void = {}
    }

    static let width: Int32 = 318

    static func open(
        for card: PartyCard, on anchor: UnsafeMutablePointer<GtkWidget>, inputs: PartyInputs,
        focusName: Bool, asks: Asks
    ) {
        guard !card.isHollow else { return }
        let popover = gtk_popover_new()!
        Gtk.addClass(popover, "party-menu")
        gtk_widget_set_parent(popover, anchor)
        gtk_popover_set_position(ptr(popover), GTK_POS_RIGHT)
        let hold = Gtk.WeakWidget(popover)
        let shut: @Sendable () -> Void = {
            if let held = hold.widget { gtk_popover_popdown(ptr(held)) }
        }
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_size_request(column, width, -1)
        Gtk.margins(column, top: 10, bottom: 10, leading: 10, trailing: 10)

        let name = gtk_entry_new()!
        Gtk.addClass(name, "party-menu-name")
        gtk_entry_set_max_length(ptr(name), Int32(ModelParty.nameLimit))
        gtk_entry_set_placeholder_text(ptr(name), card.modelWord)
        gtk_editable_set_text(op(name), card.name ?? "")
        tailscode_set_accessible_label(name, Localized.text("Name for slot %d", card.slot + 1))
        Tip.set(name, Localized.text("A name of your own. Empty gives the model's back."))
        gtk_box_append(ptr(column), name)
        let slot = card.slot
        let nameHold = Gtk.WeakWidget(name)
        let held = card.name
        let word = card.modelWord
        let commit: @Sendable () -> Void = {
            guard let entry = nameHold.widget else { return }
            let raw = gtk_editable_get_text(op(entry)).map { String(cString: $0) } ?? ""
            let typed = ModelParty.normalized(raw)
            let wanted = typed == word ? nil : typed
            if wanted != held { PartyEdits.rename(slot, wanted) }
        }
        Gtk.connect(UnsafeMutableRawPointer(name), "activate") { Gtk.onMain { shut() } }

        let verbs = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.margins(verbs, top: 8)
        gtk_box_set_homogeneous(ptr(verbs), 1)
        gtk_box_append(
            ptr(verbs),
            verb(
                card.isInUse
                    ? Localized.text("In use")
                    : (card.machine == nil
                        ? Localized.text("Switch to it") : Localized.text("Continue there")),
                primary: true, enabled: !card.isInUse && !card.isAway
            ) {
                shut()
                asks.take()
            })
        gtk_box_append(
            ptr(verbs),
            verb(Localized.text("New chat with it"), primary: false, enabled: card.resolved != nil) {
                shut()
                asks.fresh()
            })
        gtk_box_append(ptr(column), verbs)

        let levels = PartyReading.levelChoices(
            for: card, sources: inputs.sources, agentOptions: inputs.agentOptions)
        if !levels.isEmpty {
            gtk_box_append(ptr(column), heading(Localized.text("Level")))
            let flow = gtk_flow_box_new()!
            gtk_flow_box_set_selection_mode(op(flow), GTK_SELECTION_NONE)
            gtk_flow_box_set_max_children_per_line(op(flow), 6)
            gtk_flow_box_set_min_children_per_line(op(flow), 2)
            gtk_flow_box_set_column_spacing(op(flow), 4)
            gtk_flow_box_set_row_spacing(op(flow), 4)
            gtk_flow_box_set_homogeneous(op(flow), 0)
            for choice in levels {
                let effort = choice.effort
                let chip = chip(choice.title, on: choice.isOn) {
                    PartyEdits.setEffort(slot, effort)
                    shut()
                }
                if choice.isOn, case .level(let level) = effort,
                    let tint = ModelTint.effortClass(level)
                {
                    Gtk.addClass(chip, tint)
                }
                gtk_flow_box_insert(op(flow), chip, -1)
            }
            gtk_box_append(ptr(column), flow)
        }

        if card.hasRoutes {
            gtk_box_append(ptr(column), heading(Localized.text("Runs on")))
            for route in card.routes {
                let filed = card.home != nil && route.profileID == card.profileID
                let taken = card.home == nil && route.profileID == card.profileID
                let home = route.profileID
                gtk_box_append(
                    ptr(column),
                    choice(
                        route.server, detail: route.detail, on: filed,
                        mark: taken ? Localized.text("now") : nil
                    ) {
                        PartyEdits.setHome(slot, home)
                        shut()
                    })
            }
            gtk_box_append(
                ptr(column),
                choice(
                    Localized.text("Wherever I use it most"),
                    detail: Localized.text("follows your chats, and stays in this chat when it can"),
                    on: card.home == nil, mark: nil
                ) {
                    PartyEdits.setHome(slot, nil)
                    shut()
                })
        }

        gtk_box_append(ptr(column), heading(Localized.text("Slot")))
        let places = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        gtk_box_set_homogeneous(ptr(places), 1)
        for place in 0..<ModelParty.size {
            let chip = chip("\(place + 1)", on: place == slot) {
                if place != slot { PartyEdits.move(slot, to: place) }
                shut()
            }
            Tip.set(chip, Localized.text("Move to slot %d", place + 1))
            gtk_box_append(ptr(places), chip)
        }
        gtk_box_append(ptr(column), places)

        let ends = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.margins(ends, top: 12)
        gtk_box_set_homogeneous(ptr(ends), 1)
        gtk_box_append(
            ptr(ends),
            verb(Localized.text("Replace…"), primary: false, enabled: true) {
                shut()
                asks.replace()
            })
        let release = verb(Localized.text("Remove"), primary: false, enabled: true) {
            PartyEdits.release(slot)
            shut()
        }
        Gtk.addClass(release, "party-menu-danger")
        Tip.set(release, Localized.text("Put back in the box"))
        gtk_box_append(ptr(ends), release)
        gtk_box_append(ptr(column), ends)

        gtk_popover_set_child(ptr(popover), column)
        Gtk.connect(UnsafeMutableRawPointer(popover), "closed") {
            Gtk.onMain {
                commit()
                guard let held = hold.widget, gtk_widget_get_parent(held) != nil else { return }
                gtk_widget_unparent(held)
            }
        }
        gtk_popover_popup(ptr(popover))
        if focusName {
            gtk_widget_grab_focus(name)
        } else {
            var verb = gtk_widget_get_first_child(verbs)
            while let held = verb, gtk_widget_get_sensitive(held) == 0 {
                verb = gtk_widget_get_next_sibling(held)
            }
            if let verb { gtk_widget_grab_focus(verb) }
        }
    }

    static func heading(_ words: String) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.word(words.uppercased(), css: "party-menu-head")
        gtk_label_set_xalign(op(label), 0)
        Gtk.margins(label, top: 12, bottom: 5)
        return label
    }

    static func verb(
        _ words: String, primary: Bool, enabled: Bool, _ action: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "party-menu-verb")
        if primary { Gtk.addClass(button, "party-menu-primary") }
        let label = Gtk.label(words, css: "party-menu-verb-word", wrap: true, selectable: false)
        gtk_label_set_justify(op(label), GTK_JUSTIFY_CENTER)
        gtk_label_set_xalign(op(label), 0.5)
        gtk_button_set_child(ptr(button), label)
        gtk_widget_set_sensitive(button, enabled ? 1 : 0)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { Gtk.onMain { action() } }
        return button
    }

    static func chip(
        _ words: String, on: Bool, _ action: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "party-menu-chip")
        if on { Gtk.addClass(button, "party-menu-chip-on") }
        gtk_button_set_child(
            ptr(button), Gtk.word(words, css: "party-menu-chip-word"))
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { Gtk.onMain { action() } }
        return button
    }

    /// One answer in a list of which only one holds: a mark that is filled when it does, the
    /// answer, and under it what tells it from the others.
    static func choice(
        _ words: String, detail: String, on: Bool, mark: String?,
        _ action: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "party-menu-choice")
        if on { Gtk.addClass(button, "party-menu-choice-on") }
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let radio = Gtk.word(on ? "◉" : "○", css: "party-menu-radio")
        gtk_widget_set_valign(radio, GTK_ALIGN_START)
        gtk_box_append(ptr(line), radio)
        let lines = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(lines, 1)
        let title = Gtk.label(words, css: "party-menu-choice-word", wrap: true, selectable: false)
        gtk_label_set_xalign(op(title), 0)
        gtk_label_set_max_width_chars(op(title), 30)
        gtk_box_append(ptr(lines), title)
        let under = Gtk.label(detail, css: "party-menu-choice-detail", wrap: true, selectable: false)
        gtk_label_set_xalign(op(under), 0)
        gtk_label_set_max_width_chars(op(under), 36)
        gtk_box_append(ptr(lines), under)
        gtk_box_append(ptr(line), lines)
        if let mark {
            let tag = Gtk.word(mark, css: "party-menu-mark")
            gtk_widget_set_valign(tag, GTK_ALIGN_START)
            gtk_box_append(ptr(line), tag)
        }
        gtk_button_set_child(ptr(button), line)
        tailscode_set_accessible_label(
            button, [words, detail, on ? Localized.text("selected") : nil].compactMap { $0 }
                .joined(separator: ", "))
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { Gtk.onMain { action() } }
        return button
    }
}
