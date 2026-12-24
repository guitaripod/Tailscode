import AppKit
import TailscodeCore

/// The Power page of Settings: how an agent shows its effort, area by area, under a live stage that
/// wears every choice as it is made. What is on it and in what order is Core's (`PowerBoard`), the same
/// page the phone and Linux show.
@MainActor
final class PowerPane {
    let stage = PowerStageView()
    private let master = PowerSwitchRow(title: PowerBoard.Words.switchTitle, detail: PowerBoard.Words.switchDetail)
    private let presets = NSSegmentedControl(
        labels: PowerPreset.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
    private let custom = MacDialogs.detailLabel(PowerBoard.Words.custom)
    private var styles: [PowerStyleRow] = []
    private var rows: [PowerArea: PowerAreaRow] = [:]
    private let reset = NSButton(title: PowerBoard.Words.reset, target: nil, action: nil)
    private var watch: PowerWatch?
    private var settle: DispatchWorkItem?

    /// Fills `column` with the controls, `breath` putting the space between two sections.
    init(into column: NSStackView, breath: () -> Void) {
        let wide = { (view: NSView) in
            view.identifier = SettingsColumnsView.stretchID
            column.addArrangedSubview(view)
        }
        let board = PowerBoard.read(Power.current.setting, hasHaptics: true, hasKeyboard: false)
        column.addArrangedSubview(MacDialogs.sectionHeader(PowerBoard.Words.title))
        if !ActivityPulse.motionAllowed { wide(MacDialogs.detailLabel(PowerBoard.Words.stillNote, wraps: true)) }
        master.onSwitch = { [weak self] on in self?.change(playing: on ? .send : nil) { $0.isOn = on } }
        wide(master)
        wide(strengthRow())
        if board.hasStyles {
            styles = board.styles.map { style in
                PowerStyleRow(style) { [weak self] in self?.change(playing: .send) { $0.wear(style.id) } }
            }
            styles.forEach { $0.wear(stage.tier) }
            breath()
            column.addArrangedSubview(MacDialogs.sectionHeader(PowerBoard.Words.style))
            styles.forEach(wide)
        }
        for section in board.sections {
            breath()
            column.addArrangedSubview(MacDialogs.sectionHeader(section.title))
            for row in section.rows {
                let line = areaRow(row.area, board)
                wide(line)
                column.setCustomSpacing(MacTheme.Spacing.l, after: line)
            }
        }
        breath()
        reset.bezelStyle = .rounded
        reset.target = self
        reset.action = #selector(resetPressed)
        let foot = NSStackView(views: [reset])
        foot.identifier = SettingsColumnsView.spanID
        column.addArrangedSubview(foot)
        read()
        stage.onPick = { [weak self] tier in self?.picked(tier) }
        watch = PowerWatch(icons: true) { [weak self] in self?.follow() }
    }

    /// Lets go of whatever is still to be played, for a page nobody is on any more.
    func rest() {
        settle?.cancel()
        MacAuraSpeaker.shared.stop()
    }

    /// Does what a hand on the page would, for the harness: `send`, `hear`, `pick:max`, `style:<id>`
    /// for everything or `style:<area>:<id>` for one area, or an area by its name turned `lists:off`,
    /// `lists:on` or to a strength, `lists:1.6`.
    func drive(_ move: String) {
        let parts = move.split(separator: ":").map(String.init)
        if move == "send" { return stage.send() }
        if move == "hear" { return hear() }
        if parts.first == "style", let id = parts.last.map(PowerStyle.ID.init) {
            guard parts.count == 3 else { return change(playing: .send) { $0.wear(id) } }
            guard let area = PowerArea(rawValue: parts[1]) else { return }
            return change(playing: area.trial) { $0[area].style = id }
        }
        guard parts.count == 2 else { return }
        if parts[0] == "pick", let level = PowerBoard.levels.first(where: { $0.effort == parts[1] }) {
            return stage.pick(level.tier)
        }
        guard let row = PowerArea(rawValue: parts[0]).flatMap({ rows[$0] }) else { return }
        if let strength = Double(parts[1]) { row.slide(strength) } else { row.flip(parts[1] == "on") }
    }

    /// One area's controls and what is lit above them, for the harness.
    func row(_ area: PowerArea) -> PowerAreaRow? { rows[area] }
    var litPreset: PowerPreset? {
        PowerPreset.allCases.indices.contains(presets.selectedSegment) ? PowerPreset.allCases[presets.selectedSegment] : nil
    }
    var canReset: Bool { reset.isEnabled }

    private func strengthRow() -> NSView {
        let label = NSTextField(labelWithString: PowerBoard.Words.strength)
        label.font = MacTheme.Ramp.font(.panelLabel)
        let filler = NSView()
        filler.setContentHuggingPriority(.init(1), for: .horizontal)
        presets.target = self
        presets.action = #selector(presetPicked)
        presets.setAccessibilityLabel(PowerBoard.Words.strength)
        let row = NSStackView(views: [label, filler, custom, presets])
        row.spacing = MacTheme.Spacing.m
        return row
    }

    private func areaRow(_ area: PowerArea, _ board: PowerBoard) -> PowerAreaRow {
        let line = PowerAreaRow(area, styles: board.hasStyles ? board.styles : [])
        line.onSwitch = { [weak self] on in self?.change(playing: on ? area.trial : nil) { $0[area].isOn = on } }
        line.onStrength = { [weak self] strength, isHeld in
            self?.change(playing: area.trial, after: isHeld ? 0.3 : 0.05) { $0[area].strength = strength }
        }
        line.onStyle = { [weak self] style in self?.change(playing: area.trial) { $0[area].style = style } }
        line.onHear = { [weak self] in self?.hear() }
        rows[area] = line
        return line
    }

    @objc private func presetPicked() {
        guard let preset = litPreset else { return }
        change(playing: .send) { $0 = preset.applied(to: $0) }
    }

    @objc private func resetPressed() { change(playing: .send) { $0 = .standard } }

    /// Changes the setting, shows it on the stage at once and plays what was turned: right away for a
    /// control that is pressed, and once the hand has stopped for one that slides.
    private func change(playing trial: PowerBoard.Trial?, after delay: Double = 0, _ edit: (inout PowerSetting) -> Void) {
        PowerStore.update(edit)
        read()
        stage.refresh()
        settle?.cancel()
        guard let trial else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.stage.window != nil else { return }
                self.play(trial)
            }
        }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func play(_ trial: PowerBoard.Trial) {
        guard trial == .hear else { return stage.play(trial) }
        let cue = PowerSoundBank.shared.blow(Power.current.sounded(stage.tier))
        MacAuraSpeaker.shared.audition(cue)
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
        let board = PowerBoard.read(setting, hasHaptics: true, hasKeyboard: false)
        master.stand(isOn: board.isOn)
        presets.isEnabled = board.isOn
        presets.selectedSegment = board.preset.flatMap { PowerPreset.allCases.firstIndex(of: $0) } ?? -1
        custom.isHidden = board.preset != nil || !board.isOn
        for style in styles { style.stand(isWorn: board.style == style.style.id, isOn: board.isOn) }
        for row in board.rows { rows[row.area]?.stand(row, isOn: board.isOn, tier: stage.tier) }
        reset.isEnabled = board.isChanged
    }
}

/// How the Power page uses its window: the stage stays put while the controls scroll under it, beside
/// them in a window too short for both, and scrolls with them where there is room for neither. The
/// width and the height alone decide, never the display.
@MainActor
final class PowerPaneView: NSView {
    private enum Arrangement { case over, beside, among }

    let pane: PowerPane
    private let scroll: NSScrollView
    private let slot = NSView()
    private let hair = PowerPlate(MacTheme.Color.separator)
    private var arranged: Arrangement?
    private var placing: [NSLayoutConstraint] = []
    private var waiting = false

    /// The page open now, for the harness.
    private(set) static weak var open: PowerPane?

    init(_ pane: PowerPane, controls: SettingsColumnsView) {
        self.pane = pane
        let document = NSView()
        document.translatesAutoresizingMaskIntoConstraints = false
        for view in [slot, controls] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            document.addSubview(view)
        }
        scroll = MacDialogs.scrollColumn(holding: document)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        addSubview(hair)
        let empty = slot.heightAnchor.constraint(equalToConstant: 0)
        empty.priority = .init(1)
        NSLayoutConstraint.activate([
            empty,
            slot.topAnchor.constraint(equalTo: document.topAnchor),
            slot.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            slot.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            controls.topAnchor.constraint(equalTo: slot.bottomAnchor),
            controls.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            controls.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            controls.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            hair.heightAnchor.constraint(equalToConstant: 1),
            hair.leadingAnchor.constraint(equalTo: leadingAnchor),
            hair.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        arrange(.over)
        Self.open = pane
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { pane.rest() } else { Self.open = pane }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fit()
    }

    /// Asks for the arrangement this size holds once it is another than the one there is. The answer
    /// is given a turn later, because a resize is the middle of a layout pass.
    private func fit() {
        guard bounds.width > 0, bounds.height > 0, wanted != arranged, !waiting else { return }
        waiting = true
        DispatchQueue.main.async { [weak self] in
            MainThread.call {
                guard let self else { return }
                self.waiting = false
                self.arrange(self.wanted)
            }
        }
    }

    private var wanted: Arrangement {
        if bounds.height >= 600 { return .over }
        return bounds.width >= 900 ? .beside : .among
    }

    /// The stage as wide as `home`, asked for more quietly than a window asks to keep its size: any
    /// louder and the stage's widest would be the window's.
    private func filling(_ home: NSView, _ gap: CGFloat) -> NSLayoutConstraint {
        let room = pane.stage.widthAnchor.constraint(equalTo: home.widthAnchor, constant: -2 * gap)
        room.priority = MacTheme.Layout.belowWindowSize
        return room
    }

    /// The stage at a little under half of a page it shares with the controls, or as narrow as its
    /// levels can be read where that is more, and either only while the window has the room.
    private func sharing(_ gap: CGFloat) -> NSLayoutConstraint {
        let share = pane.stage.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.46, constant: -gap)
        share.priority = .init(MacTheme.Layout.belowWindowSize.rawValue - 2)
        return share
    }

    /// The controls right beside the stage, let go of when the window is made too narrow for the two in
    /// one step, as a tile is, so it gets the size it was given and the page its next arrangement.
    private func besideStage() -> NSLayoutConstraint {
        let joint = scroll.leadingAnchor.constraint(equalTo: pane.stage.trailingAnchor)
        joint.priority = MacTheme.Layout.belowWindowSize
        return joint
    }

    private func arrange(_ wanted: Arrangement) {
        guard wanted != arranged else { return }
        arranged = wanted
        NSLayoutConstraint.deactivate(placing)
        let stage = pane.stage, home = wanted == .among ? slot : self, gap = SettingsColumnsView.sideMargin
        stage.removeFromSuperview()
        home.addSubview(stage)
        hair.isHidden = wanted != .over
        let top = safeAreaLayoutGuide.topAnchor
        let held = [filling(home, gap), stage.widthAnchor.constraint(lessThanOrEqualToConstant: SettingsColumnsView.width(of: 1))]
        switch wanted {
        case .over:
            placing = held + [
                stage.centerXAnchor.constraint(equalTo: centerXAnchor),
                stage.topAnchor.constraint(equalTo: top, constant: MacTheme.Spacing.l),
                hair.topAnchor.constraint(equalTo: stage.bottomAnchor, constant: MacTheme.Spacing.m),
                scroll.topAnchor.constraint(equalTo: hair.bottomAnchor),
                scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            ]
        case .beside:
            placing = [
                stage.leadingAnchor.constraint(equalTo: leadingAnchor, constant: gap),
                sharing(gap),
                stage.topAnchor.constraint(equalTo: top, constant: MacTheme.Spacing.l),
                hair.topAnchor.constraint(equalTo: topAnchor),
                scroll.topAnchor.constraint(equalTo: topAnchor),
                besideStage(),
            ]
        case .among:
            placing = held + [
                stage.centerXAnchor.constraint(equalTo: slot.centerXAnchor),
                stage.topAnchor.constraint(equalTo: slot.topAnchor, constant: MacTheme.Spacing.l),
                stage.bottomAnchor.constraint(equalTo: slot.bottomAnchor),
                hair.topAnchor.constraint(equalTo: topAnchor),
                scroll.topAnchor.constraint(equalTo: topAnchor),
                scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            ]
        }
        NSLayoutConstraint.activate(placing)
    }
}
