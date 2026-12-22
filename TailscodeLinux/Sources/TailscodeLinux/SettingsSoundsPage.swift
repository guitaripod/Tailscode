import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The Sounds page, built to be heard as on the phone and the Mac: the agent's face plays each form
/// with its sound and its waveform lighting under the playhead, the switch that lets a chat be
/// heard plays the form the moment it is turned on, and the volume is judged on the blow itself a
/// moment after the slider stops.
enum SettingsSoundsPage {
    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        let live = SoundsPageLive()
        let hero = SettingsRows.group(AuraSoundWords.title, on: page, description: AuraSoundWords.hint)
        adw_preferences_group_add(ptr(hero), live.hero())
        let stage = SettingsRows.group(nil, on: page)
        SettingsRows.add(
            SettingsRows.switchRow(
                title: AuraSoundWords.switchTitle, subtitle: AuraSoundWords.switchDetail,
                value: AuraSpeaker.setting.enabled
            ) { [weak live] value in
                live?.toggled(value)
            }, to: stage)
        SettingsRows.add(live.volumeRow(), to: stage)
        let forms = SettingsRows.group(AuraSoundWords.forms, on: page, description: AuraSoundWords.footnote)
        for form in SoundsPageLive.forms { SettingsRows.add(live.formRow(form), to: forms) }
        raid(on: page)
        SettingsRows.keep(live, alive: page)
        live.wear(.gold, climbing: false)
        let page = Gtk.WeakWidget(live.waveWidget)
        DispatchQueue.global(qos: .userInitiated).async {
            AuraSpeaker.warm()
            Gtk.onMain { if let wave = page.widget { gtk_widget_queue_draw(wave) } }
        }
    }
}

extension SettingsSoundsPage {
    /// The raid's sound: one switch, and a slider each for its music and its effects.
    private static func raid(on page: UnsafeMutablePointer<GtkWidget>) {
        let group = SettingsRows.group(RaidSoundWords.title, on: page)
        SettingsRows.add(
            SettingsRows.switchRow(title: RaidSoundWords.sound, subtitle: RaidSoundWords.detail, value: RaidSpeaker.setting.enabled) { on in
                change { $0.enabled = on }
            }, to: group)
        SettingsRows.add(volume(RaidSoundWords.score, RaidSpeaker.setting.score) { share in change { $0.score = share } }, to: group)
        SettingsRows.add(volume(RaidSoundWords.effects, RaidSpeaker.setting.effects) { share in change { $0.effects = share } }, to: group)
    }

    private static func change(_ edit: (inout RaidSoundSetting) -> Void) {
        var setting = RaidSpeaker.setting
        edit(&setting)
        RaidSpeaker.save(setting)
    }

    private static func volume(_ name: String, _ value: Double, moved: @escaping @Sendable (Double) -> Void) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        let scale = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 1, 0.01)!
        adw_preferences_row_set_title(ptr(row), name)
        gtk_scale_set_draw_value(ptr(scale), 0)
        gtk_range_set_value(ptr(scale), value)
        gtk_widget_set_hexpand(scale, 1)
        gtk_widget_set_size_request(scale, 220, -1)
        gtk_widget_set_valign(scale, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(scale, name)
        let held = Gtk.WeakWidget(scale)
        Gtk.connect(UnsafeMutableRawPointer(scale), "value-changed") {
            if let scale = held.widget { moved(gtk_range_get_value(ptr(scale))) }
        }
        adw_action_row_add_suffix(ptr(row), scale)
        gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 0)
        return row
    }
}

/// What the Sounds page holds while it is open: the face, the waveform and its playhead, and the
/// form last played.
final class SoundsPageLive: @unchecked Sendable {
    static let forms: [AuraForm] = [.gold, .charged, .towering, .crimson, .azure]

    private let face = AgentsFace(size: .stage(112))
    private let name = Gtk.label("", css: "form-name", selectable: false)
    private let wave = gtk_drawing_area_new()!
    private let scale = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 1, 0.01)!
    private var chosen: AuraForm = .gold
    private var nameClass: String?
    private var moved = 0
    private var playing: (form: AuraForm, since: Double, from: Double)?
    private lazy var clock = RepeatingMotion(followsShed: false) { [weak self] in self?.step() }

    func hero() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        gtk_widget_set_margin_top(column, 28)
        gtk_widget_set_margin_bottom(column, 12)
        gtk_widget_set_halign(face.widget, GTK_ALIGN_CENTER)
        face.transforms = true
        gtk_widget_set_overflow(column, GTK_OVERFLOW_VISIBLE)
        gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_halign(name, GTK_ALIGN_CENTER)
        gtk_drawing_area_set_content_height(ptr(wave), 48)
        gtk_widget_set_hexpand(wave, 1)
        tailscode_set_accessible_hidden(wave, 1)
        installDraw()
        for child in [face.widget, name, wave] { gtk_box_append(ptr(column), child) }
        Gtk.onPrimaryRelease(face.widget) { [weak self] in
            guard let self else { return }
            self.audition(self.chosen)
        }
        return column
    }

    func volumeRow() -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_title(ptr(row), AuraSoundWords.volume)
        gtk_scale_set_draw_value(ptr(scale), 0)
        gtk_range_set_value(ptr(scale), AuraSpeaker.setting.volume)
        gtk_widget_set_hexpand(scale, 1)
        gtk_widget_set_size_request(scale, 220, -1)
        gtk_widget_set_valign(scale, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(scale, AuraSoundWords.volume)
        Gtk.connect(UnsafeMutableRawPointer(scale), "value-changed") { [weak self] in
            self?.volumeMoved()
        }
        adw_action_row_add_suffix(ptr(row), scale)
        gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 0)
        return row
    }

    func formRow(_ form: AuraForm) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_title(ptr(row), form.title ?? "")
        adw_action_row_set_subtitle(ptr(row), AuraSoundWords.character(form))
        let play = gtk_button_new_from_icon_name("media-playback-start-symbolic")!
        Gtk.addClass(play, "flat")
        Gtk.addClass(play, "circular")
        Gtk.addClass(play, "form-name-\(form)")
        gtk_widget_set_valign(play, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(play, form.title ?? "")
        tailscode_set_accessible_description(play, AuraSoundWords.character(form))
        Gtk.connect(UnsafeMutableRawPointer(play), "clicked") { [weak self] in
            self?.audition(form)
        }
        adw_action_row_add_suffix(ptr(row), play)
        adw_action_row_set_activatable_widget(ptr(row), play)
        return row
    }

    func toggled(_ on: Bool) {
        var setting = AuraSpeaker.setting
        setting.enabled = on
        AuraSpeaker.save(setting)
        if on {
            audition(chosen)
        } else {
            AuraSpeaker.shared.stop()
            playing = nil
            clock.lift()
            gtk_widget_queue_draw(wave)
        }
    }

    /// The slider stores the loudness as it goes, and once it has been still for a moment the blow
    /// is heard at it.
    private func volumeMoved() {
        var setting = AuraSpeaker.setting
        setting.volume = gtk_range_get_value(ptr(scale))
        AuraSpeaker.save(setting)
        moved += 1
        let mine = moved
        Gtk.after(350) { [weak self] in
            guard let self, self.moved == mine else { return }
            let start = AuraSoundBank.shared.ready(self.chosen)?.blowStart ?? 0
            self.audition(self.chosen, from: start)
        }
    }

    /// Plays `form` as a chat would: the face climbing into it from plain and the sound together,
    /// the waveform lighting under the playhead.
    private func audition(_ form: AuraForm, from start: Double = 0) {
        chosen = form
        wear(form, climbing: start == 0)
        AuraSpeaker.shared.audition(form, from: start, volume: gtk_range_get_value(ptr(scale)))
        playing = (form, Self.now, start)
        clock.lay(on: wave, meaning: .working)
    }

    func wear(_ form: AuraForm, climbing: Bool) {
        gtk_label_set_text(op(name), form.title ?? "")
        if let nameClass { gtk_widget_remove_css_class(name, nameClass) }
        nameClass = "form-name-\(form)"
        Gtk.addClass(name, "form-name-\(form)")
        if climbing { face.show(Self.crest(.plain), icon: nil, settled: false, seed: "sounds", finishedAt: nil) }
        face.show(Self.crest(form), icon: nil, settled: false, seed: "sounds", finishedAt: nil)
        gtk_widget_queue_draw(wave)
    }

    var waveWidget: UnsafeMutablePointer<GtkWidget> { wave }

    private static func crest(_ form: AuraForm) -> AgentCrest {
        AgentCrest(agent: .claudeCode, name: "Claude Code", maker: nil, form: form)
    }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    /// Where the playhead is in the clip, or nil once the clip has played out.
    private var head: Double? {
        guard let playing, playing.form == chosen else { return nil }
        let at = playing.from + Self.now - playing.since
        let length = AuraSoundBank.shared.ready(chosen)?.duration ?? .infinity
        return at < length ? at : nil
    }

    private func step() {
        gtk_widget_queue_draw(wave)
        if head == nil {
            playing = nil
            clock.lift()
        }
    }

    private func installDraw() {
        _ = Gtk.releaseInstalled
        let box = Unmanaged.passRetained(WaveBox(self)).toOpaque()
        gtk_drawing_area_set_draw_func(
            ptr(wave),
            { _, cr, width, height, raw in
                guard let cr, let raw else { return }
                Unmanaged<WaveBox>.fromOpaque(raw).takeUnretainedValue().page?.paint(
                    cr, width: Double(width), height: Double(height))
            }, box,
            { raw in
                guard let raw else { return }
                Unmanaged<WaveBox>.fromOpaque(raw).release()
            })
    }

    /// Handed to GTK's draw callback, which runs only on the GTK thread that made it, and holds the
    /// page weakly so a closed page is never drawn.
    private final class WaveBox: @unchecked Sendable {
        weak var page: SoundsPageLive?
        init(_ page: SoundsPageLive) { self.page = page }
    }

    /// The clip as bars, dim, lit in the form's glow up to where the playhead is, with the blow
    /// marked.
    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        guard let clip = AuraSoundBank.shared.ready(chosen), width > 0 else { return }
        var ink = GdkRGBA()
        gtk_widget_get_color(wave, &ink)
        let glow = chosen.callout(dark: true).glow
        let bar = 3.0, gap = 2.0
        let peaks = clip.peaks(max(1, Int((width + gap) / (bar + gap))))
        let head = self.head.map { width * $0 / clip.duration } ?? -1
        for (index, peak) in peaks.enumerated() {
            let x = Double(index) * (bar + gap)
            let tall = max(bar, pow(peak, 0.7) * height)
            if x <= head {
                cairo_set_source_rgba(cr, glow.red, glow.green, glow.blue, 1)
            } else {
                cairo_set_source_rgba(cr, Double(ink.red), Double(ink.green), Double(ink.blue), 0.25)
            }
            cairo_rectangle(cr, x, (height - tall) / 2, bar, tall)
            cairo_fill(cr)
        }
        cairo_set_source_rgba(cr, glow.red, glow.green, glow.blue, 0.55)
        cairo_rectangle(cr, width * clip.impact / clip.duration - 1, 0, 2, height)
        cairo_fill(cr)
    }
}
