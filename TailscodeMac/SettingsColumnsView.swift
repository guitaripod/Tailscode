import AppKit

/// How a Settings page uses a wide window. A page is a run of sections, and one column of them is
/// right for the window Settings opens at and leaves a maximised one an island with the sections
/// stacked in the middle of it; here the sections stand in as many columns as the width holds
/// (`minimumColumn` each, at most `most`), the shortest column taking the next, and go back to the
/// one column the moment the window is narrow again. It is the arrangement Linux Settings has,
/// worked out the same way: the width alone decides, never the display.
@MainActor
final class SettingsColumnsView: NSView {
    static let minimumColumn: CGFloat = 440
    static let most = 3
    static let gap: CGFloat = 32
    static let sideMargin: CGFloat = 24
    static let verticalMargin: CGFloat = 20
    static let betweenSections: CGFloat = 28
    static let maximumColumn: CGFloat = 640
    static let maximumSingleColumn: CGFloat = 700
    static let reach: CGFloat = width(of: most)

    private let sections: [NSView]
    private let host = NSStackView()
    private let outer = NSStackView()
    private var stacks: [NSStackView] = []
    private var pins: [NSLayoutConstraint] = []
    private var limits: [NSLayoutConstraint] = []
    private(set) var count = 0
    private var arranging = false

    init(sections: [NSView]) {
        self.sections = sections
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        host.orientation = .horizontal
        host.alignment = .top
        host.distribution = .fillEqually
        host.spacing = Self.gap
        host.setHuggingPriority(.init(1), for: .vertical)
        host.translatesAutoresizingMaskIntoConstraints = false
        outer.orientation = .vertical
        outer.alignment = .leading
        outer.spacing = Self.betweenSections
        outer.translatesAutoresizingMaskIntoConstraints = false
        outer.addArrangedSubview(host)
        host.widthAnchor.constraint(equalTo: outer.widthAnchor).isActive = true
        addSubview(outer)
        let room = outer.widthAnchor.constraint(
            lessThanOrEqualTo: widthAnchor, constant: -2 * Self.sideMargin)
        let cap = outer.widthAnchor.constraint(lessThanOrEqualToConstant: Self.width(of: 1))
        let wish = outer.widthAnchor.constraint(equalToConstant: Self.width(of: 1))
        wish.priority = .init(400)
        limits = [cap, wish]
        NSLayoutConstraint.activate([
            outer.centerXAnchor.constraint(equalTo: centerXAnchor),
            outer.topAnchor.constraint(equalTo: topAnchor, constant: Self.verticalMargin),
            bottomAnchor.constraint(equalTo: outer.bottomAnchor, constant: Self.verticalMargin),
            outer.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Self.sideMargin),
            room, cap, wish,
        ])
        place(into: 1, heights: [])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The widest the columns of a page grow, so a page of two sections on a wide screen is two
    /// readable columns in the middle of it and never two very wide ones.
    static func width(of columns: Int) -> CGFloat {
        columns <= 1 ? maximumSingleColumn : CGFloat(columns) * maximumColumn + CGFloat(columns - 1) * gap
    }

    /// How many columns a width holds: at least one, at most `most`, and never more than there are
    /// sections to fill them.
    static func columns(forWidth width: CGFloat, sections: Int) -> Int {
        let fit = Int(((width + gap) / (minimumColumn + gap)).rounded(.down))
        return max(1, min(most, sections, fit))
    }

    /// The column each section goes under, in order, the shortest so far taking the next: the
    /// answer to a list of heights, so it can be held to what it should be without a window.
    static func assignment(of heights: [CGFloat], into columns: Int) -> [Int] {
        var filled = [CGFloat](repeating: 0, count: columns)
        var taken = [Int](repeating: 0, count: columns)
        var answer: [Int] = []
        for height in heights {
            var shortest = 0
            for index in 1..<max(columns, 1) where filled[index] < filled[shortest] { shortest = index }
            filled[shortest] += height + (taken[shortest] > 0 ? betweenSections : 0)
            taken[shortest] += 1
            answer.append(shortest)
        }
        return answer
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        adapt(toWidth: newSize.width)
    }

    override func layout() {
        super.layout()
        adapt(toWidth: frame.width)
    }

    /// Asks for the columns a width holds once it is different from the ones there are. The
    /// answer is given a turn later, because both ways in are the middle of a layout pass.
    private func adapt(toWidth width: CGFloat) {
        let room = min(width - 2 * Self.sideMargin, Self.reach)
        let wanted = Self.columns(forWidth: room, sections: flowing.count)
        guard wanted != count, !arranging, width > 0 else { return }
        arranging = true
        DispatchQueue.main.async { [weak self] in
            MainThread.call { self?.rearrange(to: wanted) }
        }
    }

    /// Moves the sections into `columns` columns by what each one measures now, lets the window
    /// lay them out at their new width, and moves them once more by what they measure there: a
    /// paragraph is taller in a narrow column, and the first answer was given at the old width.
    private func rearrange(to columns: Int) {
        place(into: columns, heights: flowing.map { max($0.frame.height, 1) })
        layoutSubtreeIfNeeded()
        let measured = flowing.map { max($0.frame.height, 1) }
        let settled = Self.assignment(of: measured, into: columns)
        if settled != assigned {
            place(into: columns, heights: measured)
            layoutSubtreeIfNeeded()
        }
        for _ in 0..<2 {
            resettleWords(in: self)
            layoutSubtreeIfNeeded()
        }
        arranging = false
        adapt(toWidth: frame.width)
        DispatchQueue.main.async { [weak self] in
            MainThread.call {
                guard let self else { return }
                self.resettleWords(in: self)
                self.layoutSubtreeIfNeeded()
            }
        }
    }

    /// A sentence that wraps takes the height of the width it was last laid out at, and a section
    /// that has just moved to a column of another width is laid out once at the old one: asking
    /// each for its size again, and laying out once more, is what gives the line it wraps at now. No width
    /// is ever written down: a line that is empty or hidden is a few points wide at that moment, and one
    /// that kept those points stood a letter to a line once it had something to say.
    private func resettleWords(in view: NSView) {
        if let label = view as? NSTextField, label.cell?.wraps == true {
            label.preferredMaxLayoutWidth = 0
            label.invalidateIntrinsicContentSize()
        }
        if view is NSStackView {
            view.invalidateIntrinsicContentSize()
            view.needsUpdateConstraints = true
        }
        for child in view.subviews { resettleWords(in: child) }
    }

    private var assigned: [Int] = []

    /// What a page marks a section with when it wants the whole width, a table that reads best
    /// across it: in several columns it stands below them, and in one it keeps its own place.
    static let spanID = NSUserInterfaceItemIdentifier("settings-span")

    private var spanning: [NSView] { sections.filter { $0.identifier == Self.spanID } }

    private var flowing: [NSView] { sections.filter { $0.identifier != Self.spanID } }

    private func place(into columns: Int, heights: [CGFloat]) {
        NSLayoutConstraint.deactivate(pins)
        pins = []
        for stack in stacks {
            for view in stack.arrangedSubviews { stack.removeArrangedSubview(view) }
            host.removeArrangedSubview(stack)
            stack.removeFromSuperview()
        }
        for view in spanning where view.superview === outer {
            outer.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        stacks = (0..<columns).map { _ in Self.column() }
        for stack in stacks { host.addArrangedSubview(stack) }
        layoutSubtreeIfNeeded()
        let inColumns = columns == 1 ? sections : flowing
        let answer = columns == 1 ? sections.map { _ in 0 } : Self.assignment(of: heights, into: columns)
        for (section, index) in zip(inColumns, answer) {
            stacks[index].addArrangedSubview(section)
            pins.append(section.widthAnchor.constraint(equalTo: stacks[index].widthAnchor))
        }
        if columns > 1 {
            for section in spanning {
                outer.addArrangedSubview(section)
                pins.append(section.widthAnchor.constraint(equalTo: outer.widthAnchor))
            }
        }
        NSLayoutConstraint.activate(pins)
        assigned = answer
        count = columns
        for limit in limits { limit.constant = Self.width(of: columns) }
    }

    private static func column() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = betweenSections
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.setHuggingPriority(.required, for: .vertical)
        return stack
    }

    /// The sections of a page built as one flat column: every run of views between the breaths the
    /// page put between its sections. Each becomes a column of its own, so a section that folds
    /// to its title folds without moving the ones beside it, and what a row is pinned to is the
    /// section it sits in rather than a page that is now several columns wide.
    static func sections(of column: NSStackView, folding prefix: String?) -> [NSStackView] {
        var runs: [[NSView]] = [[]]
        for view in column.arrangedSubviews {
            if isBreath(view) {
                if !(runs.last?.isEmpty ?? true) { runs.append([]) }
            } else {
                runs[runs.count - 1].append(view)
            }
        }
        return runs.filter { !$0.isEmpty }.map { run in
            let section = NSStackView()
            section.orientation = .vertical
            section.alignment = .leading
            section.spacing = column.spacing
            section.translatesAutoresizingMaskIntoConstraints = false
            for view in run {
                let after = column.customSpacing(after: view)
                column.removeArrangedSubview(view)
                section.addArrangedSubview(view)
                section.setCustomSpacing(after, after: view)
            }
            if run.contains(where: { $0.identifier == spanID }) { section.identifier = spanID }
            if let prefix { MacSettingsFold.apply(to: section, prefix: prefix) }
            fill(section)
            return section
        }
    }

    /// A breath is a plain view with nothing in it, which is what pages put between sections.
    private static func isBreath(_ view: NSView) -> Bool {
        type(of: view) == NSView.self && view.subviews.isEmpty
    }

    /// Pins what has to be as wide as its section to it: the rows, the wrapping sentences, the
    /// search field and the custom views. A control keeps the size of its words.
    private static func fill(_ section: NSStackView) {
        for view in section.arrangedSubviews where stretches(view) {
            view.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        }
    }

    /// What a page marks a view with when it has to be as wide as its section whatever it is.
    static let stretchID = NSUserInterfaceItemIdentifier("settings-stretch")

    private static func stretches(_ view: NSView) -> Bool {
        if view is MacSettingsFold.SectionHeaderRow { return false }
        if view.identifier == stretchID { return true }
        if view is NSStackView || view is NSSearchField { return true }
        if let label = view as? NSTextField { return label.cell?.wraps == true }
        return !(view is NSControl)
    }
}
