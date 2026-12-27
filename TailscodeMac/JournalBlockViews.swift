import AppKit
import TailscodeCore
import TailscodeMetal

/// One block of the page, which takes the next version of itself in place.
@MainActor
protocol JournalBlockView: NSView {
    func show(_ block: JournalBoard.Block)
    func dress()
}

/// A block that is made anew whenever it says something else.
class JournalPlainBlock: NSView, JournalBlockView {
    private var shown: JournalBoard.Block?
    private var content: NSView?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ block: JournalBoard.Block) {
        guard block != shown else { return }
        shown = block
        rebuild(block)
    }

    func dress() { if let shown { rebuild(shown) } }

    private func rebuild(_ block: JournalBoard.Block) {
        content?.removeFromSuperview()
        content = make(block)
        content?.pinned(in: self)
    }

    func make(_ block: JournalBoard.Block) -> NSView? { nil }
}

/// What the page is about, each name a press away from the first chat it is about.
final class JournalNamesView: JournalPlainBlock {
    var onPick: ((String) -> Void)?

    override func make(_ block: JournalBoard.Block) -> NSView? {
        guard case .names(let names) = block else { return nil }
        let flow = JournalFlow()
        flow.set(
            names.enumerated().map { index, name in
                JournalChip(name, tint: JournalLook.lights[index % JournalLook.lights.count]) { [weak self] in self?.onPick?(name) }
            })
        return flow
    }
}

/// The page in numbers.
final class JournalFiguresView: JournalPlainBlock {
    override func make(_ block: JournalBoard.Block) -> NSView? {
        guard case .figures(let figures) = block else { return nil }
        return JournalLook.card(JournalTiles(figures.map(Self.tile)), inset: 16)
    }

    private static func tile(_ figure: JournalBoard.Figure) -> NSView {
        let value = RowKit.label(figure.value, font: JournalLook.figure(), color: MacTheme.Color.label)
        let name = RowKit.label(figure.name, font: JournalLook.small(), color: MacTheme.Color.secondaryLabel)
        for label in [value, name] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.setAccessibilityElement(false)
        }
        let tile = NSStackView(views: [value, name])
        tile.orientation = .vertical
        tile.alignment = .leading
        tile.spacing = 0
        tile.setAccessibilityElement(true)
        tile.setAccessibilityRole(.staticText)
        tile.setAccessibilityLabel(figure.value + " " + figure.name)
        return tile
    }
}

/// The room the figures and the chats will take, while the servers are still being asked.
final class JournalAwaitedView: JournalPlainBlock {
    override func make(_ block: JournalBoard.Block) -> NSView? {
        let column = FillingStack(
            views: [InkBones.figures(), InkBones.rows(4)].map { bones in
                bones.ink = JournalLook.resolved(MacTheme.Color.secondaryLabel.withAlphaComponent(0.26), on: self)
                bones.isStill = JournalLook.isStill
                return JournalLook.card(bones, inset: 16)
            })
        column.spacing = 24
        return column
    }
}

/// Why a page has no sentences, or no page at all, and what helps.
final class JournalNoticeView: JournalPlainBlock {
    var onAct: ((JournalBoard.Notice.Act) -> Void)?

    override func make(_ block: JournalBoard.Block) -> NSView? {
        guard case .notice(let notice) = block else { return nil }
        let column = FillingStack(topDown: false, stretches: false)
        column.spacing = 12
        if !notice.text.isEmpty { column.addArrangedSubview(line(notice)) }
        if let act = notice.act, let title = notice.button {
            let button = RowKit.ActionButton(title: title) { [weak self] in self?.onAct?(act) }
            button.image = JournalLook.symbol(Self.symbol(act), size: 11)
            button.imagePosition = .imageLeading
            button.controlSize = .large
            if notice.text.isEmpty { button.bezelColor = MacTheme.Color.accent }
            column.addArrangedSubview(button)
        }
        return notice.text.isEmpty ? column : JournalLook.card(column, inset: 16)
    }

    private static func symbol(_ act: JournalBoard.Notice.Act) -> String {
        switch act {
        case .openSettings: "gear"
        case .retry: "arrow.clockwise"
        case .addServer: "plus"
        case .turn: "chevron.backward"
        }
    }

    private func line(_ notice: JournalBoard.Notice) -> NSView {
        let mark = NSImageView(image: JournalLook.symbol(notice.symbol, size: 16, weight: .medium) ?? NSImage())
        mark.contentTintColor = notice.symbol.hasPrefix("apple") ? JournalLook.lights[2] : MacTheme.Color.secondaryLabel
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.setContentCompressionResistancePriority(.required, for: .horizontal)
        if notice.isWait, !JournalLook.isStill { mark.addSymbolEffect(.pulse, options: .repeating) }
        let words = RowKit.wrapping(notice.text, font: JournalLook.text(), color: MacTheme.Color.secondaryLabel)
        let row = NSStackView(views: [mark, words])
        row.spacing = 12
        row.alignment = .centerY
        return row
    }
}

/// The seven days of a week, the newest first, each with how much it held and what it was about.
final class JournalDaysView: JournalPlainBlock {
    var onOpen: ((JournalSpan) -> Void)?

    override func make(_ block: JournalBoard.Block) -> NSView? {
        guard case .days(let days) = block else { return nil }
        let column = FillingStack(topDown: false)
        column.spacing = 0
        for (index, day) in days.enumerated() {
            if index > 0 { column.addArrangedSubview(JournalRule(inset: 66)) }
            column.addArrangedSubview(row(day))
        }
        return JournalLook.card(column)
    }

    private func row(_ day: JournalBoard.Day) -> NSView {
        let weekday = RowKit.label(day.weekday.uppercased(), font: .systemFont(ofSize: 10, weight: .semibold), color: MacTheme.Color.secondaryLabel)
        let date = RowKit.label(day.date, font: JournalLook.figure(18), color: MacTheme.Color.label)
        let when = NSStackView(views: [weekday, date])
        when.orientation = .vertical
        when.alignment = .centerX
        when.spacing = 0
        when.widthAnchor.constraint(equalToConstant: 38).isActive = true
        let words = RowKit.label(
            day.words, font: JournalLook.text(), color: day.isWritten ? MacTheme.Color.label : MacTheme.Color.secondaryLabel)
        words.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let detail = RowKit.label(day.detail, font: JournalLook.small(), color: MacTheme.Color.secondaryLabel)
        detail.alignment = .right
        detail.setContentCompressionResistancePriority(.required, for: .horizontal)
        detail.widthAnchor.constraint(equalToConstant: 84 * MacTheme.UIScale.factor).isActive = true
        let isQuiet = day.detail.isEmpty
        let text = FillingStack(views: isQuiet ? [words] : [words, JournalBar(level: day.level)])
        text.spacing = 7
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [when, text, detail])
        row.distribution = .fill
        row.spacing = 14
        row.alignment = .centerY
        row.edgeInsets = NSEdgeInsets(top: isQuiet ? 6 : 10, left: 13, bottom: isQuiet ? 6 : 10, right: 14)
        let press = PressSurface(content: row, outset: NSEdgeInsets(), radius: 0)
        press.onPress = { [weak self] in self?.onOpen?(day.span) }
        press.setAccessibilityElement(true)
        press.setAccessibilityRole(.button)
        press.setAccessibilityLabel([day.weekday, day.date, day.words, day.detail].filter { !$0.isEmpty }.joined(separator: ", "))
        return press
    }
}

/// The projects with the least in them, a line each. A press opens one as a chapter of its own.
final class JournalProjectsView: JournalPlainBlock {
    var onOpen: ((String) -> Void)?
    var onMore: ((String) -> Void)?

    override func make(_ block: JournalBoard.Block) -> NSView? {
        guard case .projects(let projects, let hidden, let isOpen) = block else { return nil }
        let title = RowKit.label(JournalWords.otherProjects, font: JournalLook.chapter(), color: MacTheme.Color.label)
        title.setAccessibilityRole(.init(rawValue: "AXHeading"))
        let column = FillingStack(topDown: false)
        column.spacing = 0
        for (index, project) in projects.enumerated() {
            if index > 0 { column.addArrangedSubview(JournalRule(inset: 13)) }
            column.addArrangedSubview(row(project))
        }
        if hidden > 0 || isOpen {
            column.addArrangedSubview(JournalRule(inset: 13))
            let more = RowKit.ActionButton(title: hidden > 0 ? JournalWords.showMore(hidden) : JournalWords.showLess) { [weak self] in
                self?.onMore?(JournalBoard.projects)
            }
            more.isBordered = false
            more.font = JournalLook.small(.medium)
            more.contentTintColor = MacTheme.Color.accent
            more.heightAnchor.constraint(equalToConstant: 34).isActive = true
            let foot = NSStackView(views: [more])
            foot.edgeInsets = NSEdgeInsets(top: 0, left: 13, bottom: 0, right: 13)
            column.addArrangedSubview(foot)
        }
        let whole = FillingStack(views: [title, JournalLook.card(column)])
        whole.spacing = 9
        return whole
    }

    private func row(_ project: JournalBoard.Chapter) -> NSView {
        let name = RowKit.label(project.name, font: JournalLook.text(), color: MacTheme.Color.label)
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let detail = RowKit.label(project.detail, font: JournalLook.small(), color: MacTheme.Color.secondaryLabel)
        let sign = NSImageView(image: JournalLook.symbol("chevron.down", size: 9, weight: .bold) ?? NSImage())
        sign.contentTintColor = MacTheme.Color.secondaryLabel
        for view in [detail, sign] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        let row = NSStackView(views: [name, RowKit.spacer(), detail, sign])
        row.spacing = 10
        row.alignment = .centerY
        row.edgeInsets = NSEdgeInsets(top: 9, left: 13, bottom: 9, right: 14)
        let press = PressSurface(content: row, outset: NSEdgeInsets(), radius: 0)
        press.onPress = { [weak self] in self?.onOpen?(project.id) }
        press.setAccessibilityElement(true)
        press.setAccessibilityRole(.button)
        press.setAccessibilityLabel(project.spoken)
        return press
    }
}

/// The small print.
final class JournalFootView: JournalPlainBlock {
    override func make(_ block: JournalBoard.Block) -> NSView? {
        guard case .foot(let lines) = block else { return nil }
        return RowKit.wrapping(lines.joined(separator: "\n"), font: JournalLook.small(), color: MacTheme.Color.secondaryLabel)
    }
}

final class JournalRule: NSView {
    private let inset: CGFloat

    init(inset: CGFloat) {
        self.inset = inset
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 1).isActive = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        MacTheme.Color.separator.setFill()
        let isRight = userInterfaceLayoutDirection == .rightToLeft
        NSRect(x: isRight ? 0 : inset, y: 0, width: bounds.width - inset, height: 1).fill()
    }
}

/// A project's chats, or the chats that wait or only talked: a heading and a card of rows.
final class JournalChapterView: NSView, JournalBlockView {
    var onOpen: ((JournalBoard.Row) -> Void)?
    var onToggle: ((JournalBoard.Row) -> Void)?
    var onMore: ((String) -> Void)?
    var isRowOpen: ((String) -> Bool)?

    private let title = RowKit.label("", font: JournalLook.chapter(), color: MacTheme.Color.label)
    private let detail = RowKit.label("", font: JournalLook.small(), color: MacTheme.Color.secondaryLabel)
    private let bar = JournalBar(level: 0)
    private let column = FillingStack(topDown: false)
    private let ground = RowKit.Ground(frame: .zero)
    private let more: RowKit.ActionButton
    private(set) var rows: [JournalRowView] = []
    private var key = ""
    private var isWaiting = false

    init() {
        more = RowKit.ActionButton(title: "") {}
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        title.setAccessibilityRole(.init(rawValue: "AXHeading"))
        detail.setContentHuggingPriority(.required, for: .horizontal)
        detail.setContentCompressionResistancePriority(.required, for: .horizontal)
        let head = NSStackView(views: [title, RowKit.spacer(), detail])
        head.alignment = .firstBaseline
        column.spacing = 0
        let card = NSView()
        card.translatesAutoresizingMaskIntoConstraints = false
        ground.radius = JournalLook.cardRadius
        ground.pinned(in: card)
        column.pinned(in: card)
        card.wantsLayer = true
        card.layer?.cornerRadius = JournalLook.cardRadius
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        let whole = FillingStack(views: [head, bar, card])
        whole.spacing = 9
        whole.setCustomSpacing(6, after: head)
        whole.pinned(in: self)
        more.isBordered = false
        more.setAction { [weak self] in if let self { onMore?(key) } }
        dress()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func dress() {
        title.font = JournalLook.chapter()
        detail.font = JournalLook.small()
        more.font = JournalLook.small(.medium)
        more.contentTintColor = MacTheme.Color.accent
        ground.fill = MacTheme.Color.canvasRaised
        ground.stroke = isWaiting ? MacTheme.Color.warning.withAlphaComponent(0.6) : MacTheme.Color.separator
        ground.needsDisplay = true
        rows.forEach { $0.dress() }
    }

    func show(_ block: JournalBoard.Block) {
        switch block {
        case .chapter(let chapter):
            key = chapter.id
            set(chapter.name, chapter.detail, chapter.rows, hidden: chapter.hidden, isOpen: chapter.isOpen)
            bar.level = chapter.share
        case .talks(let talks, let hidden, let isOpen):
            key = JournalBoard.talks
            set(JournalWords.talks, "", talks, hidden: hidden, isOpen: isOpen)
            bar.isHidden = true
        case .waiting(let waiting, let hidden, let isOpen):
            key = JournalBoard.waiting
            isWaiting = true
            set(JournalWords.waiting, "", waiting, hidden: hidden, isOpen: isOpen)
            bar.isHidden = true
            dress()
        default: break
        }
    }

    private func set(_ name: String, _ facts: String, _ next: [JournalBoard.Row], hidden: Int, isOpen: Bool) {
        title.stringValue = name
        detail.stringValue = facts
        if rows.map({ $0.row?.id }) != next.map({ Optional($0.id) }) { rebuild(next) }
        for (view, row) in zip(rows, next) { view.show(row, isOpen: isRowOpen?(row.id) == true) }
        more.isHidden = hidden == 0 && !isOpen
        more.title = hidden > 0 ? JournalWords.showMore(hidden) : JournalWords.showLess
    }

    private func rebuild(_ next: [JournalBoard.Row]) {
        let kept = Dictionary(rows.compactMap { view in view.row.map { ($0.id, view) } }, uniquingKeysWith: { first, _ in first })
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rows = next.map { row in
            if let view = kept[row.id] { return view }
            let view = JournalRowView()
            view.onOpen = { [weak self] in self?.onOpen?($0) }
            view.onToggle = { [weak self] in self?.onToggle?($0) }
            return view
        }
        for (index, view) in rows.enumerated() {
            if index > 0 { column.addArrangedSubview(JournalRule(inset: 55)) }
            column.addArrangedSubview(view)
        }
        let foot = NSStackView(views: [more])
        foot.edgeInsets = NSEdgeInsets(top: 0, left: 55, bottom: 0, right: 13)
        foot.detachesHiddenViews = true
        more.heightAnchor.constraint(equalToConstant: 34).isActive = true
        column.addArrangedSubview(foot)
    }
}
