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

    /// The figures alone, each against the person's own, for a surface that says the rest itself.
    static func lines(_ card: ModelIntelCard) -> UnsafeMutablePointer<GtkWidget> {
        let box = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 5)
        if let against = card.against { gtk_box_append(ptr(box), wrapped(against, css: "intel-heading")) }
        for line in card.lines { gtk_box_append(ptr(box), self.line(line)) }
        if !card.tags.isEmpty {
            let tags = wrapped(card.tags.joined(separator: " · "), css: "intel-tags")
            if card.retires { Gtk.addClass(tags, "intel-retires") }
            gtk_box_append(ptr(box), tags)
        }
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

/// The week on OpenRouter as a switcher over a list: what this person can reach first, marked as
/// theirs or as reachable and named by the machine and door that run it, then what is elsewhere,
/// every model under its maker's mark. A press on a model a machine runs moves the chooser onto it.
/// Built once per order asked for, never per keystroke.
final class ModelIntelBoardList: @unchecked Sendable {
    let root = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
    private let list = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
    /// The list as long as its window stands. A press is answered a turn of the loop later, and a
    /// window closed in between leaves `list` pointing at nothing.
    private let standing: Gtk.WeakWidget
    private let read: (ModelIntelBoard.Order) -> ModelIntelBoard
    private let onReach: @Sendable (ModelRoute) -> Void
    private let showsCaption: Bool
    private var buttons: [(ModelIntelBoard.Order, UnsafeMutablePointer<GtkWidget>)] = []
    private(set) var board: ModelIntelBoard

    /// - Parameter tallest: the most the list grows before it scrolls; nil fills the room it is given.
    init(
        read: @escaping (ModelIntelBoard.Order) -> ModelIntelBoard, tallest: Int32?, showsCaption: Bool = true,
        onReach: @escaping @Sendable (ModelRoute) -> Void
    ) {
        self.read = read
        self.onReach = onReach
        self.showsCaption = showsCaption
        standing = Gtk.WeakWidget(list)
        board = read(.rising)
        let switcher = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(switcher, "linked")
        Gtk.addClass(switcher, "intel-orders")
        gtk_widget_set_halign(switcher, GTK_ALIGN_FILL)
        var first: UnsafeMutablePointer<GtkWidget>?
        for order in ModelIntelBoard.Order.allCases {
            let button = gtk_toggle_button_new_with_label(order.title)!
            gtk_widget_set_hexpand(button, 1)
            if let first { gtk_toggle_button_set_group(ptr(button), ptr(first)) } else { first = button }
            gtk_box_append(ptr(switcher), button)
            buttons.append((order, button))
        }
        gtk_box_append(ptr(root), switcher)
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        if let tallest {
            gtk_scrolled_window_set_max_content_height(op(scroller), tallest)
            gtk_scrolled_window_set_propagate_natural_height(op(scroller), 1)
        } else {
            gtk_widget_set_vexpand(scroller, 1)
            gtk_widget_set_vexpand(root, 1)
        }
        gtk_scrolled_window_set_child(op(scroller), list)
        gtk_box_append(ptr(root), scroller)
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
        guard standing.widget != nil else { return }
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
        guard showsCaption || board.captionStands else { return }
        let caption = ModelIntelCardView.wrapped(board.caption, css: "intel-source", chars: 52)
        Gtk.margins(caption, top: groups.isEmpty ? 20 : 10, leading: 6)
        gtk_box_append(ptr(list), caption)
    }

    private func row(_ entry: ModelIntelBoard.Entry) -> UnsafeMutablePointer<GtkWidget> {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 9)
        Gtk.margins(line, top: 5, bottom: 5, leading: 6, trailing: 6)
        let mark = BrandMarkView.slot(entry.mark, side: BrandMarkView.rowSide)
        gtk_widget_set_valign(mark, GTK_ALIGN_START)
        Gtk.margins(mark, top: 2)
        if entry.relation == .elsewhere { gtk_widget_set_opacity(mark, 0.7) }
        gtk_box_append(ptr(line), mark)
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

/// The board in a popover, for a chooser too narrow to give the week a column of its own.
final class ModelIntelBoardPopover: @unchecked Sendable {
    static let width: Int32 = 380
    private static let tallest: Int32 = 460

    let popover: UnsafeMutablePointer<GtkWidget>
    private let list: ModelIntelBoardList
    var board: ModelIntelBoard { list.board }

    init(
        read: @escaping (ModelIntelBoard.Order) -> ModelIntelBoard, onReach: @escaping @Sendable (ModelRoute) -> Void
    ) {
        list = ModelIntelBoardList(read: read, tallest: Self.tallest, onReach: onReach)
        popover = gtk_popover_new()!
        Gtk.addClass(popover, "intel-board-pop")
        Gtk.margins(list.root, top: 10, bottom: 10, leading: 10, trailing: 10)
        gtk_widget_set_size_request(list.root, Self.width, -1)
        gtk_popover_set_child(ptr(popover), list.root)
    }

    func show(_ order: ModelIntelBoard.Order) { list.show(order) }
}

/// The week's own column beside the pane, on a room wide enough for it: the one model this
/// machine's list suggests, as a card that says why and against what, with the press that takes
/// it and the one that turns it down; then the whole week's board under it. Rebuilt only when
/// the suggestion changes, never on a keystroke that leaves it as it was.
final class ModelWeekRail: @unchecked Sendable {
    static let width: Int32 = 340

    let root = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 12)
    let board: ModelIntelBoardList
    private weak var owner: ModelChooserWindow?
    private let spotSlot = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private var shownSuggestion: String?

    init(owner: ModelChooserWindow) {
        self.owner = owner
        let chooser = owner.chooser
        board = ModelIntelBoardList(read: { chooser.intelBoard(order: $0) }, tallest: nil, showsCaption: false) {
            [weak owner] route in Gtk.onMain { [weak owner] in owner?.reach(route) }
        }
        Gtk.addClass(root, "week-rail")
        gtk_widget_set_size_request(root, Self.width, -1)
        Gtk.margins(root, top: 14, bottom: 12, leading: 14, trailing: 14)
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let title = Gtk.label(Localized.text("This week").uppercased(), css: "week-heading", selectable: false)
        gtk_label_set_xalign(op(title), 0)
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(head), title)
        let source = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 5)
        gtk_box_append(ptr(source), BrandMarkView.widget(MarkLooks.current.house(.openRouter), side: BrandMarkView.wordSide))
        let caption = Gtk.label(board.board.caption, css: "intel-source", selectable: false)
        gtk_label_set_ellipsize(op(caption), PANGO_ELLIPSIZE_END)
        gtk_box_append(ptr(source), caption)
        gtk_box_append(ptr(head), source)
        gtk_box_append(ptr(root), head)
        gtk_box_append(ptr(root), spotSlot)
        gtk_box_append(ptr(root), board.root)
        syncSuggestion()
    }

    /// Shows the suggestion the shown machine's list makes now, or nothing when it makes none.
    func syncSuggestion() {
        let row = owner?.chooser.suggestion
        let key = row.map { $0.profileID + "|" + $0.anchor + "|" + $0.detail }
        guard key != shownSuggestion else { return }
        shownSuggestion = key
        Gtk.removeChildren(of: spotSlot)
        gtk_widget_set_visible(spotSlot, row == nil ? 0 : 1)
        guard let row, let owner else { return }
        gtk_box_append(ptr(spotSlot), spot(row, owner: owner))
    }

    private func spot(_ row: ModelChooserRow, owner: ModelChooserWindow) -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
        Gtk.addClass(card, "week-spot")

        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        let badge = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(badge, "week-spot-mark")
        gtk_widget_set_valign(badge, GTK_ALIGN_START)
        gtk_box_append(ptr(badge), BrandMarkView.slot(row.mark, side: Self.markSide))
        gtk_box_append(ptr(head), badge)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_hexpand(words, 1)
        let kicker = Gtk.label(Localized.text("Worth a look").uppercased(), css: "week-kicker", selectable: false)
        gtk_label_set_xalign(op(kicker), 0)
        gtk_box_append(ptr(words), kicker)
        gtk_box_append(ptr(words), ModelIntelCardView.wrapped(row.title, css: "week-spot-title", chars: 24))
        gtk_box_append(ptr(words), ModelIntelCardView.wrapped(row.detail, css: "week-spot-reason", chars: 36))
        gtk_box_append(ptr(head), words)
        let open = gtk_button_new()!
        Gtk.addClass(open, "flat")
        Gtk.addClass(open, "week-spot-open")
        gtk_button_set_child(ptr(open), head)
        Tip.set(open, Localized.text("Read it beside the list"))
        tailscode_set_accessible_label(open, [Localized.text("Worth a look"), row.title, row.detail].joined(separator: ", "))
        Gtk.connect(UnsafeMutableRawPointer(open), "clicked") { [weak owner] in
            Gtk.onMain { [weak owner] in owner?.inspectSuggestion() }
        }
        gtk_box_append(ptr(card), open)

        if let facts = owner.chooser.intelCard(for: row) {
            let lines = ModelIntelCardView.lines(facts)
            gtk_box_append(ptr(card), lines)
        }

        let actions = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let take = Gtk.button(owner.takeWord(for: row), css: ["week-take"]) { [weak owner] in
            Gtk.onMain { [weak owner] in owner?.takeSuggestion() }
        }
        gtk_box_append(ptr(actions), take)
        let skip = Gtk.button(Localized.text("Don't suggest it"), css: ["flat", "week-skip"]) { [weak owner] in
            Gtk.onMain { [weak owner] in owner?.skipSuggestion() }
        }
        gtk_box_append(ptr(actions), skip)
        gtk_box_append(ptr(card), actions)
        return card
    }

    private static let markSide: Int32 = 28
}

extension ModelChooserWindow {
    /// The suggestion turned down, from its menu, its fold or its card.
    func skipSuggestion() {
        guard chooser.suggestion != nil else { return }
        chooser.skipSuggestion()
        refresh(keepingScroll: true, revealingCursor: false)
    }

    /// The suggestion, taken as a pick from the list would take it.
    func takeSuggestion() {
        guard let row = chooser.suggestion else { return }
        pick(row.pick)
    }

    /// The suggested model, found in the list with the cursor on it, so the pane reads it.
    func inspectSuggestion() {
        guard chooser.focusSuggestion() else { return }
        refresh(keepingScroll: true, revealingCursor: true)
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
