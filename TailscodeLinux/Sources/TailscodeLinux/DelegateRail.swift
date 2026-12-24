import CAdw
import CGtkShim
import CodingAgentKit
import TailscodeCore

/// The ladder as one rail, cheapest rung at the top, the same on the board, on a run and in the
/// composer: a mark on a line for every rung, its name with one figure or word at the far edge, and
/// what is worth knowing about it underneath. `DelegateRailRung` decides every word.
enum DelegateRailView {
    static func make(_ rungs: [DelegateRailRung]) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        for (index, rung) in rungs.enumerated() {
            let view = row(rung, isLast: index == rungs.count - 1, isPressable: false)
            if let model = rung.fullModel { Tip.set(view, model) }
            gtk_box_append(ptr(column), view)
        }
        return column
    }

    /// The composer's ladder: pressing a rung opens what can be done with it, by name.
    static func menus(
        _ rungs: [DelegateRailRung], choices: @escaping @Sendable (String) -> [DelegateRungChoice],
        onChoice: @escaping @Sendable (DelegateRungChoice.Kind, String) -> Void
    ) -> [(tier: String, button: UnsafeMutablePointer<GtkWidget>)] {
        rungs.enumerated().map { index, rung in
            let tier = rung.tier
            let button = Gtk.menuButton("", css: ["flat", "dg-rail-press"]) {
                [Gtk.MenuSection(
                    heading: nil,
                    rows: choices(tier).map { choice in
                        Gtk.MenuRow(
                            title: choice.title, detail: nil, on: choice.isChosen,
                            action: { Gtk.onMain { onChoice(choice.kind, tier) } })
                    })]
            }
            gtk_menu_button_set_child(op(button), row(rung, isLast: index == rungs.count - 1, isPressable: true))
            tailscode_set_accessible_label(button, rung.spoken)
            return (tier, button)
        }
    }

    private static func row(
        _ rung: DelegateRailRung, isLast: Bool, isPressable: Bool
    ) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        let line = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_box_append(ptr(line), mark(rung))
        if !isLast {
            let joint = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            Gtk.addClass(joint, "dg-rail-joint")
            if rung.isClimbed { Gtk.addClass(joint, "dg-rail-climbed-\(toneName(rung.tone))") }
            gtk_widget_set_halign(joint, GTK_ALIGN_CENTER)
            gtk_widget_set_vexpand(joint, 1)
            gtk_box_append(ptr(line), joint)
        }
        gtk_widget_set_hexpand(line, 0)
        gtk_widget_set_vexpand(line, 0)
        gtk_box_append(ptr(row), line)

        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        Gtk.margins(words, top: 3, bottom: isLast ? 2 : 14)
        gtk_widget_set_hexpand(words, 1)
        gtk_widget_set_valign(words, GTK_ALIGN_START)
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let title = Gtk.label(rung.title, css: "dg-rail-title", selectable: false)
        gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_END)
        gtk_widget_set_hexpand(title, 1)
        if !rung.isInRange { Gtk.addClass(title, "dg-rail-faint") }
        gtk_box_append(ptr(head), title)
        if let trailing = rung.trailing { gtk_box_append(ptr(head), label(trailing, rung: rung, wraps: false)) }
        if isPressable {
            let arrow = gtk_image_new_from_icon_name("pan-down-symbolic")!
            Gtk.addClass(arrow, "dg-rail-faint")
            gtk_box_append(ptr(head), arrow)
        }
        gtk_box_append(ptr(words), head)
        for line in rung.lines { gtk_box_append(ptr(words), label(line, rung: rung, wraps: true)) }
        gtk_box_append(ptr(row), words)
        return row
    }

    private static func label(
        _ line: DelegateRailRung.Line, rung: DelegateRailRung, wraps: Bool
    ) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(line.text, css: line.isCode ? "dg-rail-code" : "dg-note", wrap: wraps, selectable: false)
        if line.tone != .quiet {
            DelegateToneCSS.apply(label, line.tone)
        } else if !rung.isInRange {
            Gtk.addClass(label, "dg-rail-faint")
        }
        return label
    }

    /// A rung's mark: its code while nothing has happened there, else what did.
    private static func mark(_ rung: DelegateRailRung) -> UnsafeMutablePointer<GtkWidget> {
        let disc = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(disc, "dg-rail-mark")
        gtk_widget_set_size_request(disc, 26, 26)
        gtk_widget_set_valign(disc, GTK_ALIGN_START)
        gtk_widget_set_halign(disc, GTK_ALIGN_CENTER)
        if rung.mark == .passed {
            Gtk.addClass(disc, "dg-rail-passed")
        } else if rung.isInRange, rung.tone != .quiet {
            Gtk.addClass(disc, "dg-rail-\(toneName(rung.tone))")
        } else if !rung.isInRange {
            Gtk.addClass(disc, "dg-rail-out")
        }
        let inner: UnsafeMutablePointer<GtkWidget>
        switch rung.mark {
        case .code: inner = Gtk.label(rung.tier, css: "dg-rail-tier", selectable: false)
        case .working:
            inner = Gtk.label("●", css: "dg-rail-tier", selectable: false)
            ActivityPulse.apply(.openWork, to: inner)
        case .passed: inner = gtk_image_new_from_icon_name("object-select-symbolic")!
        case .failed: inner = gtk_image_new_from_icon_name("window-close-symbolic")!
        case .held: inner = gtk_image_new_from_icon_name("media-playback-pause-symbolic")!
        case .skipped: inner = gtk_image_new_from_icon_name("media-skip-forward-symbolic")!
        }
        if tailscode_is_label(inner) == 0 { gtk_image_set_pixel_size(op(inner), 13) }
        gtk_widget_set_hexpand(inner, 1)
        gtk_widget_set_halign(inner, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(inner, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(disc), inner)
        gtk_widget_set_hexpand(disc, 0)
        return disc
    }

    private static func toneName(_ tone: ActivityTone) -> String {
        switch tone {
        case .live: return "live"
        case .attention: return "attention"
        case .danger: return "danger"
        case .quiet: return "quiet"
        }
    }
}
