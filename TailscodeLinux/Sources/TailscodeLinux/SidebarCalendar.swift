import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// List and Calendar beside the funnel: the two ways the sidebar files the same narrowed chats.
final class SidebarArrangementToggle: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    var onCalendar: (@Sendable (Bool) -> Void)?
    private let list: UnsafeMutablePointer<GtkWidget>
    private let calendar: UnsafeMutablePointer<GtkWidget>
    private var syncing = false

    init() {
        widget = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(widget, "linked")
        Gtk.addClass(widget, "cal-arrangement")
        gtk_widget_set_valign(widget, GTK_ALIGN_CENTER)
        list = gtk_toggle_button_new()!
        calendar = gtk_toggle_button_new()!
        gtk_toggle_button_set_group(ptr(calendar), ptr(list))
        gtk_toggle_button_set_active(ptr(list), 1)
        let choices: [(UnsafeMutablePointer<GtkWidget>, String, String, String, Bool)] = [
            (list, "view-list-symbolic", ChatCalendarWords.list, ChatCalendarWords.list, false),
            (calendar, "x-office-calendar-symbolic", ChatCalendarWords.calendar, ChatCalendarWords.calendar, true),
        ]
        for (button, icon, words, tip, shows) in choices {
            gtk_button_set_icon_name(ptr(button), icon)
            Gtk.addClass(button, "flat")
            tailscode_set_accessible_label(button, words)
            Tip.set(button, tip)
            let bits = UInt(bitPattern: button)
            Gtk.onNotify(UnsafeMutableRawPointer(button), property: "active") { [weak self] in
                guard let self, !self.syncing, let raw = UnsafeMutableRawPointer(bitPattern: bits),
                    gtk_toggle_button_get_active(ptr(raw)) != 0
                else { return }
                self.onCalendar?(shows)
            }
            gtk_box_append(ptr(widget), button)
        }
        wearKey(calendar: false)
    }

    func show(calendar shows: Bool) {
        syncing = true
        gtk_toggle_button_set_active(ptr(shows ? calendar : list), 1)
        syncing = false
        wearKey(calendar: shows)
    }

    /// One key turns to the other of the two, so that is the one that wears it.
    private func wearKey(calendar shows: Bool) {
        list.wears(shows ? "chat.calendar" : nil)
        calendar.wears(shows ? nil : "chat.calendar")
    }
}

/// The calendar over the sidebar's rows: Month and Year with Today and the two chevrons, the
/// month's title as a menu that jumps, then six weeks of round days or the year's small months. It
/// draws a tally and a focus and says what was pressed; the window owns the focus and hands every
/// new one back through ``show(_:tally:)``. Every day is a button made once and dressed in place,
/// so a page costs no widgets, and the whole grid is one stop for Tab: the day or the month it stands
/// on, which the arrows move.
final class SidebarCalendarPanel: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    var onFocus: (@Sendable (ChatCalendarFocus) -> Void)?
    var dayMenu: (@Sendable (ChatDay, UnsafeMutablePointer<GtkWidget>, Double, Double) -> Void)?
    var monthMenu: (@Sendable (ChatMonth, UnsafeMutablePointer<GtkWidget>, Double, Double) -> Void)?

    private(set) var focus: ChatCalendarFocus
    private(set) var tally: ChatCalendarTally
    private let calendar = Calendar.current
    private var dark = true
    private var drawn = false
    private var awaitsKeyboard = false

    private let monthToggle = gtk_toggle_button_new_with_label(ChatCalendarMode.month.title)!
    private let yearToggle = gtk_toggle_button_new_with_label(ChatCalendarMode.year.title)!
    private var syncingMode = false
    private let todayButton = Gtk.button(ChatCalendarWords.today, css: ["flat", "cal-today-button"]) {}
    private let previousButton = gtk_button_new_from_icon_name("go-previous-symbolic")!
    private let nextButton = gtk_button_new_from_icon_name("go-next-symbolic")!
    private var titleButton: UnsafeMutablePointer<GtkWidget>?
    private let titleMonth = Gtk.word("", css: "cal-title")
    private let titleYear = Gtk.word("", css: "cal-title-year")
    private let widenButton = Gtk.button("", css: ["flat", "cal-widen"]) {}

    private let monthBox = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
    private var cells: [DayCell] = []
    private var cellDays: [ChatDay?] = Array(repeating: nil, count: 42)

    private let yearScroller = gtk_scrolled_window_new()!
    private let yearFacts = Gtk.label("", css: "cal-facts", wrap: true, selectable: false)
    private var minis: [MiniMonth] = []
    private var lastStep: TimeInterval = 0

    /// One day of the month grid: the round button, its number, and the dot that rolls up its
    /// rows' marks.
    private struct DayCell {
        let button: UnsafeMutablePointer<GtkWidget>
        let number: UnsafeMutablePointer<GtkWidget>
        let dot: UnsafeMutablePointer<GtkWidget>
        var classes: [String] = []
        var dotClass: String?
    }

    /// A month of Year: its name and count over seven columns of small squares.
    private struct MiniMonth {
        let box: UnsafeMutablePointer<GtkWidget>
        let name: UnsafeMutablePointer<GtkWidget>
        let count: UnsafeMutablePointer<GtkWidget>
        let header: UnsafeMutablePointer<GtkWidget>
        var squares: [UnsafeMutablePointer<GtkWidget>]
        var squareClasses: [[String]]
        var days: [ChatDay?]
        var month: ChatMonth
    }

    init(focus: ChatCalendarFocus) {
        self.focus = focus
        self.tally = .empty(today: ChatDay(Date(), calendar: .current))
        widget = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        Gtk.addClass(widget, "cal-panel")
        Gtk.margins(widget, top: 2, bottom: 4, leading: 10, trailing: 8)
        buildControls()
        buildTitle()
        buildMonth()
        buildYear()
        Gtk.onScroll(monthBox) { [weak self] dy in self?.wheel(dy) ?? false }
    }

    func show(_ next: ChatCalendarFocus, tally nextTally: ChatCalendarTally, dark nextDark: Bool) {
        guard !drawn || next != focus || nextTally != tally || nextDark != dark else { return }
        let held = hasTheKeyboard || awaitsKeyboard
        drawn = true
        focus = next
        tally = nextTally
        dark = nextDark
        render()
        if held { takeKeyboard() }
    }

    /// Year lists no rows, so it takes the sidebar's height and scrolls inside it.
    var fills: Bool { focus.mode == .year }

    // MARK: Building

    private func buildControls() {
        let modes = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(modes, "linked")
        Gtk.addClass(modes, "cal-modes")
        gtk_toggle_button_set_group(ptr(yearToggle), ptr(monthToggle))
        for (button, mode) in [(monthToggle, ChatCalendarMode.month), (yearToggle, .year)] {
            Gtk.addClass(button, "cal-mode")
            Tip.set(button, mode.title)
            let bits = UInt(bitPattern: button)
            Gtk.onNotify(UnsafeMutableRawPointer(button), property: "active") { [weak self] in
                guard let self, !self.syncingMode, let raw = UnsafeMutableRawPointer(bitPattern: bits),
                    gtk_toggle_button_get_active(ptr(raw)) != 0, self.focus.mode != mode
                else { return }
                self.step(.toggleMode)
            }
            gtk_box_append(ptr(modes), button)
        }
        modes.wears("calendar.mode")
        let spacer = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(spacer, 1)
        Gtk.connect(UnsafeMutableRawPointer(todayButton), "clicked") { [weak self] in self?.step(.today) }
        Tip.set(todayButton, ChatCalendarWords.today)
        todayButton.wears("calendar.today")
        previousButton.wears("calendar.previousPage")
        nextButton.wears("calendar.nextPage")
        for (button, step) in [(previousButton, ChatCalendarStep.previousPage), (nextButton, .nextPage)] {
            Gtk.addClass(button, "flat")
            Gtk.addClass(button, "cal-chevron")
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in self?.step(step) }
        }
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 2)
        for part in [modes, spacer, todayButton, previousButton, nextButton] { gtk_box_append(ptr(row), part) }
        gtk_box_append(ptr(widget), row)
    }

    private func buildTitle() {
        let button = Gtk.menuButton("", css: ["flat", "cal-title-button"]) { [weak self] in
            self?.jumpSections() ?? []
        }
        let face = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_box_append(ptr(face), titleMonth)
        gtk_box_append(ptr(face), titleYear)
        let arrow = gtk_image_new_from_icon_name("pan-down-symbolic")!
        Gtk.addClass(arrow, "cal-title-arrow")
        gtk_box_append(ptr(face), arrow)
        gtk_menu_button_set_child(op(button), face)
        gtk_widget_set_halign(button, GTK_ALIGN_START)
        Tip.set(button, Localized.text("Jumps to another month or year"))
        titleButton = button
        gtk_box_append(ptr(widget), button)
    }

    private func buildMonth() {
        let weekdays = gtk_grid_new()!
        gtk_grid_set_column_homogeneous(ptr(weekdays), 1)
        let names = ChatMonthLayout.weekdayNames(calendar: calendar)
        for (index, initial) in ChatMonthLayout.weekdayInitials(calendar: calendar).enumerated() {
            let label = Gtk.word(initial, css: "cal-weekday")
            gtk_label_set_xalign(op(label), 0.5)
            tailscode_set_accessible_label(label, names[index])
            gtk_grid_attach(ptr(weekdays), label, Int32(index), 0, 1, 1)
        }
        gtk_box_append(ptr(monthBox), weekdays)
        let grid = gtk_grid_new()!
        gtk_grid_set_column_homogeneous(ptr(grid), 1)
        gtk_grid_set_row_spacing(ptr(grid), 2)
        gtk_widget_set_size_request(grid, -1, Int32(ChatMonthLayout.fixedWeeks) * Self.dayHeight + 10)
        for index in 0..<42 {
            let cell = makeDayCell(index)
            gtk_grid_attach(ptr(grid), cell.button, Int32(index % 7), Int32(index / 7), 1, 1)
            cells.append(cell)
        }
        gtk_box_append(ptr(monthBox), grid)
        Gtk.connect(UnsafeMutableRawPointer(widenButton), "clicked") { [weak self] in
            guard let self else { return }
            self.choose(ChatCalendarFocus(month: self.focus.month))
        }
        gtk_widget_set_halign(widenButton, GTK_ALIGN_START)
        gtk_box_append(ptr(monthBox), widenButton)
        gtk_box_append(ptr(widget), monthBox)
    }

    private static let dayHeight: Int32 = 30

    private func makeDayCell(_ index: Int) -> DayCell {
        let button = gtk_button_new()!
        Gtk.addClass(button, "cal-day")
        gtk_widget_set_size_request(button, Self.dayHeight, Self.dayHeight)
        gtk_widget_set_halign(button, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        let overlay = gtk_overlay_new()!
        let number = Gtk.word("", css: "cal-number")
        gtk_label_set_xalign(op(number), 0.5)
        gtk_widget_set_halign(number, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(number, GTK_ALIGN_CENTER)
        gtk_overlay_set_child(op(overlay), number)
        let dot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(dot, "cal-dot")
        gtk_widget_set_halign(dot, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(dot, GTK_ALIGN_END)
        gtk_widget_set_can_target(dot, 0)
        gtk_widget_set_visible(dot, 0)
        gtk_overlay_add_overlay(op(overlay), dot)
        gtk_button_set_child(ptr(button), overlay)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            guard let self, let day = self.cellDays[index] else { return }
            self.choose(.showing(day))
        }
        let bits = UInt(bitPattern: button)
        Gtk.onRightClick(button) { [weak self] x, y in
            guard let self, let day = self.cellDays[index], day <= self.tally.bounds.today,
                let anchor = UnsafeMutablePointer<GtkWidget>(bitPattern: bits)
            else { return }
            self.dayMenu?(day, anchor, x, y)
        }
        return DayCell(button: button, number: number, dot: dot)
    }

    private func buildYear() {
        gtk_scrolled_window_set_policy(op(yearScroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_vexpand(yearScroller, 1)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.addClass(column, "cal-year")
        gtk_box_append(ptr(column), yearFacts)
        let flow = gtk_flow_box_new()!
        gtk_flow_box_set_selection_mode(op(flow), GTK_SELECTION_NONE)
        gtk_flow_box_set_homogeneous(op(flow), 1)
        gtk_flow_box_set_min_children_per_line(op(flow), 2)
        gtk_flow_box_set_max_children_per_line(op(flow), 4)
        gtk_flow_box_set_column_spacing(op(flow), 10)
        gtk_flow_box_set_row_spacing(op(flow), 10)
        gtk_box_append(ptr(column), flow)
        let year = focus.month.year
        for (index, month) in ChatMonth.months(of: year, calendar: calendar).enumerated() {
            let mini = makeMiniMonth(index, month: month)
            gtk_flow_box_append(op(flow), mini.box)
            minis.append(mini)
        }
        gtk_box_append(ptr(column), makeLegend())
        gtk_scrolled_window_set_child(op(yearScroller), column)
        gtk_box_append(ptr(widget), yearScroller)
    }

    private func makeMiniMonth(_ index: Int, month: ChatMonth) -> MiniMonth {
        let box = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 3)
        Gtk.addClass(box, "cal-mini")
        let header = gtk_button_new()!
        Gtk.addClass(header, "flat")
        Gtk.addClass(header, "cal-mini-header")
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        let name = Gtk.word("", css: "cal-mini-name")
        let count = Gtk.word("", css: "cal-mini-count")
        gtk_widget_set_hexpand(name, 1)
        gtk_label_set_xalign(op(count), 1)
        gtk_box_append(ptr(line), name)
        gtk_box_append(ptr(line), count)
        gtk_button_set_child(ptr(header), line)
        Gtk.connect(UnsafeMutableRawPointer(header), "clicked") { [weak self] in
            guard let self else { return }
            self.choose(ChatCalendarFocus(month: self.minis[index].month))
        }
        let headerBits = UInt(bitPattern: header)
        Gtk.onRightClick(header) { [weak self] x, y in
            guard let self, let anchor = UnsafeMutablePointer<GtkWidget>(bitPattern: headerBits) else { return }
            self.monthMenu?(self.minis[index].month, anchor, x, y)
        }
        gtk_box_append(ptr(box), header)
        let grid = gtk_grid_new()!
        gtk_grid_set_row_spacing(ptr(grid), 2)
        gtk_grid_set_column_spacing(ptr(grid), 2)
        var squares: [UnsafeMutablePointer<GtkWidget>] = []
        for cell in 0..<42 {
            let square = gtk_button_new()!
            Gtk.addClass(square, "cal-square")
            gtk_widget_set_size_request(square, 10, 10)
            gtk_widget_set_focusable(square, 0)
            Gtk.connect(UnsafeMutableRawPointer(square), "clicked") { [weak self] in
                guard let self, let day = self.minis[index].days[cell] else { return }
                self.choose(.showing(day))
            }
            let squareBits = UInt(bitPattern: square)
            Gtk.onRightClick(square) { [weak self] x, y in
                guard let self, let day = self.minis[index].days[cell],
                    let anchor = UnsafeMutablePointer<GtkWidget>(bitPattern: squareBits)
                else { return }
                self.dayMenu?(day, anchor, x, y)
            }
            gtk_grid_attach(ptr(grid), square, Int32(cell % 7), Int32(cell / 7), 1, 1)
            squares.append(square)
        }
        gtk_box_append(ptr(box), grid)
        return MiniMonth(
            box: box, name: name, count: count, header: header, squares: squares,
            squareClasses: Array(repeating: [], count: 42), days: Array(repeating: nil, count: 42), month: month)
    }

    private func makeLegend() -> UnsafeMutablePointer<GtkWidget> {
        let legend = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 3)
        gtk_widget_set_halign(legend, GTK_ALIGN_END)
        gtk_box_append(ptr(legend), Gtk.word(ChatCalendarWords.fewer, css: "cal-legend"))
        for level in 0...4 {
            let square = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
            Gtk.addClass(square, "cal-swatch")
            Gtk.addClass(square, "cal-l\(level)")
            gtk_widget_set_size_request(square, 10, 10)
            gtk_widget_set_valign(square, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(legend), square)
        }
        gtk_box_append(ptr(legend), Gtk.word(ChatCalendarWords.more, css: "cal-legend"))
        return legend
    }

    // MARK: Drawing

    private func render() {
        let month = focus.mode == .month
        let bounds = tally.bounds
        syncingMode = true
        gtk_toggle_button_set_active(ptr(month ? monthToggle : yearToggle), 1)
        syncingMode = false
        gtk_label_set_text(
            op(titleMonth),
            month
                ? ChatCalendarWords.monthName(focus.month, calendar: calendar)
                : ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar))
        gtk_label_set_text(op(titleYear), ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar))
        gtk_widget_set_visible(titleYear, month ? 1 : 0)
        if let titleButton {
            tailscode_set_accessible_label(
                titleButton,
                month
                    ? ChatCalendarWords.monthTitle(focus.month, calendar: calendar)
                    : ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar))
        }
        gtk_widget_set_sensitive(todayButton, month && focus.day == bounds.today ? 0 : 1)
        gtk_widget_set_sensitive(
            previousButton, focus.stepped(.previousPage, bounds: bounds, calendar: calendar) != focus ? 1 : 0)
        gtk_widget_set_sensitive(
            nextButton, focus.stepped(.nextPage, bounds: bounds, calendar: calendar) != focus ? 1 : 0)
        let previousWord = month ? ChatCalendarWords.previousMonth : ChatCalendarWords.previousYear
        let nextWord = month ? ChatCalendarWords.nextMonth : ChatCalendarWords.nextYear
        tailscode_set_accessible_label(previousButton, previousWord)
        tailscode_set_accessible_label(nextButton, nextWord)
        Tip.set(previousButton, previousWord)
        Tip.set(nextButton, nextWord)
        gtk_widget_set_visible(monthBox, month ? 1 : 0)
        gtk_widget_set_visible(yearScroller, month ? 0 : 1)
        if month { renderMonth() } else { renderYear() }
    }

    private func renderMonth() {
        let layout = focus.month.layout(calendar: calendar)
        let today = tally.bounds.today
        let stand = focus.standing(bounds: tally.bounds, calendar: calendar)
        for index in 0..<42 {
            let day = layout.day(atCell: index)
            cellDays[index] = day
            var cell = cells[index]
            guard let day else {
                dress(&cell, classes: ["cal-blank"], dot: nil)
                gtk_widget_set_visible(cell.button, 0)
                cells[index] = cell
                continue
            }
            gtk_widget_set_visible(cell.button, 1)
            gtk_label_set_text(op(cell.number), "\(day.day)")
            let facts = tally.facts(day)
            let future = day > today
            let chosen = focus.day == day
            let level = future ? 0 : tally.level(of: day)
            var classes = future ? ["cal-future"] : ["cal-l\(level)"]
            if chosen { classes.append("cal-chosen") }
            if day == today { classes.append("cal-is-today") }
            if !chosen, ChatHeatInk.isDeep(level, dark: dark) { classes.append("cal-deep") }
            let dot: String? =
                switch facts.mark {
                case .needsYou: "cal-dot-wait"
                case .unread: "cal-dot-unread"
                case nil: nil
                }
            dress(&cell, classes: classes, dot: future ? nil : dot)
            gtk_widget_set_can_target(cell.button, future ? 0 : 1)
            gtk_widget_set_focusable(cell.button, day == stand ? 1 : 0)
            gtk_widget_set_sensitive(cell.button, future ? 0 : 1)
            let spoken = ChatCalendarWords.spoken(day, facts: facts, isToday: day == today, calendar: calendar)
            tailscode_set_accessible_label(cell.button, spoken)
            Tip.set(
                cell.button,
                future ? ChatCalendarWords.day(day, calendar: calendar) : ChatCalendarWords.tip(day, facts: facts, calendar: calendar))
            cells[index] = cell
        }
        gtk_widget_set_visible(widenButton, focus.day == nil ? 0 : 1)
        gtk_button_set_label(ptr(widenButton), ChatCalendarWords.allOf(focus.month, calendar: calendar))
    }

    private func dress(_ cell: inout DayCell, classes: [String], dot: String?) {
        if cell.classes != classes {
            for name in cell.classes where !classes.contains(name) { Gtk.removeClass(cell.button, name) }
            for name in classes where !cell.classes.contains(name) { Gtk.addClass(cell.button, name) }
            cell.classes = classes
        }
        guard cell.dotClass != dot else { return }
        if let old = cell.dotClass { Gtk.removeClass(cell.dot, old) }
        if let dot { Gtk.addClass(cell.dot, dot) }
        gtk_widget_set_visible(cell.dot, dot == nil ? 0 : 1)
        cell.dotClass = dot
    }

    private func renderYear() {
        let year = focus.month.year
        let today = tally.bounds.today
        gtk_label_set_text(op(yearFacts), ChatCalendarWords.yearLine(tally.yearFacts(year, calendar: calendar), calendar: calendar))
        for (index, month) in ChatMonth.months(of: year, calendar: calendar).enumerated() where index < minis.count {
            var mini = minis[index]
            mini.month = month
            let span = tally.span(month)
            gtk_label_set_text(op(mini.name), ChatCalendarWords.shortMonthName(month, calendar: calendar))
            gtk_label_set_text(op(mini.count), span.chats > 0 ? ChatListStatus.count(span.chats) : "")
            if month == today.chatMonth { Gtk.addClass(mini.name, "cal-mini-now") } else { Gtk.removeClass(mini.name, "cal-mini-now") }
            let started = month <= today.chatMonth
            gtk_widget_set_sensitive(mini.header, started ? 1 : 0)
            gtk_widget_set_focusable(mini.header, month == focus.month ? 1 : 0)
            tailscode_set_accessible_label(mini.header, ChatCalendarWords.spoken(month, span: span, calendar: calendar))
            Tip.set(mini.header, ChatCalendarWords.monthLine(month, span: span, calendar: calendar))
            let layout = month.layout(calendar: calendar)
            for cell in 0..<42 {
                let square = mini.squares[cell]
                let day = layout.day(atCell: cell)
                let shown = day.map { $0 <= today } ?? false
                mini.days[cell] = shown ? day : nil
                var classes: [String]
                if let day, shown {
                    classes = ["cal-l\(tally.level(of: day))"]
                    if day == today { classes.append("cal-is-today") }
                    if focus.day == day { classes.append("cal-chosen") }
                } else {
                    classes = ["cal-blank"]
                }
                let old = mini.squareClasses[cell]
                if old != classes {
                    for name in old where !classes.contains(name) { Gtk.removeClass(square, name) }
                    for name in classes where !old.contains(name) { Gtk.addClass(square, name) }
                    mini.squareClasses[cell] = classes
                }
                gtk_widget_set_visible(square, shown ? 1 : 0)
                if let day, shown {
                    let facts = tally.facts(day)
                    Tip.set(square, ChatCalendarWords.tip(day, facts: facts, calendar: calendar))
                    tailscode_set_accessible_label(
                        square, ChatCalendarWords.spoken(day, facts: facts, isToday: day == today, calendar: calendar))
                } else {
                    Tip.set(square, nil)
                }
            }
            minis[index] = mini
        }
    }

    // MARK: Presses

    /// A day's menu over its cell, as a secondary click on it opens it.
    func openMenu(on day: ChatDay) {
        guard focus.mode == .month, let index = cellDays.firstIndex(of: day) else { return }
        let button = cells[index].button
        dayMenu?(day, button, Double(gtk_widget_get_width(button)) / 2, Double(gtk_widget_get_height(button)) / 2)
    }

    func choose(_ next: ChatCalendarFocus) {
        guard next != focus else { return }
        onFocus?(next)
    }

    func step(_ step: ChatCalendarStep) {
        let next = focus.stepped(step, bounds: tally.bounds, calendar: calendar)
        guard next != focus else {
            if step == .previousPage || step == .nextPage, let display = gdk_display_get_default() {
                gdk_display_beep(display)
            }
            return
        }
        onFocus?(next)
    }

    /// Whether the keyboard is on the grid, and not on one of the buttons around it.
    var hasTheKeyboard: Bool {
        guard let root = gtk_widget_get_root(widget), let place = gtk_root_get_focus(root) else { return false }
        return cells.contains { $0.button == place } || minis.contains { $0.header == place }
    }

    /// Puts the keyboard on the day or the month the grid stands on, once that is drawn.
    func takeKeyboard() {
        awaitsKeyboard = !drawn
        guard drawn, let stop else { return }
        gtk_widget_grab_focus(stop)
    }

    func move(_ way: ChatCalendarKey.Way) {
        choose(focus.moved(way, columns: monthsPerRow, bounds: tally.bounds, calendar: calendar))
    }

    private var stop: UnsafeMutablePointer<GtkWidget>? {
        guard focus.mode == .month else { return minis.first { $0.month == focus.month }?.header }
        let day = focus.standing(bounds: tally.bounds, calendar: calendar)
        return cellDays.firstIndex(of: day).map { cells[$0].button }
    }

    /// How many months of a year stand side by side, which the width of the column decides.
    private var monthsPerRow: Int {
        func top(_ mini: MiniMonth) -> Float {
            var bounds = graphene_rect_t()
            _ = gtk_widget_compute_bounds(mini.box, yearScroller, &bounds)
            return bounds.origin.y
        }
        guard let first = minis.first.map(top) else { return 1 }
        return minis.prefix { abs(top($0) - first) < 1 }.count
    }

    /// A wheel over the month pages it, a notch a month, the way a desktop calendar turns.
    private func wheel(_ dy: Double) -> Bool {
        guard dy != 0 else { return false }
        let now = Date.timeIntervalSinceReferenceDate
        guard now - lastStep > 0.18 else { return true }
        lastStep = now
        step(dy > 0 ? .nextPage : .previousPage)
        return true
    }

    /// The title's menu: in Month, this year's months that had chats and every other year's
    /// under its heading; in Year, the years.
    private func jumpSections() -> [Gtk.MenuSection] {
        if focus.mode == .year {
            return [
                Gtk.MenuSection(
                    heading: nil,
                    rows: tally.activeYears.map { year in
                        Gtk.MenuRow(
                            title: ChatCalendarWords.yearTitle(year, calendar: calendar),
                            detail: ChatCalendarWords.chats(tally.span(year: year).chats),
                            on: year == focus.month.year,
                            action: { [weak self] in
                                Gtk.onMain { [weak self] in
                                    self?.choose(ChatCalendarFocus(mode: .year, month: ChatMonth(year: year, month: 12)))
                                }
                            })
                    })
            ]
        }
        return tally.activeYears.map { year in
            let months = ChatMonth.months(of: year, calendar: calendar).reversed().filter { tally.span($0).chats > 0 }
            return Gtk.MenuSection(
                heading: ChatCalendarWords.yearTitle(year, calendar: calendar),
                rows: months.map { month in
                    Gtk.MenuRow(
                        title: ChatCalendarWords.monthName(month, calendar: calendar),
                        detail: ChatCalendarWords.chats(tally.span(month).chats),
                        on: month == focus.month,
                        action: { [weak self] in
                            Gtk.onMain { [weak self] in
                                guard let self else { return }
                                self.choose(ChatCalendarFocus(month: month, day: self.tally.latestDay(in: month)))
                            }
                        })
                })
        }
    }
}

/// Which steps of the tint are dark enough to want light ink on them.
enum ChatHeatInk {
    static func isDeep(_ level: Int, dark: Bool) -> Bool { level >= 4 || (level == 3 && !dark) }
}
