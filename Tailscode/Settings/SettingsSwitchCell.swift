import TailscodeCore
import UIKit

/// A settings row that ends in a switch, and keeps the one switch it was built with.
///
/// A `UISwitch` costs a visual element lookup and a layer tree to make, so building one each time a
/// row is configured put that cost on every row a scroll brought into view. The cell makes it once
/// and a configure only sets what it shows.
@MainActor
final class SettingsSwitchCell: SurfaceListCell {
    private let toggleView = UISwitch()
    private var onChange: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        toggleView.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                self.onChange?(self.toggleView.isOn)
            }, for: .valueChanged)
        accessories = [.customView(configuration: .init(customView: toggleView, placement: .trailing()))]
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(title: String, isOn: Bool, onChange: @escaping (Bool) -> Void) {
        toggleView.isOn = isOn
        toggleView.accessibilityLabel = title
        self.onChange = onChange
    }
}

@MainActor
final class SettingsBetaSwitchCell: SurfaceListCell {
    private let toggleView = UISwitch()
    private let titleLabel = UILabel()
    private let badge = BetaBadge(feature: .terminalReveal, reportLines: {
        [TerminalRevealSetting.isEnabled ? "Terminal swipe alpha: on" : "Terminal swipe alpha: off"]
    })
    private var onChange: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = UIFont.preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = Theme.Color.label
        titleLabel.numberOfLines = 0
        let leading = UIStackView(arrangedSubviews: [badge, titleLabel])
        leading.axis = .horizontal
        leading.alignment = .center
        leading.spacing = Theme.Spacing.s
        leading.translatesAutoresizingMaskIntoConstraints = false
        toggleView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(leading)
        contentView.addSubview(toggleView)
        let margins = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            leading.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            leading.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 11),
            leading.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -11),
            leading.trailingAnchor.constraint(lessThanOrEqualTo: toggleView.leadingAnchor, constant: -8),
            toggleView.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            toggleView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            badge.heightAnchor.constraint(greaterThanOrEqualToConstant: 22),
        ])
        toggleView.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                self.onChange?(self.toggleView.isOn)
            }, for: .valueChanged)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(title: String, isOn: Bool, onChange: @escaping (Bool) -> Void) {
        titleLabel.text = title
        toggleView.isOn = isOn
        toggleView.accessibilityLabel = title
        self.onChange = onChange
    }
}
