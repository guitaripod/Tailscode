import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension MainWindow {
    /// The calendar over the rows at `focus`, or moved there when it already shows.
    ///
    /// - Parameter entry: a chat to bring into view once its day is listed.
    func openCalendar(at focus: ChatCalendarFocus, revealing entry: SessionEntry? = nil) {
        if searchBoard != nil || searchRunning { leaveTranscriptSearch(render: false) }
        showingArchive = false
        let opening = calendarFocus == nil
        calendarFocus = focus
        if opening { installCalendarPanel() }
        arrangeCalendar()
        lastSidebar = nil
        sidebarScrollTarget = 0
        renderSidebar()
        if let entry { revealInCalendar(entry) }
    }

    func closeCalendar() {
        guard calendarFocus != nil else { return }
        calendarFocus = nil
        calendarTally = nil
        calendarRows = []
        if let panel = calendarPanel { gtk_box_remove(ptr(calendarSlot), panel.widget) }
        calendarPanel = nil
        arrangeCalendar()
        calendarToggle.show(calendar: false)
        lastSidebar = nil
        sidebarScrollTarget = 0
        renderSidebar()
    }

    func setCalendar(_ shows: Bool) {
        guard shows != (calendarFocus != nil) else { return }
        if shows { openCalendar(at: .today()) } else { closeCalendar() }
    }

    func showCalendar(_ next: ChatCalendarFocus) {
        guard let focus = calendarFocus, next != focus else { return }
        calendarFocus = next
        if next.mode != focus.mode { arrangeCalendar() }
        lastSidebar = nil
        sidebarScrollTarget = 0
        renderSidebar()
    }

    /// C: the calendar at the day of the chat under the cursor, with the keyboard on that day, or the list
    /// again and the keyboard where it was before.
    func toggleCalendar() -> Bool {
        guard calendarFocus == nil else {
            let held = calendarPanel?.hasTheKeyboard == true
            closeCalendar()
            if held { focus(calendarCameFrom) }
            return true
        }
        calendarCameFrom = focused
        if !paneShown(.sidebar) { togglePane(.sidebar) }
        let entry = visible.indices.contains(cursor) ? visible[cursor].entries.first : nil
        openCalendar(at: entry.map { .showing(ChatCalendarFiling.home(of: $0)) } ?? .today(), revealing: entry)
        focused = .chats
        calendarPanel?.takeKeyboard()
        return true
    }

    func calendarTakesArrow(keyval: UInt32, state: UInt32) -> Bool {
        state & (Keymap.control | Keymap.shift | KeyChord.altMask) == 0 && walksCalendar(ChatCalendarKey(keyval: keyval))
    }

    /// While the calendar's grid has the keyboard, the keys that move through a conversation walk its days
    /// and the one that opens a chat goes to the chats of the day it stands on.
    func walksCalendar(_ key: ChatCalendarKey?) -> Bool {
        guard let key, let calendarPanel, let shown = calendarFocus, calendarPanel.hasTheKeyboard else { return false }
        switch key {
        case .move(let way): calendarPanel.move(way)
        case .step(let step): calendarPanel.step(step)
        case .enter where shown.mode == .year: calendarPanel.choose(ChatCalendarFocus(month: shown.month))
        case .enter: enterListedChats()
        }
        return true
    }

    /// h, l, H, L, t and M while the calendar shows; nothing otherwise, so the keys stay free.
    func stepCalendar(_ step: ChatCalendarStep) -> Bool {
        guard let calendarPanel else { return false }
        calendarPanel.step(step)
        return true
    }

    /// Keeps what a walk read by day and hands the panel the focus with it.
    func takeCalendar(_ walk: SidebarWalk) {
        calendarToggle.show(calendar: calendarFocus != nil)
        guard let tally = walk.tally, let focus = calendarFocus else { return }
        calendarTally = tally
        calendarRows = walk.calendarRows
        calendarPanel?.show(focus, tally: tally, dark: MatrixTheme.palette.isDark)
    }

    private func installCalendarPanel() {
        guard calendarPanel == nil, let focus = calendarFocus else { return }
        let panel = SidebarCalendarPanel(focus: focus)
        panel.onFocus = { [weak self] next in Gtk.onMain { [weak self] in self?.showCalendar(next) } }
        panel.dayMenu = { [weak self] day, widget, x, y in
            self?.presentCalendarMenu(for: .showing(day), on: widget, x: x, y: y)
        }
        panel.monthMenu = { [weak self] month, widget, x, y in
            self?.presentCalendarMenu(for: ChatCalendarFocus(month: month), on: widget, x: x, y: y)
        }
        gtk_box_append(ptr(calendarSlot), panel.widget)
        calendarPanel = panel
    }

    /// Year lists no rows, so it takes the whole column and the rows step aside until Month.
    private func arrangeCalendar() {
        let year = calendarFocus?.mode == .year
        if let sidebarListOverlay { gtk_widget_set_visible(sidebarListOverlay, year ? 0 : 1) }
        gtk_widget_set_vexpand(calendarSlot, year ? 1 : 0)
    }

    private func revealInCalendar(_ entry: SessionEntry) {
        let key = ChatSelection.key(entry)
        guard let index = visible.firstIndex(where: { $0.key == key }) else { return }
        cursor = index
        revealCursorRow()
    }

    /// A row's way into the calendar, at the day it last moved.
    func showInCalendarRow(_ entry: SessionEntry) -> (title: String, detail: String?, action: @Sendable () -> Void) {
        let day = ChatCalendarFiling.home(of: entry)
        return (
            ChatCalendarWords.showInCalendar, ChatCalendarWords.day(day),
            { [weak self] in Gtk.onMain { [weak self] in self?.openCalendar(at: .showing(day), revealing: entry) } }
        )
    }

    /// What a right-clicked day or month offers: to show it, to read what is new in it, to mark
    /// its chats for the bulk verbs, to copy them as a plain list, and to open them as one split.
    /// Each names its key or what it reaches in its hover line.
    func presentCalendarMenu(
        for focus: ChatCalendarFocus, on widget: UnsafeMutablePointer<GtkWidget>, x: Double, y: Double
    ) {
        let menu = calendarMenu(for: focus)
        let wrapped = menu.sections.map { run in
            run.map { row -> CalendarMenuRow in
                let action = row.action
                return (row.title, row.detail, { Gtk.onMain { action() } })
            }
        }
        Gtk.contextMenu(on: widget, x: x, y: y, heading: menu.heading, sections: wrapped)
    }

    typealias CalendarMenuRow = (title: String, detail: String?, action: @Sendable () -> Void)

    private func calendarMenu(for focus: ChatCalendarFocus) -> (heading: String, sections: [[CalendarMenuRow]]) {
        let order = ChatListSettingsStore.current.grouping.recentOrder
        let sections = ChatCalendarFiling.sections(calendarRows, focus: focus, order: order)
        let rows = sections.flatMap(\.1)
        let tally = calendarTally ?? .empty(today: ChatDay(Date(), calendar: .current))
        typealias Row = CalendarMenuRow
        let header: String
        let show: Row
        if let day = focus.day {
            header = ChatCalendarWords.tip(day, facts: tally.facts(day))
            show = (ChatCalendarWords.showDay, Localized.text("Return"), { [weak self] in self?.showCalendar(focus) })
        } else {
            header = ChatCalendarWords.monthLine(focus.month, span: tally.span(focus.month))
            show = (ChatCalendarWords.show(focus.month), nil, { [weak self] in self?.showCalendar(focus) })
        }
        var first: [Row] = [show]
        let unread = rows.filter(\.unread)
        if !unread.isEmpty {
            first.append(
                (ChatCalendarWords.markRead(unread.count), nil,
                 { [weak self] in
                     for row in unread { SessionSeenStore.markSeen(row.entry.session.id) }
                     self?.renderSidebar()
                 }))
        }
        var second: [Row] = []
        var third: [Row] = []
        if !rows.isEmpty {
            second.append(
                (ChatCalendarWords.selectThese, Localized.text("Marks them for the bulk verbs"),
                 { [weak self] in
                     guard let self else { return }
                     self.showCalendar(focus)
                     for row in rows { self.marks.insert(row.entry) }
                     self.lastSidebar = nil
                     self.renderSidebar()
                 }))
            second.append(
                (ChatCalendarWords.copyAsList, Localized.text("The date, then a line per chat"),
                 { [weak self] in
                     Gtk.copyToClipboard(ChatCalendarWords.copyList(sections: sections))
                     self?.toast(Localized.text("Copied"))
                 }))
            for arrangement in SplitEven.offers(count: rows.count) {
                third.append(
                    ("\(arrangement.glyph) \(ChatCalendarWords.openInSplits) · \(arrangement.title)",
                     arrangement.caption(count: rows.count),
                     { [weak self] in self?.openSplit(rows.map(\.entry), as: arrangement) }))
            }
        }
        return (header, [first, second, third])
    }

    /// `calendar=day|month|year|past|off|fixture|menu` for the harness: the calendar opened on
    /// today, all of this month, the year, a day a fortnight back, or closed; `fixture` lists the
    /// seeded year and a half of chats in place of the fleet, with their read marks, and `menu`
    /// opens the shown day's menu over its cell and says its rows.
    func driveCalendar(_ argument: String) {
        let today = ChatDay(Date(), calendar: .current)
        switch argument {
        case "off": closeCalendar()
        case "fixture":
            let models = ChatCalendarFixture.models()
            SessionSeenStore.markSeen(models.filter { !$0.unread }.map(\.entry.session.id))
            for model in models where model.unread {
                SessionSeenStore.markUnread(model.entry.session.id, updatedAt: model.entry.session.updatedAt)
            }
            calendarFixture = models.map(\.entry)
            noteListingMoved()
            renderSidebar()
        case "menu":
            let day = calendarFocus?.day ?? today
            calendarPanel?.openMenu(on: day)
            reportCalendarMenu(.showing(day))
        case "month": openCalendar(at: ChatCalendarFocus(month: today.chatMonth))
        case "year": openCalendar(at: ChatCalendarFocus(mode: .year, month: today.chatMonth))
        case "past": openCalendar(at: .showing(ChatCalendarFixture.showcaseDay()))
        default: openCalendar(at: .today())
        }
        let focus = calendarFocus.map { "\($0.mode.rawValue) \($0.month.key) \($0.day?.key ?? "all")" } ?? "list"
        FileHandle.standardOutput.write(
            Data("CALENDAR \(focus) rows=\(visible.count) days=\(calendarTally?.days.count ?? 0)\n".utf8))
    }

    /// `CALMENU heading: row [hover] | row || next run`, the shown day's menu as words, since a
    /// headless display never paints the popover itself.
    private func reportCalendarMenu(_ focus: ChatCalendarFocus) {
        let menu = calendarMenu(for: focus)
        let runs = menu.sections.filter { !$0.isEmpty }.map { run in
            run.map { "\($0.title)\($0.detail.map { " [\($0)]" } ?? "")" }.joined(separator: " | ")
        }
        FileHandle.standardOutput.write(Data("CALMENU \(menu.heading): \(runs.joined(separator: " || "))\n".utf8))
    }

    /// A time heading's secondary click: the calendar where its rows are. The menu hangs from the
    /// list, which outlives the heading a redraw may replace.
    func offerCalendar(on heading: UnsafeMutablePointer<GtkWidget>, opening bucket: RecentBucket) {
        let held = Gtk.WeakWidget(heading)
        Gtk.onRightClick(heading) { [weak self] x, y in
            Gtk.onMain { [weak self] in
                guard let self, let row = held.widget else { return }
                let top = tailscode_widget_offset_y(row, self.sidebarList)
                let key: String? = self.shortcuts.spelled("chat.calendar", on: .linux)
                Gtk.contextMenu(
                    on: self.sidebarList, x: x + 4, y: max(0, top) + y,
                    rows: [
                        (ChatCalendarWords.showInCalendar, key,
                         { @Sendable [weak self] in Gtk.onMain { [weak self] in self?.openCalendar(at: .opening(bucket)) } })
                    ])
            }
        }
    }
}
