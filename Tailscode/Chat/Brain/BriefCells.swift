import MidgarCore
import TailscodeCore
import UIKit

/// A row of a turn's page: a column of its parts inside the page's margins, which darkens under a
/// finger when a press does something.
@MainActor
class BriefCell: UICollectionViewCell {
    static let side: CGFloat = 20

    /// What a row was last drawn with.
    struct Shown: Equatable {
        let item: BriefItem
        let look: Int
    }

    var shown: Shown?
    let column = UIStackView()
    private let press = UIView()
    private var edges: [NSLayoutConstraint] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        press.backgroundColor = Theme.Color.label.withAlphaComponent(0.06)
        press.layer.cornerRadius = Theme.Radius.control
        press.layer.cornerCurve = .continuous
        press.alpha = 0
        contentView.addSubview(press)
        column.axis = .vertical
        column.spacing = 4
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        edges = [
            column.topAnchor.constraint(equalTo: contentView.topAnchor),
            column.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: column.bottomAnchor),
        ]
        edges[3].priority = .init(999)
        NSLayoutConstraint.activate(edges)
        inset(top: 8, bottom: 8)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Puts the row's parts in its column, once.
    func build() {}
    /// Draws an item of the row's kind.
    func show(_ item: BriefItem) {}

    func inset(top: CGFloat, bottom: CGFloat, leading: CGFloat = BriefCell.side, trailing: CGFloat = BriefCell.side) {
        for (edge, value) in zip(edges, [top, leading, trailing, bottom]) { edge.constant = value }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        press.frame = contentView.bounds.insetBy(dx: 8, dy: 0)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: isHighlighted ? 0.05 : 0.25, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.press.alpha = self.isHighlighted ? 1 : 0
            }
        }
    }

    func label(lines: Int = 0) -> UILabel {
        let label = UILabel()
        label.numberOfLines = lines
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    func set(_ label: UILabel, _ text: String?, _ role: TypeRole, _ color: UIColor) {
        label.isHidden = text?.isEmpty ?? true
        label.attributedText = text.map {
            NSAttributedString(string: $0, attributes: Theme.Ramp.attributes(role, color: color))
        }
    }

    static func symbol(_ name: String, size: CGFloat = 12, weight: UIImage.SymbolWeight = .semibold) -> UIImage? {
        BrainCanvas.image(name, size: size, weight: weight)
    }

    /// The row as one thing a screen reader stops at.
    func speak(_ words: [String?], traits: UIAccessibilityTraits = .button, value: String? = nil) {
        isAccessibilityElement = true
        accessibilityLabel = words.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        accessibilityTraits = traits
        accessibilityValue = value
    }
}

/// What the turn is for, and in one sentence where it stands.
final class BriefHeroCell: BriefCell {
    private let title = UILabel()
    private let sentence = UILabel()

    override func build() {
        inset(top: 6, bottom: 12)
        column.spacing = 6
        for label in [title, sentence] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
            column.addArrangedSubview(label)
        }
        title.numberOfLines = 6
    }

    override func show(_ item: BriefItem) {
        guard case .hero(let words, let now, let isModelWritten) = item else { return }
        let line = NSMutableAttributedString()
        if isModelWritten {
            line.append(
                NSAttributedString(
                    string: "\(NeuralGistWords.mark) ", attributes: Theme.Ramp.attributes(.statusSentence, color: Theme.Color.special)))
        }
        line.append(NSAttributedString(string: Self.keepingTheLastWord(words), attributes: Theme.Ramp.attributes(.statusSentence, color: Theme.Color.label)))
        title.attributedText = line
        title.lineBreakMode = .byTruncatingTail
        set(sentence, now, .answer, Theme.Color.secondaryLabel)
        speak([words, now], traits: .header)
    }

    /// Ties a short last word to the one before it, so a title never leaves "it" alone on a line.
    private static func keepingTheLastWord(_ words: String) -> String {
        guard let space = words.lastIndex(of: " "), words.distance(from: space, to: words.endIndex) <= 5 else { return words }
        return words.replacingCharacters(in: space...space, with: "\u{00A0}")
    }
}

/// What the agent is stopped for, in the card the account pins for it.
final class BriefAskCell: BriefCell {
    var onGo: (() -> Void)?
    var onStep: ((String) -> Void)?
    private let card = BrainAskCardView()

    override func build() {
        column.removeFromSuperview()
        contentView.addSubview(card)
        card.onGo = { [weak self] in self?.onGo?() }
        card.onShow = { [weak self] id in self?.onStep?(id) }
    }

    override func show(_ item: BriefItem) {
        guard case .ask(let ask, let step) = item else { return }
        card.configure(ask: ask, step: step)
        setNeedsLayout()
    }

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        let attributes = layoutAttributes.copy() as! UICollectionViewLayoutAttributes
        attributes.size.height = card.height(forWidth: attributes.size.width - 32) + 16
        return attributes
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        card.frame = contentView.bounds.insetBy(dx: 16, dy: 8)
    }
}

/// A raised ground inside the margins for the rows that are cards.
class BriefCardCell: BriefCell {
    let card = UIView()

    override func build() {
        card.backgroundColor = Theme.Color.secondaryBackground
        card.layer.cornerRadius = Theme.Radius.card
        card.layer.cornerCurve = .continuous
        contentView.insertSubview(card, at: 0)
        inset(top: 6 + 12, bottom: 6 + 12, leading: 16 + 14, trailing: 16 + 14)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        card.frame = contentView.bounds.insetBy(dx: 16, dy: 6)
    }
}

/// The step in flight: what it is, what it was given and the last it printed, so a long command
/// can be watched without opening anything.
final class BriefLiveCell: BriefCardCell {
    private let dot = UIView()
    private let now = UILabel()
    private let age = UILabel()
    private let title = UILabel()
    private let argument = UILabel()
    private let output = UILabel()

    override func build() {
        super.build()
        dot.layer.cornerRadius = 4
        dot.widthAnchor.constraint(equalToConstant: 8).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 8).isActive = true
        let head = UIStackView(arrangedSubviews: [dot, now, UIView(), age])
        head.alignment = .center
        head.spacing = 7
        age.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [head, title, argument, output] { column.addArrangedSubview(view) }
        title.numberOfLines = 2
        argument.numberOfLines = 2
        argument.lineBreakMode = .byTruncatingTail
        output.numberOfLines = 4
        column.setCustomSpacing(8, after: head)
        column.setCustomSpacing(8, after: argument)
    }

    override func show(_ item: BriefItem) {
        guard case .live(let live, let since, let isSilent) = item else { return }
        let tone = isSilent ? Theme.Color.warning : Theme.Color.accent
        dot.backgroundColor = tone
        set(now, NeuralReading.nowLabel, .sectionLabel, tone)
        set(age, since, .rowStamp, isSilent ? Theme.Color.warning : Theme.Color.secondaryLabel)
        set(title, live.title, .cardTitle, Theme.Color.label)
        set(argument, live.argument == live.title ? nil : live.argument, .toolDetail, Theme.Color.secondaryLabel)
        let lines = live.tail.suffix(3).map(\.text).filter { !$0.isEmpty }
        set(output, lines.joined(separator: "\n"), .toolOutput, Theme.Color.label)
        speak([NeuralReading.nowLabel, live.title, live.argument], traits: [.button, .updatesFrequently], value: since)
        if isSilent || UIAccessibility.isReduceMotionEnabled {
            dot.layer.removeAnimation(forKey: "swell")
        } else if dot.layer.animation(forKey: "swell") == nil, let swell = BrainSwell.level(for: .breath) {
            dot.layer.setRepeatingMotion(swell, forKey: "swell", meaning: .working)
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        dot.layer.removeAnimation(forKey: "swell")
        shown = nil
    }
}

/// The figures worth a look, side by side, each the way to the part of the page it counts.
final class BriefFactsCell: BriefCell {
    var onFact: ((NeuralBrief.Fact.Kind) -> Void)?
    private let row = UIStackView()

    override func build() {
        inset(top: 6, bottom: 6, leading: 16, trailing: 16)
        row.distribution = .fillEqually
        row.spacing = 8
        column.addArrangedSubview(row)
    }

    override func show(_ item: BriefItem) {
        guard case .facts(let facts) = item else { return }
        row.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        for view in row.arrangedSubviews { view.removeFromSuperview() }
        for fact in facts {
            row.addArrangedSubview(BriefFactTile(fact: fact) { [weak self] in self?.onFact?(fact.kind) })
        }
    }
}

private final class BriefFactTile: UIControl {
    private let action: () -> Void

    init(fact: NeuralBrief.Fact, action newAction: @escaping () -> Void) {
        action = newAction
        super.init(frame: .zero)
        backgroundColor = Theme.Color.secondaryBackground
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous
        func label(_ text: String?, _ role: TypeRole, _ color: UIColor) -> UILabel {
            let label = UILabel()
            label.adjustsFontForContentSizeCategory = true
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            label.attributedText = NSAttributedString(
                string: text ?? " ", attributes: Theme.Ramp.attributes(role, color: color))
            return label
        }
        let ink = fact.tone == .danger ? Theme.Color.danger : Theme.Color.label
        let column = UIStackView(arrangedSubviews: [
            label(fact.figure, .metricLarge, ink),
            label(fact.label, .rowDetail, Theme.Color.label),
            label(fact.detail, .rowStamp, Theme.Color.secondaryLabel),
        ])
        column.axis = .vertical
        column.spacing = 2
        column.isUserInteractionEnabled = false
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
        answersPointer(cornerRadius: Theme.Radius.card)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = [fact.label, fact.figure, fact.detail].compactMap { $0 }.joined(separator: ", ")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func tapped() { action() }

    override var isHighlighted: Bool {
        didSet { showsPress(isHighlighted) }
    }
}

/// How the turn answered, and the way to the whole of it in the chat.
final class BriefAnswerCell: BriefCardCell {
    /// More than its four lines hold at any width, and no more of a long answer than that is set.
    private static let most = 700
    private let words = UILabel()
    private let more = UILabel()

    override func build() {
        super.build()
        words.numberOfLines = 4
        column.spacing = 8
        column.addArrangedSubview(words)
        column.addArrangedSubview(more)
    }

    override func show(_ item: BriefItem) {
        guard case .answer(let text) = item else { return }
        words.attributedText = TextBubbleCell.rendered(String(text.prefix(Self.most)), color: Theme.Color.label)
        words.lineBreakMode = .byTruncatingTail
        set(more, Localized.text("Read the whole answer"), .control, Theme.Color.accent)
        speak([text, more.text])
    }
}

/// The agent's own task list: how far it is, and every task once pressed.
final class BriefPlanCell: BriefCardCell {
    private let title = UILabel()
    private let count = UILabel()
    private let bar = UIProgressView(progressViewStyle: .bar)
    private let tasks = UILabel()

    override func build() {
        super.build()
        let head = UIStackView(arrangedSubviews: [title, count])
        head.spacing = 8
        head.alignment = .firstBaseline
        title.numberOfLines = 2
        count.setContentHuggingPriority(.required, for: .horizontal)
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        tasks.numberOfLines = 0
        column.spacing = 10
        for view in [head, bar, tasks] { column.addArrangedSubview(view) }
    }

    override func show(_ item: BriefItem) {
        guard case .plan(let plan, let isOpen) = item else { return }
        set(title, plan.current.map { $0.activeForm ?? $0.text } ?? Localized.text("Plan"), .rowTitleStrong, Theme.Color.label)
        set(count, plan.label, .rowStamp, Theme.Color.secondaryLabel)
        bar.progressTintColor = Theme.Color.accent
        bar.trackTintColor = Theme.Color.separator
        bar.progress = plan.total > 0 ? Float(plan.done) / Float(plan.total) : 0
        tasks.isHidden = !isOpen
        let lines = NSMutableAttributedString()
        for (place, task) in plan.items.enumerated() {
            let mark = task.state == .done ? "\u{2713}" : task.isCurrent ? "\u{25B8}" : "\u{2022}"
            let ink = task.isCurrent ? Theme.Color.label : Theme.Color.secondaryLabel
            lines.append(
                NSAttributedString(
                    string: (place > 0 ? "\n" : "") + "\(mark)  \(task.text)",
                    attributes: Theme.Ramp.attributes(.cardBody, color: ink)))
        }
        tasks.attributedText = lines
        speak([Localized.text("Plan"), title.text], value: plan.label)
    }
}

/// The name of a part of the page, in words a scrolling eye catches.
final class BriefHeadingCell: BriefCell {
    private let title = UILabel()
    private let trailing = UILabel()

    override func build() {
        inset(top: 24, bottom: 6)
        let row = UIStackView(arrangedSubviews: [title, UIView(), trailing])
        row.alignment = .firstBaseline
        column.addArrangedSubview(row)
    }

    override func show(_ item: BriefItem) {
        guard case .heading(let section, let words) = item else { return }
        set(title, section.title, .headline, Theme.Color.label)
        set(trailing, words, .rowStamp, Theme.Color.secondaryLabel)
        speak([section.title, words], traits: .header)
    }
}

/// The line the stages hang on, with this row's mark on it.
private final class BriefRail: UIView {
    static let width: CGFloat = 22
    static let markCenter: CGFloat = 21
    private let above = UIView()
    private let below = UIView()
    private let mark = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        mark.contentMode = .center
        for view in [above, below, mark] { addSubview(view) }
        isUserInteractionEnabled = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(above hasAbove: Bool, below hasBelow: Bool, symbol: String?, tone: UIColor) {
        above.backgroundColor = Theme.Color.separator
        below.backgroundColor = Theme.Color.separator
        above.isHidden = !hasAbove
        below.isHidden = !hasBelow
        mark.isHidden = symbol == nil
        mark.image = symbol.flatMap { BriefCell.symbol($0, size: 15) }
        mark.tintColor = tone
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let gap: CGFloat = mark.isHidden ? 0 : 11
        let middle = bounds.midX - 0.75
        above.frame = CGRect(x: middle, y: 0, width: 1.5, height: max(0, Self.markCenter - gap))
        below.frame = CGRect(x: middle, y: Self.markCenter + gap, width: 1.5, height: max(0, bounds.height - Self.markCenter - gap))
        mark.frame = CGRect(x: 0, y: Self.markCenter - 11, width: bounds.width, height: 22)
    }
}

/// A stage of the turn: the telling's words for it, and what is counted there.
final class BriefStageCell: BriefCell {
    private let rail = BriefRail()
    private let title = UILabel()
    private let facts = UILabel()
    private let chevron = UIImageView()

    override func build() {
        inset(top: 10, bottom: 12)
        contentView.addSubview(rail)
        title.numberOfLines = 3
        facts.numberOfLines = 2
        let words = UIStackView(arrangedSubviews: [title, facts])
        words.axis = .vertical
        words.spacing = 3
        let row = UIStackView(arrangedSubviews: [words, chevron])
        row.alignment = .center
        row.spacing = 10
        row.isLayoutMarginsRelativeArrangement = true
        row.insetsLayoutMarginsFromSafeArea = false
        row.directionalLayoutMargins.leading = BriefRail.width + 10
        chevron.image = Self.symbol("chevron.down", size: 11)
        chevron.tintColor = Theme.Color.secondaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        column.addArrangedSubview(row)
    }

    override func show(_ item: BriefItem) {
        guard case .stage(let stage, let isOpen, let isFirst, let isLast) = item else { return }
        let isNow = stage.row.mark == .now
        let failed = stage.row.failed > 0
        rail.show(
            above: !isFirst, below: !isLast,
            symbol: isNow ? "circle.dotted.circle" : failed ? "xmark.circle.fill" : "checkmark.circle.fill",
            tone: isNow ? Theme.Color.accent : failed ? Theme.Color.danger : Theme.Color.secondaryLabel)
        set(title, stage.title, .rowTitleStrong, Theme.Color.label)
        set(facts, stage.facts, .rowStamp, Theme.Color.secondaryLabel)
        let turn = CGAffineTransform(rotationAngle: isOpen ? .pi : 0)
        if window != nil, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.25) { self.chevron.transform = turn }
        } else {
            chevron.transform = turn
        }
        speak([stage.title, stage.facts], value: isOpen ? Localized.text("Expanded") : Localized.text("Collapsed"))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        rail.frame = CGRect(x: Self.side, y: 0, width: BriefRail.width, height: contentView.bounds.height)
    }
}

/// What the agent said, in its own words and the chat's own type, or the work it did until it
/// spoke again as one quiet line.
final class BriefMomentCell: BriefCell {
    private let rail = BriefRail()
    private let words = UILabel()
    private let detail = UILabel()

    override func build() {
        contentView.addSubview(rail)
        words.numberOfLines = 0
        column.spacing = 2
        column.addArrangedSubview(words)
        column.addArrangedSubview(detail)
    }

    override func show(_ item: BriefItem) {
        guard case .moment(let moment, let isInStage, let hasRail) = item else { return }
        rail.show(above: hasRail, below: hasRail, symbol: nil, tone: .clear)
        let isSaid = moment.kind == .said
        inset(top: isSaid ? 8 : 5, bottom: isSaid ? 8 : 9, leading: isInStage ? Self.side + BriefRail.width + 10 : Self.side)
        if isSaid {
            words.isHidden = false
            words.attributedText = TextBubbleCell.rendered(moment.text, color: Theme.Color.label)
        } else {
            set(words, moment.text, .rowDetail, Theme.Color.secondaryLabel)
        }
        set(detail, moment.detail, .rowStamp, Theme.Color.secondaryLabel)
        speak([moment.text, moment.detail])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        rail.frame = CGRect(x: Self.side, y: 0, width: BriefRail.width, height: contentView.bounds.height)
    }
}

/// An error, a changed file or a check: a mark, what it is, the line that says more, and a figure.
final class BriefRowCell: BriefCell {
    private let icon = UIImageView()
    private let title = UILabel()
    private let detail = UILabel()
    private let trailing = UILabel()

    override func build() {
        inset(top: 10, bottom: 10)
        icon.contentMode = .center
        icon.widthAnchor.constraint(equalToConstant: BriefRail.width).isActive = true
        let top = UIStackView(arrangedSubviews: [icon, title, trailing])
        top.spacing = 10
        top.alignment = .center
        let under = UIStackView(arrangedSubviews: [detail])
        under.isLayoutMarginsRelativeArrangement = true
        under.insetsLayoutMarginsFromSafeArea = false
        under.directionalLayoutMargins.leading = BriefRail.width + 10
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)
        column.addArrangedSubview(top)
        column.addArrangedSubview(under)
    }

    override func show(_ item: BriefItem) {
        switch item {
        case .trouble(let trouble): show(trouble)
        case .change(let change): show(change)
        case .check(let check): show(check)
        default: break
        }
        speak([title.text, detail.text, trailing.text])
    }

    private func mark(_ symbol: String, _ tone: UIColor) {
        icon.image = Self.symbol(symbol, size: 13)
        icon.tintColor = tone
    }

    private func show(_ trouble: NeuralBrief.Trouble) {
        let tone = trouble.isOpen ? Theme.Color.danger : Theme.Color.secondaryLabel
        mark(BrainCanvas.symbol(for: trouble.verdict) ?? "exclamationmark.triangle", tone)
        title.numberOfLines = 2
        detail.numberOfLines = 2
        set(title, trouble.title, .rowTitleStrong, Theme.Color.label)
        set(detail, trouble.line, .toolOutput, Theme.Color.secondaryLabel)
        detail.lineBreakMode = .byTruncatingTail
        set(trailing, trouble.verdict.word, .rowStamp, tone)
    }

    private func show(_ change: NeuralAccount.Change) {
        mark("doc.text", Theme.Color.secondaryLabel)
        title.numberOfLines = 1
        title.lineBreakMode = .byTruncatingMiddle
        detail.numberOfLines = 1
        set(title, change.fileName, .rowTitleStrong, Theme.Color.label)
        set(detail, change.shortDirectory, .toolDetail, Theme.Color.secondaryLabel)
        detail.lineBreakMode = .byTruncatingHead
        let tally = NSMutableAttributedString(
            string: "+\(change.added)", attributes: Theme.Ramp.attributes(.rowMeta, color: Theme.Color.success))
        tally.append(
            NSAttributedString(
                string: " \u{2212}\(change.removed)", attributes: Theme.Ramp.attributes(.rowMeta, color: Theme.Color.danger)))
        trailing.isHidden = change.added + change.removed == 0
        trailing.attributedText = tally
    }

    private func show(_ check: NeuralAccount.Check) {
        let passed = check.verdict == .done || check.verdict == .fixed
        let failed = check.verdict == .failed || check.verdict == .tryingAgain
        let tone = passed ? Theme.Color.success : failed ? Theme.Color.danger : Theme.Color.secondaryLabel
        mark(passed ? "checkmark.circle.fill" : BrainCanvas.symbol(for: check.verdict) ?? "circle", tone)
        title.numberOfLines = 1
        detail.numberOfLines = 1
        set(title, check.label, .rowTitleStrong, Theme.Color.label)
        set(detail, check.command.replacingOccurrences(of: "\n", with: " "), .toolDetail, Theme.Color.secondaryLabel)
        detail.lineBreakMode = .byTruncatingTail
        set(trailing, check.verdictWords, .rowStamp, tone)
    }
}

/// The rest of a part that showed its first few.
final class BriefMoreCell: BriefCell {
    private let words = UILabel()

    override func build() {
        inset(top: 12, bottom: 12, leading: Self.side + BriefRail.width + 10)
        column.addArrangedSubview(words)
    }

    override func show(_ item: BriefItem) {
        guard case .more(_, let text) = item else { return }
        set(words, text, .control, Theme.Color.accent)
        speak([text])
    }
}
