import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The band's agents list as its own popover: a header that counts who is working and who is
/// done, then one row per agent led by a badge whose shape says where it stands — a turning
/// spinner while it works, a check once it is done, a pause while it idles — with the agent's
/// kind as a tinted chip ahead of its task and what it is doing beneath in the trail's mono.
/// Rows are read at open time, so a list opened mid-turn is the list as it is now.
enum AgentsPopover {
    static func button(
        _ title: String, css: [String],
        rows: @escaping @Sendable () -> [StatusFacts.Segment.Row],
        perform: @escaping @Sendable (StatusFacts.Action) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_menu_button_new()!
        gtk_menu_button_set_label(op(button), title)
        gtk_menu_button_set_can_shrink(op(button), 1)
        for name in css { Gtk.addClass(button, name) }
        let popover = gtk_popover_new()!
        Gtk.addClass(popover, "agents-pop")
        gtk_menu_button_set_popover(op(button), popover)
        let popoverBits = UInt(bitPattern: popover)
        Gtk.connect(UnsafeMutableRawPointer(popover), "map") {
            guard let raw = UnsafeMutableRawPointer(bitPattern: popoverBits) else { return }
            gtk_popover_set_child(ptr(raw), content(rows(), popoverBits: popoverBits, perform: perform))
        }
        Gtk.connect(UnsafeMutableRawPointer(popover), "closed") {
            guard let raw = UnsafeMutableRawPointer(bitPattern: popoverBits) else { return }
            gtk_popover_set_child(ptr(raw), nil)
        }
        return button
    }

    private static func content(
        _ rows: [StatusFacts.Segment.Row], popoverBits: UInt,
        perform: @escaping @Sendable (StatusFacts.Action) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let outer = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_box_append(ptr(outer), header(rows))
        let rule = gtk_separator_new(GTK_ORIENTATION_HORIZONTAL)!
        Gtk.addClass(rule, "agents-pop-rule")
        gtk_box_append(ptr(outer), rule)

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        Gtk.addClass(column, "agents-pop-list")
        for row in rows {
            gtk_box_append(ptr(column), item(row, popoverBits: popoverBits, perform: perform))
        }
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_max_content_height(op(scroller), 460)
        gtk_scrolled_window_set_propagate_natural_height(op(scroller), 1)
        gtk_scrolled_window_set_propagate_natural_width(op(scroller), 1)
        gtk_scrolled_window_set_child(op(scroller), column)
        gtk_box_append(ptr(outer), scroller)
        return outer
    }

    /// The title and, at its right, a count per standing that has any: the same badges the rows
    /// wear, so the header reads as a legend for the list beneath it.
    private static func header(_ rows: [StatusFacts.Segment.Row]) -> UnsafeMutablePointer<GtkWidget> {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        Gtk.addClass(line, "agents-pop-head")
        let title = Gtk.label(Localized.text("Agents"), css: "agents-pop-title", selectable: false)
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(line), title)
        var working = 0
        var done = 0
        var idle = 0
        for row in rows {
            switch row.agent?.standing {
            case .working: working += 1
            case .done: done += 1
            case .earlier(let count): done += count
            case .idle: idle += 1
            case nil: break
            }
        }
        for (count, glyph, tone) in [
            (working, StatusMark.open, "working"), (idle, "‖", "idle"), (done, StatusMark.done, "done"),
        ] where count > 0 {
            let tally = Gtk.label("\(glyph) \(count)", css: "agents-tally", selectable: false)
            Gtk.addClass(tally, "agents-tone-\(tone)")
            gtk_box_append(ptr(line), tally)
        }
        return line
    }

    private static func item(
        _ row: StatusFacts.Segment.Row, popoverBits: UInt,
        perform: @escaping @Sendable (StatusFacts.Action) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let face = row.agent
        let tone = toneName(face?.standing)
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        gtk_box_append(ptr(line), badge(face?.standing))

        let lines = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_hexpand(lines, 1)
        gtk_widget_set_valign(lines, GTK_ALIGN_CENTER)
        let top = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        if let face, !face.name.isEmpty {
            let chip = Gtk.label(face.name, css: "agents-chip", selectable: false)
            Gtk.addClass(chip, "agents-tone-\(tone)")
            gtk_widget_set_valign(chip, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(top), chip)
        }
        let task = Gtk.label(face?.task ?? row.title, css: "agents-task", selectable: false)
        gtk_label_set_max_width_chars(op(task), 56)
        gtk_widget_set_hexpand(task, 1)
        gtk_box_append(ptr(top), task)
        gtk_box_append(ptr(lines), top)
        if let detail = row.detail, !detail.isEmpty {
            let subtitle = Gtk.label(detail, css: "agents-detail", selectable: false)
            gtk_label_set_max_width_chars(op(subtitle), 68)
            gtk_box_append(ptr(lines), subtitle)
        }
        gtk_box_append(ptr(line), lines)

        let item = gtk_button_new()!
        Gtk.addClass(item, "flat")
        Gtk.addClass(item, "agents-row")
        Gtk.addClass(item, "agents-row-\(tone)")
        gtk_button_set_child(ptr(item), line)
        if let action = row.action {
            if let face, !face.name.isEmpty {
                gtk_widget_set_tooltip_text(item, "\(face.name) — \(face.task)")
            }
            Gtk.connect(UnsafeMutableRawPointer(item), "clicked") {
                guard let raw = UnsafeMutableRawPointer(bitPattern: popoverBits) else { return }
                gtk_popover_popdown(ptr(raw))
                perform(action)
            }
        } else {
            gtk_widget_set_can_target(item, 0)
            gtk_widget_set_focusable(item, 0)
        }
        return item
    }

    /// A fixed round slot, so every task starts on the same column whichever badge leads it.
    private static func badge(_ standing: StatusFacts.Segment.AgentFace.Standing?) -> UnsafeMutablePointer<GtkWidget> {
        let slot = gtk_center_box_new()!
        Gtk.addClass(slot, "agents-badge")
        Gtk.addClass(slot, "agents-tone-\(toneName(standing))")
        gtk_widget_set_size_request(slot, 24, 24)
        gtk_widget_set_valign(slot, GTK_ALIGN_CENTER)
        let mark: UnsafeMutablePointer<GtkWidget>
        switch standing {
        case .working:
            mark = gtk_spinner_new()!
            gtk_widget_set_size_request(mark, 12, 12)
            gtk_spinner_start(op(mark))
        case .done: mark = Gtk.label(StatusMark.done, css: "agents-glyph", selectable: false)
        case .idle: mark = Gtk.label("‖", css: "agents-glyph", selectable: false)
        case .earlier, nil: mark = Gtk.label("⋯", css: "agents-glyph", selectable: false)
        }
        gtk_center_box_set_center_widget(op(slot), mark)
        return slot
    }

    private static func toneName(_ standing: StatusFacts.Segment.AgentFace.Standing?) -> String {
        switch standing {
        case .working: return "working"
        case .done: return "done"
        case .idle: return "idle"
        case .earlier, nil: return "earlier"
        }
    }
}
