import TailscodeCore
import UIKit

/// What the numbers under it are counted in, said over the limits themselves and changed there: a
/// press opens the list, and the entries that want more than a press open the setting's own page.
@MainActor
final class QuotaUnitMenuRow: UIView {
    private let title = UILabel()
    private let button = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        title.text = QuotaUnitSetting.title
        title.font = Theme.Ramp.font(.panelLabel)
        title.adjustsFontForContentSizeCategory = true
        title.textColor = Theme.Color.secondaryLabel
        title.numberOfLines = 0
        title.isAccessibilityElement = false
        button.showsMenuAsPrimaryAction = true
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.accessibilityLabel = QuotaUnitSetting.title

        let row = UIStackView(arrangedSubviews: [title, button])
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.xs),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Says the unit in use. `openPage` shows the setting's own page, told whether
    /// it is to make a unit up.
    func render(openPage: @escaping @MainActor (Bool) -> Void) {
        let form = QuotaUnitForm()
        var look = UIButton.Configuration.gray()
        look.cornerStyle = .capsule
        look.title = form.unit.label
        look.titleLineBreakMode = .byTruncatingTail
        look.image = UIImage(systemName: "chevron.up.chevron.down")
        look.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption2)
        look.imagePlacement = .trailing
        look.imagePadding = Theme.Spacing.xs
        button.configuration = look
        button.accessibilityValue = form.unit.label
        let entries = form.options.enumerated().map { index, option in
            UIAction(title: option, state: index == form.selected ? .on : .off) { _ in
                Theme.Haptics.selection()
                if QuotaUnitForm.take(index) { openPage(true) }
            }
        }
        let page = UIAction(title: String(localized: "Settings…"), image: UIImage(systemName: "gearshape")) { _ in
            openPage(false)
        }
        button.menu = UIMenu(children: entries + [UIMenu(options: .displayInline, children: [page])])
    }
}
