import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Ironwit in Settings: how a turn's work is told, and a picture of an open Ironwit over a size
/// for the whole, a size and a switch for each panel, and the side the head and the steps stand
/// on. The picture is laid out by the code that lays out the real one, and every open Ironwit
/// follows the hand.
final class IronwitPage: @unchecked Sendable {
    private struct Line {
        let slider: UnsafeMutablePointer<GtkWidget>
        let value: UnsafeMutablePointer<GtkWidget>
        let source: UnsafeMutablePointer<GtkWidget>
        let back: UnsafeMutablePointer<GtkWidget>
        let shown: UnsafeMutablePointer<GtkWidget>?
    }

    /// What a row sizes: the whole Ironwit or one panel of it.
    private enum Scope: Hashable {
        case whole
        case panel(NeuralPanel)
    }

    private let map = IronwitMap()
    private var lines: [Scope: Line] = [:]
    private var side: UnsafeMutablePointer<GtkWidget>?
    private var reset: UnsafeMutablePointer<GtkWidget>?
    private var syncing = false

    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        addReading(to: page)
        let section = IronwitPage()
        SettingsRows.keep(section, alive: page)
        section.build(on: page)
    }

    private static func addReading(to page: UnsafeMutablePointer<GtkWidget>) {
        let group = SettingsRows.group(NeuralPanelWords.readingTitle, on: page)
        let styles = ActivityStyle.allCases
        SettingsRows.add(
            SettingsRows.segmentedRow(
                title: ActivityStyleSetting.title, subtitle: ActivityStyleSetting.explanation,
                options: styles.map(\.title), selected: styles.firstIndex(of: Preferences.activityStyle) ?? 0
            ) { Preferences.setActivityStyle(styles[$0]) },
            to: group)
        let short = SettingsRows.switchRow(
            title: NeuralGistWords.settingTitle, subtitle: NeuralGistWords.settingSubtitle,
            value: NeuralGistSetting.isOn
        ) { NeuralGistSetting.set($0) }
        adw_action_row_set_subtitle_lines(ptr(short), 0)
        SettingsRows.add(short, to: group)
        let starts = NeuralListStart.Choice.allCases
        SettingsRows.add(
            SettingsRows.segmentedRow(
                title: NeuralListStart.title, subtitle: NeuralListStart.explanation, options: starts.map(\.title),
                selected: starts.firstIndex(of: NeuralListStart.current) ?? 0
            ) { index in
                NeuralListStart.set(starts[index])
                SettingsFile.capture()
            },
            to: group)
    }

    private func build(on page: UnsafeMutablePointer<GtkWidget>) {
        let picture = SettingsRows.group(
            NeuralPanelWords.sizesTitle, on: page, description: NeuralPanelWords.sizesFooter)
        SettingsRows.add(map.widget, to: picture)
        let group = SettingsRows.group(nil, on: page)
        SettingsColumns.follow(group)
        SettingsRows.add(
            row(.whole, title: NeuralPanelWords.wholeTitle, detail: NeuralPanelWords.wholeDetail), to: group)
        for panel in NeuralPanel.allCases {
            SettingsRows.add(row(.panel(panel), title: panel.title, detail: panel.detail), to: group)
        }
        let sides = NeuralPanelSetup.ColumnSide.allCases
        let strip = SettingsRows.segmented(
            options: sides.map(\.title), selected: sides.firstIndex(of: NeuralPanelStore.current().columnSide) ?? 0
        ) { [weak self] index in
            self?.change { $0.standing(sides[index]) }
        }
        side = strip
        SettingsRows.add(
            SettingsRows.row(title: NeuralPanelWords.sideTitle, subtitle: NeuralPanelWords.sideDetail, strip: strip),
            to: group)
        let everything = SettingsRows.buttonRow(NeuralPanelWords.resetTitle, subtitle: NeuralPanelWords.resetDetail) {
            [weak self] in self?.change { _ in .standard }
        }
        reset = everything
        SettingsRows.add(everything, to: group)
        sync()
    }

    /// A name and what the panel holds, then its slider, its size with where the size comes from
    /// under it, the way back, and the switch of a panel that can go. A panel that cannot keeps
    /// the switch's room, so the sliders stand in one line.
    private func row(_ scope: Scope, title: String, detail: String) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_title(ptr(row), title)
        adw_action_row_set_subtitle(ptr(row), detail)
        adw_action_row_set_subtitle_lines(ptr(row), 0)
        let slider = gtk_scale_new_with_range(
            GTK_ORIENTATION_HORIZONTAL, TypeScale.lowest * 100, TypeScale.highest * 100, TypeScale.step * 100)!
        gtk_scale_set_draw_value(ptr(slider), 0)
        gtk_widget_set_size_request(slider, 150, -1)
        gtk_widget_set_valign(slider, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(slider, title)
        let value = Gtk.label("", css: "type-value", selectable: false)
        gtk_label_set_xalign(op(value), 1)
        let source = Gtk.label("", css: "ironwit-source", selectable: false)
        gtk_label_set_xalign(op(source), 1)
        let reading = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_valign(reading, GTK_ALIGN_CENTER)
        gtk_widget_set_size_request(reading, 96, -1)
        for part in [value, source] { gtk_box_append(ptr(reading), part) }
        let back = gtk_button_new_from_icon_name("edit-undo-symbolic")!
        gtk_widget_add_css_class(back, "flat")
        gtk_widget_set_valign(back, GTK_ALIGN_CENTER)
        Tip.set(back, NeuralPanelWords.giveBack)
        Gtk.connect(UnsafeMutableRawPointer(back), "clicked") { [weak self] in self?.size(scope, to: nil) }
        for part in [slider, reading, back] { adw_action_row_add_suffix(ptr(row), part) }

        let shown = gtk_switch_new()!
        gtk_widget_set_valign(shown, GTK_ALIGN_CENTER)
        adw_action_row_add_suffix(ptr(row), shown)
        var kept: UnsafeMutablePointer<GtkWidget>?
        if case .panel(let panel) = scope, panel.canHide {
            kept = shown
            tailscode_set_accessible_label(shown, NeuralPanelWords.shows(panel))
            Tip.set(shown, NeuralPanelWords.shows(panel))
            let bits = UInt(bitPattern: shown)
            Gtk.onNotify(UnsafeMutableRawPointer(shown), property: "active") { [weak self] in
                guard let raw = UnsafeMutableRawPointer(bitPattern: bits) else { return }
                let isOn = gtk_switch_get_active(op(raw)) != 0
                self?.change { $0.showing(panel, isOn) }
            }
        } else {
            gtk_widget_set_opacity(shown, 0)
            gtk_widget_set_sensitive(shown, 0)
            gtk_widget_set_can_target(shown, 0)
            tailscode_set_accessible_hidden(shown, 1)
        }

        lines[scope] = Line(slider: slider, value: value, source: source, back: back, shown: kept)
        let bits = UInt(bitPattern: slider)
        Gtk.connect(UnsafeMutableRawPointer(slider), "value-changed") { [weak self] in
            guard let raw = UnsafeMutableRawPointer(bitPattern: bits) else { return }
            self?.size(scope, to: gtk_range_get_value(ptr(raw)) / 100)
        }
        return row
    }

    private func size(_ scope: Scope, to scale: Double?) {
        change { setup in
            switch scope {
            case .whole: return setup.sizingWhole(to: scale)
            case .panel(let panel): return setup.sizing(panel, to: scale)
            }
        }
    }

    /// One change made by a hand: written, then every control and the picture say what is held.
    /// A control moved by `sync` changes nothing.
    private func change(_ make: (NeuralPanelSetup) -> NeuralPanelSetup) {
        guard !syncing else { return }
        NeuralPanelStore.update(make)
        sync()
    }

    private func sync() {
        syncing = true
        defer { syncing = false }
        let setup = NeuralPanelStore.current()
        for (scope, line) in lines {
            switch scope {
            case .whole:
                show(setup.wholeScale(chat: BrainPanels.chatScale), NeuralPanelWords.wholeSource(setup), true, in: line)
            case .panel(let panel):
                show(
                    setup.scale(of: panel, chat: BrainPanels.chatScale),
                    NeuralPanelWords.source(of: panel, in: setup), setup.shows(panel), in: line)
            }
        }
        if let side {
            SettingsRows.select(NeuralPanelSetup.ColumnSide.allCases.firstIndex(of: setup.columnSide) ?? 0, of: side)
            gtk_widget_set_sensitive(side, setup.shows(.head) || setup.shows(.steps) ? 1 : 0)
        }
        if let reset { gtk_widget_set_sensitive(reset, setup.isStandard ? 0 : 1) }
        map.show(setup)
    }

    /// `source` is where a size that is not the row's own comes from, nil while it is its own.
    private func show(_ scale: Double, _ source: String?, _ isShown: Bool, in line: Line) {
        gtk_range_set_value(ptr(line.slider), (scale * 100).rounded())
        gtk_label_set_text(op(line.value), TypeScale.reading(Int((scale * 100).rounded())))
        gtk_label_set_text(op(line.source), source ?? "")
        gtk_widget_set_visible(line.source, source == nil ? 0 : 1)
        gtk_widget_set_opacity(line.back, source == nil ? 1 : 0)
        gtk_widget_set_sensitive(line.back, source == nil && isShown ? 1 : 0)
        gtk_widget_set_sensitive(line.slider, isShown ? 1 : 0)
        gtk_widget_set_opacity(line.value, isShown ? 1 : 0.45)
        if let shown = line.shown { gtk_switch_set_active(op(shown), isShown ? 1 : 0) }
    }
}

/// The picture: `NeuralPanelMap`'s tiles in the colours of the theme, as wide as the page.
final class IronwitMap: @unchecked Sendable {
    private(set) var widget: UnsafeMutablePointer<GtkWidget>
    private let state = State()

    private final class State: @unchecked Sendable {
        var setup = NeuralPanelSetup.standard
        var widget: UnsafeMutablePointer<GtkWidget>?
        var height = 0

        /// The canvas asks for the height its width gives the picture, a turn after it was drawn
        /// at another.
        func ask(height wanted: Int) {
            guard wanted != height else { return }
            height = wanted
            Gtk.onMain { [weak self] in
                guard let self, let widget = self.widget else { return }
                gtk_widget_set_size_request(widget, -1, Int32(self.height))
            }
        }
    }

    init() {
        _ = Gtk.releaseInstalled
        widget = tailscode_canvas_new(
            { cr, width, _, raw in
                guard let cr, let raw else { return }
                IronwitMap.draw(cr, width: Double(width), Unmanaged<State>.fromOpaque(raw).takeUnretainedValue())
            }, Unmanaged.passRetained(state).toOpaque(),
            { raw in
                guard let raw else { return }
                let state = Unmanaged<State>.fromOpaque(raw)
                state.takeUnretainedValue().widget = nil
                state.release()
            })!
        state.widget = widget
        gtk_widget_set_hexpand(widget, 1)
        gtk_widget_set_size_request(widget, -1, 300)
        gtk_widget_set_margin_bottom(widget, 6)
        tailscode_set_accessible_label(widget, NeuralPanelWords.previewLabel)
    }

    func show(_ setup: NeuralPanelSetup) {
        state.setup = setup
        tailscode_set_accessible_description(
            widget, NeuralPanelMap.spoken(setup: setup, chat: BrainPanels.chatScale))
        gtk_widget_queue_draw(widget)
    }

    private static func draw(_ cr: OpaquePointer, width: Double, _ state: State) {
        let map = NeuralPanelMap.make(
            setup: state.setup, drawnWidth: width, density: Preferences.chatDensity, chat: BrainPanels.chatScale)
        state.ask(height: Int(map.height.rounded(.up)))
        let inks = BrainInks(palette: MatrixTheme.palette, face: .unknown)
        let family = state.widget.map(family(of:)) ?? "Sans"
        for tile in map.tiles { draw(cr, tile, setup: state.setup, inks: inks, family: family) }
    }

    private static func draw(
        _ cr: OpaquePointer, _ tile: NeuralPanelMap.Tile, setup: NeuralPanelSetup, inks: BrainInks, family: String
    ) {
        let box = tile.frame
        BrainDraw.roundedRect(cr, box.x + 0.5, box.y + 0.5, box.width - 1, box.height - 1, 6)
        BrainDraw.fill(cr, inks.card, 1)
        cairo_fill_preserve(cr)
        BrainDraw.fill(cr, inks.rule2, 1)
        cairo_set_line_width(cr, 1)
        cairo_stroke(cr)
        BrainDraw.fill(cr, inks.dim, 0.22)
        for bar in tile.bars {
            BrainDraw.roundedRect(cr, bar.x, bar.y, bar.width, bar.height, bar.height / 2)
            cairo_fill(cr)
        }
        for (zone, spot) in zip(NeuralZone.allCases, tile.zones) {
            BrainDraw.fill(cr, inks.correctedZones[zone.rawValue], 1)
            cairo_new_path(cr)
            cairo_arc(cr, spot.x + spot.width / 2, spot.y + spot.height / 2, spot.width / 2, 0, 2 * .pi)
            cairo_fill(cr)
        }
        drawName(cr, tile, setup: setup, inks: inks, family: family)
    }

    /// The panel's name, and its size beside it where both fit.
    private static func drawName(
        _ cr: OpaquePointer, _ tile: NeuralPanelMap.Tile, setup: NeuralPanelSetup, inks: BrainInks, family: String
    ) {
        let size = String(format: "%.1fpx", tile.titleSize)
        let bold = "\(family) Semi-Bold \(size)"
        let plain = "\(family) \(size)"
        let percent = TypeScale.reading(Int((setup.scale(of: tile.panel, chat: BrainPanels.chatScale) * 100).rounded()))
        let room = tile.panel == .card || tile.panel == .controls ? tile.title.width * 0.6 : tile.title.width
        let width = min(BrainDraw.measure(tile.panel.title, bold).rounded(.up) + 1, room)
        let line = BrainDraw.lineHeight(of: bold)
        BrainDraw.line(
            cr, tile.panel.title, font: bold, lineHeight: line, x: tile.title.x, top: tile.title.y,
            height: tile.title.height, width: width, color: inks.ink)
        let gap = tile.titleSize * 0.6
        guard width + gap + BrainDraw.measure(percent, plain) <= room else { return }
        BrainDraw.line(
            cr, percent, font: plain, lineHeight: line, x: tile.title.x + width + gap, top: tile.title.y,
            height: tile.title.height, color: inks.dim)
    }

    /// The window's own typeface without its size, which each name is given for itself.
    private static func family(of widget: UnsafeMutablePointer<GtkWidget>) -> String {
        var words = BrainUI.font(of: widget).split(separator: " ")
        if let last = words.last, Double(last.replacingOccurrences(of: "px", with: "")) != nil { words.removeLast() }
        return words.isEmpty ? "Sans" : words.joined(separator: " ")
    }
}
