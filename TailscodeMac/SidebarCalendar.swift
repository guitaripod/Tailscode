import AppKit
import TailscodeCore

/// The calendar over the sidebar's rows: the month's title with Today and the two chevrons, then a
/// canvas that draws the month's days or the year's small months. It draws a tally and a focus and
/// says what was pressed; the sidebar owns the focus and hands every new one back through
/// ``show(_:tally:)``.
@MainActor
final class SidebarCalendarPanel: NSView {
    var onFocus: ((ChatCalendarFocus) -> Void)?
    /// Return on a day goes to its chats.
    var onEnter: (() -> Void)?
    var dayMenu: ((ChatDay) -> NSMenu?)?
    var monthMenu: ((ChatMonth) -> NSMenu?)?

    private(set) var focus: ChatCalendarFocus
    private(set) var tally: ChatCalendarTally
    let calendar = Calendar.current
    let canvas = SidebarCalendarCanvas()
    private let titleButton = NSButton()
    private let todayButton = NSButton()
    private let previousButton = NSButton()
    private let nextButton = NSButton()
    private let widenButton = NSButton()

    init(focus: ChatCalendarFocus) {
        self.focus = focus
        self.tally = .empty(today: ChatDay(Date(), calendar: .current))
        super.init(frame: .zero)
        build()
        render()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ next: ChatCalendarFocus, tally nextTally: ChatCalendarTally) {
        guard next != focus || nextTally != tally else { return }
        focus = next
        tally = nextTally
        render()
    }

    private func build() {
        titleButton.isBordered = false
        titleButton.imagePosition = .imageTrailing
        titleButton.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        titleButton.target = self
        titleButton.action = #selector(openJumpMenu)
        titleButton.setAccessibilityHelp(Localized.text("Jumps to another month or year"))

        todayButton.title = ChatCalendarWords.today
        todayButton.bezelStyle = .recessed
        todayButton.controlSize = .small
        todayButton.target = self
        todayButton.action = #selector(goToday)
        todayButton.toolTip = ChatCalendarWords.today
        todayButton.wears("calendar.today")
        previousButton.wears("calendar.previousPage")
        nextButton.wears("calendar.nextPage")

        for (button, symbol, selector) in [
            (previousButton, "chevron.left", #selector(goPrevious)), (nextButton, "chevron.right", #selector(goNext)),
        ] {
            button.isBordered = false
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
            button.contentTintColor = MacTheme.Color.secondaryLabel
            button.target = self
            button.action = selector
            button.widthAnchor.constraint(equalToConstant: 22).isActive = true
        }

        widenButton.isBordered = false
        widenButton.target = self
        widenButton.action = #selector(widen)
        widenButton.contentTintColor = MacTheme.Color.accent
        widenButton.font = .systemFont(ofSize: 11.5 * MacTheme.UIScale.factor, weight: .medium)

        let header = NSStackView(views: [titleButton, NSView(), todayButton, previousButton, nextButton])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 4
        header.setHuggingPriority(.defaultLow, for: .horizontal)
        titleButton.setContentHuggingPriority(.defaultHigh, for: .horizontal)

        canvas.owner = self
        let stack = NSStackView(views: [header, canvas, widenButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MacTheme.Spacing.s),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -MacTheme.Spacing.s),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            canvas.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    private func render() {
        let month = focus.mode == .month
        let size = 15 * MacTheme.UIScale.factor
        let title = NSMutableAttributedString(
            string: month
                ? ChatCalendarWords.monthName(focus.month, calendar: calendar)
                : ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar),
            attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: MacTheme.Color.label])
        if month {
            title.append(
                NSAttributedString(
                    string: " " + ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar),
                    attributes: [
                        .font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: MacTheme.Color.accent,
                    ]))
        }
        titleButton.attributedTitle = title
        titleButton.setAccessibilityLabel(
            month
                ? ChatCalendarWords.monthTitle(focus.month, calendar: calendar)
                : ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar))
        let bounds = tally.bounds
        todayButton.isEnabled = !(month && focus.day == bounds.today)
        previousButton.isEnabled = focus.stepped(.previousPage, bounds: bounds, calendar: calendar) != focus
        nextButton.isEnabled = focus.stepped(.nextPage, bounds: bounds, calendar: calendar) != focus
        let previousWord = month ? ChatCalendarWords.previousMonth : ChatCalendarWords.previousYear
        let nextWord = month ? ChatCalendarWords.nextMonth : ChatCalendarWords.nextYear
        previousButton.setAccessibilityLabel(previousWord)
        nextButton.setAccessibilityLabel(nextWord)
        previousButton.toolTip = previousWord
        nextButton.toolTip = nextWord
        widenButton.isHidden = !(month && focus.day != nil)
        widenButton.title = ChatCalendarWords.allOf(focus.month, calendar: calendar)
        canvas.show(focus: focus, tally: tally, calendar: calendar)
    }

    // MARK: Presses

    func choose(_ next: ChatCalendarFocus) {
        guard next != focus else { return }
        onFocus?(next)
    }

    func step(_ step: ChatCalendarStep) {
        let next = focus.stepped(step, bounds: tally.bounds, calendar: calendar)
        guard next != focus else {
            if step == .previousPage || step == .nextPage { NSSound.beep() }
            return
        }
        onFocus?(next)
    }

    /// What a key does while the grid has the keyboard.
    func take(_ key: ChatCalendarKey) {
        switch key {
        case .move(let way):
            choose(focus.moved(way, columns: canvas.yearColumns, bounds: tally.bounds, calendar: calendar))
        case .step(let step): self.step(step)
        case .enter where focus.mode == .year: choose(ChatCalendarFocus(month: focus.month))
        case .enter: onEnter?()
        }
    }

    @objc private func goToday() { step(.today) }
    @objc private func goPrevious() { step(.previousPage) }
    @objc private func goNext() { step(.nextPage) }
    @objc private func widen() { choose(ChatCalendarFocus(month: focus.month)) }

    @objc private func openJumpMenu() {
        let menu = NSMenu()
        if focus.mode == .year {
            for year in tally.activeYears {
                let item = ClosureMenuItem(title: ChatCalendarWords.yearTitle(year, calendar: calendar)) {
                    [weak self] in self?.choose(ChatCalendarFocus(mode: .year, month: ChatMonth(year: year, month: 12)))
                }
                item.state = year == focus.month.year ? .on : .off
                menu.addItem(item)
            }
        } else {
            for year in tally.activeYears {
                let months = ChatMonth.months(of: year, calendar: calendar).reversed().filter { tally.span($0).chats > 0 }
                let target: NSMenu
                if year == focus.month.year {
                    target = menu
                    menu.addItem(NSMenuItem.sectionHeader(title: ChatCalendarWords.yearTitle(year, calendar: calendar)))
                } else {
                    let holder = NSMenuItem(title: ChatCalendarWords.yearTitle(year, calendar: calendar), action: nil, keyEquivalent: "")
                    target = NSMenu()
                    holder.submenu = target
                    if menu.items.count > 0, !(menu.items.last?.isSeparatorItem ?? true), year < focus.month.year,
                        menu.items.last?.submenu == nil
                    {
                        menu.addItem(.separator())
                    }
                    menu.addItem(holder)
                }
                for month in months {
                    let title = "\(ChatCalendarWords.monthName(month, calendar: calendar))  ·  \(ChatCalendarWords.chats(tally.span(month).chats))"
                    let item = ClosureMenuItem(title: title) { [weak self] in
                        guard let self else { return }
                        self.choose(ChatCalendarFocus(month: month, day: self.tally.latestDay(in: month)))
                    }
                    item.state = month == focus.month ? .on : .off
                    target.addItem(item)
                }
            }
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: titleButton.bounds.height + 2), in: titleButton)
    }
}

/// The tint a day or a small month's square is drawn in, by its step against the person's days.
enum SidebarHeat {
    static func fill(_ level: Int, dark: Bool) -> NSColor {
        guard level > 0 else { return dark ? NSColor(white: 1, alpha: 0.045) : NSColor(white: 0, alpha: 0.045) }
        let alphas: [CGFloat] = dark ? [0, 0.14, 0.27, 0.45, 0.72] : [0, 0.13, 0.27, 0.48, 0.78]
        return MacTheme.Color.accent.withAlphaComponent(alphas[min(level, 4)])
    }

    static func isDeep(_ level: Int, dark: Bool) -> Bool { level >= 4 || (level == 3 && !dark) }
}

/// The month's days or the year's small months in one drawn view: hovering a day says its count,
/// a click shows it, a right click offers its verbs, and while it has the keyboard the arrows walk the
/// days or the months and Return goes into the one they stand on.
@MainActor
final class SidebarCalendarCanvas: NSView, NSViewToolTipOwner {
    weak var owner: SidebarCalendarPanel?
    private var focus = ChatCalendarFocus(month: ChatMonth(year: 2026, month: 1))
    private var tally = ChatCalendarTally.empty(today: ChatDay(year: 2026, month: 1, day: 1))
    private var calendar = Calendar.current
    private var hovered: ChatDay?
    private var tracking: NSTrackingArea?
    private lazy var height = heightAnchor.constraint(equalToConstant: 200)
    private var elements: [DrawnPart] = []

    private var zoom: CGFloat { MacTheme.UIScale.factor }
    private var weekdayHeight: CGFloat { 16 * zoom }
    private var rowHeight: CGFloat { 30 * zoom }
    private static let gap: CGFloat = 2

    override init(frame: NSRect) {
        super.init(frame: frame)
        height.isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func show(focus: ChatCalendarFocus, tally: ChatCalendarTally, calendar: Calendar) {
        self.focus = focus
        self.tally = tally
        self.calendar = calendar
        height.constant = focus.mode == .month ? monthHeight : yearHeight(for: max(bounds.width, 220))
        setAccessibilityLabel(
            focus.mode == .month
                ? ChatCalendarWords.monthTitle(focus.month, calendar: calendar)
                : ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar))
        refreshTips()
        elements = []
        needsDisplay = true
        noteFocusRingMaskChanged()
    }

    private var monthHeight: CGFloat { weekdayHeight + rowHeight * CGFloat(ChatMonthLayout.fixedWeeks) }

    override func setFrameSize(_ newSize: NSSize) {
        let widthMoved = abs(newSize.width - frame.width) > 0.5
        super.setFrameSize(newSize)
        guard widthMoved else { return }
        if focus.mode == .year { height.constant = yearHeight(for: newSize.width) }
        refreshTips()
        elements = []
    }

    // MARK: Geometry

    private var cellWidth: CGFloat { bounds.width / 7 }

    private func dayRect(cell: Int) -> NSRect {
        NSRect(
            x: CGFloat(cell % 7) * cellWidth, y: weekdayHeight + CGFloat(cell / 7) * rowHeight, width: cellWidth,
            height: rowHeight)
    }

    private func discRect(cell: Int) -> NSRect {
        let frame = dayRect(cell: cell)
        let width = min(34 * zoom, frame.width - 2)
        let tall = rowHeight - Self.gap
        return NSRect(x: frame.midX - width / 2, y: frame.minY + Self.gap / 2, width: width, height: tall)
    }

    var yearColumns: Int { 3 }
    private var yearFactsHeight: CGFloat { 34 * zoom }
    private var legendHeight: CGFloat { 22 * zoom }
    private var miniTitleHeight: CGFloat { 18 * zoom }
    private var miniGap: CGFloat { 10 * zoom }

    private func miniWidth(for width: CGFloat) -> CGFloat {
        (width - miniGap * CGFloat(yearColumns - 1)) / CGFloat(yearColumns)
    }

    private func miniHeight(for width: CGFloat) -> CGFloat {
        let side = (miniWidth(for: width) - 1.5 * 6) / 7
        return miniTitleHeight + 6 * side + 5 * 1.5
    }

    private func yearHeight(for width: CGFloat) -> CGFloat {
        let rows = CGFloat((12 + yearColumns - 1) / yearColumns)
        return yearFactsHeight + rows * miniHeight(for: width) + (rows - 1) * miniGap + legendHeight + 6
    }

    private func miniFrame(_ index: Int) -> NSRect {
        let width = miniWidth(for: bounds.width)
        let tall = miniHeight(for: bounds.width)
        return NSRect(
            x: CGFloat(index % yearColumns) * (width + miniGap),
            y: yearFactsHeight + CGFloat(index / yearColumns) * (tall + miniGap), width: width, height: tall)
    }

    private func squareRect(month index: Int, cell: Int) -> NSRect {
        let frame = miniFrame(index)
        let side = (frame.width - 1.5 * 6) / 7
        return NSRect(
            x: frame.minX + CGFloat(cell % 7) * (side + 1.5),
            y: frame.minY + miniTitleHeight + CGFloat(cell / 7) * (side + 1.5), width: side, height: side)
    }

    /// What is under a point: a day of the month, a day square of the year, or a small month's name.
    private enum Spot: Equatable {
        case day(ChatDay)
        case month(ChatMonth)
    }

    private func spot(at point: NSPoint) -> Spot? {
        if focus.mode == .month {
            guard point.y >= weekdayHeight else { return nil }
            let column = Int(point.x / cellWidth)
            let row = Int((point.y - weekdayHeight) / rowHeight)
            guard (0..<7).contains(column), (0..<ChatMonthLayout.fixedWeeks).contains(row) else { return nil }
            return focus.month.layout(calendar: calendar).day(atCell: row * 7 + column).map(Spot.day)
        }
        let months = ChatMonth.months(of: focus.month.year, calendar: calendar)
        for (index, month) in months.enumerated() where miniFrame(index).contains(point) {
            let layout = month.layout(calendar: calendar)
            for cell in 0..<(ChatMonthLayout.fixedWeeks * 7) where squareRect(month: index, cell: cell).insetBy(dx: -0.75, dy: -0.75).contains(point) {
                if let day = layout.day(atCell: cell), day <= tally.bounds.today { return .day(day) }
            }
            return .month(month)
        }
        return nil
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if focus.mode == .month { drawMonth(dark: dark) } else { drawYear(dark: dark) }
    }

    private func drawMonth(dark: Bool) {
        let initials = ChatMonthLayout.weekdayInitials(calendar: calendar)
        let small = NSFont.systemFont(ofSize: 10 * zoom, weight: .semibold)
        for (index, initial) in initials.enumerated() {
            let size = (initial as NSString).size(withAttributes: [.font: small])
            (initial as NSString).draw(
                at: NSPoint(x: CGFloat(index) * cellWidth + (cellWidth - size.width) / 2, y: 1),
                withAttributes: [.font: small, .foregroundColor: MacTheme.Color.tertiaryLabel])
        }
        let layout = focus.month.layout(calendar: calendar)
        let today = tally.bounds.today
        let figure = NSFont.monospacedDigitSystemFont(ofSize: 12.5 * zoom, weight: .medium)
        let bold = NSFont.monospacedDigitSystemFont(ofSize: 12.5 * zoom, weight: .bold)
        let corner = 7 * zoom
        for cell in 0..<(ChatMonthLayout.fixedWeeks * 7) {
            guard let day = layout.day(atCell: cell) else { continue }
            let disc = discRect(cell: cell)
            let path = NSBezierPath(roundedRect: disc, xRadius: corner, yRadius: corner)
            let facts = tally.facts(day)
            let level = tally.level(of: day)
            let future = day > today
            let chosen = day == focus.day
            let deep = SidebarHeat.isDeep(level, dark: dark)
            var ink = level == 0 ? MacTheme.Color.secondaryLabel : MacTheme.Color.label
            if chosen {
                MacTheme.Color.label.setFill()
                path.fill()
                ink = MacTheme.Color.canvas
            } else if !future {
                SidebarHeat.fill(level, dark: dark).setFill()
                path.fill()
                if deep { ink = MacTheme.Color.onAccent } else if day == today { ink = MacTheme.Color.accent }
            } else {
                ink = MacTheme.Color.tertiaryLabel
            }
            if day == today, !chosen {
                MacTheme.Color.accent.setStroke()
                let ring = NSBezierPath(roundedRect: disc.insetBy(dx: 0.7, dy: 0.7), xRadius: corner, yRadius: corner)
                ring.lineWidth = 1.4
                ring.stroke()
            } else if day == hovered, !chosen, !future {
                MacTheme.Color.tertiaryLabel.setStroke()
                let ring = NSBezierPath(roundedRect: disc.insetBy(dx: 0.7, dy: 0.7), xRadius: corner, yRadius: corner)
                ring.lineWidth = 1.4
                ring.stroke()
            }
            let font = chosen || day == today ? bold : figure
            let text = "\(day.day)" as NSString
            let size = text.size(withAttributes: [.font: font])
            text.draw(
                at: NSPoint(x: disc.midX - size.width / 2, y: disc.midY - size.height / 2 - 1),
                withAttributes: [.font: font, .foregroundColor: ink])
            if let mark = facts.mark, !future {
                let color: NSColor
                switch mark {
                case .needsYou: color = MacTheme.Color.warning
                case .unread: color = deep && !chosen ? MacTheme.Color.onAccent : MacTheme.Color.accent
                }
                color.setFill()
                let side = 4 * zoom
                NSBezierPath(ovalIn: NSRect(x: disc.midX - side / 2, y: disc.maxY - side - 2, width: side, height: side))
                    .fill()
            }
        }
    }

    private func drawYear(dark: Bool) {
        let year = focus.month.year
        let line = ChatCalendarWords.yearLine(tally.yearFacts(year, calendar: calendar), calendar: calendar)
        let factsFont = NSFont.systemFont(ofSize: 11.5 * zoom)
        (line as NSString).draw(
            with: NSRect(x: 0, y: 0, width: bounds.width, height: yearFactsHeight - 4),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [.font: factsFont, .foregroundColor: MacTheme.Color.secondaryLabel])
        let today = tally.bounds.today
        let nameFont = NSFont.systemFont(ofSize: 11.5 * zoom, weight: .bold)
        let countFont = NSFont.monospacedDigitSystemFont(ofSize: 10 * zoom, weight: .regular)
        for (index, month) in ChatMonth.months(of: year, calendar: calendar).enumerated() {
            let frame = miniFrame(index)
            let span = tally.span(month)
            let name = ChatCalendarWords.shortMonthName(month, calendar: calendar) as NSString
            let focused = month == focus.month
            if case .month(month) = hovered.map(Spot.day) ?? hoveredMonth.map(Spot.month) {
                MacTheme.Color.tertiaryLabel.withAlphaComponent(0.18).setFill()
                NSBezierPath(roundedRect: frame.insetBy(dx: -3, dy: -2), xRadius: 5, yRadius: 5).fill()
            }
            name.draw(
                at: NSPoint(x: frame.minX, y: frame.minY),
                withAttributes: [.font: nameFont, .foregroundColor: focused ? MacTheme.Color.accent : MacTheme.Color.label])
            if span.chats > 0 {
                let count = ChatListStatus.count(span.chats) as NSString
                let size = count.size(withAttributes: [.font: countFont])
                count.draw(
                    at: NSPoint(x: frame.maxX - size.width, y: frame.minY + 1.5),
                    withAttributes: [.font: countFont, .foregroundColor: MacTheme.Color.tertiaryLabel])
            }
            let layout = month.layout(calendar: calendar)
            for cell in 0..<(ChatMonthLayout.fixedWeeks * 7) {
                guard let day = layout.day(atCell: cell), day <= today else { continue }
                let square = squareRect(month: index, cell: cell)
                SidebarHeat.fill(tally.level(of: day), dark: dark).setFill()
                NSBezierPath(roundedRect: square, xRadius: 2, yRadius: 2).fill()
                if day == today || day == hovered {
                    (day == today ? MacTheme.Color.accent : MacTheme.Color.label).setStroke()
                    let ring = NSBezierPath(roundedRect: square.insetBy(dx: -0.6, dy: -0.6), xRadius: 2.5, yRadius: 2.5)
                    ring.lineWidth = 1.2
                    ring.stroke()
                }
            }
        }
        drawLegend(dark: dark)
    }

    private var hoveredMonth: ChatMonth?

    private func drawLegend(dark: Bool) {
        let font = NSFont.systemFont(ofSize: 10.5 * zoom)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: MacTheme.Color.tertiaryLabel]
        let more = ChatCalendarWords.more as NSString
        let fewer = ChatCalendarWords.fewer as NSString
        let side = 10 * zoom
        let y = bounds.height - legendHeight + 6
        var x = bounds.width - more.size(withAttributes: attributes).width
        more.draw(at: NSPoint(x: x, y: y - 1), withAttributes: attributes)
        x -= 4
        for level in (0...4).reversed() {
            x -= side
            SidebarHeat.fill(level, dark: dark).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: side, height: side), xRadius: 2, yRadius: 2).fill()
            x -= 3
        }
        x -= fewer.size(withAttributes: attributes).width + 1
        fewer.draw(at: NSPoint(x: x, y: y - 1), withAttributes: attributes)
    }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let under = spot(at: point)
        var day: ChatDay?
        var month: ChatMonth?
        switch under {
        case .day(let found): day = found
        case .month(let found): month = found
        case nil: break
        }
        guard day != hovered || month != hoveredMonth else { return }
        hovered = day
        hoveredMonth = month
        needsDisplay = true
        if under != nil { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        hoveredMonth = nil
        NSCursor.arrow.set()
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let owner, let under = spot(at: convert(event.locationInWindow, from: nil)) else { return }
        switch under {
        case .day(let day):
            guard day <= tally.bounds.today else { return }
            owner.choose(.showing(day))
        case .month(let month):
            owner.choose(ChatCalendarFocus(month: month))
        }
    }

    override func mouseDown(with event: NSEvent) {}

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let owner, let under = spot(at: convert(event.locationInWindow, from: nil)) else { return nil }
        switch under {
        case .day(let day):
            guard day <= tally.bounds.today else { return nil }
            return focus.mode == .month ? owner.dayMenu?(day) : owner.monthMenu?(day.chatMonth)
        case .month(let month):
            return owner.monthMenu?(month)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard event.phase == .ended || (event.phase.isEmpty && event.momentumPhase.isEmpty),
            abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) * 1.5, abs(event.scrollingDeltaX) > 4
        else { return super.scrollWheel(with: event) }
        owner?.step(event.scrollingDeltaX < 0 ? .nextPage : .previousPage)
    }

    override func swipe(with event: NSEvent) {
        guard event.deltaX != 0 else { return }
        owner?.step(event.deltaX < 0 ? .nextPage : .previousPage)
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let held = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard held.isEmpty, let owner, let key = MacKeys.keyval(for: event).flatMap(ChatCalendarKey.init(keyval:))
        else { return super.keyDown(with: event) }
        owner.take(key)
    }

    override func drawFocusRingMask() {
        guard focus.mode == .month else {
            let months = ChatMonth.months(of: focus.month.year, calendar: calendar)
            guard let index = months.firstIndex(of: focus.month) else { return }
            return NSBezierPath(roundedRect: miniFrame(index).insetBy(dx: -3, dy: -2), xRadius: 5, yRadius: 5).fill()
        }
        let day = focus.standing(bounds: tally.bounds, calendar: calendar)
        guard let cell = focus.month.layout(calendar: calendar).cell(of: day) else { return }
        NSBezierPath(roundedRect: discRect(cell: cell), xRadius: 7 * zoom, yRadius: 7 * zoom).fill()
    }

    override var focusRingMaskBounds: NSRect { bounds }

    // MARK: Tips

    private func refreshTips() {
        removeAllToolTips()
        guard focus.mode == .month else { return }
        for cell in 0..<(ChatMonthLayout.fixedWeeks * 7) {
            addToolTip(dayRect(cell: cell), owner: self, userData: nil)
        }
    }

    nonisolated func view(
        _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?
    ) -> String {
        MainActor.assumeIsolated {
            guard case .day(let day) = spot(at: point), day <= tally.bounds.today else { return "" }
            return ChatCalendarWords.tip(day, facts: tally.facts(day), calendar: calendar)
        }
    }

    // MARK: Accessibility

    override func accessibilityChildren() -> [Any]? {
        if elements.isEmpty { elements = makeElements() }
        return elements
    }

    private func makeElements() -> [DrawnPart] {
        let now = Date()
        let today = tally.bounds.today
        if focus.mode == .month {
            let layout = focus.month.layout(calendar: calendar)
            return (0..<(ChatMonthLayout.fixedWeeks * 7)).compactMap { cell in
                guard let day = layout.day(atCell: cell) else { return nil }
                let element = DrawnPart(discRect(cell: cell), of: self) { [weak self] in
                    self?.owner?.choose(.showing(day))
                }
                element.setAccessibilityLabel(
                    ChatCalendarWords.spoken(
                        day, facts: tally.facts(day), isToday: day == today, now: now, calendar: calendar))
                element.setAccessibilityHelp(ChatCalendarWords.dayHint)
                element.setAccessibilitySelected(day == focus.day)
                element.setAccessibilityEnabled(day <= today)
                return element
            }
        }
        return ChatMonth.months(of: focus.month.year, calendar: calendar).enumerated().map { index, month in
            let element = DrawnPart(miniFrame(index), of: self) { [weak self] in
                self?.owner?.choose(ChatCalendarFocus(month: month))
            }
            element.setAccessibilityLabel(ChatCalendarWords.spoken(month, span: tally.span(month), calendar: calendar))
            element.setAccessibilityHelp(ChatCalendarWords.monthHint)
            element.setAccessibilityEnabled(true)
            return element
        }
    }
}

extension SidebarCalendarCanvas: KeyPieced {
    /// The days there have been, or the months.
    var keyPieces: [KeyPiece] {
        (accessibilityChildren() ?? []).compactMap { $0 as? DrawnPart }.filter { $0.isAccessibilityEnabled() }
            .map(KeyPiece.init)
    }
}
