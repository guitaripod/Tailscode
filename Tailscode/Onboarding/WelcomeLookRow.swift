import TailscodeCore
import UIKit

/// What the welcome says about how the app looks: the two themes that are places as previews a
/// press apart, why these two in a sentence, and that every other theme is in Settings.
final class WelcomeLookRow: UIView {
    private let cards = ThemeSelection.welcomeLook.choices.map { WelcomeLookCard(theme: $0.theme) }
    private let caption = UILabel()

    init() {
        super.init(frame: .zero)
        caption.font = Theme.Ramp.font(.panelFootnote)
        caption.adjustsFontForContentSizeCategory = true
        caption.textColor = Theme.Color.secondaryLabel
        caption.textAlignment = .center
        caption.numberOfLines = 0
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let pair = UIStackView(arrangedSubviews: cards)
        pair.axis = .horizontal
        pair.distribution = .fillEqually
        pair.alignment = .top
        pair.spacing = Theme.Spacing.m
        pair.accessibilityContainerType = .semanticGroup
        pair.accessibilityLabel = ThemeSelection.welcomeLook.title
        let column = UIStackView(arrangedSubviews: [pair, caption])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        for card in cards {
            card.addAction(UIAction { [weak self, id = card.theme.id] _ in self?.choose(id) }, for: .touchUpInside)
        }
        restate()
        NotificationCenter.default.addObserver(
            self, selector: #selector(restate), name: ThemeSelection.didChange, object: nil)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (row: WelcomeLookRow, _) in row.restate()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func restate() {
        let look = ThemeSelection.welcomeLook
        caption.text = look.caption
        let dark =
            ThemeSelection.appearance.pinnedDark ?? (traitCollection.userInterfaceStyle == .dark)
        for (card, choice) in zip(cards, look.choices) {
            card.show(
                ThemeSelection.palette(themeID: choice.id, dark: dark), chosen: choice.isChosen)
        }
    }

    private func choose(_ id: String) {
        guard ThemeSelection.themeID != id else { return }
        ThemeSelection.setThemeID(id)
        Theme.Chrome.apply()
        Theme.Haptics.selection()
    }
}

/// One theme as a press: the preview in that theme's own colours, its name under it, and a ring
/// and a check on the one being worn.
final class WelcomeLookCard: UIControl {
    let theme: AppTheme
    private let preview = ThemePreviewView()
    private let name = UILabel()
    private let check = UIImageView()

    init(theme: AppTheme) {
        self.theme = theme
        super.init(frame: .zero)
        preview.layer.cornerRadius = Theme.Radius.card
        preview.layer.cornerCurve = .continuous
        preview.clipsToBounds = true
        name.text = theme.name
        name.font = Theme.Ramp.font(.panelLabel)
        name.adjustsFontForContentSizeCategory = true
        name.numberOfLines = 0
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        check.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote)
        check.setContentHuggingPriority(.required, for: .horizontal)
        check.setContentCompressionResistancePriority(.required, for: .horizontal)
        let line = UIStackView(arrangedSubviews: [check, name])
        line.axis = .horizontal
        line.alignment = .center
        line.spacing = Theme.Spacing.xs
        let stack = UIStackView(arrangedSubviews: [preview, line])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Spacing.s
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            preview.widthAnchor.constraint(equalTo: stack.widthAnchor),
            preview.heightAnchor.constraint(
                equalTo: preview.widthAnchor, multiplier: ThemePreview.height / ThemePreview.width),
        ])
        isAccessibilityElement = true
        accessibilityLabel = "\(theme.name). \(theme.blurb)"
        accessibilityIdentifier = "welcome.look.\(theme.id)"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { preview.alpha = isHighlighted ? 0.7 : 1 }
    }

    func show(_ palette: Palette, chosen: Bool) {
        preview.palette = palette
        preview.layer.borderWidth = chosen ? 2.5 : 1
        preview.layer.borderColor = UIColor(hex: chosen ? palette.accent : palette.rule)?.cgColor
        name.textColor = chosen ? Theme.Color.label : Theme.Color.secondaryLabel
        check.image = UIImage(systemName: chosen ? "checkmark.circle.fill" : "circle")
        check.tintColor = chosen ? Theme.Color.accent : Theme.Color.tertiaryLabel
        accessibilityTraits = chosen ? [.button, .selected] : .button
    }
}
