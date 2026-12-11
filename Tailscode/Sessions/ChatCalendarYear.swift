import TailscodeCore
import UIKit

/// A year at a glance: what it added up to in one line, twelve small months of tinted squares,
/// and the scale the tint is read by. A square is a day to tap, a month's name is the month, and a
/// held month offers its verbs.
@MainActor
final class ChatYearView: UIScrollView {
    weak var owner: ChatCalendarPanel?
    private let content = UIStackView()
    private let facts = UILabel()
    private let grid = ChatYearGrid()
    private let legend = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        alwaysBounceVertical = false
        showsVerticalScrollIndicator = true
        content.axis = .vertical
        content.spacing = Theme.Spacing.m
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor, constant: Theme.Spacing.xs),
            content.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.m),
            content.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor),
        ])
        facts.numberOfLines = 0
        facts.adjustsFontForContentSizeCategory = true
        facts.font = UIFontMetrics(forTextStyle: .subheadline)
            .scaledFont(for: .systemFont(ofSize: 14, weight: .regular), maximumPointSize: 22)
        facts.textColor = Theme.Color.secondaryLabel
        content.addArrangedSubview(facts)
        content.addArrangedSubview(grid)
        buildLegend()
        content.addArrangedSubview(legend)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(year: Int, focus: ChatCalendarFocus, tally: ChatCalendarTally, calendar: Calendar) {
        facts.text = ChatCalendarWords.yearLine(tally.yearFacts(year, calendar: calendar), calendar: calendar)
        grid.owner = owner
        grid.show(year: year, focus: focus, tally: tally, calendar: calendar)
    }

    private func buildLegend() {
        legend.axis = .horizontal
        legend.spacing = 4
        legend.alignment = .center
        legend.isAccessibilityElement = false
        legend.accessibilityElementsHidden = true
        let font = UIFontMetrics(forTextStyle: .caption1)
            .scaledFont(for: .systemFont(ofSize: 12, weight: .regular), maximumPointSize: 18)
        func word(_ text: String) -> UILabel {
            let label = UILabel()
            label.text = text
            label.font = font
            label.textColor = Theme.Color.tertiaryLabel
            return label
        }
        legend.addArrangedSubview(UIView())
        legend.addArrangedSubview(word(ChatCalendarWords.fewer))
        for fill in ChatHeat.fills {
            let swatch = UIView()
            swatch.backgroundColor = fill
            swatch.layer.cornerRadius = 2.5
            swatch.widthAnchor.constraint(equalToConstant: 11).isActive = true
            swatch.heightAnchor.constraint(equalToConstant: 11).isActive = true
            legend.addArrangedSubview(swatch)
        }
        legend.addArrangedSubview(word(ChatCalendarWords.more))
    }
}

/// Twelve small months, three across on a phone and four where there is room.
@MainActor
final class ChatYearGrid: UIView {
    weak var owner: ChatCalendarPanel? {
        didSet { for month in months { month.owner = owner } }
    }
    private var months: [ChatMiniMonth] = []
    private lazy var height = heightAnchor.constraint(equalToConstant: 400)

    override init(frame: CGRect) {
        super.init(frame: frame)
        for _ in 0..<12 {
            let month = ChatMiniMonth()
            months.append(month)
            addSubview(month)
        }
        height.isActive = true
        accessibilityContainerType = .semanticGroup
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(year: Int, focus: ChatCalendarFocus, tally: ChatCalendarTally, calendar: Calendar) {
        let all = ChatMonth.months(of: year, calendar: calendar)
        for (index, view) in months.enumerated() {
            guard all.indices.contains(index) else {
                view.isHidden = true
                continue
            }
            view.isHidden = false
            view.show(all[index], focus: focus, tally: tally, calendar: calendar)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let columns = bounds.width >= 520 ? 4 : 3
        let gap = Theme.Spacing.m
        let width = (bounds.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let tall = ChatMiniMonth.height(for: width)
        for (index, view) in months.enumerated() {
            view.setFrameKeepingTransform(
                CGRect(
                    x: CGFloat(index % columns) * (width + gap), y: CGFloat(index / columns) * (tall + gap),
                    width: width, height: tall))
        }
        let rows = (months.count + columns - 1) / columns
        let needed = CGFloat(rows) * tall + CGFloat(rows - 1) * gap
        if abs(height.constant - needed) > 0.5 { height.constant = needed }
    }
}

/// One small month: its name and how many chats it held over six weeks of squares. Drawn in one
/// pass rather than as forty-two views, because a year is twelve of them.
@MainActor
final class ChatMiniMonth: UIView, UIContextMenuInteractionDelegate {
    weak var owner: ChatCalendarPanel?
    private(set) var month: ChatMonth?
    private var layout: ChatMonthLayout?
    private var levels: [Int] = []
    private var today: ChatDay?
    private var chosen: ChatDay?
    private var holdsFocus = false
    private var name = ""
    private var count = ""
    private static let gap: CGFloat = 2.5
    private static let titleHeight: CGFloat = 22

    static func height(for width: CGFloat) -> CGFloat {
        let side = (width - gap * 6) / 7
        return titleHeight + 6 * side + 5 * gap
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = ChatCalendarWords.monthHint
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        sinksWhenPressed()
        addInteraction(UIContextMenuInteraction(delegate: self))
        hoverStyle = UIHoverStyle(effect: .highlight, shape: .rect(cornerRadius: 8))
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) {
            (view: ChatMiniMonth, _) in view.setNeedsDisplay()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ month: ChatMonth, focus: ChatCalendarFocus, tally: ChatCalendarTally, calendar: Calendar) {
        let layout = month.layout(calendar: calendar)
        self.month = month
        self.layout = layout
        levels = (0..<(ChatMonthLayout.fixedWeeks * 7)).map { cell in
            guard let day = layout.day(atCell: cell) else { return -1 }
            return day > tally.bounds.today ? -2 : tally.level(of: day)
        }
        today = tally.bounds.today
        chosen = focus.mode == .month ? focus.day : nil
        holdsFocus = focus.month == month
        let span = tally.span(month)
        name = ChatCalendarWords.shortMonthName(month, calendar: calendar)
        count = span.chats > 0 ? ChatListStatus.count(span.chats) : ""
        accessibilityLabel = ChatCalendarWords.spoken(month, span: span, calendar: calendar)
        setNeedsDisplay()
    }

    private var side: CGFloat { (bounds.width - Self.gap * 6) / 7 }

    override func draw(_ rect: CGRect) {
        guard let layout else { return }
        let traits = traitCollection
        let title = UIFontMetrics(forTextStyle: .footnote)
            .scaledFont(for: .systemFont(ofSize: 13, weight: .bold), maximumPointSize: 16)
        let small = UIFontMetrics(forTextStyle: .caption2)
            .scaledFont(for: .monospacedDigitSystemFont(ofSize: 11, weight: .regular), maximumPointSize: 14)
        (name as NSString).draw(
            at: CGPoint(x: 0, y: 1),
            withAttributes: [.font: title, .foregroundColor: holdsFocus ? Theme.Color.accent : Theme.Color.label])
        let countSize = (count as NSString).size(withAttributes: [.font: small])
        (count as NSString).draw(
            at: CGPoint(x: bounds.width - countSize.width, y: 3),
            withAttributes: [.font: small, .foregroundColor: Theme.Color.tertiaryLabel])

        let side = side
        for (cell, level) in levels.enumerated() where level != -1 {
            let frame = CGRect(
                x: CGFloat(cell % 7) * (side + Self.gap), y: Self.titleHeight + CGFloat(cell / 7) * (side + Self.gap),
                width: side, height: side)
            let path = UIBezierPath(roundedRect: frame, cornerRadius: min(2.5, side / 4))
            if level >= 0 {
                ChatHeat.fills[level].resolvedColor(with: traits).setFill()
                path.fill()
            }
            let day = layout.day(atCell: cell)
            if day == chosen {
                Theme.Color.label.resolvedColor(with: traits).setStroke()
                let ring = UIBezierPath(roundedRect: frame.insetBy(dx: -0.75, dy: -0.75), cornerRadius: 3)
                ring.lineWidth = 1.5
                ring.stroke()
            } else if day == today {
                Theme.Color.accent.resolvedColor(with: traits).setStroke()
                let ring = UIBezierPath(roundedRect: frame.insetBy(dx: -0.7, dy: -0.7), cornerRadius: 3)
                ring.lineWidth = 1.4
                ring.stroke()
            }
        }
    }

    /// The day under a point, or nil over the name or between the squares' rows.
    private func day(at point: CGPoint) -> ChatDay? {
        guard let layout, point.y >= Self.titleHeight else { return nil }
        let pitch = side + Self.gap
        let column = Int(point.x / pitch)
        let row = Int((point.y - Self.titleHeight) / pitch)
        guard (0..<7).contains(column), (0..<6).contains(row) else { return nil }
        let cell = row * 7 + column
        guard levels.indices.contains(cell), levels[cell] >= 0 else { return nil }
        return layout.day(atCell: cell)
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard let month, let owner else { return }
        Theme.Haptics.selection()
        if let day = day(at: tap.location(in: self)) {
            owner.choose(.showing(day))
        } else {
            owner.choose(ChatCalendarFocus(month: month))
        }
    }

    override func accessibilityActivate() -> Bool {
        guard let month, let owner else { return false }
        owner.choose(ChatCalendarFocus(month: month))
        return true
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let month, levels.contains(where: { $0 > 0 }), let owner else { return nil }
        return UIContextMenuConfiguration(identifier: month.key as NSString, previewProvider: nil) {
            [weak owner] _ in owner?.monthMenu?(month)
        }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: any UIContextMenuInteractionCommitAnimating
    ) {
        guard let month else { return }
        animator.addCompletion { [weak self] in self?.owner?.choose(ChatCalendarFocus(month: month)) }
    }
}
