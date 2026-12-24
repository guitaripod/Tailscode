import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The Power page: how an agent shows its effort, area by area, under a live stage that wears every
/// choice as it is made. What is on it and in what order is Core's (`PowerBoard`), the same page the
/// phone and the Mac show. The stage stays put while the controls scroll under it.
enum SettingsPowerPage {
    /// The page's root: the stage over `page`, which holds the controls.
    static func build(_ page: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget> {
        let live = PowerPageLive(page)
        let root = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_box_append(ptr(root), live.stage.root)
        gtk_widget_set_vexpand(page, 1)
        gtk_box_append(ptr(root), page)
        SettingsRows.keep(live, alive: root)
        return root
    }
}

/// What the Power page holds while it is open: its stage, a row for every area, and the hand's last
/// move, whose trial is played once the hand has stopped.
final class PowerPageLive: @unchecked Sendable {
    let stage = PowerStage()
    private var rows: [PowerArea: PowerAreaRow] = [:]
    private let master: UnsafeMutablePointer<GtkWidget>
    private let presetRow: UnsafeMutablePointer<GtkWidget>
    private var presets: [UnsafeMutablePointer<GtkWidget>] = []
    private var styles: [(style: PowerStyle, choice: UnsafeMutablePointer<GtkWidget>, face: AgentsFace)] = []
    private let reset: UnsafeMutablePointer<GtkWidget>
    private var watch: PowerWatch?
    private var writing = false
    private var moves = 0

    /// The page open now, for the harness.
    private(set) nonisolated(unsafe) static weak var open: PowerPageLive?

    /// How long a slider has to hold still before what it turned is played, in milliseconds.
    private static let rest: UInt32 = 320

    init(_ page: UnsafeMutablePointer<GtkWidget>) {
        master = adw_switch_row_new()!
        presetRow = adw_action_row_new()!
        reset = Gtk.button(PowerBoard.Words.reset, css: ["flat"]) {}
        let board = PowerBoard.read(Power.current.setting, hasHaptics: false, hasKeyboard: false)
        buildTop(on: page, board)
        for section in board.sections {
            let group = SettingsRows.group(section.title, on: page)
            for row in section.rows { add(row, to: group, board) }
        }
        buildFoot(on: page)
        stage.onPick = { [weak self] tier in self?.picked(tier) }
        watch = PowerWatch { [weak self] in self?.follow() }
        read()
        Self.open = self
    }

    /// Does what a hand on the page would, for the harness: `send`, `pick:max`, `style:<id>` for
    /// everything or `style:<area>:<id>` for one area, or an area by its name turned `lists:off`,
    /// `lists:on` or to a strength, `lists:1.6`.
    func drive(_ move: String) {
        let parts = move.split(separator: ":").map(String.init)
        if move == "send" { return stage.send() }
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

    /// The one switch over all of it, how strongly at once, and which style where there are several.
    private func buildTop(on page: UnsafeMutablePointer<GtkWidget>, _ board: PowerBoard) {
        let top = SettingsRows.group(nil, on: page)
        adw_preferences_row_set_title(ptr(master), PowerBoard.Words.switchTitle)
        adw_action_row_set_subtitle(ptr(master), PowerBoard.Words.switchDetail)
        Gtk.onNotify(UnsafeMutableRawPointer(master), property: "active") { [weak self] in
            guard let self, !self.writing else { return }
            let on = adw_switch_row_get_active(op(UnsafeMutableRawPointer(self.master))) != 0
            self.change(playing: on ? .send : nil) { $0.isOn = on }
        }
        SettingsRows.add(master, to: top)

        adw_preferences_row_set_title(ptr(presetRow), PowerBoard.Words.strength)
        let strip = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(strip, "linked")
        gtk_widget_set_valign(strip, GTK_ALIGN_CENTER)
        for preset in PowerPreset.allCases {
            let button = gtk_toggle_button_new_with_label(preset.title)!
            if let first = presets.first { gtk_toggle_button_set_group(ptr(button), ptr(first)) }
            let held = Gtk.WeakWidget(button)
            Gtk.onNotify(UnsafeMutableRawPointer(button), property: "active") { [weak self] in
                guard let self, !self.writing, let button = held.widget,
                    gtk_toggle_button_get_active(ptr(button)) != 0
                else { return }
                self.change(playing: .send) { $0 = preset.applied(to: $0) }
            }
            gtk_box_append(ptr(strip), button)
            presets.append(button)
        }
        adw_action_row_add_suffix(ptr(presetRow), strip)
        SettingsRows.add(presetRow, to: top)

        guard board.hasStyles else { return }
        let group = SettingsRows.group(PowerBoard.Words.style, on: page)
        for style in board.styles { SettingsRows.add(styleRow(style), to: group) }
    }

    /// A style to dress everything in, worn by the face beside its name at the level on the stage.
    private func styleRow(_ style: PowerStyle) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_title(ptr(row), style.name)
        adw_action_row_set_subtitle(ptr(row), style.detail)
        let face = AgentsFace(size: .row, power: PowerBoard.dressed(in: style))
        gtk_widget_set_valign(face.widget, GTK_ALIGN_CENTER)
        Gtk.margins(face.widget, top: 10, bottom: 10, leading: 8, trailing: 8)
        let choice = gtk_check_button_new()!
        gtk_widget_set_valign(choice, GTK_ALIGN_CENTER)
        if let first = styles.first { gtk_check_button_set_group(ptr(choice), ptr(first.choice)) }
        let held = Gtk.WeakWidget(choice)
        Gtk.onNotify(UnsafeMutableRawPointer(choice), property: "active") { [weak self] in
            guard let self, !self.writing, let choice = held.widget, gtk_check_button_get_active(ptr(choice)) != 0
            else { return }
            self.change(playing: .send) { $0.wear(style.id) }
        }
        adw_action_row_add_prefix(ptr(row), face.widget)
        adw_action_row_add_suffix(ptr(row), choice)
        adw_action_row_set_activatable_widget(ptr(row), choice)
        styles.append((style, choice, face))
        wear(face, stage.tier)
        return row
    }

    private func add(_ row: PowerBoard.Row, to group: UnsafeMutablePointer<GtkWidget>, _ board: PowerBoard) {
        let area = row.area
        let line = PowerAreaRow(row, styles: board.hasStyles ? board.styles : [])
        line.onSwitch = { [weak self] on in
            self?.change(playing: on ? area.trial : nil) { $0[area].isOn = on }
        }
        line.onStrength = { [weak self] strength in
            self?.change(playing: area.trial, onceStill: true) { $0[area].strength = strength }
        }
        line.onStyle = { [weak self] style in
            self?.change(playing: area.trial) { $0[area].style = style }
        }
        line.onHear = { [weak self] in self?.hear() }
        rows[area] = line
        SettingsRows.add(line.widget, to: group)
    }

    private func buildFoot(on page: UnsafeMutablePointer<GtkWidget>) {
        let foot = SettingsRows.group(
            nil, on: page, description: RepeatingMotion.deskAllows ? nil : PowerBoard.Words.stillNote)
        gtk_widget_set_halign(reset, GTK_ALIGN_START)
        Gtk.connect(UnsafeMutableRawPointer(reset), "clicked") { [weak self] in
            self?.change(playing: .send) { $0 = .standard }
        }
        adw_preferences_group_add(ptr(foot), reset)
    }

    /// Changes the setting, shows it on the stage at once and plays what was turned: right away for
    /// a control that is pressed, and once the hand has stopped for one that slides.
    private func change(
        playing trial: PowerBoard.Trial?, onceStill: Bool = false, _ edit: (inout PowerSetting) -> Void
    ) {
        PowerStore.update(edit)
        read()
        stage.refresh()
        moves += 1
        let mine = moves
        guard trial != nil else { return }
        Gtk.after(onceStill ? Self.rest : 1) { [weak self] in
            guard let self, self.moves == mine, gtk_widget_get_mapped(self.stage.root) != 0 else { return }
            self.play(trial)
        }
    }

    private func play(_ trial: PowerBoard.Trial?) {
        guard trial == .hear else { return stage.play(trial) }
        let cue = PowerSoundBank.shared.blow(Power.current.sounded(stage.tier))
        AuraSpeaker.shared.play(cue)
        rows[.sound]?.wave?.follow(from: cue.start)
    }

    /// The whole sound with the whole show, asked for by its own button whatever the switch says.
    private func hear() {
        stage.send(heard: true)
        rows[.sound]?.wave?.follow(from: 0)
    }

    private func picked(_ tier: PowerTier) {
        for entry in styles { wear(entry.face, tier) }
        rows[.sound]?.wave?.show(tier)
        rows[.sound]?.wave?.load()
        read()
    }

    /// Follows a change made somewhere else, in the levels or in the icon the agents here wear.
    private func follow() {
        stage.wear()
        for entry in styles { wear(entry.face, stage.tier) }
        read()
    }

    private func wear(_ face: AgentsFace, _ tier: PowerTier) {
        face.show(PowerBoard.crest(tier), icon: PowerBoard.working, settled: false, seed: "power-style", finishedAt: nil)
    }

    /// Stands every control where the setting stands, without any of them answering for it.
    func read() {
        writing = true
        defer { writing = false }
        let setting = Power.current.setting
        let board = PowerBoard.read(setting, hasHaptics: false, hasKeyboard: false)
        adw_switch_row_set_active(op(UnsafeMutableRawPointer(master)), board.isOn ? 1 : 0)
        for (preset, button) in zip(PowerPreset.allCases, presets) {
            gtk_toggle_button_set_active(ptr(button), board.preset == preset ? 1 : 0)
        }
        adw_action_row_set_subtitle(ptr(presetRow), board.isOn && board.preset == nil ? PowerBoard.Words.custom : "")
        for entry in styles { gtk_check_button_set_active(ptr(entry.choice), board.style == entry.style.id ? 1 : 0) }
        for row in board.rows {
            rows[row.area]?.stand(
                row, isOn: board.isOn, sounding: setting.style(of: .sound).sound(stage.tier))
        }
        gtk_widget_set_sensitive(reset, board.isChanged ? 1 : 0)
    }

    /// One area's controls, for the harness.
    func row(_ area: PowerArea) -> PowerAreaRow? { rows[area] }
    /// The preset lit among the three, for the harness.
    var litPreset: PowerPreset? {
        zip(PowerPreset.allCases, presets).first { gtk_toggle_button_get_active(ptr($0.1)) != 0 }?.0
    }
    var canReset: Bool { gtk_widget_get_sensitive(reset) != 0 }
}

/// One area on the Power page: what it is and its switch, and while it is on, how strongly it shows
/// and the style it wears where there are several. The sound's own row draws the level's sound and
/// plays it.
final class PowerAreaRow: @unchecked Sendable {
    let widget = adw_preferences_row_new()!
    let toggle = gtk_switch_new()!
    let scale: UnsafeMutablePointer<GtkWidget>
    private let share = Gtk.label("", css: "power-share", selectable: false)
    private let more = gtk_revealer_new()!
    private var picker: UnsafeMutablePointer<GtkWidget>?
    private let character = Gtk.label("", css: "power-row-detail", wrap: true, selectable: false)
    private(set) var wave: PowerWave?
    private let styles: [PowerStyle]
    private let area: PowerArea
    private var writing = false

    var onSwitch: (@Sendable (Bool) -> Void)?
    var onStrength: (@Sendable (Double) -> Void)?
    var onStyle: (@Sendable (PowerStyle.ID?) -> Void)?
    var onHear: (@Sendable () -> Void)?

    init(_ row: PowerBoard.Row, styles: [PowerStyle]) {
        area = row.area
        self.styles = styles
        let range = row.area.range
        scale = gtk_scale_new_with_range(
            GTK_ORIENTATION_HORIZONTAL, range.lowerBound * 100, range.upperBound * 100, PowerArea.step * 100)!
        adw_preferences_row_set_title(ptr(widget), area.title)
        gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(widget)), 0)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.margins(column, top: 10, bottom: 10, leading: 14, trailing: 14)
        gtk_box_append(ptr(column), head())
        if row.strength != nil || !styles.isEmpty {
            gtk_revealer_set_child(op(UnsafeMutableRawPointer(more)), controls(graded: row.strength != nil))
            gtk_revealer_set_transition_type(op(UnsafeMutableRawPointer(more)), GTK_REVEALER_TRANSITION_TYPE_SLIDE_DOWN)
            gtk_revealer_set_transition_duration(op(UnsafeMutableRawPointer(more)), Gtk.animationsAllowed ? 160 : 0)
            gtk_box_append(ptr(column), more)
        }
        gtk_list_box_row_set_child(ptr(UnsafeMutableRawPointer(widget)), column)
    }

    /// Stands the controls where `row` says, without answering for it.
    func stand(_ row: PowerBoard.Row, isOn: Bool, sounding: String) {
        writing = true
        defer { writing = false }
        gtk_widget_set_sensitive(widget, isOn ? 1 : 0)
        gtk_switch_set_active(op(UnsafeMutableRawPointer(toggle)), row.isOn ? 1 : 0)
        gtk_revealer_set_reveal_child(op(UnsafeMutableRawPointer(more)), row.isOn ? 1 : 0)
        if let strength = row.strength {
            let whole = (strength * 100).rounded()
            if abs(gtk_range_get_value(ptr(scale)) - whole) >= 1 { gtk_range_set_value(ptr(scale), whole) }
            gtk_label_set_text(op(share), row.share)
        }
        if let picker {
            let index = row.style.flatMap { own in styles.firstIndex { $0.id == own } }.map { $0 + 1 } ?? 0
            gtk_drop_down_set_selected(op(UnsafeMutableRawPointer(picker)), guint(index))
        }
        if area == .sound { gtk_label_set_text(op(character), sounding) }
    }

    /// Turns the switch as a press would, for the harness.
    func flip(_ on: Bool) { gtk_switch_set_active(op(UnsafeMutableRawPointer(toggle)), on ? 1 : 0) }
    /// Slides the strength as a hand would, for the harness.
    func slide(_ strength: Double) { gtk_range_set_value(ptr(scale), strength * 100) }
    var isOpen: Bool { gtk_revealer_get_reveal_child(op(UnsafeMutableRawPointer(more))) != 0 }

    private func head() -> UnsafeMutablePointer<GtkWidget> {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_hexpand(words, 1)
        gtk_box_append(ptr(words), Gtk.label(area.title, css: "power-row-title", wrap: true, selectable: false))
        gtk_box_append(ptr(words), Gtk.label(area.detail, css: "power-row-detail", wrap: true, selectable: false))
        gtk_box_append(ptr(line), words)
        gtk_widget_set_valign(toggle, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(toggle, area.title)
        tailscode_set_accessible_description(toggle, area.detail)
        Gtk.onNotify(UnsafeMutableRawPointer(toggle), property: "active") { [weak self] in
            guard let self, !self.writing else { return }
            self.onSwitch?(gtk_switch_get_active(op(UnsafeMutableRawPointer(self.toggle))) != 0)
        }
        gtk_box_append(ptr(line), toggle)
        return line
    }

    private func controls(graded: Bool) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.margins(column, top: 6)
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        if graded { slider(on: line) }
        if !styles.isEmpty { gtk_box_append(ptr(line), styleMenu(alone: !graded)) }
        gtk_box_append(ptr(column), line)
        if area == .sound { sound(on: column) }
        return column
    }

    private func slider(on line: UnsafeMutablePointer<GtkWidget>) {
        gtk_scale_set_draw_value(ptr(scale), 0)
        gtk_widget_set_hexpand(scale, 1)
        gtk_scale_add_mark(ptr(scale), PowerSetting.shipped(area).strength * 100, GTK_POS_BOTTOM, nil)
        tailscode_set_accessible_label(
            scale, "\(area.title), \(area == .sound ? PowerBoard.Words.volume : PowerBoard.Words.strength)")
        Gtk.connect(UnsafeMutableRawPointer(scale), "value-changed") { [weak self] in
            guard let self, !self.writing else { return }
            let strength = gtk_range_get_value(ptr(self.scale)).rounded() / 100
            self.onStrength?(PowerBoard.settled(strength, in: self.area))
        }
        gtk_box_append(ptr(line), scale)
        gtk_label_set_width_chars(op(share), 5)
        gtk_label_set_xalign(op(share), 1)
        gtk_label_set_ellipsize(op(share), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(line), share)
    }

    private func styleMenu(alone: Bool) -> UnsafeMutablePointer<GtkWidget> {
        let model = gtk_string_list_new(nil)!
        gtk_string_list_append(model, PowerBoard.Words.everywhere)
        for style in styles { gtk_string_list_append(model, style.name) }
        let menu = gtk_drop_down_new(OpaquePointer(UnsafeMutableRawPointer(model)), nil)!
        gtk_widget_set_valign(menu, GTK_ALIGN_CENTER)
        if alone { gtk_widget_set_halign(menu, GTK_ALIGN_START) }
        tailscode_set_accessible_label(menu, "\(area.title), \(PowerBoard.Words.style)")
        Gtk.onNotify(UnsafeMutableRawPointer(menu), property: "selected") { [weak self] in
            guard let self, !self.writing, let menu = self.picker else { return }
            let index = Int(gtk_drop_down_get_selected(op(UnsafeMutableRawPointer(menu))))
            self.onStyle?(self.styles.indices.contains(index - 1) ? self.styles[index - 1].id : nil)
        }
        picker = menu
        return menu
    }

    private func sound(on column: UnsafeMutablePointer<GtkWidget>) {
        let wave = PowerWave(tier: .top)
        self.wave = wave
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        gtk_box_append(ptr(line), wave.widget)
        let hear = Gtk.button(PowerBoard.Words.hear) { [weak self] in self?.onHear?() }
        gtk_widget_set_valign(hear, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(line), hear)
        gtk_box_append(ptr(column), line)
        gtk_box_append(ptr(column), character)
        gtk_box_append(
            ptr(column), Gtk.label(PowerBoard.Words.soundNote, css: "power-row-detail", wrap: true, selectable: false))
        Gtk.connect(UnsafeMutableRawPointer(wave.widget), "map") { [weak wave] in wave?.load() }
    }
}
