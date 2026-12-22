import AppKit
import ObjectiveC
import TailscodeCore

/// The Sounds page of Settings, built to be heard as on the phone: the agent's face plays each form
/// with its sound and its waveform lighting under the playhead, the switch that lets a chat be
/// heard plays the form the moment it is turned on, and the volume is judged on the blow itself the
/// moment the slider is let go.
@MainActor
final class SoundsPane: NSObject {
    private static var key: UInt8 = 0
    private static let forms: [AuraForm] = [.gold, .charged, .towering, .crimson, .azure]

    private let face = AgentFaceView(size: .stage(112))
    private let formName = NSTextField(labelWithString: "")
    private let wave = MacAuraWaveView()
    private let enabled = NSSwitch()
    private let slider = NSSlider(value: 0.7, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let raid = RaidSoundRows()
    private var buttons: [(form: AuraForm, button: NSButton)] = []
    private var chosen: AuraForm = .gold
    private var settle: DispatchWorkItem?
    private var volumeSettle: DispatchWorkItem?

    /// Fills `column` with the page and ties this pane's life to it.
    static func fill(_ column: NSStackView) {
        let pane = SoundsPane()
        objc_setAssociatedObject(column, &key, pane, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        pane.build(into: column)
        MacAuraSpeaker.warm(priority: .userInitiated)
        pane.wear(.gold, climbing: false)
    }

    private func build(into column: NSStackView) {
        let wide = { (view: NSView) in
            column.addArrangedSubview(view)
            view.identifier = SettingsColumnsView.stretchID
        }
        column.addArrangedSubview(MacDialogs.sectionHeader(AuraSoundWords.title))
        wide(stage())
        column.setCustomSpacing(18, after: column.arrangedSubviews.last ?? column)
        wide(switchRow())
        wide(volumeRow())
        column.setCustomSpacing(18, after: column.arrangedSubviews.last ?? column)
        column.addArrangedSubview(MacDialogs.sectionHeader(AuraSoundWords.forms))
        for form in Self.forms { wide(formRow(form)) }
        column.setCustomSpacing(14, after: column.arrangedSubviews.last ?? column)
        wide(MacDialogs.detailLabel(AuraSoundWords.footnote, wraps: true))
        column.setCustomSpacing(18, after: column.arrangedSubviews.last ?? column)
        column.addArrangedSubview(MacDialogs.sectionHeader(RaidSoundWords.title))
        for row in raid.rows() { wide(row) }
    }

    private func stage() -> NSView {
        face.translatesAutoresizingMaskIntoConstraints = false
        face.setAccessibilityElement(false)
        face.transforms = true
        formName.font = MacTheme.Ramp.font(.formName)
        formName.alignment = .center
        let hint = MacDialogs.detailLabel(AuraSoundWords.hint, wraps: true)
        hint.alignment = .center
        wave.translatesAutoresizingMaskIntoConstraints = false
        let column = NSStackView(views: [face, formName, wave, hint])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = MacTheme.Spacing.s
        NSLayoutConstraint.activate([
            face.widthAnchor.constraint(equalToConstant: 112),
            face.heightAnchor.constraint(equalToConstant: 112),
            wave.heightAnchor.constraint(equalToConstant: 48),
            wave.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
        column.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(replay)))
        return column
    }

    private func switchRow() -> NSView {
        let title = NSTextField(labelWithString: AuraSoundWords.switchTitle)
        title.font = MacTheme.Ramp.font(.panelLabel)
        let detail = MacDialogs.detailLabel(AuraSoundWords.switchDetail, wraps: true)
        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        enabled.state = MacAuraSpeaker.setting.enabled ? .on : .off
        enabled.target = self
        enabled.action = #selector(toggled)
        enabled.setAccessibilityLabel(AuraSoundWords.switchTitle)
        let row = NSStackView(views: [text, enabled])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        return row
    }

    private func volumeRow() -> NSView {
        let label = NSTextField(labelWithString: AuraSoundWords.volume)
        label.font = MacTheme.Ramp.font(.panelLabel)
        let quiet = NSImageView(image: NSImage(systemSymbolName: "speaker.fill", accessibilityDescription: nil) ?? NSImage())
        let loud = NSImageView(
            image: NSImage(systemSymbolName: "speaker.wave.3.fill", accessibilityDescription: nil) ?? NSImage())
        for glyph in [quiet, loud] { glyph.contentTintColor = .secondaryLabelColor }
        slider.doubleValue = MacAuraSpeaker.setting.volume
        slider.target = self
        slider.action = #selector(volumeMoved)
        slider.isContinuous = true
        slider.setAccessibilityLabel(AuraSoundWords.volume)
        let line = NSStackView(views: [quiet, slider, loud])
        line.orientation = .horizontal
        line.spacing = MacTheme.Spacing.s
        let column = NSStackView(views: [label, line])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        line.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }

    private func formRow(_ form: AuraForm) -> NSView {
        let glow = ComposerAura.color(form.callout(dark: true).glow)
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.backgroundColor = glow.cgColor
        dot.layer?.cornerRadius = 5
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 10), dot.heightAnchor.constraint(equalToConstant: 10),
        ])
        let title = NSTextField(labelWithString: form.title ?? "")
        title.font = MacTheme.Ramp.font(.panelLabel)
        let detail = MacDialogs.detailLabel(AuraSoundWords.character(form), wraps: true)
        let text = NSStackView(views: [title, detail])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        let play = NSButton(
            image: NSImage(systemSymbolName: "play.circle.fill", accessibilityDescription: form.title) ?? NSImage(),
            target: self, action: #selector(playPressed(_:)))
        play.isBordered = false
        play.contentTintColor = glow
        play.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 20, weight: .regular)
        play.tag = form.rawValue
        play.setAccessibilityLabel(form.title)
        play.setAccessibilityHelp(AuraSoundWords.character(form))
        buttons.append((form, play))
        let row = NSStackView(views: [dot, text, play])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        row.spacing = MacTheme.Spacing.s
        return row
    }

    @objc private func replay() { audition(chosen) }

    @objc private func playPressed(_ sender: NSButton) {
        guard let form = AuraForm(rawValue: sender.tag) else { return }
        audition(form)
    }

    @objc private func toggled() {
        var setting = MacAuraSpeaker.setting
        setting.enabled = enabled.state == .on
        MacAuraSpeaker.setting = setting
        if setting.enabled {
            audition(chosen)
        } else {
            MacAuraSpeaker.shared.stop()
            mark(playing: nil)
            wave.rest()
        }
    }

    /// The slider moves the stored loudness as it goes, and once let go the blow is heard at it.
    @objc private func volumeMoved() {
        var setting = MacAuraSpeaker.setting
        setting.volume = slider.doubleValue
        MacAuraSpeaker.setting = setting
        volumeSettle?.cancel()
        switch NSApp.currentEvent?.type {
        case .leftMouseUp: hearVolume()
        case .leftMouseDown, .leftMouseDragged: return
        default: hearVolumeOnceSettled()
        }
    }

    /// A step from the keyboard or VoiceOver is heard once the steps stop, as a let-go slider is.
    private func hearVolumeOnceSettled() {
        let hear = DispatchWorkItem { [weak self] in self?.hearVolume() }
        volumeSettle = hear
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: hear)
    }

    private func hearVolume() {
        guard let clip = AuraSoundBank.shared.ready(chosen) else { return audition(chosen) }
        audition(chosen, from: clip.blowStart)
    }

    /// Plays `form` as a chat would: the face climbing into it from plain, the trackpad's knock and
    /// the sound together, the waveform lighting under the playhead.
    private func audition(_ form: AuraForm, from start: Double = 0) {
        guard let move = AuraTransformation.of(form) else { return }
        chosen = form
        wear(form, climbing: start == 0)
        MacAuraSpeaker.shared.audition(form, from: start, volume: slider.doubleValue)
        if start == 0 { MacHaptics.shared.play(move) }
        wave.sweep(from: start)
        mark(playing: form)
        settle?.cancel()
        let done = DispatchWorkItem { [weak self] in
            self?.mark(playing: nil)
            self?.wave.rest()
        }
        settle = done
        let length = AuraSoundBank.shared.ready(form)?.duration ?? move.duration + AuraSound.tail
        DispatchQueue.main.asyncAfter(deadline: .now() + length - start, execute: done)
    }

    private func wear(_ form: AuraForm, climbing: Bool) {
        let dark = face.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let colors = form.callout(dark: dark)
        formName.stringValue = form.title ?? ""
        formName.textColor = ComposerAura.color(colors.ink)
        let shadow = NSShadow()
        shadow.shadowColor = ComposerAura.color(colors.glow)
        shadow.shadowBlurRadius = 8
        formName.shadow = shadow
        let glow = ComposerAura.color(colors.glow)
        if let clip = AuraSoundBank.shared.ready(form) {
            wave.show(clip, color: glow)
        } else {
            wave.show(nil, color: glow)
            Task { [weak self] in
                let clip = await Task.detached(priority: .userInitiated) { AuraSoundBank.shared.clip(form) }.value
                guard let self, self.chosen == form else { return }
                self.wave.show(clip, color: glow)
            }
        }
        if climbing { face.show(Self.crest(.plain), icon: nil, seed: "sounds") }
        face.show(Self.crest(form), icon: nil, seed: "sounds")
    }

    private static func crest(_ form: AuraForm) -> AgentCrest {
        AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, form: form)
    }

    private func mark(playing form: AuraForm?) {
        for entry in buttons {
            let on = entry.form == form
            entry.button.setAccessibilityValue(on ? AuraSoundWords.playing : nil)
            entry.button.contentTintColor = on ? .controlAccentColor : ComposerAura.color(entry.form.callout(dark: true).glow)
            entry.button.image = NSImage(
                systemSymbolName: on ? "speaker.wave.2.circle.fill" : "play.circle.fill",
                accessibilityDescription: entry.form.title)
        }
    }
}
