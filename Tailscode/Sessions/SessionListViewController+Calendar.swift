import CodingAgentKit
import TailscodeCore
import UIKit

/// How the calendar and its rows share the screen: stacked on a phone held upright and in a
/// column, side by side where the window is wide and wider than tall, and Year alone over all of
/// it, because Year lists no rows.
struct ChatCalendarArrangement: Equatable {
    let besides: Bool
    let year: Bool
    let column: Bool
}

extension SessionListViewController {
    var showsCalendar: Bool { calendarFocus != nil }

    /// Puts the calendar over the rows, when this list is a calendar.
    func configureCalendar() {
        guard let focus = calendarFocus else { return }
        let panel = ChatCalendarPanel(focus: focus)
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.backgroundColor = .clear
        panel.onFocus = { [weak self] next in self?.showCalendar(next) }
        panel.dayMenu = { [weak self] day in self?.dayMenu(day) ?? UIMenu() }
        panel.dayPreview = { [weak self] day in self?.dayPreview(day) }
        panel.monthMenu = { [weak self] month in self?.monthMenu(month) ?? UIMenu() }
        view.addSubview(panel)
        calendarPanel = panel
        listTop.isActive = false
        arrangeCalendar()
    }

    func arrangeCalendar() {
        guard let panel = calendarPanel, let focus = calendarFocus, view.bounds.width > 0 else { return }
        let size = view.bounds.size
        let next = ChatCalendarArrangement(
            besides: size.width >= 600 && size.width > size.height, year: focus.mode == .year,
            column: showsAsColumn)
        guard next != calendarLayout else { return }
        calendarLayout = next
        NSLayoutConstraint.deactivate(calendarArrangement)
        let guide = view.safeAreaLayoutGuide
        let top = unreachableLabel.bottomAnchor
        let leading = next.column ? guide.leadingAnchor : view.leadingAnchor
        let trailing = next.column ? guide.trailingAnchor : view.trailingAnchor
        var edges = [
            panel.topAnchor.constraint(equalTo: top, constant: Theme.Spacing.xs),
            panel.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: trailing),
        ]
        if next.year {
            edges += [
                panel.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
                panel.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
                collectionView.leadingAnchor.constraint(equalTo: leading),
                collectionView.topAnchor.constraint(equalTo: panel.bottomAnchor),
            ]
        } else if next.besides {
            let width = panel.widthAnchor.constraint(equalTo: guide.widthAnchor, multiplier: 0.44)
            width.priority = .defaultHigh
            edges += [
                width,
                panel.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
                panel.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
                collectionView.leadingAnchor.constraint(equalTo: panel.trailingAnchor),
                collectionView.topAnchor.constraint(equalTo: top, constant: Theme.Spacing.xs),
            ]
        } else {
            edges += [
                panel.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
                collectionView.leadingAnchor.constraint(equalTo: leading),
                collectionView.topAnchor.constraint(equalTo: panel.bottomAnchor),
            ]
        }
        calendarArrangement = edges
        NSLayoutConstraint.activate(edges)
        collectionView.isHidden = next.year
    }

    // MARK: Focus

    /// Shows another day, month or year. The rows are filed again from the last walk's narrowed
    /// rows rather than by walking the fleet, so a tap on a day answers in the frame it lands in.
    func showCalendar(_ next: ChatCalendarFocus) {
        guard let focus = calendarFocus, next != focus else { return }
        calendarFocus = next
        keyCursor = nil
        if next.mode != focus.mode { arrangeCalendar() }
        refileCalendar()
        collectionView.setContentOffset(
            CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
    }

    private func refileCalendar() {
        guard let focus = calendarFocus, let tally = calendarTally else { return applySnapshot() }
        let sections = ChatCalendarFiling.sections(
            calendarRows, focus: focus, now: Date(), order: ChatListSettingsStore.current.grouping.recentOrder)
        let walk = ChatListWalk.laid(
            sections, cache: rowCache, boards: rowBoards, digest: digest(), readAll: false,
            candidates: calendarCounts.candidates, outsideNeedsYou: calendarCounts.outsideNeedsYou, tally: tally,
            calendarRows: calendarRows)
        present(walk, readAll: false)
    }

    /// Keeps what a walk read by day and hands the panel the focus with it.
    func takeCalendar(_ walk: ChatListWalk) {
        guard let tally = walk.tally, let focus = calendarFocus else { return }
        calendarTally = tally
        calendarRows = walk.calendarRows
        calendarCounts = (walk.candidates, walk.outsideNeedsYou)
        calendarPanel?.show(focus, tally: tally)
    }

    /// Opens the calendar over this list, or moves the calendar this list is.
    ///
    /// - Parameter entry: a chat to mark once its day is on screen.
    func pushCalendar(at focus: ChatCalendarFocus, revealing entry: SessionEntry? = nil) {
        if showsCalendar {
            revealKey = entry.map(ChatSelection.key)
            showCalendar(focus)
            revealIfAsked()
            return
        }
        Theme.Haptics.tap()
        let calendar = SessionListViewController(calendar: focus, scope: listScope, filter: listFilter)
        calendar.showsAsColumn = showsAsColumn
        calendar.revealKey = entry.map(ChatSelection.key)
        navigationController?.pushViewController(calendar, animated: true)
    }

    /// The list again: the calendar steps back to the list it was opened over.
    func leaveCalendar() {
        guard showsCalendar else { return }
        Theme.Haptics.tap()
        navigationController?.popViewController(animated: true)
    }

    /// A chat a calendar was opened to show, scrolled to and marked for a moment.
    func revealIfAsked() {
        guard let key = revealKey, let path = dataSource.indexPath(for: key) else { return }
        revealKey = nil
        keyCursor = visibleEntries.firstIndex { ChatSelection.key($0) == key }
        collectionView.scrollToItem(at: path, at: .centeredVertically, animated: false)
        guard !showsAsColumn else { return }
        collectionView.selectItem(at: path, animated: false, scrollPosition: [])
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            self?.collectionView.deselectItem(at: path, animated: true)
        }
    }

    // MARK: Verbs

    /// The rows a focus lists, stamped as the list stamps them.
    private func calendarRows(for focus: ChatCalendarFocus) -> [(ChatListSection, [SessionRowModel])] {
        ChatCalendarFiling.sections(
            calendarRows, focus: focus, now: Date(), order: ChatListSettingsStore.current.grouping.recentOrder)
    }

    func dayMenu(_ day: ChatDay) -> UIMenu {
        UIMenu(children: verbs(for: .showing(day)) { [weak self] in self?.showCalendar(.showing(day)) })
    }

    func monthMenu(_ month: ChatMonth) -> UIMenu {
        let span = calendarTally?.span(month) ?? .init()
        return UIMenu(
            title: ChatCalendarWords.monthLine(month, span: span),
            children: verbs(for: ChatCalendarFocus(month: month), show: ChatCalendarWords.show(month)) {
                [weak self] in self?.showCalendar(ChatCalendarFocus(month: month))
            })
    }

    /// What a held day or month offers: to show it, to read what is new in it, to select its chats
    /// for the bulk verbs, and to copy them as a plain list.
    private func verbs(
        for focus: ChatCalendarFocus, show: String = ChatCalendarWords.showDay, showing: @escaping () -> Void
    ) -> [UIMenuElement] {
        let rows = calendarRows(for: focus).flatMap(\.1)
        var first: [UIMenuElement] = [
            UIAction(title: show, image: UIImage(systemName: "calendar")) { _ in
                Theme.Haptics.selection()
                showing()
            }
        ]
        let unread = rows.filter(\.unread)
        if !unread.isEmpty {
            first.append(
                UIAction(
                    title: ChatCalendarWords.markRead(unread.count), image: UIImage(systemName: "envelope.open")
                ) { [weak self] _ in self?.markCalendarRead(unread) })
        }
        guard !rows.isEmpty else { return first }
        let rest: [UIMenuElement] = [
            UIAction(title: ChatCalendarWords.selectThese, image: UIImage(systemName: "checklist")) {
                [weak self] _ in self?.selectCalendarRows(of: focus)
            },
            UIAction(title: ChatCalendarWords.copyAsList, image: UIImage(systemName: "doc.on.doc")) {
                [weak self] _ in self?.copyCalendar(focus)
            },
        ]
        return [UIMenu(options: .displayInline, children: first), UIMenu(options: .displayInline, children: rest)]
    }

    private func markCalendarRead(_ rows: [SessionRowModel]) {
        for row in rows { SessionSeenStore.markSeen(row.entry.session.id) }
        Theme.Haptics.success()
        applySnapshot()
    }

    /// Shows the day or month and marks every chat on it, so the bulk bar is one press away.
    private func selectCalendarRows(of focus: ChatCalendarFocus) {
        showCalendar(focus)
        if !isSelecting { setSelecting(true) }
        for entry in visibleEntries { selection.insert(entry) }
        updateSelectionBar()
        refreshVisibleRows()
        Theme.Haptics.selection()
    }

    private func copyCalendar(_ focus: ChatCalendarFocus) {
        UIPasteboard.general.string = ChatCalendarWords.copyList(sections: calendarRows(for: focus))
        Theme.Haptics.success()
    }

    /// What a held day lifts into view: the day's chats, the first four of them and how many more.
    func dayPreview(_ day: ChatDay) -> UIViewController? {
        let rows = calendarRows(for: .showing(day)).flatMap(\.1)
        guard !rows.isEmpty else { return nil }
        return ChatDayPreviewController(day: day, rows: rows)
    }

    func updateCalendarEmptyState(itemCount: Int, working: Bool) {
        guard let focus = calendarFocus, itemCount == 0, !working, focus.mode == .month else {
            collectionView.backgroundView = nil
            return
        }
        var config = UIContentUnavailableConfiguration.empty()
        config.image = UIImage(systemName: "calendar")
        config.text = ChatCalendarWords.empty(focus)
        if listFilter.narrows || !searchQuery.isEmpty {
            config.secondaryText = listStatus.map { ChatListStatus.announcement($0) }
        }
        if focus.day != nil, (calendarTally?.span(focus.month).chats ?? 0) > 0 {
            var button = UIButton.Configuration.tinted()
            button.title = ChatCalendarWords.allOf(focus.month)
            button.cornerStyle = .capsule
            config.button = button
            config.buttonProperties.primaryAction = UIAction { [weak self] _ in
                self?.showCalendar(ChatCalendarFocus(month: focus.month))
            }
        }
        collectionView.backgroundView = UIContentUnavailableView(configuration: config)
    }

    // MARK: Entry points

    /// What a heading carries at its end: a time heading of the list opens the calendar where its
    /// rows are; a chosen day's heading in the calendar widens to all of its month.
    func headingAccessories(for section: ChatListSection) -> [UICellAccessory] {
        switch section {
        case .recent(let bucket):
            let button = headingButton(
                image: "calendar", label: ChatCalendarWords.showInCalendar
            ) { [weak self] in self?.pushCalendar(at: .opening(bucket)) }
            return [Self.trailing(button)]
        case .day:
            guard let focus = calendarFocus, focus.day != nil else { return [] }
            let button = headingButton(title: ChatCalendarWords.allOf(focus.month)) { [weak self] in
                Theme.Haptics.selection()
                self?.showCalendar(ChatCalendarFocus(month: focus.month))
            }
            return [Self.trailing(button)]
        default:
            return []
        }
    }

    private func headingButton(
        image: String? = nil, title: String? = nil, label: String? = nil, action: @escaping () -> Void
    ) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 0)
        if let image {
            config.image = UIImage(
                systemName: image, withConfiguration: UIImage.SymbolConfiguration(textStyle: .subheadline))
        }
        if let title {
            config.title = title
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = UIFont.preferredFont(forTextStyle: .subheadline)
                return outgoing
            }
        }
        let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
        button.accessibilityLabel = label ?? title
        button.pointerStyleProvider = { button, _, _ in
            UIPointerStyle(effect: .highlight(UITargetedPreview(view: button)))
        }
        return button
    }

    private static func trailing(_ view: UIView) -> UICellAccessory {
        .customView(
            configuration: .init(
                customView: view, placement: .trailing(displayed: .always), reservedLayoutWidth: .actual,
                maintainsFixedSize: false))
    }

    /// The row menu's way into the calendar: the day the chat last moved, with the chat marked.
    func showInCalendarAction(for entry: SessionEntry) -> UIAction {
        let home = ChatCalendarFiling.home(of: entry)
        return UIAction(
            title: ChatCalendarWords.showInCalendar, subtitle: ChatCalendarWords.day(home),
            image: UIImage(systemName: "calendar")
        ) { [weak self] _ in self?.pushCalendar(at: .showing(home), revealing: entry) }
    }

    /// List and Calendar, leading the funnel's menu the way Notes and Files offer their views.
    func arrangementMenu() -> UIMenu {
        UIMenu(
            options: [.displayInline, .singleSelection],
            children: [
                UIAction(
                    title: ChatCalendarWords.list, image: UIImage(systemName: "list.bullet"),
                    state: showsCalendar ? .off : .on
                ) { [weak self] _ in self?.leaveCalendar() },
                UIAction(
                    title: ChatCalendarWords.calendar, image: UIImage(systemName: "calendar"),
                    state: showsCalendar ? .on : .off
                ) { [weak self] _ in
                    guard let self, !self.showsCalendar else { return }
                    self.pushCalendar(at: .today())
                },
            ])
    }

    /// The calendar's key: open it over the list at the cursor's day, or step back to the list.
    func toggleCalendar() {
        if showsCalendar { return leaveCalendar() }
        let entry = keyCursor.flatMap { visibleEntries.indices.contains($0) ? visibleEntries[$0] : nil }
        pushCalendar(at: entry.map { .showing(ChatCalendarFiling.home(of: $0)) } ?? .today(), revealing: entry)
    }

    // MARK: Fixture

    #if DEBUG
        /// `TAILSCODE_CALENDAR_FIXTURE=day|month|year|past` opens the calendar over the list on
        /// its first appearance and fills it with the seeded year rather than the listing.
        private static let calendarFixture = ProcessInfo.processInfo.environment["TAILSCODE_CALENDAR_FIXTURE"]
        private static let fixtureRows = ChatCalendarFixture.models()

        func openCalendarFixtureIfAsked() {
            guard let mode = Self.calendarFixture, !showsCalendar,
                navigationController?.topViewController === self,
                !(navigationController?.viewControllers.contains { ($0 as? SessionListViewController)?.showsCalendar == true }
                    ?? false)
            else { return }
            let today = ChatDay(Date(), calendar: .current)
            let focus: ChatCalendarFocus
            switch mode {
            case "year": focus = ChatCalendarFocus(mode: .year, month: today.chatMonth)
            case "month": focus = ChatCalendarFocus(month: today.chatMonth)
            case "past": focus = .showing(today.adding(days: -16, calendar: .current))
            default: focus = .showing(today)
            }
            pushCalendar(at: focus)
        }
    #endif

    func calendarFixtureWalk() -> ChatListWalk? {
        #if DEBUG
            guard Self.calendarFixture != nil, let focus = calendarFocus else { return nil }
            let rows = ChatListNarrowing.apply(Self.fixtureRows, scope: .all, filter: effectiveFilter, held: []).rows
            return ChatListWalk.laid(
                ChatCalendarFiling.sections(rows, focus: focus), cache: rowCache, boards: rowBoards,
                digest: digestNow(), readAll: false, candidates: Self.fixtureRows.count,
                tally: ChatCalendarFiling.tally(rows), calendarRows: rows)
        #else
            return nil
        #endif
    }
}

/// A held day's preview: its name, how many chats it held, and the first four of them as the
/// list draws them, with how many more there are.
@MainActor
final class ChatDayPreviewController: UIViewController {
    private let day: ChatDay
    private let rows: [SessionRowModel]

    init(day: ChatDay, rows: [SessionRowModel]) {
        self.day = day
        self.rows = rows
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedSurface
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: Theme.Spacing.l),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Theme.Spacing.l),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Theme.Spacing.l),
        ])

        let head = UIStackView()
        head.axis = .horizontal
        head.alignment = .firstBaseline
        head.spacing = Theme.Spacing.s
        head.addArrangedSubview(label(ChatCalendarWords.day(day), style: .headline, color: Theme.Color.label))
        let fresh = rows.count(where: \.unread)
        if fresh > 0 {
            head.addArrangedSubview(
                label(SectionHeading(section: .day(day), rows: rows.count, fresh: fresh).freshLabel ?? "",
                      style: .subheadline, color: Theme.Color.accent))
        }
        head.addArrangedSubview(UIView())
        head.addArrangedSubview(
            label(ChatCalendarWords.chats(rows.count), style: .subheadline, color: Theme.Color.secondaryLabel))
        stack.addArrangedSubview(head)

        for row in rows.prefix(4) {
            let item = UIStackView()
            item.axis = .vertical
            item.spacing = 2
            let title = label(row.title, style: .body, color: Theme.Color.label)
            if row.unread {
                title.font = UIFontMetrics(forTextStyle: .body).scaledFont(
                    for: .systemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .semibold))
            }
            item.addArrangedSubview(title)
            item.addArrangedSubview(label(row.detail, style: .footnote, color: Theme.Color.secondaryLabel))
            stack.addArrangedSubview(item)
        }
        if rows.count > 4 {
            stack.addArrangedSubview(
                label(Localized.text("and %@ more", ChatListStatus.count(rows.count - 4)), style: .footnote,
                      color: Theme.Color.tertiaryLabel))
        }
        let width: CGFloat = 320
        let fitted = stack.systemLayoutSizeFitting(
            CGSize(width: width - 2 * Theme.Spacing.l, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        preferredContentSize = CGSize(width: width, height: fitted.height + 2 * Theme.Spacing.l)
    }

    private func label(_ text: String, style: UIFont.TextStyle, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = UIFont.preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        return label
    }
}
