import CodingAgentKit
import TailscodeCore
import UIKit

/// The card under the party's tiles that says what the catalogs said lately (`ModelNews`): a newer
/// model on a line the person uses, or one they hold that a server stopped offering. It stands over
/// a list somebody came to pick from, so of several lines it shows the first and its heading opens
/// the rest. Each
/// line is the model on its house's colour over one sentence, with its presses under the words so
/// they keep a thumb's width on the narrowest phone, and a close. A hold offers those presses and
/// dismisses the line, or every line when more than one is showing. Everything it says is Core's
/// reading (`PartyInputs.news`, `ModelNewsLine.hold`).
@MainActor
final class PartyNewsCard: UIView {
    var onPress: ((ModelNewsLine, ModelNewsLine.Action) -> Void)?
    /// The card opened or folded, so whoever holds it makes room.
    var onFold: (() -> Void)?
    private let stack = UIStackView()
    private let heading = UILabel()
    private let head = NewsHead()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.down"))
    private(set) var lines: [ModelNewsLine] = []
    private(set) var isUnfolded = false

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
        heading.font = PartyType.font(12, .semibold)
        heading.adjustsFontForContentSizeCategory = true
        heading.textColor = Theme.Color.secondaryLabel
        buildHead()
        restyle()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (card: PartyNewsCard, _) in
            card.restyle()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func buildHead() {
        let spark = UIImageView(image: UIImage(systemName: "sparkles"))
        spark.tintColor = Theme.Color.accent
        spark.preferredSymbolConfiguration = .init(pointSize: 12, weight: .semibold)
        spark.setContentHuggingPriority(.required, for: .horizontal)
        chevron.tintColor = Theme.Color.secondaryLabel
        chevron.preferredSymbolConfiguration = .init(pointSize: 11, weight: .semibold)
        chevron.contentMode = .center
        chevron.widthAnchor.constraint(equalToConstant: 44).isActive = true
        head.isAccessibilityElement = true
        [spark, heading, chevron].forEach(head.addArrangedSubview)
        head.spacing = 6
        head.alignment = .center
        head.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(headPressed)))
        head.onActivate = { [weak self] in self?.headPressed() }
    }

    func show(_ fresh: [ModelNewsLine]) {
        guard fresh != lines else { return }
        lines = fresh
        fill()
    }

    /// Back to the first line alone, for a list that opens again.
    func fold() {
        guard isUnfolded else { return }
        isUnfolded = false
        fill()
    }

    @objc private func headPressed() {
        guard lines.count > 1 else { return }
        Theme.Haptics.tap()
        isUnfolded.toggle()
        fill()
        onFold?()
    }

    private func fill() {
        isHidden = lines.isEmpty
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard !lines.isEmpty else { return }
        heading.text = ModelNewsLine.heading(lines.count)
        chevron.isHidden = lines.count < 2
        chevron.transform = isUnfolded ? CGAffineTransform(rotationAngle: .pi) : .identity
        head.accessibilityLabel = heading.text
        head.accessibilityTraits = lines.count < 2 ? .header : [.header, .button]
        head.accessibilityValue =
            lines.count < 2 ? nil : isUnfolded ? String(localized: "Expanded") : String(localized: "Collapsed")
        stack.addArrangedSubview(head)
        stack.setCustomSpacing(4, after: head)
        for (index, line) in (isUnfolded ? lines : Array(lines.prefix(1))).enumerated() {
            if index > 0 { stack.addArrangedSubview(Self.rule()) }
            let row = Row(line: line, among: lines.count)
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
        let among: Int

        init(line: ModelNewsLine, among: Int) {
            self.line = line
            self.among = among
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
            title.font = PartyType.font(16, .semibold)
            title.adjustsFontForContentSizeCategory = true
            title.textColor = line.kind == .gone ? Theme.Color.secondaryLabel : Theme.Color.label
            title.numberOfLines = 2
            let detail = UILabel()
            detail.text = line.detail
            detail.font = PartyType.font(13, .regular)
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
            words.accessibilityCustomActions = Self.removals(line: line, among: among)
            addInteraction(UIContextMenuInteraction(delegate: self))
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        private static func button(
            _ title: String, prominent: Bool, press: @escaping () -> Void
        ) -> UIButton {
            var config: UIButton.Configuration = prominent ? .borderedProminent() : .bordered()
            config.cornerStyle = .capsule
            config.buttonSize = .small
            var words = AttributedString(title)
            words.font = PartyType.font(14, .semibold)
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

        private func menu() -> UIMenu {
            var sections: [Int: [UIMenuElement]] = [:]
            for hold in line.hold(among: among) {
                let verb = hold.verb
                let action = UIAction(
                    title: hold.title, image: UIImage(systemName: Self.symbol(verb)),
                    attributes: hold.removes ? .destructive : []
                ) { [weak self] _ in self?.perform(verb) }
                sections[hold.section, default: []].append(action)
            }
            return UIMenu(children: sections.keys.sorted().map { key in
                UIMenu(options: .displayInline, children: sections[key] ?? [])
            })
        }

        private func perform(_ verb: ModelNewsLine.Hold.Verb) {
            switch verb {
            case .act(let action): onPress?(action)
            case .dismiss: ModelNews.dismiss(line.id)
            case .dismissAll: ModelNews.dismissAll()
            }
        }

        private var previewTarget: UITargetedPreview {
            let parameters = UIPreviewParameters()
            parameters.backgroundColor = Theme.Color.accent.withAlphaComponent(0.09)
            parameters.visiblePath = UIBezierPath(roundedRect: bounds, cornerRadius: 14)
            return UITargetedPreview(view: self, parameters: parameters)
        }

        private static func removals(line: ModelNewsLine, among: Int) -> [UIAccessibilityCustomAction] {
            line.hold(among: among).filter(\.removes).map { hold in
                UIAccessibilityCustomAction(name: hold.title) { _ in
                    switch hold.verb {
                    case .dismiss: ModelNews.dismiss(line.id)
                    case .dismissAll: ModelNews.dismissAll()
                    case .act: break
                    }
                    return true
                }
            }
        }

        private static func symbol(_ verb: ModelNewsLine.Hold.Verb) -> String {
            switch verb {
            case .act(.take): return "arrow.right.circle"
            case .act(.swap): return "arrow.left.arrow.right"
            case .act(.place): return "plus.circle"
            case .act(.refill): return "arrow.triangle.2.circlepath"
            case .dismiss: return "xmark"
            case .dismissAll: return "xmark.circle"
            }
        }
    }
}

/// The card's heading, which opens the lines under it for a screen reader as a press does.
@MainActor
private final class NewsHead: UIStackView {
    var onActivate: (() -> Void)?

    override func accessibilityActivate() -> Bool {
        onActivate?()
        return onActivate != nil
    }
}

extension PartyNewsCard.Row: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration.offering(identifier: nil, previewProvider: nil) { [weak self] _ in
            self?.menu()
        }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        previewTarget
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForDismissingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        previewTarget
    }
}
