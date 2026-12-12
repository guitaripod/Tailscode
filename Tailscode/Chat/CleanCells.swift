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

/// The questions a tidied reply asks. Under the newest reply they are a question card like the one
/// an agent's own question tool raises: its badge, each question's topic in a capsule and its
/// answers as tiles, a single question sending on a tap and several sending together. Under an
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

    func configure(
        _ asking: CleanAsking, onPick: @escaping (Int, String) -> Void, onSend: @escaping () -> Void,
        onYourCall: @escaping () -> Void
    ) {
        self.onPick = onPick
        self.onSend = onSend
        self.onYourCall = onYourCall
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        glass.isHidden = !asking.active
        glassSides.forEach { $0.constant = asking.active ? Theme.Spacing.l : Theme.Spacing.m }
        insets.forEach { $0.constant = asking.active ? Theme.Spacing.l : 0 }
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
        stack.spacing = Theme.Spacing.m
        stack.addArrangedSubview(QuestionCell.badgeRow(submitted: false))
        let picks = asking.picks
        for (index, decision) in asking.decisions.enumerated() {
            addQuestion(decision, index: index, picks: picks, marked: !asking.sendsOnPick)
            if index < asking.decisions.count - 1 {
                stack.setCustomSpacing(Theme.Spacing.xl, after: stack.arrangedSubviews.last!)
            }
        }
        stack.setCustomSpacing(Theme.Spacing.l, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(footer(asking, picked: !picks.isEmpty))
    }

    /// One question: its topic, the question itself, and its answers as tiles, side by side when
    /// they are a few short words each and stacked otherwise.
    private func addQuestion(_ decision: CleanDecision, index: Int, picks: [Int: String], marked: Bool) {
        if let topic = decision.topic {
            let chip = QuestionCell.headerChip(topic)
            stack.addArrangedSubview(chip)
            stack.setCustomSpacing(Theme.Spacing.s, after: chip)
        }
        let question = UILabel()
        question.text = decision.asked
        question.font = Theme.Ramp.font(.cardTitle)
        question.adjustsFontForContentSizeCategory = true
        question.numberOfLines = 0
        question.textColor = Theme.Color.label
        stack.addArrangedSubview(question)
        guard !decision.options.isEmpty else { return }
        let short = decision.options.count <= 3 && decision.options.allSatisfy { $0.label.count <= 16 }
        let tiles = decision.options.map { option in
            tile(option, index: index, chosen: picks[index] == option.answer, marked: marked)
        }
        guard short else {
            tiles.forEach(stack.addArrangedSubview)
            return
        }
        let row = UIStackView(arrangedSubviews: tiles)
        row.axis = .horizontal
        row.spacing = Theme.Spacing.s
        row.distribution = .fillEqually
        stack.addArrangedSubview(row)
    }

    private func tile(_ option: CleanDecision.Option, index: Int, chosen: Bool, marked: Bool) -> UIButton {
        var config = QuestionCell.tile(option.label, detail: "", selected: chosen, multiple: false)
        if !marked { config.image = nil }
        let button = UIButton(configuration: config)
        button.contentHorizontalAlignment = .leading
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: TouchSlop.hit).isActive = true
        button.accessibilityHint = CleanAsking.accessibilityHint
        button.accessibilityTraits = chosen ? [.button, .selected] : .button
        button.addAction(UIAction { [weak self] _ in self?.onPick?(index, option.answer) }, for: .touchUpInside)
        return button
    }

    /// Your call, which hands every question back to the agent, and Send under several questions,
    /// lit once one has an answer.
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
        guard !asking.sendsOnPick else {
            footer.addArrangedSubview(UIView())
            return footer
        }
        let send = PrimaryButton(title: asking.sendTitle)
        send.isEnabled = picked
        send.addAction(UIAction { [weak self] _ in self?.onSend?() }, for: .touchUpInside)
        footer.addArrangedSubview(send)
        return footer
    }
}
