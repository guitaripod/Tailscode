import TailscodeCore
import UIKit

/// The calendar that stands over the chat list: a month of round days tinted by how many chats
/// each held against the person's own days, with a dot for what waits or is unread, or a year of
/// small months. It draws a tally and a focus and says what was pressed; the list owns the focus
/// and hands every new one back through ``show(_:tally:)``.
@MainActor
final class ChatCalendarPanel: UIView {
    var onFocus: ((ChatCalendarFocus) -> Void)?
    var dayMenu: ((ChatDay) -> UIMenu)?
    var dayPreview: ((ChatDay) -> UIViewController?)?
    var monthMenu: ((ChatMonth) -> UIMenu)?

    private(set) var focus: ChatCalendarFocus
    private(set) var tally: ChatCalendarTally
    let calendar: Calendar

    private let stack = UIStackView()
    private let modeControl = UISegmentedControl()
    private let header = UIStackView()
    private var titleRung = TitleRung.full
    private let titleButton = UIButton(type: .system)
    private let todayButton = UIButton(type: .system)
    private let previousButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let weekdayRow = UIStackView()
    private let monthGrid = ChatMonthGrid()
    private let yearView = ChatYearView()
    private let filler = UIView()

    init(focus: ChatCalendarFocus, calendar: Calendar = .current) {
        self.focus = focus
        self.calendar = calendar
        self.tally = .empty(today: ChatDay(Date(), calendar: calendar))
        super.init(frame: .zero)
        build()
        render(animated: false, from: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Draws a new focus or tally, sliding the month across when the month moved by one.
    func show(_ next: ChatCalendarFocus, tally nextTally: ChatCalendarTally) {
        let previous = focus
        guard next != focus || nextTally != tally else { return }
        focus = next
        tally = nextTally
        render(animated: window != nil, from: previous)
    }

    private func build() {
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.s
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let readable = stack.widthAnchor.constraint(lessThanOrEqualToConstant: 520)
        let full = stack.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * Theme.Spacing.l)
        full.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.s),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.s),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            readable, full,
        ])

        buildModeControl()
        buildHeader()
        buildWeekdays()
        monthGrid.owner = self
        yearView.owner = self
        stack.addArrangedSubview(modeControl)
        stack.addArrangedSubview(header)
        stack.setCustomSpacing(Theme.Spacing.xs, after: header)
        stack.addArrangedSubview(weekdayRow)
        stack.setCustomSpacing(2, after: weekdayRow)
        stack.addArrangedSubview(monthGrid)
        stack.addArrangedSubview(yearView)
        stack.addArrangedSubview(filler)
        for flexible in [yearView, filler] {
            let collapse = flexible.heightAnchor.constraint(equalToConstant: 0)
            collapse.priority = UILayoutPriority(1)
            collapse.isActive = true
            flexible.setContentHuggingPriority(UILayoutPriority(1), for: .vertical)
        }

        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            for target in [monthGrid as UIView, yearView] {
                let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
                swipe.direction = direction
                target.addGestureRecognizer(swipe)
            }
        }
    }

    private func buildModeControl() {
        for (index, mode) in [ChatCalendarMode.month, .year].enumerated() {
            modeControl.insertSegment(
                action: UIAction(title: mode.title) { [weak self] _ in self?.choose(mode: mode) }, at: index,
                animated: false)
        }
    }

    private func buildHeader() {
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = Theme.Spacing.xs

        var title = UIButton.Configuration.plain()
        title.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 4)
        title.image = UIImage(
            systemName: "chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        title.imagePlacement = .trailing
        title.imagePadding = 6
        title.titleLineBreakMode = .byTruncatingTail
        titleButton.configuration = title
        titleButton.showsMenuAsPrimaryAction = true
        titleButton.menu = UIMenu(children: [
            UIDeferredMenuElement.offered { [weak self] done in done(self?.jumpMenu() ?? []) }
        ])
        titleButton.accessibilityHint = Localized.text("Jumps to another month or year")
        titleButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleButton.contentHorizontalAlignment = .leading

        var today = UIButton.Configuration.tinted()
        today.cornerStyle = .capsule
        today.title = ChatCalendarWords.today
        today.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10)
        today.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFontMetrics(forTextStyle: .subheadline)
                .scaledFont(for: .systemFont(ofSize: 15, weight: .medium), maximumPointSize: 22)
            return outgoing
        }
        todayButton.configuration = today
        todayButton.addAction(UIAction { [weak self] _ in self?.step(.today) }, for: .primaryActionTriggered)
        todayButton.setContentHuggingPriority(.required, for: .horizontal)
        todayButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        for (button, symbol, step) in [
            (previousButton, "chevron.left", ChatCalendarStep.previousPage),
            (nextButton, "chevron.right", ChatCalendarStep.nextPage),
        ] {
            var config = UIButton.Configuration.plain()
            config.image = UIImage(
                systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10)
            button.configuration = config
            button.addAction(UIAction { [weak self] _ in self?.step(step) }, for: .primaryActionTriggered)
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }

        header.addArrangedSubview(titleButton)
        header.addArrangedSubview(todayButton)
        header.addArrangedSubview(previousButton)
        header.addArrangedSubview(nextButton)
    }

    private func buildWeekdays() {
        weekdayRow.axis = .horizontal
        weekdayRow.distribution = .fillEqually
        weekdayRow.isAccessibilityElement = false
        weekdayRow.accessibilityElementsHidden = true
        for initial in ChatMonthLayout.weekdayInitials(calendar: calendar) {
            let label = UILabel()
            label.text = initial
            label.textAlignment = .center
            label.font = UIFontMetrics(forTextStyle: .caption1)
                .scaledFont(for: .systemFont(ofSize: 12, weight: .semibold), maximumPointSize: 17)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = Theme.Color.secondaryLabel
            weekdayRow.addArrangedSubview(label)
        }
    }

    // MARK: Drawing

    private func render(animated: Bool, from previous: ChatCalendarFocus?) {
        let month = focus.mode == .month
        modeControl.selectedSegmentIndex = month ? 0 : 1
        weekdayRow.isHidden = !month
        monthGrid.isHidden = !month
        filler.isHidden = !month
        yearView.isHidden = month
        renderHeader()
        if month {
            let slide = animated && previous?.mode == .month && previous?.month != focus.month
            let forward = (previous?.month).map { focus.month > $0 } ?? true
            monthGrid.transition(slide ? (forward ? .forward : .backward) : .none) { [self] in
                monthGrid.show(focus: focus, tally: tally, calendar: calendar)
            }
        } else {
            let slide = animated && previous?.mode == .year && previous?.month.year != focus.month.year
            let forward = (previous?.month.year).map { focus.month.year > $0 } ?? true
            yearView.transition(slide ? (forward ? .forward : .backward) : .none) { [self] in
                yearView.show(year: focus.month.year, focus: focus, tally: tally, calendar: calendar)
            }
        }
    }

    /// How much of the month's title a narrow column keeps, longest first.
    private enum TitleRung: CaseIterable {
        case full, short, small, bare
    }

    private func titleText(_ rung: TitleRung) -> NSAttributedString {
        let small = rung == .small || rung == .bare
        let font = UIFontMetrics(forTextStyle: small ? .title3 : .title2)
            .scaledFont(for: .systemFont(ofSize: small ? 18 : 22, weight: .bold), maximumPointSize: 30)
        let text = NSMutableAttributedString()
        guard focus.mode == .month else {
            text.append(
                NSAttributedString(
                    string: ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar),
                    attributes: [.font: font, .foregroundColor: Theme.Color.label]))
            return text
        }
        let name =
            rung == .full
            ? ChatCalendarWords.monthName(focus.month, calendar: calendar)
            : ChatCalendarWords.shortMonthName(focus.month, calendar: calendar)
        text.append(NSAttributedString(string: name, attributes: [.font: font, .foregroundColor: Theme.Color.label]))
        guard rung != .bare else { return text }
        text.append(
            NSAttributedString(
                string: " " + ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar),
                attributes: [.font: font, .foregroundColor: Theme.Color.accent]))
        return text
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fitTitle()
    }

    /// The month's full name while it fits beside Today and the chevrons, then its short name, then
    /// smaller type, and in this year's months the short name alone ("Dec" in an iPad's sidebar),
    /// so the title is never cut short. The button's own chevron and insets are measured, not guessed.
    private func fitTitle() {
        guard header.bounds.width > 0 else { return }
        let others = [todayButton, previousButton, nextButton].reduce(CGFloat(0)) { $0 + $1.bounds.width }
        let shown = titleText(titleRung).size().width
        let chrome = max(0, titleButton.intrinsicContentSize.width - shown)
        let room = header.bounds.width - others - header.spacing * 3 - chrome
        let thisYear = focus.month.year == ChatDay(Date(), calendar: calendar).year
        let rungs = TitleRung.allCases.filter { $0 != .bare || thisYear }
        let fitting = focus.mode == .month ? rungs.first { titleText($0).size().width <= room } ?? rungs.last! : .full
        guard fitting != titleRung else { return }
        titleRung = fitting
        titleButton.configuration?.attributedTitle = AttributedString(titleText(fitting))
    }

    private func renderHeader() {
        let month = focus.mode == .month
        titleButton.configuration?.attributedTitle = AttributedString(titleText(month ? titleRung : .full))
        setNeedsLayout()
        titleButton.accessibilityLabel =
            month
            ? ChatCalendarWords.monthTitle(focus.month, calendar: calendar)
            : ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar)

        let bounds = tally.bounds
        let showingToday = month && focus.day == bounds.today
        todayButton.isEnabled = !showingToday
        let back = focus.stepped(.previousPage, bounds: bounds, calendar: calendar)
        let forth = focus.stepped(.nextPage, bounds: bounds, calendar: calendar)
        previousButton.isEnabled = back != focus
        nextButton.isEnabled = forth != focus
        previousButton.accessibilityLabel = month ? ChatCalendarWords.previousMonth : ChatCalendarWords.previousYear
        nextButton.accessibilityLabel = month ? ChatCalendarWords.nextMonth : ChatCalendarWords.nextYear
    }

    // MARK: Presses

    func choose(_ next: ChatCalendarFocus) {
        guard next != focus else { return }
        onFocus?(next)
    }

    func step(_ step: ChatCalendarStep) {
        let next = focus.stepped(step, bounds: tally.bounds, calendar: calendar)
        guard next != focus else {
            if step == .previousPage || step == .nextPage { Theme.Haptics.warning() }
            return
        }
        switch step {
        case .previousPage, .nextPage, .toggleMode: Theme.Haptics.notch()
        default: Theme.Haptics.selection()
        }
        onFocus?(next)
    }

    private func choose(mode: ChatCalendarMode) {
        guard mode != focus.mode else { return }
        step(.toggleMode)
    }

    @objc private func swiped(_ swipe: UISwipeGestureRecognizer) {
        step(swipe.direction == .left ? .nextPage : .previousPage)
    }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        switch direction {
        case .left, .next: step(.nextPage)
        case .right, .previous: step(.previousPage)
        default: return false
        }
        let page =
            focus.mode == .month
            ? ChatCalendarWords.monthTitle(focus.month, calendar: calendar)
            : ChatCalendarWords.yearTitle(focus.month.year, calendar: calendar)
        UIAccessibility.post(notification: .pageScrolled, argument: page)
        return true
    }

    /// The title's menu: this year's months that had chats, then every other year that had any.
    private func jumpMenu() -> [UIMenuElement] {
        let years = tally.activeYears
        guard focus.mode == .month else {
            return years.map { year in
                UIAction(
                    title: ChatCalendarWords.yearTitle(year, calendar: calendar),
                    subtitle: ChatCalendarWords.chats(tally.span(year: year).chats),
                    state: year == focus.month.year ? .on : .off
                ) { [weak self] _ in self?.choose(ChatCalendarFocus(mode: .year, month: ChatMonth(year: year, month: 12))) }
            }
        }
        var menu: [UIMenuElement] = []
        for year in years {
            let months = ChatMonth.months(of: year, calendar: calendar).reversed()
                .filter { tally.span($0).chats > 0 }
                .map { month in
                    UIAction(
                        title: ChatCalendarWords.monthName(month, calendar: calendar),
                        subtitle: ChatCalendarWords.chats(tally.span(month).chats),
                        state: month == focus.month ? .on : .off
                    ) { [weak self] _ in
                        guard let self else { return }
                        Theme.Haptics.selection()
                        self.choose(ChatCalendarFocus(month: month, day: self.tally.latestDay(in: month)))
                    }
                }
            let title = ChatCalendarWords.yearTitle(year, calendar: calendar)
            menu.append(
                year == focus.month.year
                    ? UIMenu(title: title, options: .displayInline, children: months)
                    : UIMenu(title: title, subtitle: ChatCalendarWords.chats(tally.span(year: year).chats), children: months))
        }
        return menu
    }
}

/// Which way a page of the calendar moves when it changes.
enum ChatCalendarSlide {
    case none
    case forward
    case backward
}

extension UIView {
    /// Changes what a calendar page shows, sliding the old page out the way it went and the new
    /// one in behind it, or fading when the person asked for less motion.
    @MainActor
    func transition(_ slide: ChatCalendarSlide, change: @escaping () -> Void) {
        guard slide != .none, let superview, window != nil, bounds.width > 0 else {
            change()
            return
        }
        guard !UIAccessibility.isReduceMotionEnabled else {
            UIView.transition(with: self, duration: 0.2, options: .transitionCrossDissolve, animations: change)
            return
        }
        guard let old = snapshotView(afterScreenUpdates: false) else {
            change()
            return
        }
        old.frame = frame
        superview.insertSubview(old, aboveSubview: self)
        change()
        let shift = bounds.width * 0.6 * (slide == .forward ? 1 : -1)
        transform = CGAffineTransform(translationX: shift, y: 0)
        alpha = 0
        UIView.animate(
            withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.transform = .identity
            self.alpha = 1
            old.transform = CGAffineTransform(translationX: -shift, y: 0)
            old.alpha = 0
        } completion: { _ in
            old.removeFromSuperview()
        }
    }
}

/// The tint a day or a small month's square is drawn in, by its step against the person's days.
enum ChatHeat {
    private static let darkAlphas: [CGFloat] = [0, 0.14, 0.27, 0.45, 0.72]
    private static let lightAlphas: [CGFloat] = [0, 0.13, 0.27, 0.48, 0.78]

    static let fills: [UIColor] = (0...4).map { level in
        UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            if level == 0 {
                return dark ? UIColor(white: 1, alpha: 0.045) : UIColor(white: 0, alpha: 0.04)
            }
            let alphas = dark ? darkAlphas : lightAlphas
            return Theme.Color.accent.resolvedColor(with: traits).withAlphaComponent(alphas[level])
        }
    }

    /// Whether a day at this step wears the accent's own ink for its figure and its dot.
    static func isDeep(_ level: Int, traits: UITraitCollection) -> Bool {
        level >= 4 || (level == 3 && traits.userInterfaceStyle != .dark)
    }
}

/// Six weeks of days, each a round cell the size of a fingertip.
@MainActor
final class ChatMonthGrid: UIView, UIContextMenuInteractionDelegate {
    weak var owner: ChatCalendarPanel?
    static let rowHeight: CGFloat = 46
    private var cells: [ChatDayCell] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        for _ in 0..<(ChatMonthLayout.fixedWeeks * 7) {
            let cell = ChatDayCell()
            cell.addAction(
                UIAction { [weak self, weak cell] _ in
                    guard let day = cell?.day else { return }
                    self?.pressed(day)
                }, for: .primaryActionTriggered)
            cell.addInteraction(UIContextMenuInteraction(delegate: self))
            cells.append(cell)
            addSubview(cell)
        }
        heightAnchor.constraint(equalToConstant: Self.rowHeight * CGFloat(ChatMonthLayout.fixedWeeks)).isActive = true
        accessibilityContainerType = .semanticGroup
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width / 7
        for (index, cell) in cells.enumerated() {
            cell.frame = CGRect(
                x: CGFloat(index % 7) * width, y: CGFloat(index / 7) * Self.rowHeight, width: width,
                height: Self.rowHeight)
        }
    }

    func show(focus: ChatCalendarFocus, tally: ChatCalendarTally, calendar: Calendar) {
        let layout = focus.month.layout(calendar: calendar)
        let today = tally.bounds.today
        let now = Date()
        for (index, cell) in cells.enumerated() {
            guard let day = layout.day(atCell: index) else {
                cell.show(nil)
                continue
            }
            let facts = tally.facts(day)
            cell.show(
                ChatDayCell.Look(
                    day: day, number: day.day, level: tally.level(of: day), mark: facts.mark,
                    isToday: day == today, isChosen: day == focus.day, isFuture: day > today,
                    spoken: ChatCalendarWords.spoken(day, facts: facts, isToday: day == today, now: now, calendar: calendar)))
        }
        accessibilityLabel = ChatCalendarWords.monthTitle(focus.month, calendar: calendar)
    }

    private func pressed(_ day: ChatDay) {
        guard let owner else { return }
        Theme.Haptics.selection()
        owner.choose(.showing(day))
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let cell = interaction.view as? ChatDayCell, let day = cell.day, !cell.isFuture, let owner else {
            return nil
        }
        return UIContextMenuConfiguration.offering(
            identifier: day.key as NSString,
            previewProvider: { [weak owner] in owner?.dayPreview?(day) },
            actionProvider: { [weak owner] _ in owner?.dayMenu?(day) })
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        (interaction.view as? ChatDayCell)?.targetedPreview()
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        (interaction.view as? ChatDayCell)?.targetedPreview()
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: any UIContextMenuInteractionCommitAnimating
    ) {
        guard let day = (interaction.view as? ChatDayCell)?.day else { return }
        animator.preferredCommitStyle = .dismiss
        animator.addCompletion { [weak self] in self?.owner?.choose(.showing(day)) }
    }
}

/// One day: its number on a disc tinted by its step, a ring for today, the ink of the label for
/// the chosen day, and a dot under the number for a chat that waits or is unread.
@MainActor
final class ChatDayCell: UIControl {
    struct Look: Equatable {
        let day: ChatDay
        let number: Int
        let level: Int
        let mark: ChatCalendarTally.Mark?
        let isToday: Bool
        let isChosen: Bool
        let isFuture: Bool
        let spoken: String
    }

    static let diameter: CGFloat = 42
    private(set) var day: ChatDay?
    private var look: Look?
    let disc = UIView()
    private let number = UILabel()
    private let dot = UIView()

    var isFuture: Bool { look?.isFuture ?? true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        disc.isUserInteractionEnabled = false
        disc.layer.cornerRadius = Self.diameter / 2
        disc.layer.cornerCurve = .circular
        addSubview(disc)
        number.textAlignment = .center
        number.adjustsFontForContentSizeCategory = true
        disc.addSubview(number)
        dot.layer.cornerRadius = 2.5
        disc.addSubview(dot)
        isAccessibilityElement = true
        hoverStyle = UIHoverStyle(effect: .lift, shape: .circle)
        sendsPrimaryActionOnTap()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) {
            (cell: ChatDayCell, _) in cell.paint()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(Self.diameter, bounds.width - 2, bounds.height - 2)
        disc.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        disc.center = CGPoint(x: bounds.midX, y: bounds.midY)
        disc.layer.cornerRadius = side / 2
        number.frame = disc.bounds.offsetBy(dx: 0, dy: -1)
        dot.frame = CGRect(x: (side - 5) / 2, y: side - 9, width: 5, height: 5)
    }

    func show(_ next: Look?) {
        guard next != look || next == nil else { return }
        look = next
        day = next?.day
        paint()
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            let scale: CGFloat = isHighlighted ? 0.9 : 1
            UIView.animate(
                withDuration: 0.18, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) { self.disc.transform = CGAffineTransform(scaleX: scale, y: scale) }
        }
    }

    func targetedPreview() -> UITargetedPreview? {
        guard window != nil else { return nil }
        let parameters = UIPreviewParameters()
        parameters.visiblePath = UIBezierPath(ovalIn: disc.bounds)
        parameters.backgroundColor = .clear
        return UITargetedPreview(view: disc, parameters: parameters)
    }

    private func paint() {
        guard let look else {
            isHidden = true
            isEnabled = false
            accessibilityElementsHidden = true
            return
        }
        isHidden = false
        accessibilityElementsHidden = false
        isEnabled = !look.isFuture
        let traits = traitCollection
        let deep = ChatHeat.isDeep(look.level, traits: traits)
        let weight: UIFont.Weight = look.isChosen || look.isToday ? .bold : .medium
        number.font = UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: .monospacedDigitSystemFont(ofSize: 16, weight: weight), maximumPointSize: 21)
        number.text = NumberFormatter.localizedString(from: NSNumber(value: look.number), number: .none)

        if look.isChosen {
            disc.backgroundColor = Theme.Color.label
            number.textColor = Theme.Color.background
            disc.layer.borderWidth = 0
        } else {
            disc.backgroundColor = look.isFuture ? .clear : ChatHeat.fills[look.level]
            if look.isFuture {
                number.textColor = Theme.Color.tertiaryLabel
            } else if deep {
                number.textColor = Theme.Color.onAccent
            } else if look.isToday {
                number.textColor = Theme.Color.accent
            } else {
                number.textColor = look.level == 0 ? Theme.Color.secondaryLabel : Theme.Color.label
            }
            disc.layer.borderWidth = look.isToday ? 1.6 : 0
            disc.layer.borderColor = Theme.Color.accent.resolvedColor(with: traits).cgColor
        }

        switch look.mark {
        case .needsYou:
            dot.isHidden = false
            dot.backgroundColor = Theme.Color.warning
        case .unread:
            dot.isHidden = false
            dot.backgroundColor = deep && !look.isChosen ? Theme.Color.onAccent : Theme.Color.accent
        case nil:
            dot.isHidden = true
        }

        accessibilityLabel = look.spoken
        accessibilityHint = look.isFuture ? nil : ChatCalendarWords.dayHint
        var traitsOut: UIAccessibilityTraits = .button
        if look.isChosen { traitsOut.insert(.selected) }
        if look.isFuture { traitsOut.insert(.notEnabled) }
        accessibilityTraits = traitsOut
    }
}
