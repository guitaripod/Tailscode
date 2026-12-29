import TailscodeCore
import UIKit

/// The raid's sound in the Colosseum's options: one switch, and a slider each for its music and its
/// effects.
@MainActor
final class RaidSoundRows: UIStackView {
    private let enabled = UISwitch()
    private let score = UISlider()
    private let effects = UISlider()

    init() {
        super.init(frame: .zero)
        axis = .vertical
        spacing = Theme.Spacing.l
        addArrangedSubview(switchRow())
        addArrangedSubview(volumeRow(RaidSoundWords.score, score))
        addArrangedSubview(volumeRow(RaidSoundWords.effects, effects))
        sync()
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    private func switchRow() -> UIView {
        let title = UILabel()
        title.text = RaidSoundWords.sound
        title.font = Theme.Ramp.font(.cardTitle)
        let detail = UILabel()
        detail.text = RaidSoundWords.detail
        detail.font = Theme.Ramp.font(.panelDetail)
        detail.textColor = Theme.Color.secondaryLabel
        for label in [title, detail] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }
        let text = UIStackView(arrangedSubviews: [title, detail])
        text.axis = .vertical
        text.spacing = 2
        enabled.accessibilityLabel = RaidSoundWords.title
        enabled.addAction(UIAction { [weak self] _ in self?.store() }, for: .valueChanged)
        enabled.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [text, enabled])
        row.alignment = .center
        row.spacing = Theme.Spacing.m
        return row
    }

    private func volumeRow(_ name: String, _ slider: UISlider) -> UIView {
        let label = UILabel()
        label.text = name
        label.font = Theme.Ramp.font(.panelLabel)
        label.adjustsFontForContentSizeCategory = true
        slider.minimumValueImage = UIImage(systemName: "speaker.fill")
        slider.maximumValueImage = UIImage(systemName: "speaker.wave.3.fill")
        slider.tintColor = Theme.Color.accent
        slider.accessibilityLabel = name
        slider.addAction(UIAction { [weak self] _ in self?.store() }, for: .valueChanged)
        let column = UIStackView(arrangedSubviews: [label, slider])
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        return column
    }

    private func store() {
        AppPreferences.raidSound = RaidSoundSetting(
            enabled: enabled.isOn, score: Double(score.value), effects: Double(effects.value))
        dim()
    }

    private func sync() {
        let setting = AppPreferences.raidSound
        enabled.isOn = setting.enabled
        score.value = Float(setting.score)
        effects.value = Float(setting.effects)
        dim()
    }

    private func dim() {
        for slider in [score, effects] { slider.superview?.alpha = enabled.isOn ? 1 : 0.55 }
    }
}

/// The raid's sound as a row of a list, which holds its sliders for as long as the list stands.
final class RaidSoundCell: SurfaceListCell {
    override init(frame: CGRect) {
        super.init(frame: frame)
        let rows = RaidSoundRows()
        rows.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(rows)
        let edge = contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            rows.leadingAnchor.constraint(equalTo: edge.leadingAnchor), rows.trailingAnchor.constraint(equalTo: edge.trailingAnchor),
            rows.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.m),
            rows.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.m),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Lays the words out at the row's width before they are measured: a label that has not been
    /// wrapped yet asks for one line, and the row then cuts off the word above it.
    override func preferredLayoutAttributesFitting(
        _ attributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        bounds.size.width = attributes.size.width
        setNeedsLayout()
        layoutIfNeeded()
        return super.preferredLayoutAttributesFitting(attributes)
    }
}
