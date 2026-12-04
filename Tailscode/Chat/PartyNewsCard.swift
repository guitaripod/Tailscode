import CodingAgentKit
import TailscodeCore
import UIKit

/// The card at the head of the party sheet that says what the catalogs said lately (`ModelNews`):
/// a newer model on a line the person uses, or one they hold that a server stopped offering. Each
/// line is the model on its house's colour over one sentence, with its presses under the words so
/// they keep a thumb's width on the narrowest phone, and a close. Everything it says is Core's
/// reading (`PartyInputs.news`).
@MainActor
final class PartyNewsCard: UIView {
    var onPress: ((ModelNewsLine, ModelNewsLine.Action) -> Void)?
    private let stack = UIStackView()
    private let heading = UILabel()
    private(set) var lines: [ModelNewsLine] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        stack.axis = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
        heading.font = PartyCardView.font(12, .semibold)
        heading.adjustsFontForContentSizeCategory = true
        heading.textColor = Theme.Color.secondaryLabel
        heading.accessibilityTraits = .header
        restyle()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (card: PartyNewsCard, _) in
            card.restyle()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ fresh: [ModelNewsLine]) {
        guard fresh != lines else { return }
        lines = fresh
        isHidden = fresh.isEmpty
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard !fresh.isEmpty else { return }
        let spark = UIImageView(image: UIImage(systemName: "sparkles"))
        spark.tintColor = Theme.Color.accent
        spark.preferredSymbolConfiguration = .init(pointSize: 12, weight: .semibold)
        spark.setContentHuggingPriority(.required, for: .horizontal)
        heading.text = ModelNewsLine.heading(fresh.count)
        let head = UIStackView(arrangedSubviews: [spark, heading])
        head.spacing = 6
        head.alignment = .center
        stack.addArrangedSubview(head)
        stack.setCustomSpacing(4, after: head)
        for (index, line) in fresh.enumerated() {
            if index > 0 { stack.addArrangedSubview(Self.rule()) }
            let row = Row(line: line)
            row.onPress = { [weak self] action in self?.onPress?(line, action) }
            stack.addArrangedSubview(row)
        }
    }

    private static func rule() -> UIView {
        let rule = UIView()
        rule.backgroundColor = Theme.Color.separator
        rule.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale).isActive = true
        return rule
    }

    private func restyle() {
        backgroundColor = Theme.Color.accent.withAlphaComponent(0.09)
        layer.borderColor = Theme.Color.accent.withAlphaComponent(0.35)
            .resolvedColor(with: traitCollection).cgColor
    }

    /// One line: the house's dot, the name over the sentence, the presses under them, a close.
    @MainActor
    final class Row: UIView {
        var onPress: ((ModelNewsLine.Action) -> Void)?
        let line: ModelNewsLine

        init(line: ModelNewsLine) {
            self.line = line
            super.init(frame: .zero)
            let hue = line.chip.map { Theme.Color.modelIdentity($0) } ?? Theme.Color.tertiaryLabel
            let dot = UIView()
            dot.layer.cornerRadius = 5
            if line.kind == .gone {
                dot.layer.borderWidth = 1.5
                dot.layer.borderColor = hue.resolvedColor(with: traitCollection).cgColor
            } else {
                dot.backgroundColor = hue
            }
            dot.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                dot.widthAnchor.constraint(equalToConstant: 10),
                dot.heightAnchor.constraint(equalToConstant: 10),
            ])
            let title = UILabel()
            title.text = line.title
            title.font = PartyCardView.font(16, .semibold)
            title.adjustsFontForContentSizeCategory = true
            title.textColor = line.kind == .gone ? Theme.Color.secondaryLabel : Theme.Color.label
            title.numberOfLines = 2
            let detail = UILabel()
            detail.text = line.detail
            detail.font = PartyCardView.font(13, .regular)
            detail.adjustsFontForContentSizeCategory = true
            detail.textColor = line.kind == .gone ? Theme.Color.danger : Theme.Color.secondaryLabel
            detail.numberOfLines = 0
            let words = UIStackView(arrangedSubviews: [title, detail])
            words.axis = .vertical
            words.spacing = 1
            let close = UIButton(type: .system)
            close.setImage(
                UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)),
                for: .normal)
            close.tintColor = Theme.Color.tertiaryLabel
            close.accessibilityLabel = String(localized: "Dismiss")
            close.addAction(UIAction { _ in ModelNews.dismiss(line.id) }, for: .touchUpInside)
            close.setContentHuggingPriority(.required, for: .horizontal)
            NSLayoutConstraint.activate([
                close.widthAnchor.constraint(equalToConstant: 44),
                close.heightAnchor.constraint(equalToConstant: 44),
            ])
            let dotBox = UIView()
            dotBox.addSubview(dot)
            dotBox.translatesAutoresizingMaskIntoConstraints = false
            let top = UIStackView(arrangedSubviews: [dotBox, words, close])
            top.spacing = 10
            top.alignment = .top
            NSLayoutConstraint.activate([
                dotBox.widthAnchor.constraint(equalToConstant: 10),
                dot.centerXAnchor.constraint(equalTo: dotBox.centerXAnchor),
                dot.centerYAnchor.constraint(equalTo: title.centerYAnchor),
            ])
            let presses = [line.secondary, line.primary].compactMap { $0 }.map { press in
                Self.button(press.title, prominent: press.title == line.primary?.title) { [weak self] in
                    self?.onPress?(press.action)
                }
            }
            let buttons = UIStackView(arrangedSubviews: [UIView()] + presses)
            buttons.spacing = 8
            buttons.alignment = .center
            buttons.isHidden = presses.isEmpty
            let column = UIStackView(arrangedSubviews: [top, buttons])
            column.axis = .vertical
            column.spacing = 2
            column.translatesAutoresizingMaskIntoConstraints = false
            column.isLayoutMarginsRelativeArrangement = true
            column.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 10, trailing: 6)
            addSubview(column)
            NSLayoutConstraint.activate([
                column.topAnchor.constraint(equalTo: topAnchor),
                column.leadingAnchor.constraint(equalTo: leadingAnchor),
                column.trailingAnchor.constraint(equalTo: trailingAnchor),
                column.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
            isAccessibilityElement = false
            words.isAccessibilityElement = true
            words.accessibilityLabel = line.spoken
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        private static func button(
            _ title: String, prominent: Bool, press: @escaping () -> Void
        ) -> UIButton {
            var config: UIButton.Configuration = prominent ? .borderedProminent() : .bordered()
            config.cornerStyle = .capsule
            config.buttonSize = .small
            var words = AttributedString(title)
            words.font = PartyCardView.font(14, .semibold)
            config.attributedTitle = words
            if prominent {
                config.baseBackgroundColor = Theme.Color.accent
            } else {
                config.baseForegroundColor = Theme.Color.label
            }
            let button = UIButton(configuration: config, primaryAction: UIAction { _ in press() })
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
            return button
        }
    }
}
