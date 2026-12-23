import AppKit
import CodingAgentKit
import TailscodeCore

/// List and Calendar under the search field, with Month and Year beside them while the calendar
/// shows: the two ways the sidebar files the same chats.
@MainActor
final class SidebarCalendarBar: NSView {
    var onCalendar: ((Bool) -> Void)?
    var onMode: ((ChatCalendarMode) -> Void)?
    /// List or Calendar as two icons, which the sidebar seats beside the search field and the
    /// filter button, the way the Linux list does; the bar itself holds Month and Year and folds
    /// away while the list shows.
    let arrangement = NSSegmentedControl()
    private let modes = NSSegmentedControl()
    private var folded: NSLayoutConstraint?

    init() {
        super.init(frame: .zero)
        configure(
            arrangement,
            segments: [
                (ChatCalendarWords.list, "list.bullet"), (ChatCalendarWords.calendar, "calendar"),
            ], action: #selector(arrangementChanged))
        arrangement.setToolTip(ChatCalendarWords.list, forSegment: 0)
        arrangement.setToolTip(ChatCalendarWords.calendar, forSegment: 1)
        arrangement.setAccessibilityLabel(ChatListSettingsWords.groupTitle)
        modes.setAccessibilityLabel(ChatCalendarWords.calendar)
        for index in 0..<2 {
            arrangement.setLabel("", forSegment: index)
            arrangement.setWidth(26, forSegment: index)
        }
        arrangement.controlSize = .regular
        arrangement.translatesAutoresizingMaskIntoConstraints = false
        arrangement.setContentHuggingPriority(.required, for: .horizontal)
        configure(
            modes, segments: [(ChatCalendarMode.month.title, nil), (ChatCalendarMode.year.title, nil)],
            action: #selector(modeChanged))
        modes.setToolTip(ChatCalendarMode.month.title, forSegment: 0)
        modes.setToolTip(ChatCalendarMode.year.title, forSegment: 1)
        let row = NSStackView(views: [NSView(), modes])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        let fits = row.bottomAnchor.constraint(equalTo: bottomAnchor)
        fits.priority = .defaultHigh
        fits.isActive = true
        clipsToBounds = true
        folded = heightAnchor.constraint(equalToConstant: 0)
        show(calendar: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func configure(_ control: NSSegmentedControl, segments: [(String, String?)], action: Selector) {
        control.segmentCount = segments.count
        control.trackingMode = .selectOne
        control.controlSize = .small
        control.segmentStyle = .automatic
        for (index, segment) in segments.enumerated() {
            control.setLabel(segment.0, forSegment: index)
            if let symbol = segment.1 {
                control.setImage(
                    NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                        .withSymbolConfiguration(.init(pointSize: 10, weight: .medium)),
                    forSegment: index)
                control.setImageScaling(.scaleProportionallyDown, forSegment: index)
            }
            control.setWidth(0, forSegment: index)
        }
        control.target = self
        control.action = action
    }

    func show(calendar focus: ChatCalendarFocus?) {
        arrangement.selectedSegment = focus == nil ? 0 : 1
        modes.isHidden = focus == nil
        folded?.isActive = focus == nil
        modes.selectedSegment = focus?.mode == .year ? 1 : 0
        for index in 0..<2 {
            arrangement.wears(index == arrangement.selectedSegment ? nil : .shortcut("chat.calendar"), onChoice: index)
            modes.wears(index == modes.selectedSegment ? nil : .shortcut("calendar.mode"), onChoice: index)
        }
    }

    @objc private func arrangementChanged() { onCalendar?(arrangement.selectedSegment == 1) }

    @objc private func modeChanged() { onMode?(modes.selectedSegment == 1 ? .year : .month) }
}

extension SidebarViewController {
    /// The calendar over the rows at `focus`, or moved there when it already shows.
    ///
    /// - Parameter entry: a chat to bring into view once its day is listed.
    func openCalendar(at focus: ChatCalendarFocus, revealing entry: SessionEntry? = nil) {
        if showingArchive { showingArchive = false }
        let opening = calendarFocus == nil
        calendarFocus = focus
        if opening { installCalendarPanel() }
        arrangeCalendar()
        listNeedsRebuild = true
        render()
        if let entry { revealInCalendar(entry) } else { tableView.scrollRowToVisible(0) }
    }

    #if DEBUG
        /// `TAILSCODE_CALENDAR=day|month|year|past`: the sidebar opens on the calendar, so `--shot`
        /// can draw it from a Mac nobody is sitting at; `TAILSCODE_CALENDAR_FIXTURE=1` lists the
        /// seeded chats, with their read marks, in place of the fleet.
        func openCalendarIfAsked() {
            let environment = ProcessInfo.processInfo.environment
            guard calendarFocus == nil, let mode = environment["TAILSCODE_CALENDAR"] else { return }
            if environment["TAILSCODE_CALENDAR_FIXTURE"] != nil { listCalendarFixture() }
            let today = ChatDay(Date(), calendar: .current)
            switch mode {
            case "year": openCalendar(at: ChatCalendarFocus(mode: .year, month: today.chatMonth))
            case "month": openCalendar(at: ChatCalendarFocus(month: today.chatMonth))
            case "past": openCalendar(at: .showing(ChatCalendarFixture.showcaseDay()))
            default: openCalendar(at: .today())
            }
        }

        private func listCalendarFixture() {
            let models = ChatCalendarFixture.models()
            SessionSeenStore.markSeen(models.filter { !$0.unread }.map(\.entry.session.id))
            for model in models where model.unread {
                SessionSeenStore.markUnread(model.entry.session.id, updatedAt: model.entry.session.updatedAt)
            }
            calendarFixture = models.map(\.entry)
        }
    #endif

    func closeCalendar() {
        guard calendarFocus != nil else { return }
        calendarFocus = nil
        calendarTally = nil
        calendarRows = []
        calendarPanel?.removeFromSuperview()
        calendarPanel = nil
        arrangeCalendar()
        calendarBar.show(calendar: nil)
        listNeedsRebuild = true
        render()
    }

    func setCalendar(_ shows: Bool) {
        guard shows != (calendarFocus != nil) else { return }
        if shows { openCalendar(at: .today()) } else { closeCalendar() }
    }

    func chooseCalendarMode(_ mode: ChatCalendarMode) {
        guard let focus = calendarFocus, focus.mode != mode else { return }
        showCalendar(focus.stepped(.toggleMode, bounds: calendarTally?.bounds ?? .init(first: focus.month, today: ChatDay(Date(), calendar: .current))))
    }

    func showCalendar(_ next: ChatCalendarFocus) {
        guard let focus = calendarFocus, next != focus else { return }
        calendarFocus = next
        if next.mode != focus.mode { arrangeCalendar() }
        listNeedsRebuild = true
        render()
        tableView.scrollRowToVisible(0)
    }

    /// C: the calendar at the day of the chat under the cursor, or the list again.
    func toggleCalendar() -> Bool {
        guard calendarFocus == nil else {
            closeCalendar()
            return true
        }
        let entry = visible.indices.contains(cursor) ? visible[cursor].entries.first : nil
        openCalendar(at: entry.map { .showing(ChatCalendarFiling.home(of: $0)) } ?? .today(), revealing: entry)
        return true
    }

    /// Whether the keyboard is on the calendar's grid.
    var calendarHasTheKeyboard: Bool {
        calendarPanel.map { $0.window?.firstResponder === $0.canvas } ?? false
    }

    func giveCalendarTheKeyboard() {
        guard let calendarPanel else { return }
        view.window?.makeFirstResponder(calendarPanel.canvas)
    }

    /// While the calendar's grid has the keyboard, the keys that move through a conversation walk its days
    /// and the one that opens a chat goes to the chats of the day it stands on.
    func walksCalendar(_ action: KeyAction) -> Bool {
        guard calendarHasTheKeyboard, let calendarPanel, let key = ChatCalendarKey(action) else { return false }
        calendarPanel.take(key)
        return true
    }

    func stepCalendar(_ step: ChatCalendarStep) -> Bool {
        guard let calendarPanel else { return false }
        calendarPanel.step(step)
        return true
    }

    /// Keeps what a walk read by day and hands the panel the focus with it.
    func takeCalendar(_ walk: SidebarWalk) {
        calendarBar.show(calendar: calendarFocus)
        guard let tally = walk.tally, let focus = calendarFocus else { return }
        calendarTally = tally
        calendarRows = walk.calendarRows
        calendarPanel?.show(focus, tally: tally)
    }

    private func installCalendarPanel() {
        guard calendarPanel == nil, let focus = calendarFocus else { return }
        let panel = SidebarCalendarPanel(focus: focus)
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.onFocus = { [weak self] next in self?.showCalendar(next) }
        panel.onEnter = { [weak self] in self?.enterListedChats() }
        panel.dayMenu = { [weak self] day in self?.calendarMenu(for: .showing(day)) }
        panel.monthMenu = { [weak self] month in self?.calendarMenu(for: ChatCalendarFocus(month: month)) }
        view.addSubview(panel)
        calendarPanel = panel
    }

    /// Stacks the calendar over the rows, or gives Year the whole height, which lists no rows.
    private func arrangeCalendar() {
        NSLayoutConstraint.deactivate(calendarEdges)
        calendarEdges = []
        guard let panel = calendarPanel, let focus = calendarFocus, let footer = sidebarFooter else {
            listTop?.isActive = true
            scrollView.isHidden = false
            return
        }
        listTop?.isActive = false
        var edges = [
            panel.topAnchor.constraint(equalTo: filterStatus.bottomAnchor, constant: 2),
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: panel.bottomAnchor, constant: 2),
        ]
        if focus.mode == .year {
            edges.append(panel.bottomAnchor.constraint(lessThanOrEqualTo: footer.topAnchor, constant: -MacTheme.Spacing.xs))
        }
        scrollView.isHidden = focus.mode == .year
        calendarEdges = edges
        NSLayoutConstraint.activate(edges)
    }

    private func revealInCalendar(_ entry: SessionEntry) {
        let key = ChatSelection.key(entry)
        guard let index = rows.firstIndex(where: { row in
            if case .session(let model, _, _) = row { return ChatSelection.key(model.entry) == key }
            return false
        }) else { return }
        tableView.scrollRowToVisible(index)
        cursor = visible.firstIndex { $0.key == key } ?? cursor
    }

    /// What a right-clicked day or month offers: to show it, to read what is new in it, to hold
    /// its chats for the bulk verbs, to copy them as a plain list, and to open them as one split.
    func calendarMenu(for focus: ChatCalendarFocus) -> NSMenu {
        let order = ChatListSettingsStore.current.grouping.recentOrder
        let sections = ChatCalendarFiling.sections(calendarRows, focus: focus, order: order)
        let rows = sections.flatMap(\.1)
        let tally = calendarTally ?? .empty(today: ChatDay(Date(), calendar: .current))
        let menu = NSMenu()
        let header: String
        let show: String
        if let day = focus.day {
            header = ChatCalendarWords.tip(day, facts: tally.facts(day))
            show = ChatCalendarWords.showDay
        } else {
            header = ChatCalendarWords.monthLine(focus.month, span: tally.span(focus.month))
            show = ChatCalendarWords.show(focus.month)
        }
        menu.addItem(NSMenuItem.sectionHeader(title: header))
        menu.addItem(ClosureMenuItem(title: show) { [weak self] in self?.showCalendar(focus) })
        let unread = rows.filter(\.unread)
        if !unread.isEmpty {
            menu.addItem(
                ClosureMenuItem(title: ChatCalendarWords.markRead(unread.count)) { [weak self] in
                    for row in unread { SessionSeenStore.markSeen(row.entry.session.id) }
                    self?.render()
                })
        }
        guard !rows.isEmpty else { return menu }
        menu.addItem(
            ClosureMenuItem(title: ChatCalendarWords.selectThese) { [weak self] in
                guard let self else { return }
                self.showCalendar(focus)
                for row in rows { self.selection.insert(row.entry) }
                self.listNeedsRebuild = true
                self.render()
            })
        menu.addItem(
            ClosureMenuItem(title: ChatCalendarWords.copyAsList) { [weak self] in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(ChatCalendarWords.copyList(sections: sections), forType: .string)
                self?.announce?(Localized.text("Copied"))
            })
        let offers = SplitEven.offers(count: rows.count)
        if !offers.isEmpty, onOpenSplit != nil {
            menu.addItem(.separator())
            let holder = NSMenuItem(title: ChatCalendarWords.openInSplits, action: nil, keyEquivalent: "")
            let arrangements = NSMenu()
            for arrangement in offers {
                arrangements.addItem(
                    ClosureMenuItem(title: arrangement.title) { [weak self] in
                        self?.onOpenSplit?(rows.map(\.entry), arrangement)
                    })
            }
            holder.submenu = arrangements
            menu.addItem(holder)
        }
        return menu
    }
}
