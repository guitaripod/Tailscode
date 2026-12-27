import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// One block of the page, which takes the next version of itself in place.
@MainActor
protocol JournalBlockView: UIView {
    func show(_ block: JournalBoard.Block)
}

/// What the page is about, each name a press away from the first chat it is about.
final class JournalNamesView: UIView, JournalBlockView {
    var onPick: ((String) -> Void)?
    private let flow = JournalFlow()
    private var names: [String] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        fill(with: flow)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ block: JournalBoard.Block) {
        guard case .names(let next) = block, next != names else { return }
        let kept = Set(names)
        names = next
        var delay = 0.0
        flow.set(
            next.enumerated().map { index, name in
                let chip = chip(name, tint: JournalStyle.lights[index % JournalStyle.lights.count])
                guard !kept.contains(name), window != nil, !UIAccessibility.isReduceMotionEnabled else { return chip }
                chip.alpha = 0
                chip.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
                UIView.animate(withDuration: 0.5, delay: delay, usingSpringWithDamping: 0.72, initialSpringVelocity: 0) {
                    chip.alpha = 1
                    chip.transform = .identity
                }
                delay += 0.07
                return chip
            })
    }

    private func chip(_ name: String, tint: UIColor) -> UIView {
        var config = UIButton.Configuration.plain()
        config.title = name
        config.cornerStyle = .capsule
        config.baseForegroundColor = Theme.Color.label
        config.background.backgroundColor = tint.withAlphaComponent(0.16)
        config.background.strokeColor = tint.withAlphaComponent(0.55)
        config.background.strokeWidth = 1
        config.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 13, bottom: 7, trailing: 13)
        config.titleLineBreakMode = .byTruncatingTail
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 14, weight: .medium))
            return outgoing
        }
        return UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in self?.onPick?(name) })
    }
}

/// The page in numbers, three abreast.
final class JournalFiguresView: UIView, JournalBlockView {
    private let grid = UIStackView()
    private var figures: [JournalBoard.Figure] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        grid.axis = .vertical
        grid.spacing = 16
        let card = JournalStyle.card()
        fill(with: card)
        card.fill(with: grid, inset: 16)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ block: JournalBoard.Block) {
        guard case .figures(let next) = block, next != figures else { return }
        let grew = next.count != figures.count && !figures.isEmpty
        figures = next
        grid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let abreast = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 2 : 3
        for start in stride(from: 0, to: next.count, by: abreast) {
            let tiles = (start..<start + abreast).map { next.indices.contains($0) ? Self.tile(next[$0]) : UIView() }
            let row = UIStackView(arrangedSubviews: tiles)
            row.distribution = .fillEqually
            row.alignment = .top
            row.spacing = 10
            grid.addArrangedSubview(row)
            if grew, start > 0 {
                row.alpha = 0
                UIView.animate(withDuration: 0.5) { row.alpha = 1 }
            }
        }
    }

    private static func tile(_ figure: JournalBoard.Figure) -> UIView {
        let value = JournalStyle.label(JournalStyle.figure(), Theme.Color.label, lines: 1)
        value.text = figure.value
        value.adjustsFontSizeToFitWidth = true
        value.minimumScaleFactor = 0.6
        let name = JournalStyle.label(JournalStyle.small(), Theme.Color.secondaryLabel, lines: 2)
        name.text = figure.name
        let tile = UIStackView(arrangedSubviews: [value, name])
        tile.axis = .vertical
        tile.spacing = 1
        tile.isAccessibilityElement = true
        tile.accessibilityLabel = figure.value + " " + figure.name
        return tile
    }
}

/// Why a page has no sentences, or no page at all, and what helps.
final class JournalNoticeView: UIView, JournalBlockView {
    var onAct: ((JournalBoard.Notice.Act) -> Void)?
    private let column = UIStackView()
    private var notice: JournalBoard.Notice?

    override init(frame: CGRect) {
        super.init(frame: frame)
        column.axis = .vertical
        column.spacing = 12
        column.alignment = .leading
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ block: JournalBoard.Block) {
        guard case .notice(let next) = block, next != notice else { return }
        notice = next
        subviews.forEach { $0.removeFromSuperview() }
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if next.text.isEmpty {
            fill(with: column)
        } else {
            let card = JournalStyle.card()
            fill(with: card)
            card.fill(with: column, inset: 16)
            column.addArrangedSubview(line(next))
        }
        if let act = next.act, let title = next.button {
            column.addArrangedSubview(
                JournalStyle.button(title, symbol: Self.symbol(act), prominent: next.text.isEmpty) { [weak self] in self?.onAct?(act) })
        }
    }

    private static func symbol(_ act: JournalBoard.Notice.Act) -> String {
        switch act {
        case .openSettings: "gear"
        case .retry: "arrow.clockwise"
        case .addServer: "plus"
        case .turn: "chevron.backward"
        }
    }

    private func line(_ notice: JournalBoard.Notice) -> UIView {
        let mark = UIImageView(image: UIImage(systemName: notice.symbol) ?? UIImage(systemName: "sparkles"))
        mark.tintColor = notice.symbol.hasPrefix("apple") ? JournalStyle.lights[2] : Theme.Color.secondaryLabel
        mark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.setContentCompressionResistancePriority(.required, for: .horizontal)
        if notice.isWait { mark.addSymbolEffect(.pulse, options: .repeating) }
        let words = JournalStyle.label(Theme.Ramp.font(.rowTitle), Theme.Color.secondaryLabel)
        words.text = notice.text
        let row = UIStackView(arrangedSubviews: [mark, words])
        row.spacing = 12
        row.alignment = .firstBaseline
        return row
    }
}

/// The room the figures and the chats will take, while the servers are still being asked.
final class JournalAwaitedView: UIView, JournalBlockView {
    private let bones = [InkBones.figures(), InkBones.rows(4)]

    override init(frame: CGRect) {
        super.init(frame: frame)
        let column = UIStackView(
            arrangedSubviews: bones.map { bones in
                let card = JournalStyle.card()
                card.fill(with: bones, inset: 16)
                return card
            })
        column.axis = .vertical
        column.spacing = 26
        fill(with: column)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (view: Self, _) in view.dress() }
        dress()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func dress() {
        for bones in bones {
            bones.ink = Theme.Color.secondaryLabel.resolvedColor(with: traitCollection).withAlphaComponent(0.26).cgColor
            bones.isStill = UIAccessibility.isReduceMotionEnabled
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { dress() }
    }

    func show(_ block: JournalBoard.Block) {}
}

/// The seven days of a week, the newest first, each with how much it held and what it was about.
/// Every bar starts and ends where the others do, so the days can be read against each other.
final class JournalDaysView: UIView, JournalBlockView {
    private static let dayWidth: CGFloat = 38, gap: CGFloat = 14
    var onOpen: ((JournalSpan) -> Void)?
    private let column = UIStackView()
    private var days: [JournalBoard.Day] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        column.axis = .vertical
        let card = JournalStyle.card()
        card.clipsToBounds = true
        fill(with: card)
        card.fill(with: column, inset: 0)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _) in view.build() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ block: JournalBoard.Block) {
        guard case .days(let next) = block, next != days else { return }
        days = next
        build()
    }

    private func build() {
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let isLarge = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let font = JournalStyle.small()
        let widest = days.map { ($0.detail as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let when = isLarge ? UIFontMetrics(forTextStyle: .title2).scaledValue(for: Self.dayWidth) : Self.dayWidth
        for (index, day) in days.enumerated() {
            if index > 0 { column.addArrangedSubview(JournalRule(inset: 14 + when + Self.gap)) }
            column.addArrangedSubview(row(day, when: when, detail: isLarge ? nil : widest.rounded(.up)))
        }
    }

    /// - Parameter width: what is kept for the count beside the bar; nil has it stand under the bar.
    private func row(_ day: JournalBoard.Day, when width: CGFloat, detail wide: CGFloat?) -> UIView {
        let isQuiet = day.detail.isEmpty
        let weekday = JournalStyle.label(JournalStyle.weekday(), Theme.Color.secondaryLabel, lines: 1)
        weekday.text = day.weekday.uppercased()
        weekday.textAlignment = .center
        weekday.adjustsFontSizeToFitWidth = true
        weekday.minimumScaleFactor = 0.7
        let date = JournalStyle.label(JournalStyle.figure(20), isQuiet ? Theme.Color.secondaryLabel : Theme.Color.label, lines: 1)
        date.text = day.date
        date.textAlignment = .center
        date.adjustsFontSizeToFitWidth = true
        date.minimumScaleFactor = 0.7
        let when = UIStackView(arrangedSubviews: [weekday, date])
        when.axis = .vertical
        when.widthAnchor.constraint(equalToConstant: width).isActive = true
        let words = JournalStyle.label(Theme.Ramp.font(.rowTitle), day.isWritten ? Theme.Color.label : Theme.Color.secondaryLabel, lines: wide == nil ? 4 : 2)
        words.text = day.words
        let text = UIStackView(arrangedSubviews: isQuiet ? [words] : [words, foot(day, wide)])
        text.axis = .vertical
        text.spacing = 6
        let row = UIStackView(arrangedSubviews: [when, text])
        row.spacing = Self.gap
        row.alignment = .center
        row.isUserInteractionEnabled = false
        let press = JournalPress { [weak self] in self?.onOpen?(day.span) }
        press.fill(with: row, inset: 14, above: isQuiet ? 8 : 12)
        press.isAccessibilityElement = true
        press.accessibilityTraits = .button
        press.accessibilityLabel = [day.weekday, day.date, day.words, day.detail].filter { !$0.isEmpty }.joined(separator: ", ")
        return press
    }

    /// How much the day held: a bar as long as its share of the busiest day, and the count.
    private func foot(_ day: JournalBoard.Day, _ wide: CGFloat?) -> UIView {
        let detail = JournalStyle.label(JournalStyle.small(), Theme.Color.secondaryLabel, lines: 1)
        detail.text = day.detail
        let foot = UIStackView(arrangedSubviews: [JournalBar(level: day.level), detail])
        guard let wide else {
            foot.axis = .vertical
            foot.spacing = 5
            return foot
        }
        detail.textAlignment = effectiveUserInterfaceLayoutDirection == .rightToLeft ? .left : .right
        detail.setContentCompressionResistancePriority(.required, for: .horizontal)
        detail.widthAnchor.constraint(equalToConstant: wide).isActive = true
        foot.spacing = 12
        foot.alignment = .center
        return foot
    }
}

/// The projects with the least in them, a line each. A press opens one as a chapter of its own.
final class JournalProjectsView: UIView, JournalBlockView {
    var onOpen: ((String) -> Void)?
    var onMore: ((String) -> Void)?
    private let title = JournalStyle.label(JournalStyle.chapter(), Theme.Color.label, lines: 1)
    private let column = UIStackView()
    private var shown: JournalBoard.Block?

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.text = JournalWords.otherProjects
        title.accessibilityTraits = .header
        column.axis = .vertical
        let card = JournalStyle.card()
        card.clipsToBounds = true
        card.fill(with: column)
        let whole = UIStackView(arrangedSubviews: [title, card])
        whole.axis = .vertical
        whole.spacing = 10
        fill(with: whole)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: Self, _) in
            if let shown = view.shown { view.build(shown) }
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ block: JournalBoard.Block) {
        guard block != shown else { return }
        shown = block
        build(block)
    }

    private func build(_ block: JournalBoard.Block) {
        guard case .projects(let projects, let hidden, let isOpen) = block else { return }
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, project) in projects.enumerated() {
            if index > 0 { column.addArrangedSubview(JournalRule(inset: 14)) }
            column.addArrangedSubview(row(project))
        }
        guard hidden > 0 || isOpen else { return }
        column.addArrangedSubview(JournalRule(inset: 14))
        column.addArrangedSubview(
            JournalStyle.more(hidden > 0 ? JournalWords.showMore(hidden) : JournalWords.showLess) { [weak self] in self?.onMore?(JournalBoard.projects) })
    }

    private func row(_ project: JournalBoard.Chapter) -> UIView {
        let name = JournalStyle.label(Theme.Ramp.font(.rowTitle), Theme.Color.label, lines: 1)
        name.text = project.name
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let detail = JournalStyle.label(JournalStyle.small(), Theme.Color.secondaryLabel, lines: 1)
        detail.text = project.detail
        let sign = UIImageView(image: UIImage(systemName: "chevron.down"))
        sign.tintColor = Theme.Color.secondaryLabel
        sign.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)
        for view in [detail, sign] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        let isLarge = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let words = UIStackView(arrangedSubviews: [name, detail])
        words.axis = isLarge ? .vertical : .horizontal
        words.alignment = isLarge ? .leading : .firstBaseline
        words.spacing = isLarge ? 2 : 10
        let row = UIStackView(arrangedSubviews: [words, sign])
        row.spacing = 10
        row.alignment = .center
        row.isUserInteractionEnabled = false
        let press = JournalPress { [weak self] in self?.onOpen?(project.id) }
        press.fill(with: row, inset: 14, above: 12)
        press.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        press.isAccessibilityElement = true
        press.accessibilityTraits = .button
        press.accessibilityLabel = project.spoken
        return press
    }
}

/// A project's chats, or the chats that wait or only talked: a heading and a card of rows.
final class JournalChapterView: UIView, JournalBlockView {
    var onOpen: ((JournalBoard.Row) -> Void)?
    var onToggle: ((JournalBoard.Row) -> Void)?
    var onMore: ((String) -> Void)?
    var isRowOpen: ((String) -> Bool)?

    private let title = JournalStyle.label(JournalStyle.chapter(), Theme.Color.label, lines: 1)
    private let detail = JournalStyle.label(JournalStyle.small(), Theme.Color.secondaryLabel, lines: 1)
    private let bar = JournalBar(level: 0)
    private let card = JournalStyle.card()
    private let column = UIStackView()
    private(set) var rows: [JournalRowView] = []
    private lazy var more = JournalStyle.more("") { [weak self] in if let self { onMore?(key) } }
    private let moreRule = JournalRule(inset: 14)
    private var key = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.accessibilityTraits = .header
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.72
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detail.setContentCompressionResistancePriority(.required, for: .horizontal)
        detail.setContentHuggingPriority(.required, for: .horizontal)
        let head = UIStackView(arrangedSubviews: [title, detail])
        head.alignment = .firstBaseline
        head.spacing = 10
        let heading = UIStackView(arrangedSubviews: [head, bar])
        heading.axis = .vertical
        heading.spacing = 7
        heading.isLayoutMarginsRelativeArrangement = true
        heading.directionalLayoutMargins = .zero
        column.axis = .vertical
        card.clipsToBounds = true
        card.fill(with: column)
        let whole = UIStackView(arrangedSubviews: [heading, card])
        whole.axis = .vertical
        whole.spacing = 10
        fill(with: whole)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (view: Self, _) in view.frameWaiting() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ block: JournalBoard.Block) {
        switch block {
        case .chapter(let chapter):
            key = chapter.id
            set(chapter.name, chapter.detail, chapter.rows, hidden: chapter.hidden, isOpen: chapter.isOpen)
            bar.isHidden = false
            bar.set(chapter.share)
        case .talks(let talks, let hidden, let isOpen):
            key = JournalBoard.talks
            set(JournalWords.talks, "", talks, hidden: hidden, isOpen: isOpen)
            bar.isHidden = true
        case .waiting(let waiting, let hidden, let isOpen):
            key = JournalBoard.waiting
            set(JournalWords.waiting, "", waiting, hidden: hidden, isOpen: isOpen)
            bar.isHidden = true
            frameWaiting()
        default: break
        }
    }

    private func frameWaiting() {
        guard key == JournalBoard.waiting else { return }
        card.layer.borderWidth = 1
        card.layer.borderColor = Theme.Color.warning.resolvedColor(with: traitCollection).withAlphaComponent(0.6).cgColor
    }

    private func set(_ name: String, _ facts: String, _ next: [JournalBoard.Row], hidden: Int, isOpen: Bool) {
        title.text = name
        detail.text = facts
        if rows.map({ $0.row?.id }) != next.map({ Optional($0.id) }) { rebuild(next) }
        for (view, row) in zip(rows, next) { view.show(row, isOpen: isRowOpen?(row.id) == true) }
        let canFold = hidden > 0 || isOpen
        more.isHidden = !canFold
        moreRule.isHidden = !canFold
        more.configuration?.title = hidden > 0 ? JournalWords.showMore(hidden) : JournalWords.showLess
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
            if index > 0 { column.addArrangedSubview(JournalRule(inset: 60)) }
            column.addArrangedSubview(view)
        }
        column.addArrangedSubview(moreRule)
        column.addArrangedSubview(more)
    }
}

/// The small print, and what can be done with a page once it is read.
final class JournalFootView: UIView, JournalBlockView {
    private let words = JournalStyle.label(JournalStyle.tiny(), Theme.Color.secondaryLabel)

    override init(frame: CGRect) {
        super.init(frame: frame)
        fill(with: words)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ block: JournalBoard.Block) {
        guard case .foot(let lines) = block else { return }
        words.text = lines.joined(separator: "\n")
    }
}

/// A line of the lights' colours as long as its share. The colours stand still and the share
/// uncovers them, so a short line and a long one differ in colour as well.
final class JournalBar: UIView {
    private let fillLayer = CAGradientLayer()
    private let cover = CALayer()
    private var level: Double

    init(level: Double) {
        self.level = level
        super.init(frame: .zero)
        layer.cornerRadius = 2
        cover.cornerRadius = 2
        cover.backgroundColor = UIColor.black.cgColor
        fillLayer.mask = cover
        fillLayer.startPoint.y = 0.5
        fillLayer.endPoint.y = 0.5
        fillLayer.colors = JournalStyle.lights.map(\.cgColor)
        layer.addSublayer(fillLayer)
        backgroundColor = UIColor { Theme.Color.secondaryLabel.resolvedColor(with: $0).withAlphaComponent(0.14) }
        heightAnchor.constraint(equalToConstant: 4).isActive = true
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func set(_ next: Double) {
        guard next != level else { return }
        level = next
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let long = max(bounds.width * min(max(level, 0), 1), level > 0 ? 4 : 0)
        let isRight = effectiveUserInterfaceLayoutDirection == .rightToLeft
        fillLayer.frame = bounds
        fillLayer.startPoint.x = isRight ? 1 : 0
        fillLayer.endPoint.x = isRight ? 0 : 1
        cover.frame = CGRect(x: isRight ? bounds.width - long : 0, y: 0, width: long, height: bounds.height)
        CATransaction.commit()
    }
}

final class JournalRule: UIView {
    init(inset: CGFloat) {
        super.init(frame: .zero)
        let line = UIView()
        line.backgroundColor = Theme.Color.separator
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset), line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.topAnchor.constraint(equalTo: topAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 1 / max(UITraitCollection.current.displayScale, 1)),
        ])
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

/// Anything pressed as one.
final class JournalPress: UIControl {
    init(_ act: @escaping () -> Void) {
        super.init(frame: .zero)
        addAction(UIAction { _ in act() }, for: .primaryActionTriggered)
        answersPointer(cornerRadius: JournalStyle.cardRadius)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue, isEnabled else { return }
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.3) { self.alpha = self.isHighlighted ? 0.55 : 1 }
        }
    }
}

extension UIView {
    /// Puts a view inside this one, edge to edge or that far from every edge.
    ///
    /// - Parameter above: how far from the top and the bottom, where that is not as far as from the sides.
    func fill(with view: UIView, inset: CGFloat = 0, above: CGFloat? = nil) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor, constant: above ?? inset),
            view.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -(above ?? inset)),
            view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            view.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
        ])
    }
}
