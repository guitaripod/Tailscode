import TailscodeCore
import UIKit

/// The line under a reply Clean tidied: the stop and the words it saved in the dimmest ink the
/// transcript has, the model's mark when a model wrote it, and Show all, which opens the reply
/// whole in place. When the person keeps opening replies whole, it offers the fuller stop for
/// this chat.
final class CleanBarCell: UICollectionViewCell, RowGapCell {
    static let reuseID = "CleanBarCell"

    private let line = UILabel()
    private let toggle = UIButton(type: .system)
    private let suggestion = UIButton(type: .system)
    private let row = UIStackView()
    private var top: NSLayoutConstraint!
    private var onToggle: (() -> Void)?
    private var onSuggestion: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var gapAbove: CGFloat = 0 {
        didSet { top.constant = gapAbove }
    }

    private func build() {
        line.font = Theme.Ramp.font(.rowMeta)
        line.adjustsFontForContentSizeCategory = true
        line.numberOfLines = 1
        line.lineBreakMode = .byTruncatingTail
        line.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for button in [toggle, suggestion] {
            var config = UIButton.Configuration.plain()
            config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = Theme.Ramp.font(.rowMeta)
                return outgoing
            }
            button.configuration = config
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        toggle.addAction(UIAction { [weak self] _ in self?.onToggle?() }, for: .touchUpInside)
        suggestion.addAction(UIAction { [weak self] _ in self?.onSuggestion?(true) }, for: .touchUpInside)
        suggestion.menu = nil
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 2
        row.addArrangedSubview(line)
        row.addArrangedSubview(toggle)
        row.addArrangedSubview(suggestion)
        row.addArrangedSubview(UIView())
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        top = row.topAnchor.constraint(equalTo: contentView.topAnchor)
        NSLayoutConstraint.activate([
            top,
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.m),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.m),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 32),
        ])
    }

    func configure(_ bar: CleanBar, onToggle: @escaping () -> Void, onSuggestion: @escaping (Bool) -> Void) {
        self.onToggle = onToggle
        self.onSuggestion = onSuggestion
        line.text = bar.writing ? bar.line + " · " + Localized.text("tidying…") : bar.line
        line.textColor = bar.writer == nil ? Theme.Color.tertiaryLabel : Theme.Color.special
        toggle.configuration?.title = bar.toggleTitle
        toggle.tintColor = Theme.Color.accent
        if let title = bar.suggestionTitle {
            suggestion.isHidden = false
            suggestion.configuration?.title = title
            suggestion.tintColor = Theme.Color.secondaryLabel
            suggestion.menu = UIMenu(children: [
                UIAction(title: Localized.text("Not here")) { [weak self] _ in self?.onSuggestion?(false) }
            ])
            suggestion.showsMenuAsPrimaryAction = false
        } else {
            suggestion.isHidden = true
        }
        line.isAccessibilityElement = true
        line.accessibilityLabel = "\(bar.line). \(bar.credit)"
    }
}

/// The questions a tidied reply asks. Under the newest reply they are a compact card: each
/// question's topic in a capsule, the question in small strong type and its answers as pills that
/// wrap, a single question sending on a tap and several sending together. Under an
/// older reply the questions stand as plain lines, since the conversation has moved on.
final class CleanAskingCell: UICollectionViewCell, RowGapCell {
    static let reuseID = "CleanAskingCell"

    private let glass = Theme.Glass.view()
    private let stack = UIStackView()
    private var glassTop: NSLayoutConstraint!
    private var glassSides: [NSLayoutConstraint] = []
    private var insets: [NSLayoutConstraint] = []
    private var onPick: ((Int, String) -> Void)?
    private var onSend: (() -> Void)?
    private var onYourCall: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        glass.translatesAutoresizingMaskIntoConstraints = false
        glass.layer.cornerRadius = Theme.Radius.card
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        contentView.addSubview(glass)
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.m
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        glassTop = glass.topAnchor.constraint(equalTo: contentView.topAnchor)
        glassSides = [
            glass.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
        ]
        insets = [
            stack.topAnchor.constraint(equalTo: glass.topAnchor),
            glass.bottomAnchor.constraint(equalTo: stack.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ]
        NSLayoutConstraint.activate(
            [glassTop, glass.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)] + glassSides + insets)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var gapAbove: CGFloat = 0 {
        didSet { glassTop.constant = gapAbove }
    }

    private var configured: CleanAsking?
    private var packedWidth: CGFloat = 0

    func configure(
        _ asking: CleanAsking, onPick: @escaping (Int, String) -> Void, onSend: @escaping () -> Void,
        onYourCall: @escaping () -> Void
    ) {
        self.onPick = onPick
        self.onSend = onSend
        self.onYourCall = onYourCall
        configured = asking
        rebuild(asking, cellWidth: contentView.bounds.width)
    }

    override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes
    {
        repack(for: layoutAttributes.size.width)
        return super.preferredLayoutAttributesFitting(layoutAttributes)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if repack(for: contentView.bounds.width) { invalidateIntrinsicContentSize() }
    }

    /// Lays the answers out again when the cell's width no longer matches the one they were packed for.
    @discardableResult
    private func repack(for cellWidth: CGFloat) -> Bool {
        guard let configured, configured.active, cellWidth > 0, abs(Self.pillWidth(in: cellWidth) - packedWidth) > 1
        else { return false }
        rebuild(configured, cellWidth: cellWidth)
        return true
    }

    private func rebuild(_ asking: CleanAsking, cellWidth: CGFloat) {
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        glass.isHidden = !asking.active
        glassSides.forEach { $0.constant = asking.active ? Theme.Spacing.l : Theme.Spacing.m }
        insets.forEach { $0.constant = asking.active ? Theme.Spacing.m : 0 }
        guard asking.active else {
            stack.spacing = Theme.Spacing.s
            for decision in asking.decisions {
                let line = UILabel()
                line.text = CleanAsking.heading(decision)
                line.font = Theme.Ramp.font(.answer)
                line.adjustsFontForContentSizeCategory = true
                line.numberOfLines = 0
                line.textColor = Theme.Color.secondaryLabel
                stack.addArrangedSubview(line)
            }
            return
        }
        packedWidth = Self.pillWidth(in: cellWidth)
        stack.spacing = Theme.Spacing.s
        let picks = asking.picks
        for (index, decision) in asking.decisions.enumerated() {
            addQuestion(decision, index: index, picks: picks)
            if index < asking.decisions.count - 1 {
                stack.setCustomSpacing(Theme.Spacing.m, after: stack.arrangedSubviews.last!)
            }
        }
        stack.setCustomSpacing(Theme.Spacing.s + 2, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(footer(asking, picked: !picks.isEmpty))
    }

    /// The width the answers wrap in: the cell less the card's margins and its padding, or a
    /// phone's width before the cell has one.
    private static func pillWidth(in cell: CGFloat) -> CGFloat {
        let width = cell > 0 ? cell : 375
        return max(120, width - 2 * Theme.Spacing.l - 2 * Theme.Spacing.m)
    }

    /// One question: its topic, the question in small strong type, and its answers as pills that
    /// wrap onto as many rows as they need.
    private func addQuestion(_ decision: CleanDecision, index: Int, picks: [Int: String]) {
        if let topic = decision.topic {
            let chip = QuestionCell.headerChip(topic)
            stack.addArrangedSubview(chip)
            stack.setCustomSpacing(Theme.Spacing.xs + 2, after: chip)
        }
        let question = UILabel()
        question.text = decision.asked
        question.font = Theme.Ramp.font(.rowTitleStrong)
        question.adjustsFontForContentSizeCategory = true
        question.numberOfLines = 0
        question.textColor = Theme.Color.label
        stack.addArrangedSubview(question)
        guard !decision.options.isEmpty else { return }
        let pills = decision.options.map { option in
            pill(option, index: index, chosen: picks[index] == option.answer)
        }
        stack.addArrangedSubview(Self.rows(of: pills, width: packedWidth))
    }

    /// Pills packed into rows left to right, a new row whenever the next would not fit.
    private static func rows(of pills: [UIButton], width: CGFloat) -> UIView {
        let column = UIStackView()
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = Theme.Spacing.s
        var row: UIStackView?
        var used: CGFloat = 0
        for pill in pills {
            let size = min(ceil(pill.intrinsicContentSize.width), width)
            if let current = row, used + Theme.Spacing.s + size <= width {
                current.addArrangedSubview(pill)
                used += Theme.Spacing.s + size
            } else {
                let fresh = UIStackView(arrangedSubviews: [pill])
                fresh.axis = .horizontal
                fresh.spacing = Theme.Spacing.s
                fresh.alignment = .center
                column.addArrangedSubview(fresh)
                row = fresh
                used = size
            }
            pill.widthAnchor.constraint(equalToConstant: size).isActive = true
        }
        return column
    }

    private func pill(_ option: CleanDecision.Option, index: Int, chosen: Bool) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.background.backgroundColor = chosen ? Theme.Color.accent : Theme.Color.secondaryBackground
        config.background.cornerRadius = 15
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        config.titleLineBreakMode = .byWordWrapping
        var title = AttributedString(option.label)
        title.font = Theme.Ramp.font(.control)
        title.foregroundColor = chosen ? UIColor.white : Theme.Color.label
        config.attributedTitle = title
        let button = SlopButton(configuration: config)
        button.titleLabel?.numberOfLines = 0
        button.accessibilityHint = CleanAsking.accessibilityHint
        button.accessibilityTraits = chosen ? [.button, .selected] : .button
        button.addAction(UIAction { [weak self] _ in self?.onPick?(index, option.answer) }, for: .touchUpInside)
        return button
    }

    /// Your call, which hands every question back to the agent, and a small Send under several
    /// questions, lit once one has an answer.
    private func footer(_ asking: CleanAsking, picked: Bool) -> UIView {
        let footer = UIStackView()
        footer.axis = .horizontal
        footer.spacing = Theme.Spacing.m
        footer.alignment = .center
        let yourCall = SlopButton(type: .system)
        yourCall.setTitle(CleanDecisions.yourCall, for: .normal)
        yourCall.titleLabel?.font = Theme.Ramp.font(.control)
        yourCall.setTitleColor(Theme.Color.secondaryLabel, for: .normal)
        yourCall.setContentHuggingPriority(.required, for: .horizontal)
        yourCall.addAction(UIAction { [weak self] _ in self?.onYourCall?() }, for: .touchUpInside)
        footer.addArrangedSubview(yourCall)
        footer.addArrangedSubview(UIView())
        guard !asking.sendsOnPick else { return footer }
        var config = UIButton.Configuration.filled()
        config.cornerStyle = .capsule
        config.baseBackgroundColor = Theme.Color.accent
        config.baseForegroundColor = .white
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14)
        var title = AttributedString(asking.sendTitle)
        title.font = Theme.Ramp.font(.control)
        config.attributedTitle = title
        let send = SlopButton(configuration: config)
        send.isEnabled = picked
        send.setContentHuggingPriority(.required, for: .horizontal)
        send.addAction(UIAction { [weak self] _ in self?.onSend?() }, for: .touchUpInside)
        footer.addArrangedSubview(send)
        return footer
    }
}
