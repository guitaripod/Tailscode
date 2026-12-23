import AppKit
import TailscodeCore

/// What a row of the Power page says and the switch it ends in.
@MainActor
final class PowerSwitchRow: NSStackView {
    private let toggle = NSSwitch()
    var onSwitch: ((Bool) -> Void)?

    init(title: String, detail: String) {
        super.init(frame: .zero)
        let name = NSTextField(labelWithString: title)
        name.font = MacTheme.Ramp.font(.panelLabel)
        let about = MacDialogs.detailLabel(detail, wraps: true)
        let words = NSStackView(views: [name, about])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        words.setContentHuggingPriority(.init(1), for: .horizontal)
        about.widthAnchor.constraint(equalTo: words.widthAnchor).isActive = true
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(turned)
        toggle.setAccessibilityLabel(title)
        toggle.setAccessibilityHelp(detail)
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        setViews([words, toggle], in: .leading)
        orientation = .horizontal
        alignment = .centerY
        distribution = .fill
        spacing = MacTheme.Spacing.m
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func stand(isOn: Bool, isEnabled: Bool = true) {
        toggle.state = isOn ? .on : .off
        toggle.isEnabled = isEnabled
    }

    @objc private func turned() { onSwitch?(toggle.state == .on) }
}

/// One area on the Power page: what it is and its switch, and while it is on, how strongly it shows
/// and the style it wears where there are several. The sound's own row draws the level's sound and
/// plays it.
@MainActor
final class PowerAreaRow: NSStackView {
    private let area: PowerArea
    private let styles: [PowerStyle]
    private let head: PowerSwitchRow
    private let slider: PowerSlider
    private let share = NSTextField(labelWithString: "")
    private let more = NSStackView()
    private let wave = PowerWaveView()
    private let character = MacDialogs.detailLabel("", wraps: true)
    private let hearButton = NSButton(title: PowerBoard.Words.hear, target: nil, action: nil)
    private let stylePicker = NSPopUpButton()
    private var shown: PowerSoundCue?

    var onSwitch: ((Bool) -> Void)?
    /// Told of every strength the slider passes, and whether the pointer still holds it.
    var onStrength: ((Double, Bool) -> Void)?
    var onStyle: ((PowerStyle.ID?) -> Void)?
    var onHear: (() -> Void)?

    init(_ area: PowerArea, styles: [PowerStyle]) {
        self.area = area
        self.styles = styles
        head = PowerSwitchRow(title: area.title, detail: area.detail)
        slider = PowerSlider(area)
        super.init(frame: .zero)
        head.onSwitch = { [weak self] on in self?.onSwitch?(on) }
        for stack in [self, more] {
            stack.orientation = .vertical
            stack.alignment = .leading
        }
        spacing = 6
        more.spacing = 6
        if area.isGraded || !styles.isEmpty { hold(controls()) }
        if area == .sound {
            hold(soundLine())
            hold(character)
            hold(MacDialogs.detailLabel(PowerBoard.Words.soundNote, wraps: true))
        }
        addArrangedSubview(head)
        head.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        guard !more.arrangedSubviews.isEmpty else { return }
        addArrangedSubview(more)
        more.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Stands the controls where `row` says while power as a whole `isOn`, the sound at `tier`'s.
    func stand(_ row: PowerBoard.Row, isOn: Bool, tier: PowerTier) {
        head.stand(isOn: row.isOn, isEnabled: isOn)
        alphaValue = isOn ? 1 : 0.5
        for control in [slider, hearButton, stylePicker] as [NSControl] { control.isEnabled = isOn }
        if let strength = row.strength {
            slider.stand(at: strength)
            share.stringValue = row.share
        }
        stylePicker.selectItem(at: row.style.flatMap { own in styles.firstIndex { $0.id == own } }.map { $0 + 1 } ?? 0)
        if area == .sound, row.isOn { hear(tier) }
        if more.isHidden == row.isOn { more.isHidden = !row.isOn }
    }

    /// Follows a sound that has just begun `start` seconds in.
    func follow(from start: Double) {
        guard let shown, PowerSoundBank.shared.ready(shown) != nil else { return }
        wave.sweep(from: start)
    }

    /// Whether what stands under the switch is out, for the harness.
    var isOpen: Bool { !more.isHidden }

    /// Turns the switch or slides the strength as a hand would, for the harness.
    func flip(_ on: Bool) { onSwitch?(on) }
    func slide(_ strength: Double) { onStrength?(PowerBoard.settled(strength, in: area), false) }

    private func hold(_ line: NSView) {
        more.addArrangedSubview(line)
        line.widthAnchor.constraint(equalTo: more.widthAnchor).isActive = true
    }

    /// Draws `tier`'s sound, made off the main thread when it is wanted for the first time.
    private func hear(_ tier: PowerTier) {
        let cue = Power.current.sounded(tier)
        character.stringValue = Power.current.wear(.sound).style.sound(tier)
        guard shown.map({ !$0.isSameClip(as: cue) }) ?? true else { return }
        shown = cue
        let color = ComposerAura.color(Power.current.wear(.send).style.tint(tier, dark: effectiveAppearance.isDark))
        wave.show(PowerSoundBank.shared.ready(cue), color: color)
        guard PowerSoundBank.shared.ready(cue) == nil else { return }
        Task { [weak self] in
            let clip = await Task.detached(priority: .userInitiated) { PowerSoundBank.shared.clip(cue) }.value
            guard let self, self.shown?.isSameClip(as: cue) == true else { return }
            self.wave.show(clip, color: color)
        }
    }

    /// The strength and the style on one line, as wide as the row.
    private func controls() -> NSView {
        let line = NSStackView()
        line.spacing = MacTheme.Spacing.m
        if area.isGraded {
            slider.onMove = { [weak self] strength, isHeld in self?.onStrength?(strength, isHeld) }
            share.font = .monospacedDigitSystemFont(ofSize: MacTheme.Ramp.font(.panelFootnote).pointSize, weight: .medium)
            share.textColor = MacTheme.Color.secondaryLabel
            share.alignment = .right
            share.setAccessibilityElement(false)
            share.widthAnchor.constraint(greaterThanOrEqualToConstant: 42).isActive = true
            slider.setContentHuggingPriority(.init(1), for: .horizontal)
            line.addArrangedSubview(slider)
            line.addArrangedSubview(share)
        }
        guard !styles.isEmpty else { return line }
        stylePicker.addItems(withTitles: [PowerBoard.Words.everywhere] + styles.map(\.name))
        stylePicker.controlSize = .small
        stylePicker.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
        stylePicker.target = self
        stylePicker.action = #selector(styled)
        stylePicker.setAccessibilityLabel("\(area.title), \(PowerBoard.Words.style)")
        stylePicker.setContentHuggingPriority(.required, for: .horizontal)
        if !area.isGraded {
            let filler = NSView()
            filler.setContentHuggingPriority(.init(1), for: .horizontal)
            line.addArrangedSubview(filler)
        }
        line.addArrangedSubview(stylePicker)
        return line
    }

    private func soundLine() -> NSView {
        hearButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
        hearButton.imagePosition = .imageLeading
        hearButton.controlSize = .small
        hearButton.bezelStyle = .rounded
        hearButton.target = self
        hearButton.action = #selector(hearPressed)
        hearButton.setContentHuggingPriority(.required, for: .horizontal)
        wave.setContentHuggingPriority(.init(1), for: .horizontal)
        let line = NSStackView(views: [wave, hearButton])
        line.spacing = MacTheme.Spacing.m
        return line
    }

    @objc private func styled() {
        let index = stylePicker.indexOfSelectedItem - 1
        onStyle?(styles.indices.contains(index) ? styles[index].id : nil)
    }

    @objc private func hearPressed() { onHear?() }
}

/// How strongly an area shows, with a mark where its style was drawn, which the knob clicks to.
@MainActor
final class PowerSlider: NSSlider {
    private let area: PowerArea
    private let mark = PowerPlate(MacTheme.Color.tertiaryLabel, radius: 1)
    private var rests = false
    /// Told of every strength the knob passes, and whether the pointer still holds it.
    var onMove: ((Double, Bool) -> Void)?

    init(_ area: PowerArea) {
        self.area = area
        super.init(frame: .zero)
        minValue = area.range.lowerBound
        maxValue = area.range.upperBound
        isContinuous = true
        controlSize = .small
        target = self
        action = #selector(moved)
        altIncrementValue = PowerArea.step
        setAccessibilityLabel("\(area.title), \(area == .sound ? PowerBoard.Words.volume : PowerBoard.Words.strength)")
        mark.translatesAutoresizingMaskIntoConstraints = true
        addSubview(mark)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func stand(at strength: Double) {
        setAccessibilityValueDescription(PowerBoard.share(strength))
        guard abs(doubleValue - strength) > 0.001 else { return }
        doubleValue = strength
    }

    override func layout() {
        super.layout()
        let knob = (cell as? NSSliderCell)?.knobRect(flipped: isFlipped).width ?? 16
        let drawn = (PowerSetting.shipped(area).strength - minValue) / (maxValue - minValue)
        let x = knob / 2 + CGFloat(drawn) * (bounds.width - knob)
        mark.frame = CGRect(x: x - 1, y: isFlipped ? bounds.height - 3 : -1, width: 2, height: 4)
    }

    @objc private func moved() {
        let raw = doubleValue, strength = PowerBoard.settled(raw, in: area)
        let isHeld = [.leftMouseDown, .leftMouseDragged].contains(NSApp.currentEvent?.type)
        let isResting = strength != raw || strength == PowerSetting.shipped(area).strength
        if isResting, !rests, isHeld { MacHaptics.shared.play(.notch) }
        rests = isResting
        if strength != raw { doubleValue = strength }
        onMove?((strength * 100).rounded() / 100, isHeld)
    }
}

/// A style to dress everything in, worn by the face beside its name at the level on the stage.
@MainActor
final class PowerStyleRow: NSStackView {
    let style: PowerStyle
    private let face: AgentFaceView
    private let radio: NSButton
    private let chosen: () -> Void

    init(_ style: PowerStyle, chosen: @escaping () -> Void) {
        self.style = style
        self.chosen = chosen
        face = AgentFaceView(size: .row, power: PowerBoard.dressed(in: style))
        radio = NSButton(radioButtonWithTitle: "", target: nil, action: nil)
        super.init(frame: .zero)
        radio.target = self
        radio.action = #selector(pressed)
        radio.setAccessibilityLabel(style.name)
        radio.setAccessibilityHelp(style.detail)
        let name = NSTextField(labelWithString: style.name)
        name.font = MacTheme.Ramp.font(.panelLabel)
        let detail = MacDialogs.detailLabel(style.detail, wraps: true)
        let words = NSStackView(views: [name, detail])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        words.setContentHuggingPriority(.init(1), for: .horizontal)
        setViews([radio, face, words], in: .leading)
        orientation = .horizontal
        alignment = .centerY
        distribution = .fill
        spacing = MacTheme.Spacing.m
        setCustomSpacing(MacTheme.Spacing.l, after: radio)
        edgeInsets = NSEdgeInsets(top: 12, left: 0, bottom: 2, right: 0)
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(pressed)))
        isKeyPart(.twin)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func wear(_ tier: PowerTier) {
        face.show(PowerBoard.crest(tier), icon: PowerBoard.working, seed: "power-style")
    }

    func stand(isWorn: Bool, isOn: Bool) {
        radio.state = isWorn ? .on : .off
        radio.isEnabled = isOn
        alphaValue = isOn ? 1 : 0.5
    }

    @objc private func pressed() {
        guard radio.isEnabled else { return }
        chosen()
    }
}
