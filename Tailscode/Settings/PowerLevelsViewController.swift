import TailscodeCore
import UIKit

/// The Power page: how an agent shows its effort, area by area, under a live stage that wears every
/// choice as it is made. What is on it and in what order is Core's (`PowerBoard`), the same page the
/// Mac and Linux show. The stage stays put while the controls scroll under it, beside them in a
/// window too short for both, and scrolls with them where there is room for neither.
@MainActor
final class PowerLevelsViewController: UIViewController {
    private let stage = PowerStageView()
    private let hair = UIView()
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let master = PowerSwitchRow(title: PowerBoard.Words.switchTitle, detail: PowerBoard.Words.switchDetail)
    private let presets = UISegmentedControl(items: PowerPreset.allCases.map(\.title))
    private let custom = UILabel()
    private var styles: [PowerStyleRow] = []
    private var rows: [PowerArea: PowerAreaRow] = [:]
    private let reset = UIButton(configuration: .plain())
    private var watch: PowerWatch?
    private var settle: DispatchWorkItem?
    private var arranged: Arrangement?
    private var placing: [NSLayoutConstraint] = []

    /// Where the stage stands: over the controls, beside them, or among them.
    private enum Arrangement { case over, beside, among }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = PowerBoard.Words.title
        explain(.look)
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.Color.groupedBackground
        build()
        read()
        stage.onPick = { [weak self] tier in self?.picked(tier) }
        watch = PowerWatch(icons: true) { [weak self] in self?.follow() }
        HapticEngine.shared.prepare()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if DEBUG
            tryFromLaunch()
        #endif
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        settle?.cancel()
        AuraSpeaker.shared.stop()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        arrange()
    }

    private var hasHaptics: Bool { HapticEngine.shared.supportsComposedHaptics }

    private func build() {
        for view in [stage, hair, scroll, stack] as [UIView] { view.translatesAutoresizingMaskIntoConstraints = false }
        hair.backgroundColor = Theme.Color.separator
        scroll.alwaysBounceVertical = true
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.xl
        view.addSubview(scroll)
        view.addSubview(hair)
        scroll.addSubview(stack)
        let board = PowerBoard.read(Power.current.setting, hasHaptics: hasHaptics, hasKeyboard: true)
        if UIAccessibility.isReduceMotionEnabled { stack.addArrangedSubview(Self.note(PowerBoard.Words.stillNote)) }
        stack.addArrangedSubview(topCard())
        if board.hasStyles {
            styles = board.styles.map { style in
                PowerStyleRow(style) { [weak self] in self?.change(playing: .send) { $0.wear(style.id) } }
            }
            styles.forEach { $0.wear(stage.tier) }
            stack.addArrangedSubview(section(PowerBoard.Words.style, styles))
        }
        for section in board.sections {
            let controls = section.rows.map { row in areaRow(row, board) }
            let note = section.rows.contains { $0.area == .sound }
                ? PowerBoard.Words.soundNote + " " + PowerBoard.Words.ringSwitch : nil
            stack.addArrangedSubview(self.section(section.title, controls, footer: note))
        }
        var plain = UIButton.Configuration.plain()
        plain.title = PowerBoard.Words.reset
        plain.baseForegroundColor = Theme.Color.accent
        reset.configuration = plain
        reset.addAction(
            UIAction { [weak self] _ in self?.change(playing: .send) { $0 = .standard } }, for: .primaryActionTriggered)
        stack.addArrangedSubview(reset)
    }

    /// The one switch over all of it, and how strongly at once.
    private func topCard() -> UIView {
        master.onSwitch = { [weak self] on in self?.change(playing: on ? .send : nil) { $0.isOn = on } }
        let label = UILabel()
        label.text = PowerBoard.Words.strength
        label.font = Theme.Ramp.font(.panelLabel)
        label.adjustsFontForContentSizeCategory = true
        custom.text = PowerBoard.Words.custom
        custom.font = Theme.Ramp.font(.panelDetail)
        custom.adjustsFontForContentSizeCategory = true
        custom.textColor = Theme.Color.secondaryLabel
        custom.textAlignment = .right
        presets.addAction(
            UIAction { [weak self] _ in
                guard let self, PowerPreset.allCases.indices.contains(self.presets.selectedSegmentIndex) else { return }
                let preset = PowerPreset.allCases[self.presets.selectedSegmentIndex]
                Theme.Haptics.selection()
                self.change(playing: .send) { $0 = preset.applied(to: $0) }
            }, for: .valueChanged)
        let head = UIStackView(arrangedSubviews: [label, custom])
        let column = UIStackView(arrangedSubviews: [head, presets])
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        return Self.card([master, column])
    }

    private func areaRow(_ row: PowerBoard.Row, _ board: PowerBoard) -> PowerAreaRow {
        let area = row.area
        let line = PowerAreaRow(area, styles: board.hasStyles ? board.styles : [])
        line.onSwitch = { [weak self] on in self?.change(playing: on ? area.trial : nil) { $0[area].isOn = on } }
        line.onStrength = { [weak self] strength, isHeld in
            self?.change(playing: area.trial, after: isHeld ? nil : 0.3) { $0[area].strength = strength }
        }
        line.onLetGo = { [weak self] in self?.playSoon(area.trial, after: 0) }
        line.onStyle = { [weak self] style in self?.change(playing: area.trial) { $0[area].style = style } }
        line.onHear = { [weak self] in self?.hear() }
        rows[area] = line
        return line
    }

    /// Changes the setting, shows it on the stage at once and plays what was turned: right away for a
    /// control that is pressed, once the steps stop for a slider moved without a finger, and not
    /// before it is let go for one under a finger, whose `delay` is nil.
    private func change(
        playing trial: PowerBoard.Trial?, after delay: Double? = 0, _ edit: (inout PowerSetting) -> Void
    ) {
        PowerStore.update(edit)
        read()
        stage.refresh()
        settle?.cancel()
        guard let delay else { return }
        playSoon(trial, after: delay)
    }

    private func playSoon(_ trial: PowerBoard.Trial?, after delay: Double) {
        settle?.cancel()
        guard let trial else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.view.window != nil else { return }
            self.play(trial)
        }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func play(_ trial: PowerBoard.Trial) {
        guard trial == .hear else { return stage.play(trial) }
        let cue = PowerSoundBank.shared.blow(Power.current.sounded(stage.tier))
        AuraSpeaker.shared.audition(cue)
        rows[.sound]?.follow(from: cue.start)
    }

    /// The whole sound with the whole show, asked for by its own button whatever the switch says.
    private func hear() {
        stage.send(heard: true)
        rows[.sound]?.follow(from: 0)
    }

    private func picked(_ tier: PowerTier) {
        styles.forEach { $0.wear(tier) }
        read()
    }

    /// Follows a change made somewhere else, in the levels or in the icon the agents here wear.
    private func follow() {
        stage.wear()
        styles.forEach { $0.wear(stage.tier) }
        read()
    }

    /// Stands every control where the setting stands, without any of them answering for it.
    private func read() {
        let setting = Power.current.setting
        let board = PowerBoard.read(setting, hasHaptics: hasHaptics, hasKeyboard: true)
        master.stand(isOn: board.isOn)
        presets.isEnabled = board.isOn
        presets.selectedSegmentIndex =
            board.preset.flatMap { PowerPreset.allCases.firstIndex(of: $0) } ?? UISegmentedControl.noSegment
        custom.isHidden = board.preset != nil || !board.isOn
        for style in styles { style.stand(isWorn: board.style == style.style.id, isOn: board.isOn) }
        for row in board.rows { rows[row.area]?.stand(row, isOn: board.isOn, tier: stage.tier) }
        reset.isEnabled = board.isChanged
    }

    /// Stands the stage where this window has room for it.
    private func arrange() {
        let size = view.safeAreaLayoutGuide.layoutFrame.size
        guard size.width > 0 else { return }
        let wanted: Arrangement = size.height >= 620 ? .over : size.width >= 620 ? .beside : .among
        stage.isShort = wanted == .beside && size.height < 400
        guard wanted != arranged else { return }
        arranged = wanted
        NSLayoutConstraint.deactivate(placing)
        stage.removeFromSuperview()
        let safe = view.safeAreaLayoutGuide, gap = Theme.Spacing.l
        if wanted == .among {
            stack.insertArrangedSubview(stage, at: 0)
        } else {
            view.addSubview(stage)
        }
        hair.isHidden = wanted != .over
        let column = scroll.contentLayoutGuide, frame = scroll.frameLayoutGuide
        placing = [
            stack.topAnchor.constraint(equalTo: column.topAnchor, constant: gap),
            stack.bottomAnchor.constraint(equalTo: column.bottomAnchor, constant: -Theme.Spacing.xxl),
            stack.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
            hair.heightAnchor.constraint(equalToConstant: 1 / max(1, traitCollection.displayScale)),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
        ] + Self.held(stack, in: frame, gap: gap)
        switch wanted {
        case .over:
            placing += [
                stage.topAnchor.constraint(equalTo: safe.topAnchor, constant: Theme.Spacing.s),
                stage.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
                hair.topAnchor.constraint(equalTo: stage.bottomAnchor, constant: Theme.Spacing.m),
                hair.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                hair.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                scroll.topAnchor.constraint(equalTo: hair.bottomAnchor),
                scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            ] + Self.held(stage, in: safe, gap: gap)
        case .beside:
            placing += [
                stage.topAnchor.constraint(equalTo: safe.topAnchor, constant: Theme.Spacing.s),
                stage.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: gap),
                stage.widthAnchor.constraint(equalTo: safe.widthAnchor, multiplier: 0.48, constant: -gap),
                hair.topAnchor.constraint(equalTo: view.topAnchor),
                hair.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                hair.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                scroll.topAnchor.constraint(equalTo: view.topAnchor),
                scroll.leadingAnchor.constraint(equalTo: stage.trailingAnchor),
            ]
        case .among:
            placing += [
                hair.topAnchor.constraint(equalTo: view.topAnchor),
                hair.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                hair.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                scroll.topAnchor.constraint(equalTo: view.topAnchor),
                scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            ]
        }
        NSLayoutConstraint.activate(placing)
    }

    /// As wide as `guide` leaves room for, up to a width a control still reads at.
    private static func held(_ view: UIView, in guide: UILayoutGuide, gap: CGFloat) -> [NSLayoutConstraint] {
        let fill = view.widthAnchor.constraint(equalTo: guide.widthAnchor, constant: -2 * gap)
        fill.priority = .required - 1
        return [
            fill, view.widthAnchor.constraint(lessThanOrEqualToConstant: 680),
            view.widthAnchor.constraint(lessThanOrEqualTo: guide.widthAnchor, constant: -2 * gap),
        ]
    }

    private func section(_ title: String, _ rows: [UIView], footer: String? = nil) -> UIView {
        let label = Self.note(title.uppercased())
        label.font = Theme.Ramp.font(.sectionLabel)
        label.accessibilityLabel = title
        label.accessibilityTraits = .header
        let column = UIStackView(arrangedSubviews: [label, Self.card(rows)] + (footer.map { [Self.note($0)] } ?? []))
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        return column
    }

    private static func note(_ words: String) -> UILabel {
        let label = UILabel()
        label.text = words
        label.font = Theme.Ramp.font(.panelFootnote)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Theme.Color.secondaryLabel
        label.numberOfLines = 0
        return label
    }

    /// Rows on one inset card, a hairline between each.
    private static func card(_ rows: [UIView]) -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.Color.groupedSurface
        card.layer.cornerRadius = 22
        card.layer.cornerCurve = .continuous
        let column = UIStackView()
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        for (index, row) in rows.enumerated() {
            if index > 0 {
                let rule = UIView()
                rule.backgroundColor = Theme.Color.separator
                rule.heightAnchor.constraint(equalToConstant: 1 / max(1, UITraitCollection.current.displayScale)).isActive = true
                column.addArrangedSubview(rule)
            }
            column.addArrangedSubview(row)
        }
        card.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            column.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
            column.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Theme.Spacing.l),
            column.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Theme.Spacing.l),
        ])
        return card
    }

    #if DEBUG
        /// `TAILSCODE_POWER_TRY=pick:max+send` does what a hand on the page would, a step a second
        /// after the page shows, so a picture of it needs no hand on the glass: `send`, `hear`,
        /// `pick:<effort>`, `scroll:<points>`, `turn:landscape`, `style:<id>` for everything or
        /// `style:<area>:<id>` for one area, or an area by its name turned `lists:off` or `lists:1.6`.
        private func tryFromLaunch() {
            guard let raw = ProcessInfo.processInfo.environment["TAILSCODE_POWER_TRY"] else { return }
            for (index, step) in raw.split(separator: "+").enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1 + Double(index)) { [weak self] in self?.attempt(String(step)) }
            }
        }

        private func attempt(_ step: String) {
            let parts = step.split(separator: ":").map(String.init)
            switch (parts.first, parts.last) {
            case ("send", _): stage.send()
            case ("hear", _): hear()
            case ("scroll", let points?): scroll.contentOffset.y = Double(points) ?? 0
            case ("pick", let effort?):
                if let level = PowerBoard.levels.first(where: { $0.effort == effort }) { stage.pick(level.tier) }
            case ("turn", let way?):
                view.window?.windowScene?.requestGeometryUpdate(
                    .iOS(interfaceOrientations: way == "portrait" ? .portrait : .landscapeRight))
            case ("style", let id?):
                let style = PowerStyle.ID(rawValue: id)
                guard parts.count == 3 else { return change(playing: .send) { $0.wear(style) } }
                guard let area = PowerArea(rawValue: parts[1]) else { return }
                change(playing: area.trial) { $0[area].style = style }
            case (let name?, let turn?):
                guard let area = PowerArea(rawValue: name) else { return }
                change(playing: area.trial) { setting in
                    if let strength = Double(turn) { setting[area].strength = strength } else { setting[area].isOn = turn == "on" }
                }
            default: break
            }
        }
    #endif
}
