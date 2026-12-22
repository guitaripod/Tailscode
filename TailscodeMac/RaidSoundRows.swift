import AppKit
import TailscodeCore

/// The raid's sound in the Colosseum's options: one switch, and a slider each for its music and its
/// effects.
@MainActor
final class RaidSoundRows: NSObject {
    static var setting: RaidSoundSetting {
        get { RaidSoundSetting(reading: UserDefaults.standard.object(forKey:)) }
        set {
            UserDefaults.standard.set(newValue.enabled, forKey: RaidSoundSetting.enabledKey)
            UserDefaults.standard.set(newValue.score, forKey: RaidSoundSetting.scoreKey)
            UserDefaults.standard.set(newValue.effects, forKey: RaidSoundSetting.effectsKey)
            newValue.announce()
        }
    }

    private let enabled = NSSwitch()
    private let score = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let effects = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)

    func rows() -> [NSView] {
        let setting = Self.setting
        enabled.state = setting.enabled ? .on : .off
        score.doubleValue = setting.score
        effects.doubleValue = setting.effects
        enabled.setAccessibilityLabel(RaidSoundWords.title)
        for control in [enabled, score, effects] as [NSControl] {
            control.target = self
            control.action = #selector(store)
        }
        dim()
        return [switchRow(), volumeRow(RaidSoundWords.score, score), volumeRow(RaidSoundWords.effects, effects)]
    }

    private func switchRow() -> NSView {
        let detail = MacDialogs.detailLabel(RaidSoundWords.detail, wraps: true)
        detail.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [detail, enabled])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        return row
    }

    private func volumeRow(_ name: String, _ slider: NSSlider) -> NSView {
        let label = NSTextField(labelWithString: name)
        label.font = MacTheme.Ramp.font(.panelLabel)
        slider.isContinuous = true
        slider.setAccessibilityLabel(name)
        let ends = ["speaker.fill", "speaker.wave.3.fill"].map { symbol in
            let glyph = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
            glyph.contentTintColor = .secondaryLabelColor
            return glyph
        }
        let line = NSStackView(views: [ends[0], slider, ends[1]])
        line.orientation = .horizontal
        line.spacing = MacTheme.Spacing.s
        let column = NSStackView(views: [label, line])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        line.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }

    @objc private func store() {
        Self.setting = RaidSoundSetting(enabled: enabled.state == .on, score: score.doubleValue, effects: effects.doubleValue)
        dim()
    }

    private func dim() {
        for slider in [score, effects] { slider.alphaValue = enabled.state == .on ? 1 : 0.55 }
    }
}
