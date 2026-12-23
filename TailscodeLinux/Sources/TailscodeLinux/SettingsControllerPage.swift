import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The Controller page: the pad that is connected as a live picture, how it is read, and what every button
/// does, each changed by pressing the button it is to have.
enum SettingsControllerPage {
    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        let live = ControllerPageLive(context)
        live.build(on: page)
        SettingsRows.keep(live, alive: page)
        live.watch()
    }
}

/// What the page holds while it is open.
final class ControllerPageLive: @unchecked Sendable {
    private let context: SettingsContext
    private let picture = PadPictureArea()
    private var map = PadMapFile.load()
    private var ear: PadHub.Listening?
    private var padGroup: Gtk.WeakWidget?
    private var padRow: Gtk.WeakWidget?
    private var lackRow: Gtk.WeakWidget?
    private var waysGroup: Gtk.WeakWidget?
    private var needs: [Gtk.WeakWidget] = []
    private var keys: [(id: String, row: Gtk.WeakWidget, keys: Gtk.WeakWidget?)] = []
    private var restoreRow: Gtk.WeakWidget?

    init(_ context: SettingsContext) { self.context = context }

    func build(on page: UnsafeMutablePointer<GtkWidget>) {
        let group = SettingsRows.group(PadWords.title, on: page)
        padGroup = Gtk.WeakWidget(group)
        adw_preferences_group_add(ptr(group), picture.make())
        let row = adw_action_row_new()!
        padRow = Gtk.WeakWidget(row)
        SettingsRows.add(row, to: group)
        let lack = lackingRow()
        lackRow = Gtk.WeakWidget(lack)
        SettingsRows.add(lack, to: group)

        let ways = SettingsRows.group(nil, on: page), setting = Preferences.pad
        waysGroup = Gtk.WeakWidget(ways)
        SettingsRows.add(
            SettingsRows.switchRow(title: PadWords.switchTitle, subtitle: PadWords.switchDetail, value: setting.isOn) { [weak self] value in
                self?.change { $0.isOn = value }
            }, to: ways)
        let more = [
            SettingsRows.switchRow(title: PadWords.swapsTitle, subtitle: PadWords.swapsDetail, value: setting.swaps) { [weak self] value in
                self?.change { $0.swaps = value }
            },
            SettingsRows.segmentedRow(
                title: PadWords.reachTitle, subtitle: PadWords.reachDetail, options: PadReach.allCases.map(\.title),
                selected: PadReach.allCases.firstIndex(of: setting.reach) ?? 1
            ) { [weak self] index in self?.change { $0.reach = PadReach.allCases[index] } },
            SettingsRows.switchRow(title: PadWords.rumblesTitle, subtitle: PadWords.rumblesDetail, value: setting.rumbles) { [weak self] value in
                self?.change { $0.rumbles = value }
            },
        ]
        for row in more {
            SettingsRows.add(row, to: ways)
            needs.append(Gtk.WeakWidget(row))
        }
        for (index, section) in PadMapEditor.sections().enumerated() {
            let group = SettingsRows.group(section.group.title, on: page, description: index == 0 ? PadWords.buttonsDetail : nil)
            for definition in section.definitions { SettingsRows.add(actionRow(definition), to: group) }
            needs.append(Gtk.WeakWidget(group))
        }
        let last = SettingsRows.group(nil, on: page, description: PadWords.file)
        let restore = SettingsRows.buttonRow(PadWords.restoreAll, label: PadWords.restore) { [weak self] in
            self?.write(Dictionary(uniqueKeysWithValues: PadRegistry.all.map { ($0.id, .restoreDefault) }))
        }
        restoreRow = Gtk.WeakWidget(restore)
        SettingsRows.add(restore, to: last)
        needs.append(Gtk.WeakWidget(last))
        showPad()
        showKeys()
        showNeeds()
    }

    /// Hears a pad come and go for as long as the page is there, and SDL3 having been found.
    func watch() {
        let hear: @Sendable () -> Void = { [weak self] in Gtk.onMain { [weak self] in self?.showPad(); self?.showKeys() } }
        ear = PadHub.shared.listen { event in
            switch event.kind {
            case .arrived, .left: hear()
            default: break
            }
        }
        PadSource.shared.onStanding(hear)
    }

    /// Said in place of the pad on a machine without SDL3: what is missing, and its name to copy.
    private func lackingRow() -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_title(ptr(row), PadWords.noLibrary)
        adw_action_row_set_subtitle(ptr(row), PadWords.noLibraryDetail(PadLibrary.package))
        let again = Gtk.button(PadWords.lookAgain, css: ["flat"]) { PadSource.shared.start(Preferences.pad) }
        gtk_widget_set_valign(again, GTK_ALIGN_CENTER)
        adw_action_row_add_suffix(ptr(row), again)
        let copy = Gtk.button(Localized.text("Copy"), css: ["flat"]) { [weak self] in
            if let row = self?.lackRow?.widget { gdk_clipboard_set_text(gtk_widget_get_clipboard(row), PadLibrary.package) }
            self?.context.toast(Localized.text("Copied"))
        }
        gtk_widget_set_valign(copy, GTK_ALIGN_CENTER)
        adw_action_row_add_suffix(ptr(row), copy)
        return row
    }

    private func actionRow(_ definition: PadDefinition) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!, id = definition.id
        adw_preferences_row_set_title(ptr(row), definition.title)
        gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 1)
        Gtk.connect(UnsafeMutableRawPointer(row), "activated") { [weak self] in Gtk.onMain { [weak self] in self?.record(id, keeps: false) } }
        let place = Gtk.WeakWidget(row)
        Gtk.onRightClick(row) { [weak self] x, y in
            Gtk.onMain { [weak self] in if let row = place.widget { self?.offer(id, on: row, x, y) } }
        }
        keys.append((id, Gtk.WeakWidget(row), nil))
        return row
    }

    private func showPad() {
        let pad = PadHub.shared.pad, standing = PadSource.shared.reading
        picture.show(pad)
        var lacks = false
        if pad == nil {
            switch standing {
            case .missing: lacks = true
            case .refused(let why):
                lacks = true
                if let row = lackRow?.widget { adw_action_row_set_subtitle(ptr(row), why) }
            case .off, .ready: break
            }
        }
        if let row = lackRow?.widget { gtk_widget_set_visible(row, lacks ? 1 : 0) }
        guard let row = padRow?.widget else { return }
        gtk_widget_set_visible(row, lacks ? 0 : 1)
        adw_preferences_row_set_use_markup(ptr(row), 0)
        adw_preferences_row_set_title(ptr(row), pad?.name ?? PadWords.none)
        let facts = pad.map { [PadWords.connected, $0.battery.map(PadWords.battery)].compactMap { $0 }.joined(separator: " · ") }
        adw_action_row_set_subtitle(ptr(row), facts.map { $0 + "\n" + PadWords.pressSomething } ?? PadWords.noneDetail)
        if let ways = waysGroup?.widget { adw_preferences_group_set_description(ptr(ways), pad?.canRumble == false ? PadWords.noRumble : nil) }
    }

    /// Writes beside every action what it comes on now.
    private func showKeys() {
        let kind = PadHub.shared.pad?.kind ?? .xbox
        for index in keys.indices {
            guard let row = keys[index].row.widget else { continue }
            if let old = keys[index].keys?.widget { adw_action_row_remove(ptr(row), old) }
            let presses = Self.presses(of: keys[index].id, in: map), line = PadKeys.widget(presses, on: kind)
            adw_action_row_add_suffix(ptr(row), line)
            keys[index].keys = Gtk.WeakWidget(line)
            tailscode_set_accessible_description(row, PadKeys.spoken(presses, on: kind))
        }
        let isCustomized = PadRegistry.all.contains { PadMapEditor.isCustomized($0.id, in: map) }
        if let row = restoreRow?.widget { gtk_widget_set_sensitive(row, isCustomized ? 1 : 0) }
    }

    private func showNeeds() {
        let isOn = Preferences.pad.isOn
        for need in needs { if let widget = need.widget { gtk_widget_set_visible(widget, isOn ? 1 : 0) } }
    }

    private static func presses(of id: String, in map: PadMap) -> [PadPress] {
        var seen: Set<PadPress> = []
        return (map.specs[id] ?? []).compactMap { PadPress.parse($0)?.press }.filter { seen.insert($0).inserted }
    }

    private func change(_ setting: (inout PadSetting) -> Void) {
        var now = Preferences.pad
        setting(&now)
        guard now != Preferences.pad else { return }
        Preferences.pad = now
        PadDriver.shared.adopt()
        showNeeds()
    }

    private func offer(_ id: String, on row: UnsafeMutablePointer<GtkWidget>, _ x: Double, _ y: Double) {
        func item(_ title: String, _ deed: @escaping (ControllerPageLive) -> Void) -> (title: String, detail: String?, action: @Sendable () -> Void) {
            nonisolated(unsafe) let deed = deed
            return (title, nil, { [weak self] in Gtk.onMain { [weak self] in if let self { deed(self) } } })
        }
        var rows = [item(PadWords.change) { $0.record(id, keeps: false) }, item(PadWords.add) { $0.record(id, keeps: true) }]
        if PadMapEditor.isCustomized(id, in: map) { rows.append(item(PadWords.restore) { $0.write([id: .restoreDefault]) }) }
        if let changes = PadMapEditor.clearing(id, in: map) { rows.append(item(PadWords.clear) { $0.write(changes) }) }
        Gtk.contextMenu(on: row, x: x, y: y, rows: rows)
    }

    private func record(_ id: String, keeps: Bool) {
        PadRecorder.present(over: context.window.widget, for: id, keeps: keeps, in: map, on: PadHub.shared.pad?.kind ?? .xbox) { [weak self] changes in
            self?.write(changes)
        }
    }

    func write(_ changes: [String: PadMapFile.Change]) {
        do {
            try PadMapFile.write(changes)
        } catch {
            context.toast(PadWords.notSaved)
            return
        }
        map = PadMapFile.load()
        PadDriver.shared.adopt()
        showKeys()
    }
}

/// What this machine calls the library that reads controllers.
enum PadLibrary {
    static let package: String = {
        let said = (try? String(contentsOfFile: "/etc/os-release", encoding: .utf8)) ?? ""
        let families = said.split(separator: "\n").filter { $0.hasPrefix("ID=") || $0.hasPrefix("ID_LIKE=") }.joined(separator: " ").lowercased()
        if families.contains("debian") || families.contains("ubuntu") { return "libsdl3-0" }
        if families.contains("fedora") || families.contains("rhel") || families.contains("suse") { return "SDL3" }
        return "sdl3"
    }()
}

/// The window that waits for the button something is to have, and asks before it takes one from something else.
final class PadRecorder: @unchecked Sendable {
    private let map: PadMap
    private let kind: PadKind
    private let done: ([String: PadMapFile.Change]) -> Void
    private var recording: PadRecording?
    private var taking: [String: PadMapFile.Change]?
    private var showing: PadPress?
    private let window: Gtk.WeakWidget
    private let detail = Gtk.label(PadWords.recordingDetail, css: "dim-label", wrap: true, selectable: false)
    private let keys = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    private let left = gtk_progress_bar_new()!
    private let take: UnsafeMutablePointer<GtkWidget>

    static func present(
        over parent: UnsafeMutablePointer<GtkWidget>?, for id: String, keeps: Bool, in map: PadMap, on kind: PadKind,
        done: @escaping ([String: PadMapFile.Change]) -> Void
    ) {
        let title = PadRegistry.definition(id)?.title ?? id
        let (window, content, actions) = Dialogs.windowWithActions(title: title, parent: parent, width: 420)
        let recorder = PadRecorder(in: map, on: kind, window: window, done: done)
        recorder.build(title, content, actions)
        SettingsRows.keep(recorder, alive: window)
        gtk_window_present(ptr(window))
        recorder.recording = PadRecording(for: id, keeps: keeps)
        recorder.beat()
    }

    private init(in map: PadMap, on kind: PadKind, window: UnsafeMutablePointer<GtkWidget>, done: @escaping ([String: PadMapFile.Change]) -> Void) {
        (self.map, self.kind, self.done, self.window) = (map, kind, done, Gtk.WeakWidget(window))
        take = gtk_button_new_with_label(PadWords.takeIt)!
    }

    private func build(_ title: String, _ content: UnsafeMutablePointer<GtkWidget>, _ actions: UnsafeMutablePointer<GtkWidget>) {
        let heading = Gtk.label(PadWords.recording(title), css: "title-3", wrap: true, selectable: false)
        for label in [heading, detail] {
            gtk_label_set_justify(op(label), GTK_JUSTIFY_CENTER)
            gtk_label_set_xalign(op(label), 0.5)
        }
        gtk_widget_set_size_request(keys, -1, 56)
        gtk_widget_set_halign(keys, GTK_ALIGN_CENTER)
        gtk_progress_bar_set_fraction(op(left), 1)
        for part in [heading, detail, keys, left] { gtk_box_append(ptr(content), part) }
        Gtk.addClass(take, "suggested-action")
        gtk_widget_set_visible(take, 0)
        Gtk.connect(UnsafeMutableRawPointer(take), "clicked") { [weak self] in Gtk.onMain { [weak self] in self?.finish() } }
        gtk_box_append(ptr(actions), Gtk.button(Localized.text("Cancel"), css: ["flat"]) { [weak self] in Gtk.onMain { [weak self] in self?.close() } })
        gtk_box_append(ptr(actions), take)
        say(nil, isFirst: true)
    }

    private func beat() {
        guard window.widget != nil, recording != nil else { return }
        switch recording?.step(in: map) {
        case .waiting(let press, let share):
            say(press ?? showing)
            gtk_progress_bar_set_fraction(op(left), share)
        case .refused(let why):
            tell(why)
            say(nil)
            PadHub.shared.rumble(.refuse)
        case .offered(.free(let press, let changes)):
            say(press)
            taking = changes
            return finish()
        case .offered(.taken(let press, let owners, let changes)):
            say(press)
            taking = changes
            return ask(owners.map(\.title))
        case .offered(.refused), nil: break
        case .lapsed: return close()
        }
        Gtk.after(33) { [weak self] in Gtk.onMain { [weak self] in self?.beat() } }
    }

    /// Others have it: the pad works again, so either answer can be given with it.
    private func ask(_ owners: [String]) {
        recording = nil
        tell(PadWords.has(owners))
        gtk_widget_set_visible(left, 0)
        gtk_widget_set_visible(take, 1)
        gtk_widget_grab_focus(take)
        PadDriver.shared.stand(on: take)
    }

    private func finish() {
        guard let taking else { return }
        recording = nil
        PadHub.shared.rumble(.settled)
        close()
        done(taking)
    }

    private func close() {
        recording = nil
        if let widget = window.widget { gtk_window_destroy(ptr(widget)) }
    }

    private func tell(_ words: String) {
        gtk_label_set_text(op(detail), words)
        gtk_widget_remove_css_class(detail, "dim-label")
    }

    private func say(_ press: PadPress?, isFirst: Bool = false) {
        guard isFirst || press != showing else { return }
        showing = press
        Gtk.removeChildren(of: keys)
        gtk_box_append(ptr(keys), PadKeys.widget(press.map { [$0] } ?? [], on: kind, none: "…", size: 1.8))
    }
}
