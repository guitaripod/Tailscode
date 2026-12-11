import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The world's facts on the inspector: each figure beside the same figure for a model the person
/// uses, as two short bars where a bar means something, then the tags, the sources and, when the
/// week is known, the way onto the whole week.
enum ModelIntelCardView {
    private static let barWidth: Int32 = 72
    private static let lineChars: Int32 = 34

    static func make(_ card: ModelIntelCard, onWeek: (@Sendable (Gtk.WeakWidget) -> Void)?) -> UnsafeMutablePointer<GtkWidget> {
        let box = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.addClass(box, "intel-card")
        Gtk.margins(box, top: 14)
        gtk_box_append(
            ptr(box), wrapped(card.against ?? Localized.text("From OpenRouter"), css: "intel-heading"))
        for line in card.lines { gtk_box_append(ptr(box), self.line(line)) }
        if !card.tags.isEmpty {
            let tags = wrapped(card.tags.joined(separator: " · "), css: "intel-tags")
            if card.retires { Gtk.addClass(tags, "intel-retires") }
            gtk_box_append(ptr(box), tags)
        }
        let foot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let source = wrapped(card.source, css: "intel-source")
        gtk_widget_set_hexpand(source, 1)
        gtk_box_append(ptr(foot), source)
        if let onWeek {
            let week = gtk_button_new()!
            Gtk.addClass(week, "flat")
            Gtk.addClass(week, "intel-week")
            gtk_button_set_child(ptr(week), Gtk.word(Localized.text("This week"), css: "intel-week-word"))
            gtk_widget_set_valign(week, GTK_ALIGN_CENTER)
            Tip.set(week, Localized.text("This week on OpenRouter"))
            let hold = Gtk.WeakWidget(week)
            Gtk.connect(UnsafeMutableRawPointer(week), "clicked") { onWeek(hold) }
            gtk_box_append(ptr(foot), week)
        }
        gtk_box_append(ptr(box), foot)
        tailscode_set_accessible_label(box, card.spoken)
        return box
    }

    static func wrapped(_ words: String, css: String, chars: Int32 = lineChars) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(words, css: css, wrap: true, selectable: false)
        gtk_label_set_xalign(op(label), 0)
        gtk_label_set_max_width_chars(op(label), chars)
        return label
    }

    static func toneClass(_ tone: ModelIntelCard.Tone) -> String {
        switch tone {
        case .better: return "intel-better"
        case .worse: return "intel-worse"
        case .same, .plain: return "intel-plain"
        }
    }

    private static func line(_ line: ModelIntelCard.Line) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let name = Gtk.label(line.label, css: "intel-label", selectable: false)
        gtk_label_set_xalign(op(name), 0)
        gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_END)
        gtk_widget_set_size_request(name, 84, -1)
        gtk_box_append(ptr(row), name)
        let bars = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_valign(bars, GTK_ALIGN_CENTER)
        gtk_widget_set_hexpand(bars, 1)
        gtk_widget_set_size_request(bars, barWidth, -1)
        for (fraction, css) in [(line.bar, toneClass(line.tone)), (line.baselineBar, "intel-bar-theirs")] {
            let bar = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
            gtk_widget_set_halign(bar, GTK_ALIGN_START)
            gtk_widget_set_size_request(bar, max(0, Int32((Double(barWidth) * (fraction ?? 0)).rounded())), 3)
            Gtk.addClass(bar, "intel-bar")
            Gtk.addClass(bar, css)
            if fraction == nil { gtk_widget_set_opacity(bar, 0) }
            gtk_box_append(ptr(bars), bar)
        }
        gtk_box_append(ptr(row), bars)
        let figure = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let value = Gtk.word(line.value, css: "intel-value")
        Gtk.addClass(value, toneClass(line.tone))
        gtk_box_append(ptr(figure), value)
        if let baseline = line.baseline { gtk_box_append(ptr(figure), Gtk.word(baseline, css: "intel-theirs")) }
        gtk_box_append(ptr(row), figure)
        return row
    }
}

/// The week on OpenRouter as a short list in a popover: what this person can reach first, marked
/// as theirs or as reachable and named by the machine and door that run it, then what is
/// elsewhere. A press on a model a machine runs closes it and moves the chooser onto that model.
final class ModelIntelBoardPopover: @unchecked Sendable {
    static let width: Int32 = 380
    private static let tallest: Int32 = 460

    let popover: UnsafeMutablePointer<GtkWidget>
    private let list: UnsafeMutablePointer<GtkWidget>
    private let read: (ModelIntelBoard.Order) -> ModelIntelBoard
    private let onReach: @Sendable (ModelRoute) -> Void
    private var buttons: [(ModelIntelBoard.Order, UnsafeMutablePointer<GtkWidget>)] = []
    private(set) var board: ModelIntelBoard

    init(
        read: @escaping (ModelIntelBoard.Order) -> ModelIntelBoard, onReach: @escaping @Sendable (ModelRoute) -> Void
    ) {
        self.read = read
        self.onReach = onReach
        board = read(.rising)
        popover = gtk_popover_new()!
        Gtk.addClass(popover, "intel-board-pop")
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.margins(column, top: 10, bottom: 10, leading: 10, trailing: 10)
        gtk_widget_set_size_request(column, Self.width, -1)
        let switcher = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(switcher, "linked")
        gtk_widget_set_halign(switcher, GTK_ALIGN_CENTER)
        var first: UnsafeMutablePointer<GtkWidget>?
        for order in ModelIntelBoard.Order.allCases {
            let button = gtk_toggle_button_new_with_label(order.title)!
            if let first { gtk_toggle_button_set_group(ptr(button), ptr(first)) } else { first = button }
            gtk_box_append(ptr(switcher), button)
            buttons.append((order, button))
        }
        gtk_box_append(ptr(column), switcher)
        list = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_max_content_height(op(scroller), Self.tallest)
        gtk_scrolled_window_set_propagate_natural_height(op(scroller), 1)
        gtk_scrolled_window_set_child(op(scroller), list)
        gtk_box_append(ptr(column), scroller)
        gtk_popover_set_child(ptr(popover), column)
        if let first { gtk_toggle_button_set_active(ptr(first), 1) }
        for (order, button) in buttons {
            let hold = Gtk.WeakWidget(button)
            Gtk.connect(UnsafeMutableRawPointer(button), "toggled") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self, let button = hold.widget, gtk_toggle_button_get_active(ptr(button)) != 0
                    else { return }
                    self.fill(order)
                }
            }
        }
        fill(.rising)
    }

    /// Shows an order, for the switcher and for a harness.
    func show(_ order: ModelIntelBoard.Order) {
        guard let button = buttons.first(where: { $0.0 == order })?.1 else { return }
        if gtk_toggle_button_get_active(ptr(button)) != 0 {
            fill(order)
        } else {
            gtk_toggle_button_set_active(ptr(button), 1)
        }
    }

    private func fill(_ order: ModelIntelBoard.Order) {
        board = read(order)
        Gtk.removeChildren(of: list)
        let groups = [
            (Localized.text("On your machines"), board.reachable),
            (Localized.text("Elsewhere"), board.elsewhere),
        ].filter { !$0.1.isEmpty }
        for (index, (title, entries)) in groups.enumerated() {
            let heading = Gtk.label(title.uppercased(), css: "section-title", selectable: false)
            gtk_label_set_xalign(op(heading), 0)
            Gtk.margins(heading, top: index == 0 ? 2 : 12, bottom: 2, leading: 6)
            gtk_box_append(ptr(list), heading)
            for entry in entries { gtk_box_append(ptr(list), row(entry)) }
        }
        let caption = ModelIntelCardView.wrapped(board.caption, css: "intel-source", chars: 52)
        Gtk.margins(caption, top: groups.isEmpty ? 20 : 10, leading: 6)
        gtk_box_append(ptr(list), caption)
    }

    private func row(_ entry: ModelIntelBoard.Entry) -> UnsafeMutablePointer<GtkWidget> {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.margins(line, top: 4, bottom: 4, leading: 6, trailing: 6)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        gtk_widget_set_hexpand(words, 1)
        let title = ModelIntelCardView.wrapped(entry.title, css: "row-title", chars: 40)
        if entry.relation == .elsewhere { Gtk.addClass(title, "intel-elsewhere") }
        gtk_box_append(ptr(words), title)
        if !entry.detail.isEmpty {
            gtk_box_append(ptr(words), ModelIntelCardView.wrapped(entry.detail, css: "row-detail", chars: 44))
        }
        gtk_box_append(ptr(line), words)
        let figure = Gtk.word(entry.figure, css: "intel-figure")
        if entry.figureTone == .better { Gtk.addClass(figure, "intel-better") }
        gtk_widget_set_valign(figure, GTK_ALIGN_START)
        gtk_box_append(ptr(line), figure)
        let spoken = [entry.title, entry.figure, entry.detail].filter { !$0.isEmpty }.joined(separator: ", ")
        guard let route = entry.route else {
            tailscode_set_accessible_label(line, spoken)
            return line
        }
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "intel-board-row")
        gtk_button_set_child(ptr(button), line)
        tailscode_set_accessible_label(button, spoken)
        let onReach = onReach
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { Gtk.onMain { onReach(route) } }
        return button
    }
}

extension ModelChooserWindow {
    /// The suggestion turned down from its menu: the same as folding its heading.
    func skipSuggestion() {
        guard chooser.setCollapsed(true, section: ModelChooser.lookID) else { return }
        refresh(keepingScroll: true, revealingCursor: false)
    }

    /// The week on OpenRouter for this fleet, from what asked for it. A press on a model a
    /// machine runs closes it and moves the list onto that model, so the board is a way into the
    /// catalog, never around it.
    func openWeek(on anchor: UnsafeMutablePointer<GtkWidget>, x: Double?, y: Double?) {
        closeWeek()
        let chooser = chooser
        let board = ModelIntelBoardPopover(read: { chooser.intelBoard(order: $0) }) { [weak self] route in
            Gtk.onMain { [weak self] in self?.reach(route) }
        }
        let popover = board.popover
        gtk_widget_set_parent(popover, anchor)
        if let x, let y {
            var rect = GdkRectangle(x: gint(x), y: gint(y), width: 1, height: 1)
            gtk_popover_set_pointing_to(ptr(popover), &rect)
        }
        let hold = Gtk.WeakWidget(popover)
        Gtk.connect(UnsafeMutableRawPointer(popover), "closed") { [weak self] in
            Gtk.onMain { [weak self] in
                if let shown = self?.week, shown.popover == hold.widget { self?.week = nil }
                guard let held = hold.widget, gtk_widget_get_parent(held) != nil else { return }
                gtk_widget_unparent(held)
            }
        }
        week = board
        gtk_popover_popup(ptr(popover))
    }

    func closeWeek() {
        guard let shown = week else { return }
        week = nil
        gtk_popover_popdown(ptr(shown.popover))
        if gtk_widget_get_parent(shown.popover) != nil { gtk_widget_unparent(shown.popover) }
    }

    func reach(_ route: ModelRoute) {
        closeWeek()
        reveal(route)
        gtk_widget_grab_focus(entry)
    }
}
