import TailscodeCore
import UIKit

/// The welcome's table of avatars: a row for the app's own cast and one for every pack, a column for every level of
/// power, and in each place one of the set alive at that level, as it burns beside a chat. A press puts the set on.
final class WelcomeAvatarTable: UIView {
    /// Asked with what a press on a row should put on: a pack, or nil for the app's own cast.
    var onChoose: ((AvatarPack?) -> Void)?
    private let rows: [WelcomeAvatarRow]
    private let levels: [WelcomeAvatars.Level]
    private let heads: [UILabel]

    private static var table: WelcomeAvatars { .reading(isOpen: AvatarDoor.isOpen) }

    init() {
        let table = Self.table
        rows = table.options.map(WelcomeAvatarRow.init)
        levels = table.levels
        heads = levels.map { _ in UILabel() }
        super.init(frame: .zero)
        let title = UILabel()
        title.text = table.title
        title.font = Theme.Ramp.font(.cardTitle)
        title.textColor = Theme.Color.label
        title.accessibilityTraits = .header
        let caption = UILabel()
        caption.text = table.caption
        caption.font = Theme.Ramp.font(.panelFootnote)
        caption.textColor = Theme.Color.secondaryLabel
        for label in [title, caption] {
            label.adjustsFontForContentSizeCategory = true
            label.textAlignment = .center
            label.numberOfLines = 0
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let head = makeHead()
        let list = UIStackView(arrangedSubviews: [head] + rows)
        list.axis = .vertical
        list.spacing = Theme.Spacing.s
        list.accessibilityContainerType = .semanticGroup
        list.accessibilityLabel = table.title
        let column = UIStackView(arrangedSubviews: [title, list, caption])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.pin(to: self)
        for row in rows {
            row.addAction(UIAction { [weak self] _ in self?.onChoose?(row.pack) }, for: .touchUpInside)
        }
        for name in [MarkLookStore.didChange, ProAccess.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(restate), name: name, object: nil)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (table: WelcomeAvatarTable, _) in
            table.restate()
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (table: WelcomeAvatarTable, _) in
            head.isHidden = table.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        }
        head.isHidden = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        restate()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The levels' names, each over its own column. The rows say them to VoiceOver themselves, and letters too large for
    /// a fifth of a phone are better without them.
    private func makeHead() -> UIView {
        for (label, level) in zip(heads, levels) {
            label.text = level.title
            label.font = Theme.Ramp.font(.panelFootnote).withTraits(.traitBold)
            label.textAlignment = .center
            label.adjustsFontForContentSizeCategory = true
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.6
            label.isAccessibilityElement = false
        }
        let head = UIStackView(arrangedSubviews: heads)
        head.distribution = .fillEqually
        head.isLayoutMarginsRelativeArrangement = true
        head.directionalLayoutMargins = .init(top: 0, leading: Theme.Spacing.m, bottom: 0, trailing: Theme.Spacing.m)
        return head
    }

    /// The theme is known once it stands in a window, and the ring is painted in it.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { restate() }
    }

    @objc private func restate() {
        for (label, level) in zip(heads, levels) {
            let ink = PowerStyle.standard.tint(level.tier, dark: traitCollection.userInterfaceStyle == .dark)
            label.textColor = UIColor(red: ink.red, green: ink.green, blue: ink.blue, alpha: 1)
        }
        for (row, option) in zip(rows, Self.table.options) { row.show(option) }
    }
}

/// One set as a press: a check and its name over its avatars, and a ring round the set that is worn.
private final class WelcomeAvatarRow: UIControl {
    private static let largest: CGFloat = 72

    let pack: AvatarPack?
    private let check = UIImageView()
    private let name = UILabel()
    private let line = UILabel()
    private let pro = StatusPillView()

    init(_ option: WelcomeAvatars.Option) {
        pack = option.pack
        super.init(frame: .zero)
        backgroundColor = Theme.Color.groupedSurface
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous
        name.text = option.title
        name.font = Theme.Ramp.font(.panelLabel)
        name.textColor = Theme.Color.label
        line.text = option.line
        line.font = Theme.Ramp.font(.panelFootnote)
        line.textColor = Theme.Color.secondaryLabel
        for label in [name, line] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        check.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        for part in [check, pro] as [UIView] {
            part.setContentHuggingPriority(.required, for: .horizontal)
            part.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        let words = UIStackView(arrangedSubviews: [name, line])
        words.axis = .vertical
        words.spacing = 1
        let head = UIStackView(arrangedSubviews: [check, words, pro])
        head.alignment = .center
        head.spacing = Theme.Spacing.s
        let faces = AvatarStandsView(option.stands, tallest: Self.largest, headroom: 1.22, spreads: true)
        let column = UIStackView(arrangedSubviews: [head, faces])
        column.axis = .vertical
        column.spacing = Theme.Spacing.xs
        column.isUserInteractionEnabled = false
        column.isLayoutMarginsRelativeArrangement = true
        column.directionalLayoutMargins = .init(top: Theme.Spacing.m, leading: Theme.Spacing.m, bottom: Theme.Spacing.m, trailing: Theme.Spacing.m)
        column.pin(to: self)
        isAccessibilityElement = true
        accessibilityIdentifier = "welcome.avatars.\(option.id)"
        show(option)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.7 : 1 }
    }

    func show(_ option: WelcomeAvatars.Option) {
        layer.borderWidth = option.isChosen ? 2.5 : 1
        layer.borderColor = (option.isChosen ? Theme.Color.accent : Theme.Color.separator).resolvedColor(with: traitCollection).cgColor
        check.image = UIImage(systemName: option.isChosen ? "checkmark.circle.fill" : "circle")
        check.tintColor = option.isChosen ? Theme.Color.accent : Theme.Color.tertiaryLabel
        pro.set(option.needsPro ? WelcomeAvatars.mark : nil, symbol: "lock.fill", tint: Theme.Color.secondaryLabel)
        accessibilityLabel = option.spoken
        accessibilityTraits = option.isChosen ? [.button, .selected] : .button
    }
}
