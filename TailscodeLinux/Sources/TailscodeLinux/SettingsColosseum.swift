import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The Colosseum as Settings shows it: Core's own list of what there is to choose, the same rows the
/// phone and the Mac show. A choice is stored at once and put on an open world at once.
enum SettingsColosseum {
    /// More choices than this fold into a list, where a strip of buttons would leave no room for words.
    private static let longestStrip = 4

    nonisolated(unsafe) private static var heading: Gtk.WeakWidget?
    nonisolated(unsafe) private static var first: Gtk.WeakWidget?

    @discardableResult
    static func add(to page: UnsafeMutablePointer<GtkWidget>) -> [UnsafeMutablePointer<GtkWidget>] {
        let group = SettingsRows.group(
            "Colosseum", on: page,
            description: Localized.text("Your agents in a fight, where each blow they land is work they did. Kept on this machine."))
        adw_preferences_group_set_header_suffix(ptr(group), FeatureGuideView.button { .colosseum })
        let style = Preferences.colosseumStyle
        let rows = ColosseumSetting.allCases.map { row(for: $0, in: style) }
        for row in rows { SettingsRows.add(row, to: group) }
        addSound(to: page)
        heading = Gtk.WeakWidget(group)
        first = rows.first.map { Gtk.WeakWidget($0) }
        return rows
    }

    private static func row(for setting: ColosseumSetting, in style: ColosseumStyle) -> UnsafeMutablePointer<GtkWidget> {
        let options = setting.choices, chosen = setting.chosen(in: style)
        let choose: @Sendable (Int) -> Void = { index in Gtk.onMain { choose(index, of: setting) } }
        if options.isEmpty {
            return SettingsRows.switchRow(title: setting.title, subtitle: setting.note, value: chosen == 1) { choose($0 ? 1 : 0) }
        }
        let make = options.count > longestStrip ? SettingsRows.comboRow : SettingsRows.segmentedRow
        return make(setting.title, setting.note, options, chosen, choose)
    }

    /// The raid's sound: one switch, and a slider each for its music and its effects.
    private static func addSound(to page: UnsafeMutablePointer<GtkWidget>) {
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

    static func choose(_ index: Int, of setting: ColosseumSetting) {
        let was = Preferences.colosseumStyle, style = setting.choosing(index, in: was)
        guard style != was else { return }
        Preferences.setColosseumStyle(style)
        ColosseumDoor.shared?.restyle()
    }

    /// Brings the group to the top of the page once Settings is up, and gives its first row the focus.
    static func reveal() {
        Gtk.after(250) {
            Gtk.onMain {
                if let group = heading?.widget { scroll(to: group) }
                if let row = first?.widget { gtk_widget_grab_focus(row) }
            }
        }
    }

    /// Moves the page's scrolled window so the group's title, or the row given, is at its top edge.
    static func scroll(to group: UnsafeMutablePointer<GtkWidget>) {
        guard let window = gtk_widget_get_ancestor(group, gtk_scrolled_window_get_type()),
            let viewport = gtk_scrolled_window_get_child(op(window)), let content = gtk_viewport_get_child(op(viewport)),
            let adjustment = gtk_scrolled_window_get_vadjustment(op(window))
        else { return }
        var x = 0.0
        var y = 0.0
        guard gtk_widget_translate_coordinates(group, content, 0, 0, &x, &y) != 0 else { return }
        gtk_adjustment_set_value(adjustment, max(0, y - 12))
    }
}
