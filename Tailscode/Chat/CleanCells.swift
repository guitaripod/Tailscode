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

/// The questions a tidied reply asks, each with the answers it offered as buttons. Under the
/// newest reply a single question sends on a tap and several send together; under an older reply
/// the questions stand as plain lines, since the conversation has moved on.
final class CleanAskingCell: UICollectionViewCell, RowGapCell {
    static let reuseID = "CleanAskingCell"

    private let stack = UIStackView()
    private var top: NSLayoutConstraint!
    private var onPick: ((Int, String) -> Void)?
    private var onSend: (() -> Void)?
    private var onYourCall: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .vertical
        stack.spacing = 10
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        top = stack.topAnchor.constraint(equalTo: contentView.topAnchor)
        NSLayoutConstraint.activate([
            top,
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.m),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.m),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var gapAbove: CGFloat = 0 {
        didSet { top.constant = gapAbove }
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
        let active = asking.active
        let picks = asking.picks
        for (index, decision) in asking.decisions.enumerated() {
            let question = UILabel()
            question.text = decision.question
            question.font = Theme.Ramp.font(.answer)
            question.adjustsFontForContentSizeCategory = true
            question.numberOfLines = 0
            question.textColor = Theme.Color.label
            guard active, !decision.options.isEmpty else {
                stack.addArrangedSubview(question)
                continue
            }
            let options = UIStackView()
            let short = decision.options.count <= 3 && decision.options.allSatisfy { $0.label.count <= 16 }
            options.axis = short ? .horizontal : .vertical
            options.alignment = short ? .center : .fill
            options.spacing = 8
            for option in decision.options {
                let chosen = picks[index] == option.answer
                var config = Self.chip(option.label, chosen: chosen)
                if !short {
                    config.cornerStyle = .large
                    config.titleAlignment = .leading
                    var words = AttributedString(option.label)
                    words.font = UIFont.preferredFont(forTextStyle: .subheadline)
                    config.attributedTitle = words
                    config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
                }
                let button = UIButton(configuration: config)
                button.contentHorizontalAlignment = .leading
                button.accessibilityHint = CleanAsking.accessibilityHint
                button.accessibilityTraits = chosen ? [.button, .selected] : .button
                button.addAction(
                    UIAction { [weak self] _ in self?.onPick?(index, option.answer) }, for: .touchUpInside)
                options.addArrangedSubview(button)
            }
            if short { options.addArrangedSubview(UIView()) }
            let group = UIStackView(arrangedSubviews: [question, options])
            group.axis = .vertical
            group.spacing = 6
            stack.addArrangedSubview(group)
        }
        guard active else { return }
        let footer = UIStackView()
        footer.axis = .horizontal
        footer.spacing = 8
        footer.alignment = .center
        let yourCall = UIButton(configuration: Self.chip(CleanDecisions.yourCall, chosen: false))
        yourCall.addAction(UIAction { [weak self] _ in self?.onYourCall?() }, for: .touchUpInside)
        footer.addArrangedSubview(yourCall)
        footer.addArrangedSubview(UIView())
        if !asking.sendsOnPick || asking.decisions.first?.options.isEmpty == true {
            var send = Theme.Glass.buttonConfiguration(prominent: true)
            send.title = asking.sendTitle
            send.image = UIImage(systemName: "arrow.up")
            send.imagePadding = 6
            let button = UIButton(configuration: send)
            button.isEnabled = !picks.isEmpty
            button.addAction(UIAction { [weak self] _ in self?.onSend?() }, for: .touchUpInside)
            footer.addArrangedSubview(button)
        }
        stack.addArrangedSubview(footer)
    }

    private static func chip(_ title: String, chosen: Bool) -> UIButton.Configuration {
        var config: UIButton.Configuration = chosen ? .filled() : Theme.Glass.buttonConfiguration()
        config.cornerStyle = .capsule
        config.title = title
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        if chosen {
            config.baseBackgroundColor = Theme.Color.accent
            config.baseForegroundColor = Theme.Color.onAccent
        }
        config.titleLineBreakMode = .byWordWrapping
        return config
    }
}
