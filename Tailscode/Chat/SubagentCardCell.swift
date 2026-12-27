import CodingAgentKit
import TailscodeCore
import UIKit

/// One spawned agent, as it appears inside the conversation that spawned it:
/// a card at the exact point of the Task call, expandable in place. A subagent
/// is a branch of this conversation, not a conversation of its own, so it never
/// gets a screen of its own to be lost behind.
struct SubagentCard: Hashable {
    let agentID: String
    let title: String
    let agentType: String?
    let isActive: Bool
    let isCompleted: Bool
    let updatedAt: Date
    let expanded: Bool
    let isLoading: Bool
    let steps: [ActivityStep]
    let report: String?
    /// One line of live progress — todo position or tool trail — while the agent works.
    var progress: String?
    /// What the spawning tool call recorded as the agent's answer. Already in
    /// the parent transcript, so a finished card can say what came back before
    /// anyone asks for the agent's own transcript.
    var spawnSummary: String?

    var answer: String? {
        guard let text = report ?? spawnSummary, text.contains(where: { !$0.isWhitespace }) else {
            return nil
        }
        return text
    }

    /// Folded, the card answers "what is it doing / what did it find": the live tool trail while it
    /// runs, how what it reported begins once it is done.
    var preview: String? {
        if isActive { return stepSummary ?? String(localized: "Working on it…") }
        return answer.map(Self.opening) ?? stepSummary
    }

    /// The start of a report as one run of words, cut at more than two lines of the widest card can
    /// hold: a report is often pages long, and only its start is ever drawn.
    static func opening(of report: String) -> String {
        let most = 600
        var opening = ""
        var isBetweenWords = false
        var taken = 0
        for letter in report {
            guard !letter.isWhitespace else {
                isBetweenWords = taken > 0
                continue
            }
            if isBetweenWords { opening.append(" ") }
            isBetweenWords = false
            opening.append(letter)
            taken += 1
            if taken == most { break }
        }
        return opening
    }

    /// Whether this is `earlier` with its agent further along and nothing else drawn differently: a
    /// folded card of an agent at work, whose clock and newest tool are the line under its title.
    func isFurtherAlong(than earlier: SubagentCard) -> Bool {
        guard isActive, earlier.isActive, !expanded, !earlier.expanded else { return false }
        return agentID == earlier.agentID && title == earlier.title && agentType == earlier.agentType
            && isLoading == earlier.isLoading && steps == earlier.steps
    }

    var statusText: String {
        if isActive { return progress ?? String(localized: "Working") }
        if isCompleted {
            return String(
                localized: "Finished \(Elapsed.ago(updatedAt))")
        }
        return String(
            localized: "Idle since \(Elapsed.ago(updatedAt))")
    }

    var statusColor: UIColor {
        if isActive { return Theme.Color.success }
        if isCompleted { return Theme.Color.secondaryLabel }
        return Theme.Color.tertiaryLabel
    }

    /// What the card says about the work when collapsed: the tools it has
    /// reached for so far, so a running agent is legible without opening it.
    var stepSummary: String? {
        guard !steps.isEmpty else { return nil }
        var names: [String] = []
        var thoughts = 0
        for step in steps {
            switch step {
            case .tool(let call): if !names.contains(call.name) { names.append(call.name) }
            case .reasoning: thoughts += 1
            }
        }
        var parts = [String(localized: "\(steps.count) steps")]
        if !names.isEmpty {
            let shown = names.prefix(3).joined(separator: " · ")
            parts.append(names.count > 3 ? "\(shown) +\(names.count - 3)" : shown)
        } else if thoughts > 0 {
            parts.append(String(localized: "thinking"))
        }
        return parts.joined(separator: "  ·  ")
    }
}

/// A fan-out too wide to read card by card. A workflow run can spawn a hundred
/// agents; they still belong to this conversation, so they collapse behind one
/// row here rather than being moved somewhere else or flooding the transcript.
struct SubagentGroup: Hashable {
    let id: String
    let total: Int
    let live: Int
    let expanded: Bool

    var title: String { String(localized: "\(total) agents") }

    var detail: String {
        live > 0
            ? String(localized: "\(live) working · tap to see them all")
            : String(localized: "tap to see them all")
    }
}

/// The workflows of one turn that are over, folded to the line they rest in, with the runs so Find
/// and a copied transcript still read what each of them did.
struct WorkflowGroupRow: Hashable {
    let group: WorkflowGroup
    let runs: [WorkflowRun]
    let expanded: Bool

    var reading: WorkflowGroupReading { WorkflowGroupReading(group, runs: runs) }
}

/// A fan-out of agents as one flat line, the way a run of tool calls rests: a mark for whether any
/// are still working, the count in the name's voice and what to do about it in the quiet one. It
/// is a 32-point row with the visible line inside, and the text grows with Dynamic Type.
final class SubagentGroupCell: UICollectionViewCell {
    static let reuseID = "SubagentGroupCell"

    private let container = UIView()
    private let iconView = UIImageView()
    private let summaryLabel = UILabel()
    private let mark = ActivityBadgeView(pointSize: 11)
    private let chevron = UIImageView()
    private let toggle = UIButton(type: .system)
    private var onToggle: (() -> Void)?
    private var containerTop: NSLayoutConstraint!

    var gapAbove: CGFloat = 0 {
        didSet { containerTop.constant = gapAbove }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        container.translatesAutoresizingMaskIntoConstraints = false

        iconView.tintColor = Theme.Color.accent
        iconView.contentMode = .center
        iconView.translatesAutoresizingMaskIntoConstraints = false

        summaryLabel.adjustsFontForContentSizeCategory = true
        summaryLabel.numberOfLines = 0
        summaryLabel.isAccessibilityElement = false
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false

        chevron.image = UIImage(
            systemName: "chevron.right",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold))
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.contentMode = .center
        chevron.translatesAutoresizingMaskIntoConstraints = false

        toggle.translatesAutoresizingMaskIntoConstraints = false
        toggle.addTarget(self, action: #selector(toggleTapped), for: .touchUpInside)
        toggle.answersPointer(cornerRadius: Theme.Radius.control)

        contentView.addSubview(container)
        [chevron, iconView, summaryLabel, mark, toggle].forEach(container.addSubview)
        mark.translatesAutoresizingMaskIntoConstraints = false

        containerTop = container.topAnchor.constraint(equalTo: contentView.topAnchor)
        NSLayoutConstraint.activate([
            containerTop,
            container.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            container.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor, constant: Theme.Spacing.s),
            container.trailingAnchor.constraint(
                equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.s),
            container.heightAnchor.constraint(
                greaterThanOrEqualToConstant: CGFloat(Theme.Chat.metrics.activityRowHeight)),

            chevron.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Theme.Spacing.s),
            chevron.widthAnchor.constraint(equalToConstant: 10),
            chevron.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            iconView.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: Theme.Spacing.xs),
            iconView.widthAnchor.constraint(equalToConstant: 14),
            iconView.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            summaryLabel.leadingAnchor.constraint(
                equalTo: iconView.trailingAnchor, constant: Theme.Spacing.xs),
            summaryLabel.topAnchor.constraint(equalTo: container.topAnchor, constant: 4),
            summaryLabel.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),

            mark.leadingAnchor.constraint(
                greaterThanOrEqualTo: summaryLabel.trailingAnchor, constant: Theme.Spacing.s),
            mark.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Theme.Spacing.s),
            mark.centerYAnchor.constraint(equalTo: container.centerYAnchor),

            toggle.topAnchor.constraint(equalTo: container.topAnchor),
            toggle.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            toggle.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            toggle.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ group: SubagentGroup, onToggle: @escaping () -> Void) {
        iconView.image = Self.symbol("square.stack.3d.up")
        wear(
            title: group.title,
            detail: group.expanded ? String(localized: "tap to collapse") : group.detail,
            spoken: "\(group.title), \(group.detail)", mark: group.live > 0 ? .openWork : nil,
            tint: group.live > 0 ? Theme.Color.success : Theme.Color.accent,
            expanded: group.expanded, onToggle: onToggle)
    }

    /// A turn's finished workflows, under the workflow card's own mark. The line never says how to
    /// open it: the chevron does, and the room is for what the runs came to.
    func configure(_ row: WorkflowGroupRow, onToggle: @escaping () -> Void) {
        let reading = row.reading
        iconView.image = Self.symbol("point.3.connected.trianglepath.dotted")
        wear(
            title: reading.title, detail: reading.detail, spoken: reading.spoken, mark: reading.icon,
            tint: Theme.Color.accent, expanded: row.expanded, onToggle: onToggle)
    }

    private static func symbol(_ name: String) -> UIImage? {
        UIImage(
            systemName: name,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
    }

    private func wear(
        title: String, detail: String, spoken: String, mark icon: ActivityIcon?, tint: UIColor,
        expanded: Bool, onToggle: @escaping () -> Void
    ) {
        self.onToggle = onToggle
        let text = NSMutableAttributedString(
            string: title,
            attributes: Theme.Ramp.attributes(.toolName, color: Theme.Color.label))
        text.append(
            NSAttributedString(
                string: "  " + detail,
                attributes: Theme.Ramp.attributes(.toolDetail, color: Theme.Color.secondaryLabel)))
        summaryLabel.attributedText = text
        iconView.tintColor = tint
        mark.show(icon, spoken: nil)
        chevron.transform = expanded ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
        toggle.accessibilityLabel = spoken
        toggle.accessibilityValue =
            expanded ? String(localized: "Expanded") : String(localized: "Collapsed")
    }

    @objc private func toggleTapped() {
        Theme.Haptics.selection()
        onToggle?()
    }
}

/// One agent's card in the transcript.
///
/// A folded card is placed by hand from the sizes of its words, which are remembered, over a pane
/// that is only pictures (`CardPaneView`), because a chat that delegates is a page of these and each
/// one arrives while the page is moving. Only the work a card is opened onto is laid out by
/// constraints, and none of that exists until it is opened.
final class SubagentCardCell: UICollectionViewCell, PaneCell {
    static let reuseID = "SubagentCardCell"

    let pane = CardPaneView(rail: Measure.rail, isDelegated: true)
    private let container = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let typePlate = UIView()
    private let typeLabel = UILabel()
    private let statusLabel = UILabel()
    private let statusDot = UIView()
    private let mark = ActivityBadgeView(pointSize: 11)
    private let chevron = UIImageView()
    private let previewLabel = UILabel()
    private lazy var stack = Self.column()
    /// The steps alone, so an agent at work changes its newest step and leaves the rest standing.
    private lazy var stepStack = Self.column()
    private let toggle = UIButton(type: .system)
    private let renderer = ToolStepRenderer()
    private var onToggle: (() -> Void)?
    private var isOpen = false
    private var shaped: (width: CGFloat, shape: Shape)?

    var gapAbove: CGFloat = 0 {
        didSet { if gapAbove != oldValue { setNeedsLayout() } }
    }

    /// The card's own measures, in points from its leading edge unless they say otherwise.
    private enum Measure {
        static let leading = Theme.Spacing.l + Theme.Spacing.m
        static let trailing = Theme.Spacing.l
        static let rail: CGFloat = 3
        static let inset = Theme.Spacing.m
        static let icon: CGFloat = 16
        static let words = rail + inset + icon + Theme.Spacing.s
        static let chevron: CGFloat = 12
        static let wordsTrailing = Theme.Spacing.s + chevron + inset
        static let dot: CGFloat = 6
        static let gap = Theme.Spacing.xs
        static let typePadding = CGSize(width: 5, height: 2)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        container.clipsToBounds = true
        contentView.addSubview(container)

        iconView.image = UIImage(
            systemName: "point.3.connected.trianglepath.dotted",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        iconView.contentMode = .scaleAspectFit

        titleLabel.textColor = Theme.Color.label
        titleLabel.numberOfLines = 2
        previewLabel.textColor = Theme.Color.secondaryLabel
        previewLabel.numberOfLines = 2

        typeLabel.textColor = Theme.Color.accent
        typePlate.backgroundColor = Theme.Color.accent.withAlphaComponent(0.12)
        typePlate.layer.cornerRadius = 5
        typePlate.layer.cornerCurve = .continuous
        typePlate.addSubview(typeLabel)
        statusDot.layer.cornerRadius = Measure.dot / 2

        chevron.image = UIImage(
            systemName: "chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.contentMode = .scaleAspectFit

        for label in [titleLabel, statusLabel, typeLabel, previewLabel] {
            label.adjustsFontForContentSizeCategory = true
        }
        wearFonts()

        toggle.addTarget(self, action: #selector(toggleTapped(_:event:)), for: .touchUpInside)
        toggle.answersPointer(cornerRadius: Theme.Radius.card)
        [
            pane, iconView, titleLabel, statusDot, statusLabel, typePlate, mark, previewLabel, chevron,
            toggle,
        ].forEach(container.addSubview)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (cell: SubagentCardCell, _) in cell.sizeOfWordsChanged()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static func column() -> UIStackView {
        let column = UIStackView()
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        column.isUserInteractionEnabled = false
        return column
    }

    private func wearFonts() {
        titleLabel.font = Theme.Ramp.font(.cardTitle)
        statusLabel.font = Theme.Ramp.font(.rowDetail)
        typeLabel.font = Theme.Ramp.font(.pill)
        previewLabel.font = Theme.Ramp.font(.cardBody)
    }

    private func sizeOfWordsChanged() {
        shaped = nil
        setNeedsLayout()
        invalidateIntrinsicContentSize()
    }

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        ScrollCost.time("agent.fit") {
            let height = gapAbove + shape(in: cardWidth(in: layoutAttributes.size.width)).height
            guard height != layoutAttributes.size.height,
                let fitted = layoutAttributes.copy() as? UICollectionViewLayoutAttributes
            else { return layoutAttributes }
            fitted.size.height = height
            return fitted
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        ScrollCost.time("agent.layout") { place() }
    }

    private func cardWidth(in width: CGFloat) -> CGFloat {
        max(0, width - Measure.leading - Measure.trailing)
    }

    /// Where everything on the card stands for its width, before a right-to-left reader's card is
    /// turned round.
    private struct Shape {
        var title = CGRect.zero
        var dot = CGRect.zero
        var status = CGRect.zero
        var type = CGRect.zero
        var mark = CGRect.zero
        var preview = CGRect.zero
        var work = CGRect.zero
        var height: CGFloat = 0
    }

    private func shape(in width: CGFloat) -> Shape {
        if let shaped, shaped.width == width { return shaped.shape }
        let made = makeShape(in: width)
        shaped = (width, made)
        return made
    }

    private func makeShape(in width: CGFloat) -> Shape {
        var shape = Shape()
        let column = max(0, width - Measure.words - Measure.wordsTrailing)
        func row(_ y: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: Measure.words, y: y, width: column, height: height)
        }
        var y = Measure.inset
        shape.title = row(
            y, LabelFit.size(of: titleLabel.text, font: titleLabel.font, width: column, lines: 2).height)
        y = placeStatus(in: &shape, under: shape.title.maxY + Measure.gap, column: column)
        if !previewLabel.isHidden {
            shape.preview = row(
                y + Measure.gap,
                LabelFit.size(of: previewLabel.text, font: previewLabel.font, width: column, lines: 2).height)
            y = shape.preview.maxY
        }
        if isOpen {
            shape.work = row(
                y + Measure.gap,
                stack.systemLayoutSizeFitting(
                    CGSize(width: column, height: 0), withHorizontalFittingPriority: .required,
                    verticalFittingPriority: .fittingSizeLevel
                ).height)
            y = shape.work.maxY
        }
        shape.height = y + Measure.inset
        return shape
    }

    /// The line under the title: how the agent stands, what kind it is and, while it works, the mark
    /// that says so. The words give way first, then the kind, which never takes more than half.
    private func placeStatus(in shape: inout Shape, under top: CGFloat, column: CGFloat) -> CGFloat {
        let markSize = mark.isHidden ? .zero : mark.intrinsicContentSize
        var typeSize = CGSize.zero
        if !typePlate.isHidden {
            let words = LabelFit.size(
                of: typeLabel.text, font: typeLabel.font,
                width: max(0, column / 2 - Measure.typePadding.width * 2))
            typeSize = CGSize(
                width: words.width + Measure.typePadding.width * 2,
                height: words.height + Measure.typePadding.height * 2)
        }
        let after = [typeSize.width, markSize.width].filter { $0 > 0 }.reduce(0) { $0 + Measure.gap + $1 }
        let status = LabelFit.size(
            of: statusLabel.text, font: statusLabel.font,
            width: max(0, column - Measure.dot - Measure.gap - after))
        let height = max(Measure.dot, status.height, typeSize.height, markSize.height)
        var x = Measure.words
        func stand(_ size: CGSize) -> CGRect {
            defer { x += size.width + Measure.gap }
            return CGRect(
                x: x, y: onPixel(top + (height - size.height) / 2), width: size.width, height: size.height)
        }
        shape.dot = stand(CGSize(width: Measure.dot, height: Measure.dot))
        shape.status = stand(status)
        if typeSize.width > 0 { shape.type = stand(typeSize) }
        if markSize.width > 0 { shape.mark = stand(markSize) }
        return top + height
    }

    private func onPixel(_ value: CGFloat) -> CGFloat {
        let scale = max(1, traitCollection.displayScale)
        return (value * scale).rounded() / scale
    }

    private func place() {
        let isTurned = effectiveUserInterfaceLayoutDirection == .rightToLeft
        func turned(_ rect: CGRect, in width: CGFloat) -> CGRect {
            guard isTurned else { return rect }
            return CGRect(x: width - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)
        }
        let whole = contentView.bounds
        let width = cardWidth(in: whole.width)
        let shape = shape(in: width)
        container.frame = turned(
            CGRect(x: Measure.leading, y: gapAbove, width: width, height: max(0, whole.height - gapAbove)),
            in: whole.width)
        pane.frame = container.bounds
        toggle.frame = container.bounds
        let icon = CGRect(
            x: Measure.rail + Measure.inset, y: Measure.inset, width: Measure.icon, height: Measure.icon)
        iconView.frame = turned(icon, in: width)
        chevron.setFrameKeepingTransform(
            turned(
                CGRect(
                    x: width - Measure.inset - Measure.chevron, y: icon.minY, width: Measure.chevron,
                    height: icon.height), in: width))
        titleLabel.frame = turned(shape.title, in: width)
        statusDot.frame = turned(shape.dot, in: width)
        statusLabel.frame = turned(shape.status, in: width)
        typePlate.frame = turned(shape.type, in: width)
        typeLabel.frame = typePlate.bounds.insetBy(
            dx: Measure.typePadding.width, dy: Measure.typePadding.height)
        mark.frame = turned(shape.mark, in: width)
        previewLabel.frame = turned(shape.preview, in: width)
        if isOpen { stack.frame = turned(shape.work, in: width) }
    }

    func configure(
        _ card: SubagentCard, pages: Int = 1, onToggle: @escaping () -> Void,
        onEarlier: (() -> Void)? = nil, onLinkTap: ((URL) -> Void)? = nil
    ) {
        ScrollCost.time("agent.configure") {
            self.onToggle = onToggle
            renderer.onLinkTap = onLinkTap
            renderer.onToolTap = nil
            wearFonts()
            write(card)
            writeWork(of: card, pages: pages, onEarlier: onEarlier)
            shaped = nil
            setNeedsLayout()
        }
    }

    /// Writes how far along the agent is and nothing else. The line is one line whatever it says, so
    /// the card stays as tall as it was.
    func follow(_ card: SubagentCard) {
        let status = card.statusText
        guard statusLabel.text != status else { return }
        statusLabel.text = status
        toggle.accessibilityValue = Self.spoken(status, of: card)
        shaped = nil
        setNeedsLayout()
    }

    private static func spoken(_ status: String, of card: SubagentCard) -> String {
        "\(status). " + (card.expanded ? String(localized: "Expanded") : String(localized: "Collapsed"))
    }

    private func write(_ card: SubagentCard) {
        let status = card.statusText
        let tone = card.isActive ? Theme.Color.success : Theme.Color.accent
        titleLabel.text = card.title
        statusLabel.text = status
        statusLabel.textColor = card.statusColor
        statusDot.backgroundColor = card.statusColor
        pane.tone = tone
        iconView.tintColor = tone
        typeLabel.text = card.agentType
        typePlate.isHidden = card.agentType?.isEmpty != false
        mark.show(card.isActive && !card.expanded ? .openWork : nil, spoken: nil)
        chevron.transform = card.expanded ? CGAffineTransform(rotationAngle: .pi) : .identity
        previewLabel.text = card.expanded ? nil : card.preview
        previewLabel.isHidden = previewLabel.text == nil

        isAccessibilityElement = false
        toggle.accessibilityLabel = String(localized: "Agent: \(card.title)")
        toggle.accessibilityValue = Self.spoken(status, of: card)
        toggle.accessibilityHint = card.expanded
            ? String(localized: "Double tap to hide this agent's work")
            : String(localized: "Double tap to show this agent's work")
    }

    private func writeWork(of card: SubagentCard, pages: Int, onEarlier: (() -> Void)?) {
        guard card.expanded else {
            if isOpen { foldWork() }
            return
        }
        if !isOpen {
            isOpen = true
            container.insertSubview(stack, belowSubview: toggle)
        }
        for view in stack.arrangedSubviews where view !== stepStack { view.removeFromSuperview() }
        if card.steps.isEmpty { renderer.clear(stepStack) }
        if card.isLoading && card.steps.isEmpty {
            stack.addArrangedSubview(Self.loadingRow())
        }
        if !card.steps.isEmpty {
            renderer.draw(card.steps, pages: pages, into: stepStack, onEarlier: onEarlier)
            stack.addArrangedSubview(stepStack)
        }
        if let answer = card.answer {
            stack.addArrangedSubview(Self.reportView(answer))
        } else if !card.isLoading && card.steps.isEmpty {
            stack.addArrangedSubview(
                ToolStepRenderer.pathLabel(
                    String(localized: "This agent has not written anything yet.")))
        }
    }

    private func foldWork() {
        isOpen = false
        renderer.clear(stepStack)
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        stack.removeFromSuperview()
    }

    private static func loadingRow() -> UIView {
        let mark = ActivityBadgeView(pointSize: 11)
        mark.show(.openWork, spoken: nil)
        let label = ToolStepRenderer.pathLabel(
            String(localized: "Loading this agent's transcript…"))
        let row = UIStackView(arrangedSubviews: [mark, label, UIView()])
        row.axis = .horizontal
        row.spacing = Theme.Spacing.s
        row.alignment = .center
        return row
    }

    /// The agent's answer to the parent — the one part of a subagent run the
    /// parent conversation actually consumed, so it is set apart from the steps
    /// and rendered as prose and code the way any other message would be.
    private static func reportView(_ report: String) -> UIView {
        let heading = UILabel()
        heading.font = Theme.Ramp.font(.sectionLabel)
        heading.textColor = Theme.Color.tertiaryLabel
        heading.text = String(localized: "REPORTED BACK")
        let column = UIStackView(arrangedSubviews: [heading])
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        for segment in MessageSegment.split(report) {
            switch segment {
            case .prose(let text):
                let body = UILabel()
                body.numberOfLines = 0
                body.attributedText = TextBubbleCell.rendered(text, color: Theme.Color.label)
                column.addArrangedSubview(body)
            case .code(let language, let source):
                column.addArrangedSubview(codeView(CodeBlock(language: language, source: source)))
            case .table(let table):
                column.addArrangedSubview(TableCell.tableView(table))
            case .picture:
                continue
            }
        }
        return column
    }

    private static func codeView(_ block: CodeBlock) -> UIView {
        let label = DiffWashLabel()
        label.numberOfLines = 0
        label.lineBreakMode = SyntaxHighlighter.isDiff(block.language) ? .byClipping : .byCharWrapping
        label.font = Theme.Ramp.font(.code)
        label.textColor = Theme.Color.label
        label.attributedText = CodeBlockCell.highlightedCode(
            block.source, language: block.language, font: Theme.Ramp.font(.code))
        label.washes = CodeBlockCell.washes(block.source, language: block.language)
        label.translatesAutoresizingMaskIntoConstraints = false
        let box = UIView()
        box.backgroundColor = Theme.Color.codeBackground
        box.layer.cornerRadius = Theme.Radius.control
        box.layer.cornerCurve = .continuous
        box.addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: box.topAnchor, constant: Theme.Spacing.s),
            label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -Theme.Spacing.s),
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: Theme.Spacing.s),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -Theme.Spacing.s),
        ])
        return box
    }

    @objc private func toggleTapped(_ sender: UIButton, event: UIEvent) {
        if let touch = event.allTouches?.first,
            renderer.handleTap(at: touch.location(in: container), in: container)
        {
            Theme.Haptics.tap()
            return
        }
        Theme.Haptics.selection()
        onToggle?()
    }
}

final class PaddedLabel: UILabel {
    private let insets = UIEdgeInsets(top: 2, left: 5, bottom: 2, right: 5)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(
            width: size.width + insets.left + insets.right,
            height: size.height + insets.top + insets.bottom)
    }
}
