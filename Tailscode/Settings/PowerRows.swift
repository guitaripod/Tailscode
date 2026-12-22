import TailscodeCore
import UIKit

/// What a row of the Power page says and the switch it ends in.
@MainActor
final class PowerSwitchRow: UIView {
    private let toggle = UISwitch()
    var onSwitch: ((Bool) -> Void)?

    init(title: String, detail: String) {
        super.init(frame: .zero)
        let name = UILabel(), about = UILabel()
        name.text = title
        name.font = Theme.Ramp.font(.panelLabel)
        name.textColor = Theme.Color.label
        about.text = detail
        about.font = Theme.Ramp.font(.panelDetail)
        about.textColor = Theme.Color.secondaryLabel
        for label in [name, about] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }
        let words = UIStackView(arrangedSubviews: [name, about])
        words.axis = .vertical
        words.spacing = 2
        toggle.onTintColor = Theme.Color.accent
        toggle.accessibilityLabel = title
        toggle.accessibilityHint = detail
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        toggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        toggle.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                self.onSwitch?(self.toggle.isOn)
            }, for: .valueChanged)
        let line = UIStackView(arrangedSubviews: [words, toggle])
        line.alignment = .center
        line.spacing = Theme.Spacing.m
        fill(with: line)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func stand(isOn: Bool, isEnabled: Bool = true) {
        if toggle.isOn != isOn { toggle.setOn(isOn, animated: window != nil) }
        toggle.isEnabled = isEnabled
    }
}

/// One area on the Power page: what it is and its switch, and while it is on, how strongly it shows
/// and the style it wears where there are several. The sound's own row draws the level's sound and
/// plays it.
@MainActor
final class PowerAreaRow: UIView {
    private let area: PowerArea
    private let styles: [PowerStyle]
    private let head: PowerSwitchRow
    private let slider: PowerSlider
    private let share = UILabel()
    private let more = UIStackView()
    private let wave = PowerWaveView()
    private let character = UILabel()
    private let styleButton = UIButton(configuration: .plain())
    private var shown: PowerSoundCue?

    var onSwitch: ((Bool) -> Void)?
    /// Told of every strength the slider passes, and whether a finger still holds it.
    var onStrength: ((Double, Bool) -> Void)?
    /// Told once the finger lifts off the slider.
    var onLetGo: (() -> Void)?
    var onStyle: ((PowerStyle.ID?) -> Void)?
    var onHear: (() -> Void)?

    init(_ area: PowerArea, styles: [PowerStyle]) {
        self.area = area
        self.styles = styles
        head = PowerSwitchRow(title: area.title, detail: area.detail)
        slider = PowerSlider(area)
        super.init(frame: .zero)
        head.onSwitch = { [weak self] on in self?.onSwitch?(on) }
        more.axis = .vertical
        more.spacing = Theme.Spacing.s
        if area.isGraded { more.addArrangedSubview(strengthLine()) }
        if area == .sound {
            more.addArrangedSubview(soundLine())
            more.addArrangedSubview(character)
        }
        if !styles.isEmpty { more.addArrangedSubview(styleLine()) }
        let column = UIStackView(arrangedSubviews: more.arrangedSubviews.isEmpty ? [head] : [head, more])
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        fill(with: column)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Stands the controls where `row` says while power as a whole `isOn`, the sound at `tier`'s.
    func stand(_ row: PowerBoard.Row, isOn: Bool, tier: PowerTier) {
        head.stand(isOn: row.isOn, isEnabled: isOn)
        alpha = isOn ? 1 : 0.45
        more.isUserInteractionEnabled = isOn
        if let strength = row.strength {
            slider.stand(at: strength)
            share.text = row.share
        }
        styleButton.menu = styleMenu(row.style)
        styleButton.configuration?.title =
            row.style.flatMap { own in styles.first { $0.id == own }?.name } ?? PowerBoard.Words.everywhere
        if area == .sound, row.isOn { hear(tier) }
        open(row.isOn)
    }

    /// Follows a sound that has just begun `start` seconds in.
    func follow(from start: Double) {
        guard let shown, PowerSoundBank.shared.ready(shown) != nil else { return }
        wave.sweep(from: start)
    }

    private func open(_ isOpen: Bool) {
        guard more.isHidden == isOpen else { return }
        let turn = { [more] in
            more.isHidden = !isOpen
            more.alpha = isOpen ? 1 : 0
        }
        guard let window, !UIAccessibility.isReduceMotionEnabled else { return turn() }
        UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            turn()
            window.layoutIfNeeded()
        }
    }

    /// Draws `tier`'s sound, made off the main thread when it is wanted for the first time.
    private func hear(_ tier: PowerTier) {
        let cue = Power.current.sounded(tier), dark = traitCollection.userInterfaceStyle == .dark
        character.text = Power.current.wear(.sound).style.sound(tier)
        guard shown.map({ !$0.isSameClip(as: cue) }) ?? true else { return }
        shown = cue
        let style = Power.current.wear(.send).style, color = ComposerAura.ui(style.tint(tier, dark: dark))
        wave.show(PowerSoundBank.shared.ready(cue), color: color)
        guard PowerSoundBank.shared.ready(cue) == nil else { return }
        Task { [weak self] in
            let clip = await Task.detached(priority: .userInitiated) { PowerSoundBank.shared.clip(cue) }.value
            guard let self, self.shown?.isSameClip(as: cue) == true else { return }
            self.wave.show(clip, color: color)
        }
    }

    private func strengthLine() -> UIView {
        slider.onMove = { [weak self] strength, isHeld in self?.onStrength?(strength, isHeld) }
        slider.onLetGo = { [weak self] in self?.onLetGo?() }
        let digits = UIFont.monospacedDigitSystemFont(ofSize: Theme.Ramp.font(.panelDetail).pointSize, weight: .medium)
        share.font = digits
        share.textColor = Theme.Color.secondaryLabel
        share.textAlignment = .right
        share.isAccessibilityElement = false
        share.setContentHuggingPriority(.required, for: .horizontal)
        share.widthAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        let line = UIStackView(arrangedSubviews: [slider, share])
        line.alignment = .center
        line.spacing = Theme.Spacing.m
        return line
    }

    private func soundLine() -> UIView {
        character.font = Theme.Ramp.font(.panelFootnote)
        character.adjustsFontForContentSizeCategory = true
        character.textColor = Theme.Color.secondaryLabel
        character.numberOfLines = 0
        var look = UIButton.Configuration.tinted()
        look.cornerStyle = .capsule
        look.buttonSize = .small
        look.title = PowerBoard.Words.hear
        look.image = UIImage(systemName: "play.fill")
        look.imagePadding = 5
        look.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption2)
        let button = UIButton(configuration: look)
        button.tintColor = Theme.Color.accent
        button.accessibilityTraits = [.button, .startsMediaSession]
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.addAction(UIAction { [weak self] _ in self?.onHear?() }, for: .primaryActionTriggered)
        let line = UIStackView(arrangedSubviews: [wave, button])
        line.alignment = .center
        line.spacing = Theme.Spacing.m
        return line
    }

    private func styleLine() -> UIView {
        let label = UILabel()
        label.text = PowerBoard.Words.style
        label.font = Theme.Ramp.font(.panelDetail)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Theme.Color.secondaryLabel
        label.isAccessibilityElement = false
        var look = UIButton.Configuration.plain()
        look.indicator = .popup
        look.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 0)
        look.baseForegroundColor = Theme.Color.accent
        styleButton.configuration = look
        styleButton.showsMenuAsPrimaryAction = true
        styleButton.accessibilityLabel = "\(area.title), \(PowerBoard.Words.style)"
        styleButton.contentHorizontalAlignment = .trailing
        let line = UIStackView(arrangedSubviews: [label, styleButton])
        line.alignment = .center
        line.distribution = .equalSpacing
        return line
    }

    private func styleMenu(_ worn: PowerStyle.ID?) -> UIMenu {
        let choices: [(String, PowerStyle.ID?)] = [(PowerBoard.Words.everywhere, nil)] + styles.map { ($0.name, $0.id) }
        return UIMenu(
            options: .singleSelection,
            children: choices.map { name, id in
                UIAction(title: name, state: worn == id ? .on : .off) { [weak self] _ in
                    Theme.Haptics.selection()
                    self?.onStyle?(id)
                }
            })
    }
}

/// How strongly an area shows, with a mark where its style was drawn and a click as the thumb finds it.
@MainActor
final class PowerSlider: UISlider {
    private let area: PowerArea
    private let mark = UIView()
    private var rests = false
    var onMove: ((Double, Bool) -> Void)?
    var onLetGo: (() -> Void)?

    init(_ area: PowerArea) {
        self.area = area
        super.init(frame: .zero)
        minimumValue = Float(area.range.lowerBound)
        maximumValue = Float(area.range.upperBound)
        minimumTrackTintColor = Theme.Color.accent
        accessibilityLabel = "\(area.title), \(area == .sound ? PowerBoard.Words.volume : PowerBoard.Words.strength)"
        mark.backgroundColor = Theme.Color.tertiaryLabel
        mark.isUserInteractionEnabled = false
        mark.layer.cornerRadius = 1
        insertSubview(mark, at: 0)
        addAction(UIAction { [weak self] _ in self?.moved() }, for: .valueChanged)
        addAction(UIAction { [weak self] _ in self?.onLetGo?() }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Stands the thumb at `strength`, unless a finger is on it.
    func stand(at strength: Double) {
        accessibilityValue = PowerBoard.share(strength)
        guard !isTracking, abs(Double(value) - strength) > 0.001 else { return }
        setValue(Float(strength), animated: window != nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let track = trackRect(forBounds: bounds)
        let thumb = thumbRect(forBounds: bounds, trackRect: track, value: Float(PowerSetting.shipped(area).strength))
        mark.frame = CGRect(x: thumb.midX - 1, y: track.maxY + 6, width: 2, height: 6)
    }

    override func accessibilityIncrement() { step(PowerArea.step) }
    override func accessibilityDecrement() { step(-PowerArea.step) }

    private func step(_ by: Double) {
        value = Float(((Double(value) + by) * 10).rounded() / 10)
        moved()
    }

    private func moved() {
        let raw = Double(value), strength = PowerBoard.settled(raw, in: area)
        let isResting = strength != raw || strength == PowerSetting.shipped(area).strength
        if isResting, !rests, isTracking { Theme.Haptics.notch() }
        rests = isResting
        if strength != raw { value = Float(strength) }
        onMove?((strength * 100).rounded() / 100, isTracking)
    }
}

/// A style to dress everything in, worn by the face beside its name at the level on the stage.
@MainActor
final class PowerStyleRow: UIControl {
    let style: PowerStyle
    private let face: AgentFaceView
    private let tick = UIImageView(image: UIImage(systemName: "checkmark"))
    private let chosen: () -> Void

    init(_ style: PowerStyle, chosen: @escaping () -> Void) {
        self.style = style
        self.chosen = chosen
        face = AgentFaceView(size: .row, power: PowerBoard.dressed(in: style))
        super.init(frame: .zero)
        let name = UILabel(), detail = UILabel()
        name.text = style.name
        name.font = Theme.Ramp.font(.panelLabel)
        name.textColor = Theme.Color.label
        detail.text = style.detail
        detail.font = Theme.Ramp.font(.panelDetail)
        detail.textColor = Theme.Color.secondaryLabel
        for label in [name, detail] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }
        let words = UIStackView(arrangedSubviews: [name, detail])
        words.axis = .vertical
        words.spacing = 2
        tick.tintColor = Theme.Color.accent
        tick.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
        tick.setContentHuggingPriority(.required, for: .horizontal)
        tick.setContentCompressionResistancePriority(.required, for: .horizontal)
        let line = UIStackView(arrangedSubviews: [face, words, tick])
        line.alignment = .center
        line.spacing = Theme.Spacing.m
        line.isUserInteractionEnabled = false
        line.isLayoutMarginsRelativeArrangement = true
        line.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 4, bottom: 2, trailing: 0)
        fill(with: line)
        isAccessibilityElement = true
        accessibilityLabel = "\(style.name). \(style.detail)"
        addAction(
            UIAction { [weak self] _ in
                Theme.Haptics.selection()
                self?.chosen()
            }, for: .primaryActionTriggered)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func wear(_ tier: PowerTier) {
        face.show(PowerBoard.crest(tier), icon: PowerBoard.working, seed: "power-style")
    }

    func stand(isWorn: Bool, isOn: Bool) {
        tick.isHidden = !isWorn
        isEnabled = isOn
        alpha = isOn ? 1 : 0.45
        accessibilityTraits = isWorn ? [.button, .selected] : .button
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : isEnabled ? 1 : 0.45 }
    }
}

extension UIView {
    /// Lays `content` over the whole of the view.
    fileprivate func fill(with content: UIView) {
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }
}
