import TailscodeCore
import UIKit

/// Where the transformation sounds are chosen. A sound cannot be judged by reading about it, so
/// this screen is built to be heard: each form plays on the agent's own face with its sound and the
/// hand's beats together, exactly as it lands in a chat, its waveform lighting under the playhead,
/// and the volume is judged on the blow itself the moment the slider is let go.
@MainActor
final class SoundsViewController: UIViewController {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let face = AgentFaceView(size: .stage(132))
    private let formName = UILabel()
    private let wave = AuraWaveView()
    private let enabledSwitch = UISwitch()
    private let slider = UISlider()
    private let raid = RaidSoundRows()
    private var volumeCard = UIView()
    private var rows: [(form: AuraForm, glyph: UIImageView, button: UIControl)] = []
    private var chosen: AuraForm = .gold
    private var settle: DispatchWorkItem?
    private var volumeSettle: DispatchWorkItem?

    private static let forms: [AuraForm] = [.gold, .charged, .towering, .crimson, .azure]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = AuraSoundWords.title
        view.backgroundColor = Theme.Color.groupedBackground
        build()
        sync()
        AuraSpeaker.warm(priority: .userInitiated)
        wear(chosen, climbing: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if DEBUG
            auditionFromLaunch()
        #endif
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        AuraSpeaker.shared.stop()
    }

    private func build() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.l
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Theme.Spacing.l),
            stack.bottomAnchor.constraint(
                equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.xxl),
            stack.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
            stack.trailingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.l),
        ])
        stack.addArrangedSubview(heroCard())
        stack.addArrangedSubview(switchCard())
        volumeCard = self.volumeCardView()
        stack.addArrangedSubview(volumeCard)
        stack.addArrangedSubview(sectionLabel(AuraSoundWords.forms))
        stack.addArrangedSubview(formsCard())
        stack.addArrangedSubview(footnote())
        stack.addArrangedSubview(sectionLabel(RaidSoundWords.title))
        stack.addArrangedSubview(card(raid))
    }

    private func heroCard() -> UIView {
        face.translatesAutoresizingMaskIntoConstraints = false
        face.isAccessibilityElement = false
        face.transforms = true
        let stage = UIView()
        stage.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(face)
        NSLayoutConstraint.activate([
            stage.heightAnchor.constraint(equalToConstant: 132 + 2 * Theme.Spacing.l),
            face.widthAnchor.constraint(equalToConstant: 132),
            face.heightAnchor.constraint(equalToConstant: 132),
            face.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            face.centerYAnchor.constraint(equalTo: stage.centerYAnchor),
        ])
        formName.font = Theme.Ramp.font(.formName)
        formName.adjustsFontForContentSizeCategory = true
        formName.textAlignment = .center
        let hint = UILabel()
        hint.text = AuraSoundWords.hint
        hint.font = Theme.Ramp.font(.panelFootnote)
        hint.adjustsFontForContentSizeCategory = true
        hint.textColor = Theme.Color.secondaryLabel
        hint.textAlignment = .center
        hint.numberOfLines = 0
        let column = UIStackView(arrangedSubviews: [stage, formName, wave, hint])
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        column.setCustomSpacing(Theme.Spacing.m, after: formName)
        let tap = UITapGestureRecognizer(target: self, action: #selector(replay))
        stage.addGestureRecognizer(tap)
        return card(column)
    }

    private func switchCard() -> UIView {
        let title = UILabel()
        title.text = AuraSoundWords.switchTitle
        title.font = Theme.Ramp.font(.cardTitle)
        title.adjustsFontForContentSizeCategory = true
        let subtitle = UILabel()
        subtitle.text = AuraSoundWords.switchDetail
        subtitle.font = Theme.Ramp.font(.panelDetail)
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.textColor = Theme.Color.secondaryLabel
        subtitle.numberOfLines = 0
        let text = UIStackView(arrangedSubviews: [title, subtitle])
        text.axis = .vertical
        text.spacing = 2
        enabledSwitch.accessibilityLabel = AuraSoundWords.switchTitle
        enabledSwitch.addAction(UIAction { [weak self] _ in self?.toggle() }, for: .valueChanged)
        enabledSwitch.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [text, enabledSwitch])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Spacing.m
        return card(row)
    }

    private func volumeCardView() -> UIView {
        let label = UILabel()
        label.text = AuraSoundWords.volume
        label.font = Theme.Ramp.font(.panelLabel)
        label.adjustsFontForContentSizeCategory = true
        slider.minimumValueImage = UIImage(systemName: "speaker.fill")
        slider.maximumValueImage = UIImage(systemName: "speaker.wave.3.fill")
        slider.tintColor = Theme.Color.accent
        slider.accessibilityLabel = AuraSoundWords.volume
        slider.addAction(UIAction { [weak self] _ in self?.volumeMoved() }, for: .valueChanged)
        slider.addAction(
            UIAction { [weak self] _ in self?.volumeChosen() }, for: [.touchUpInside, .touchUpOutside])
        let column = UIStackView(arrangedSubviews: [label, slider])
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        return card(column)
    }

    private func formsCard() -> UIView {
        let column = UIStackView()
        column.axis = .vertical
        column.spacing = 0
        for (index, form) in Self.forms.enumerated() {
            if index > 0 { column.addArrangedSubview(divider()) }
            column.addArrangedSubview(formRow(form))
        }
        return card(column)
    }

    private func formRow(_ form: AuraForm) -> UIView {
        let colors = form.callout(dark: traitCollection.userInterfaceStyle == .dark)
        let dot = UIView()
        dot.backgroundColor = ComposerAura.ui(colors.glow)
        dot.layer.cornerRadius = 6
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.widthAnchor.constraint(equalToConstant: 12).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 12).isActive = true
        let title = UILabel()
        title.text = form.title
        title.font = Theme.Ramp.font(.panelLabel)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        let detail = UILabel()
        detail.text = AuraSoundWords.character(form)
        detail.font = Theme.Ramp.font(.panelFootnote)
        detail.adjustsFontForContentSizeCategory = true
        detail.textColor = Theme.Color.secondaryLabel
        detail.numberOfLines = 0
        let text = UIStackView(arrangedSubviews: [title, detail])
        text.axis = .vertical
        text.spacing = 1
        let glyph = UIImageView(image: UIImage(systemName: "play.circle.fill"))
        glyph.tintColor = ComposerAura.ui(colors.glow)
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 24, weight: .regular)
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [dot, text, glyph])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Spacing.m
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: Theme.Spacing.m, leading: 0, bottom: Theme.Spacing.m, trailing: 0)
        let button = UIControl()
        button.addSubview(row)
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: button.topAnchor),
            row.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: button.trailingAnchor),
        ])
        button.isAccessibilityElement = true
        button.accessibilityTraits = [.button, .startsMediaSession]
        button.accessibilityLabel = form.title
        button.accessibilityHint = AuraSoundWords.character(form)
        button.addAction(UIAction { [weak self] _ in self?.audition(form) }, for: .touchUpInside)
        rows.append((form, glyph, button))
        return button
    }

    private func footnote() -> UIView {
        let label = UILabel()
        label.font = Theme.Ramp.font(.panelFootnote)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Theme.Color.secondaryLabel
        label.numberOfLines = 0
        label.textAlignment = .center
        label.text = AuraSoundWords.footnote + " " + AuraSoundWords.ringSwitch
        return label
    }

    private func sectionLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(.panelDetail)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Theme.Color.secondaryLabel
        return label
    }

    private func divider() -> UIView {
        let line = UIView()
        line.backgroundColor = Theme.Color.separator
        line.translatesAutoresizingMaskIntoConstraints = false
        line.heightAnchor.constraint(equalToConstant: 1 / max(1, traitCollection.displayScale)).isActive = true
        return line
    }

    /// The screen's one surface idiom, the same glass the Haptics screen's cards are cut from.
    private func card(_ content: UIView) -> UIView {
        let glass = Theme.Glass.view()
        glass.layer.cornerRadius = Theme.Radius.card
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        glass.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(glass)
        container.addSubview(content)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: container.topAnchor),
            glass.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: Theme.Spacing.l),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -Theme.Spacing.l),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Theme.Spacing.l),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Theme.Spacing.l),
        ])
        return container
    }

    #if DEBUG
        /// `TAILSCODE_SOUNDS_AUDITION=<form number>` plays that form a second after the screen
        /// shows, so a device test can hear it without a hand on the glass.
        private func auditionFromLaunch() {
            guard let raw = ProcessInfo.processInfo.environment["TAILSCODE_SOUNDS_AUDITION"],
                let number = Int(raw), let form = AuraForm(rawValue: number), form != .plain
            else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.audition(form) }
        }
    #endif

    @objc private func replay() { audition(chosen) }

    /// Plays `form` as a chat would: the face climbing into it from plain, the hand's beats and the
    /// sound together, the waveform lighting under the playhead.
    private func audition(_ form: AuraForm, from start: Double = 0) {
        guard let move = AuraTransformation.of(form) else { return }
        chosen = form
        wear(form, climbing: start == 0)
        AuraSpeaker.shared.audition(form, from: start, volume: Double(slider.value))
        if start == 0 { HapticEngine.shared.play(move) }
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

    /// Dresses the hero in `form`: its name in the form's ink, its waveform, and the face wearing
    /// it, climbing into it from plain when it is being played.
    private func wear(_ form: AuraForm, climbing: Bool) {
        let colors = form.callout(dark: traitCollection.userInterfaceStyle == .dark)
        formName.text = form.title
        formName.textColor = ComposerAura.ui(colors.ink)
        formName.layer.shadowColor = ComposerAura.ui(colors.glow).cgColor
        formName.layer.shadowRadius = 8
        formName.layer.shadowOpacity = 0.8
        formName.layer.shadowOffset = .zero
        wave.show(AuraSoundBank.shared.ready(form), color: ComposerAura.ui(colors.glow))
        if AuraSoundBank.shared.ready(form) == nil {
            Task { [weak self] in
                let clip = await Task.detached(priority: .userInitiated) { AuraSoundBank.shared.clip(form) }.value
                guard let self, self.chosen == form else { return }
                self.wave.show(clip, color: ComposerAura.ui(colors.glow))
            }
        }
        if climbing { face.show(Self.crest(.plain), icon: nil, seed: "sounds") }
        face.show(Self.crest(form), icon: nil, seed: "sounds")
    }

    private static func crest(_ form: AuraForm) -> AgentCrest {
        AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, form: form)
    }

    private func mark(playing form: AuraForm?) {
        for row in rows {
            let on = row.form == form
            row.button.accessibilityValue = on ? AuraSoundWords.playing : nil
            row.glyph.image = UIImage(systemName: on ? "speaker.wave.2.circle.fill" : "play.circle.fill")
            if on {
                row.glyph.addSymbolEffect(.variableColor.iterative, options: .repeating)
            } else {
                row.glyph.removeAllSymbolEffects()
            }
        }
    }

    private func toggle() {
        var setting = AppPreferences.auraSound
        setting.enabled = enabledSwitch.isOn
        AppPreferences.auraSound = setting
        sync()
        if setting.enabled {
            audition(chosen)
        } else {
            AuraSpeaker.shared.stop()
            mark(playing: nil)
            wave.rest()
        }
    }

    private func volumeMoved() {
        var setting = AppPreferences.auraSound
        setting.volume = Double(slider.value)
        AppPreferences.auraSound = setting
        if !slider.isTracking { hearSettledVolume() }
    }

    /// A step that came without a finger on the slider, from VoiceOver's swipe or a keyboard, is
    /// heard once the steps stop, as a let-go slider is.
    private func hearSettledVolume() {
        volumeSettle?.cancel()
        let hear = DispatchWorkItem { [weak self] in self?.volumeChosen() }
        volumeSettle = hear
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: hear)
    }

    /// The slider let go: the blow is heard at the new loudness, from a beat before it lands.
    private func volumeChosen() {
        volumeSettle?.cancel()
        var setting = AppPreferences.auraSound
        setting.volume = Double(slider.value)
        AppPreferences.auraSound = setting
        guard let clip = AuraSoundBank.shared.ready(chosen) else { return audition(chosen) }
        audition(chosen, from: clip.blowStart)
    }

    private func sync() {
        let setting = AppPreferences.auraSound
        enabledSwitch.isOn = setting.enabled
        slider.value = Float(setting.volume)
        volumeCard.alpha = setting.enabled ? 1 : 0.55
    }
}
