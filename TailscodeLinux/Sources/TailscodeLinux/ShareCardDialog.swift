import CAdw
import CGtkShim
import Dispatch
import Foundation
import TailscodeCore

/// The picture as it will leave, before it leaves. Sharing a picture nobody has seen is a guess,
/// so the clipboard and the file dialog are reached through this window: the format (a post X
/// shows whole, a square, a portrait, the full-length column), a preset for the month as a whole,
/// a chip for every module the account can fill with its own one-value reading, the price switch,
/// the look, and the picture itself, redrawn off the GTK thread a moment after anything changes.
/// The choice is remembered per device; nothing in the panel behind changes, because the share
/// dresses the picture only.
final class ShareCardDialog: @unchecked Sendable {
    private static let redrawDelay: UInt32 = 120
    private static let exportScale: Double = 2

    private let analytics: UsageAnalytics
    private let package: AnalyticsShare
    private let slot: UnsafeMutablePointer<GtkWidget>
    private let note: UnsafeMutablePointer<GtkWidget>
    private let pricesLabel: UnsafeMutablePointer<GtkWidget>
    private let pricesSwitch = gtk_switch_new()!
    private var stylePicker: UnsafeMutablePointer<GtkWidget>?
    private var formatButtons: [ShareFormat: UnsafeMutablePointer<GtkWidget>] = [:]
    private var presetButtons: [String: UnsafeMutablePointer<GtkWidget>] = [:]
    private var chips: [ShareModule: UnsafeMutablePointer<GtkWidget>] = [:]
    private var factLabels: [ShareModule: UnsafeMutablePointer<GtkWidget>] = [:]
    private var window: UnsafeMutablePointer<GtkWidget>?
    private var updating = false
    private var closed = false
    private var generation = 0
    private var surpriseTurns: UInt64 = 0
    private var pendingKey: RenderKey?
    private var installedKey: RenderKey?
    private var exported: (key: RenderKey, data: Data)?
    private var isExporting = false
    private var waitingExports: [(key: RenderKey, done: @Sendable (Data?) -> Void)] = []

    private(set) var selection: ShareSelection
    private(set) var previewSize: (width: Int, height: Int)?
    private(set) var previewPNG: Data?
    private(set) var previewRevision = 0
    private(set) var offers: [String] = []

    private struct RenderKey: Equatable, Sendable {
        let selection: ShareSelection
        let dark: Bool
    }

    private struct RenderedCard: Sendable {
        let png: Data
        let width: Int
        let height: Int
    }

    @discardableResult
    static func present(
        _ analytics: UsageAnalytics, parent: UnsafeMutablePointer<GtkWidget>?,
        selection: ShareSelection = ShareSelectionStore.load()
    ) -> ShareCardDialog {
        let dialog = ShareCardDialog(analytics, selection: selection)
        dialog.build(parent: parent)
        return dialog
    }

    var hasPreview: Bool { gtk_widget_get_first_child(slot) != nil }

    var fit: ShareFit { selection.fit(analytics) }

    var caption: String { package.caption(selection) }

    var altText: String { package.altText(selection) }

    var isMoneyShown: Bool { selection.money == .shown }

    func close() {
        guard let window, !closed else { return }
        gtk_window_destroy(ptr(window))
    }

    func isEnabled(_ module: ShareModule) -> Bool {
        guard let chip = chips[module] else { return false }
        return gtk_widget_get_sensitive(chip) != 0
    }

    func isOn(_ module: ShareModule) -> Bool {
        guard let chip = chips[module] else { return false }
        return gtk_toggle_button_get_active(ptr(chip)) != 0
    }

    func chipFact(_ module: ShareModule) -> String? { package.chipFacts[module] }

    func chipFactText(_ module: ShareModule) -> String? {
        guard let label = factLabels[module], let text = gtk_label_get_text(op(label)) else {
            return nil
        }
        return String(cString: text)
    }

    var pricesTitle: String {
        guard let text = gtk_label_get_text(op(pricesLabel)) else { return "" }
        return String(cString: text)
    }

    func presetReason(_ id: String) -> String? {
        guard let preset = SharePreset.named(id) else { return nil }
        return unavailableReason(for: preset)
    }

    @discardableResult
    func setMoney(_ money: ShareMoney) -> Bool {
        guard money != selection.money else { return false }
        selection.money = money
        remember()
        refreshControls()
        scheduleRedraw()
        return true
    }

    @discardableResult
    func applyPreset(_ id: String) -> Bool {
        guard let preset = SharePreset.named(id) else { return false }
        if let reason = unavailableReason(for: preset) {
            show(note: reason)
            return false
        }
        selection.apply(preset, in: analytics)
        remember()
        refreshControls()
        scheduleRedraw()
        return true
    }

    @discardableResult
    func applySurprise(seed: UInt64) -> [ShareModule] {
        let roll = ShareSurprise.roll(
            for: analytics, format: selection.format, seed: seed, current: fit.shown)
        guard !roll.modules.isEmpty else { return [] }
        selection.apply(roll.modules, money: roll.money, in: analytics)
        remember()
        refreshControls()
        scheduleRedraw()
        return fit.shown
    }

    private init(_ analytics: UsageAnalytics, selection: ShareSelection) {
        self.analytics = analytics
        self.package = AnalyticsShare(analytics)
        self.selection = selection
        slot = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        note = Gtk.label("", css: "dim-label", wrap: true, selectable: false)
        pricesLabel = Gtk.label("", css: "dim-label", selectable: false)
    }

    private func build(parent: UnsafeMutablePointer<GtkWidget>?) {
        let (made, content, actions) = Dialogs.windowWithActions(
            title: Localized.text("Share card"), parent: parent, width: 780)
        window = made
        gtk_window_set_default_size(ptr(made), 780, 900)

        gtk_box_append(ptr(content), formatRow())
        gtk_box_append(ptr(content), presetRow())
        gtk_box_append(ptr(content), moduleRow())
        gtk_widget_set_visible(note, 0)
        gtk_box_append(ptr(content), note)
        gtk_box_append(ptr(content), styleRow())

        gtk_widget_set_hexpand(slot, 1)
        gtk_box_append(ptr(content), slot)

        let retained = Unmanaged.passRetained(self).toOpaque()
        g_object_set_data_full(
            ptr(made), "tailscode-share-card", retained,
            { raw in
                guard let raw else { return }
                let dialog = Unmanaged<ShareCardDialog>.fromOpaque(raw).takeRetainedValue()
                dialog.closed = true
            })

        let windowHold = Gtk.WeakWidget(made)
        let captionButton = Gtk.button(Localized.text("Copy caption")) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                Gtk.copyToClipboard(self.caption)
            }
        }
        let copy = Gtk.button(Localized.text("Copy card")) { [weak self] in
            Gtk.onMain { [weak self] in self?.copyCard() }
        }
        let save = Gtk.button(Localized.text("Save image…")) { [weak self] in
            Gtk.onMain { [weak self] in self?.saveCard(window: windowHold) }
        }
        let close = Gtk.button(Localized.text("Close"), css: ["suggested-action"]) {
            guard let raw = windowHold.widget else { return }
            gtk_window_destroy(ptr(raw))
        }
        close.closesItsWindow()
        for button in [captionButton, copy, save, close] { gtk_box_append(ptr(actions), button) }
        offers = [
            Localized.text("Copy caption"), Localized.text("Copy card"),
            Localized.text("Save image…"), Localized.text("Close"),
        ]
        Gtk.onKey(made) { keyval, _ in
            guard keyval == Keymap.escape else { return false }
            guard let raw = windowHold.widget else { return true }
            gtk_window_destroy(ptr(raw))
            return true
        }
        refreshControls()
        gtk_window_present(ptr(made))
        scheduleRedraw(immediately: true)
    }

    private func formatRow() -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        gtk_box_append(ptr(row), Gtk.label(Localized.text("Format"), css: "dim-label", selectable: false))
        let group = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(group, "linked")
        var lead: UnsafeMutablePointer<GtkWidget>?
        for format in ShareFormat.allCases {
            let button = gtk_toggle_button_new_with_label(format.title)!
            if let lead { gtk_toggle_button_set_group(ptr(button), ptr(lead)) } else { lead = button }
            Tip.set(button, format.tagline)
            tailscode_set_accessible_label(button, format.title)
            tailscode_set_accessible_description(button, format.tagline)
            let hold = Gtk.WeakWidget(button)
            Gtk.connect(UnsafeMutableRawPointer(button), "toggled") { [weak self] in
                guard let self, !self.updating, let raw = hold.widget,
                    gtk_toggle_button_get_active(ptr(raw)) != 0
                else { return }
                Gtk.onMain { [weak self] in self?.choose(format) }
            }
            formatButtons[format] = button
            gtk_box_append(ptr(group), button)
        }
        gtk_box_append(ptr(row), group)
        return row
    }

    private func presetRow() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_box_append(
            ptr(column), Gtk.label(Localized.text("Presets"), css: "dim-label", selectable: false))
        var buttons: [UnsafeMutablePointer<GtkWidget>] = []
        for preset in SharePreset.all {
            let button = gtk_button_new()!
            let content = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
            gtk_box_append(ptr(content), gtk_image_new_from_icon_name(Self.icon(preset))!)
            gtk_box_append(ptr(content), gtk_label_new(preset.title)!)
            gtk_button_set_child(ptr(button), content)
            tailscode_set_accessible_label(button, preset.title)
            tailscode_set_accessible_description(button, preset.tagline)
            let hold = Gtk.WeakWidget(button)
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self, hold.widget != nil else { return }
                    self.applyPreset(preset.id)
                }
            }
            presetButtons[preset.id] = button
            buttons.append(button)
        }
        let surprise = gtk_button_new()!
        let content = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_box_append(
            ptr(content), gtk_image_new_from_icon_name("media-playlist-shuffle-symbolic")!)
        gtk_box_append(ptr(content), gtk_label_new(ShareSurprise.title)!)
        gtk_button_set_child(ptr(surprise), content)
        Tip.set(surprise, ShareSurprise.hint)
        tailscode_set_accessible_label(surprise, ShareSurprise.title)
        tailscode_set_accessible_description(
            surprise, ShareSurprise.hint)
        Gtk.connect(UnsafeMutableRawPointer(surprise), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, !self.closed else { return }
                self.applySurprise(seed: self.nextSurpriseSeed())
            }
        }
        buttons.append(surprise)
        gtk_box_append(ptr(column), Gtk.wrapRow(buttons, spacing: 6))
        return column
    }

    private func moduleRow() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_box_append(ptr(column), Gtk.label(Localized.text("Modules"), css: "dim-label", selectable: false))
        let flow = gtk_flow_box_new()!
        gtk_flow_box_set_selection_mode(op(flow), GTK_SELECTION_NONE)
        gtk_flow_box_set_max_children_per_line(op(flow), 6)
        gtk_flow_box_set_column_spacing(op(flow), 6)
        gtk_flow_box_set_row_spacing(op(flow), 6)
        gtk_flow_box_set_homogeneous(op(flow), 0)
        for module in ShareModule.selectable {
            let chip = gtk_toggle_button_new()!
            let content = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
            gtk_box_append(ptr(line), gtk_image_new_from_icon_name(Self.icon(module))!)
            gtk_box_append(ptr(line), gtk_label_new(module.title)!)
            gtk_box_append(ptr(content), line)
            let fact = Gtk.label("", css: "dim-label", selectable: false)
            Self.tabular(fact)
            gtk_widget_set_visible(fact, 0)
            gtk_box_append(ptr(content), fact)
            gtk_button_set_child(ptr(chip), content)
            tailscode_set_accessible_label(chip, module.title)
            let hold = Gtk.WeakWidget(chip)
            Gtk.connect(UnsafeMutableRawPointer(chip), "toggled") { [weak self] in
                guard let self, !self.updating, hold.widget != nil else { return }
                Gtk.onMain { [weak self] in self?.press(module) }
            }
            chips[module] = chip
            factLabels[module] = fact
            gtk_flow_box_append(op(flow), chip)
        }
        gtk_box_append(ptr(column), flow)
        return column
    }

    private func styleRow() -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(row), Gtk.label(Localized.text("Card style"), css: "dim-label", selectable: false))
        let model = gtk_string_list_new(nil)!
        for candidate in CardStyle.all { gtk_string_list_append(model, candidate.name) }
        let picker = gtk_drop_down_new(OpaquePointer(UnsafeMutableRawPointer(model)), nil)!
        Tip.set(picker, Localized.text("Card style"))
        tailscode_set_accessible_label(picker, Localized.text("Card style"))
        let hold = Gtk.WeakWidget(picker)
        Gtk.onNotify(UnsafeMutableRawPointer(picker), property: "selected") { [weak self] in
            guard let self, let raw = hold.widget, !self.updating else { return }
            let selected = Int(gtk_drop_down_get_selected(op(raw)))
            guard CardStyle.all.indices.contains(selected) else { return }
            let picked = CardStyle.all[selected]
            guard picked.id != self.selection.style.id else { return }
            self.selection.style = picked
            CardStyleSelection.set(picked)
            SettingsFile.capture()
            self.scheduleRedraw()
        }
        stylePicker = picker
        gtk_box_append(ptr(row), picker)
        let gap = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(gap, 1)
        gtk_box_append(ptr(row), gap)
        gtk_widget_set_valign(pricesLabel, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(row), pricesLabel)
        gtk_widget_set_valign(pricesSwitch, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(pricesSwitch, Localized.text("Prices"))
        gtk_box_append(ptr(row), pricesSwitch)
        Gtk.onNotify(UnsafeMutableRawPointer(pricesSwitch), property: "active") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, !self.updating else { return }
                let shown = gtk_switch_get_active(op(self.pricesSwitch)) != 0
                self.setMoney(shown ? .shown : .hidden)
            }
        }
        return row
    }

    func choose(_ format: ShareFormat) {
        guard format != selection.format else { return }
        selection.format = format
        selection.style = CardStyleSelection.current(for: format)
        remember()
        refreshControls()
        scheduleRedraw()
    }

    func press(_ module: ShareModule) {
        let outcome = selection.toggle(module, in: analytics)
        remember()
        refreshControls()
        if case .refused(let reason) = outcome {
            show(note: reason)
            return
        }
        scheduleRedraw()
    }

    private func remember() {
        ShareSelectionStore.save(selection)
        SettingsFile.capture()
    }

    private func unavailableReason(for preset: SharePreset) -> String? {
        guard !preset.isAvailable(in: analytics) else { return nil }
        return ShareModule.local.unavailableReason(in: analytics)
    }

    private func nextSurpriseSeed() -> UInt64 {
        surpriseTurns &+= 1
        let clock = UInt64(Date().timeIntervalSince1970 * 1_000)
        return clock &* 6_364_136_223_846_793_005 &+ surpriseTurns
    }

    private func show(note text: String?) {
        guard let text, !text.isEmpty else {
            gtk_widget_set_visible(note, 0)
            return
        }
        gtk_label_set_text(op(note), text)
        gtk_widget_set_visible(note, 1)
    }

    private func refreshControls() {
        updating = true
        defer { updating = false }
        for (format, button) in formatButtons {
            gtk_toggle_button_set_active(ptr(button), format == selection.format ? 1 : 0)
        }
        for preset in SharePreset.all {
            guard let button = presetButtons[preset.id] else { continue }
            let reason = unavailableReason(for: preset)
            gtk_widget_set_sensitive(button, reason == nil ? 1 : 0)
            Tip.set(button, reason ?? preset.tagline)
            tailscode_set_accessible_description(button, reason ?? preset.tagline)
        }
        let current = fit
        for module in ShareModule.selectable {
            guard let chip = chips[module] else { continue }
            let state = current.state(of: module)
            let on: Bool
            var reason: String?
            switch state {
            case .on:
                on = true
            case .off:
                on = false
            case .blocked(let why):
                on = false
                reason = why
            }
            gtk_toggle_button_set_active(ptr(chip), on ? 1 : 0)
            gtk_widget_set_sensitive(chip, reason == nil ? 1 : 0)
            let fact = package.chipFacts[module]
            if let label = factLabels[module] {
                gtk_label_set_text(op(label), fact ?? "")
                gtk_widget_set_visible(label, fact == nil ? 0 : 1)
            }
            let tip = reason ?? module.title
            Tip.set(chip, fact.map { "\(tip) · \($0)" } ?? tip)
            tailscode_set_accessible_description(chip, reason ?? fact ?? "")
        }
        if let picker = stylePicker {
            let index = CardStyle.all.firstIndex { $0.id == selection.style.id } ?? 0
            gtk_drop_down_set_selected(op(picker), guint(index))
        }
        gtk_label_set_text(op(pricesLabel), selection.money.title)
        gtk_switch_set_active(op(pricesSwitch), selection.money == .shown ? 1 : 0)
        tailscode_set_accessible_description(pricesSwitch, selection.money.title)
        show(note: current.note)
    }

    private func scheduleRedraw(immediately: Bool = false) {
        generation += 1
        let mine = generation
        if immediately {
            renderPreview(generation: mine)
            return
        }
        Gtk.after(Self.redrawDelay) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, !self.closed, mine == self.generation else { return }
                self.renderPreview(generation: mine)
            }
        }
    }

    /// The preview is drawn off the GTK thread at the card's own logical size, a quarter of the
    /// pixels the copy will carry, and only the bytes come back: the picture already on screen
    /// stays until the new one is ready, so a press never blanks it, and a selection identical to
    /// the one installed draws nothing at all.
    private func renderPreview(generation mine: Int) {
        guard !closed, mine == generation else { return }
        let key = renderKey
        guard key != installedKey, key != pendingKey else { return }
        pendingKey = key
        let share = package
        let selection = self.selection
        let dark = key.dark
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let rendered = AnalyticsCardRenderer.render(
                share, selection: selection, scale: 1, dark: dark
            ).flatMap { poster in
                poster.png.map {
                    RenderedCard(png: $0, width: poster.width, height: poster.height)
                }
            }
            Gtk.onMain { [weak self] in
                guard let self else { return }
                if self.pendingKey == key { self.pendingKey = nil }
                guard !self.closed, key == self.renderKey, let rendered else { return }
                self.installedKey = key
                self.previewPNG = rendered.png
                self.previewSize = (rendered.width, rendered.height)
                self.previewRevision += 1
                self.installPreview(rendered.png)
            }
        }
    }

    private func installPreview(_ png: Data) {
        let picture: UnsafeMutablePointer<GtkWidget>? = png.withUnsafeBytes { raw in
            guard let base = raw.baseAddress,
                let texture = tailscode_texture_from_bytes(base, gsize(png.count))
            else { return nil }
            defer { g_object_unref(UnsafeMutableRawPointer(texture)) }
            return tailscode_picture_for_texture(texture)
        }
        guard let picture else { return }
        gtk_widget_set_hexpand(picture, 1)
        Gtk.addClass(picture, "share-card-preview")
        tailscode_set_accessible_label(picture, Localized.text("Card preview"))
        tailscode_set_accessible_description(picture, altText)
        Gtk.removeChildren(of: slot)
        gtk_box_append(ptr(slot), picture)
    }

    private var renderKey: RenderKey {
        RenderKey(selection: selection, dark: MatrixTheme.palette.isDark)
    }

    private func exportPNG(_ done: @escaping @Sendable (Data?) -> Void) {
        let key = renderKey
        if let exported, exported.key == key {
            done(exported.data)
            return
        }
        guard !isExporting else {
            waitingExports.append((key, done))
            return
        }
        isExporting = true
        let share = package
        let selection = self.selection
        let dark = key.dark
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = AnalyticsCardRenderer.png(
                share, selection: selection, scale: Self.exportScale, dark: dark)
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.isExporting = false
                if let data { self.exported = (key, data) }
                done(data)
                self.drainWaitingExports(finished: key, data: data)
            }
        }
    }

    /// A Copy or Save pressed while the 2× picture is being made waits for it rather than falling
    /// on the floor; a press whose picture has moved on since it was made is asked again for the
    /// one on screen.
    private func drainWaitingExports(finished key: RenderKey, data: Data?) {
        let waiting = waitingExports
        waitingExports = []
        for waiter in waiting {
            if waiter.key == key, let data {
                waiter.done(data)
            } else {
                exportPNG(waiter.done)
            }
        }
    }

    private func copyCard() {
        let selection = self.selection
        exportPNG { [weak self] data in
            guard let self else { return }
            let text = self.package.plainText(selection)
            guard let data else {
                Gtk.copyToClipboard(text)
                return
            }
            data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                tailscode_clipboard_set_text_and_image_png(text, base, gsize(data.count))
            }
        }
    }

    private func saveCard(window hold: Gtk.WeakWidget) {
        exportPNG { [weak self] data in
            guard let self, let data, let raw = hold.widget else { return }
            Gtk.saveFile(
                parent: ptr(raw), suggestedName: self.package.filename, data: data) { _ in }
        }
    }

    private static func tabular(_ label: UnsafeMutablePointer<GtkWidget>) {
        guard let list = pango_attr_list_new() else { return }
        pango_attr_list_insert(list, pango_attr_font_features_new("tnum"))
        gtk_label_set_attributes(op(label), list)
        pango_attr_list_unref(list)
    }

    private static func icon(_ preset: SharePreset) -> String {
        if preset == SharePreset.wrapped { return "starred-symbolic" }
        if preset == SharePreset.models { return "applications-engineering-symbolic" }
        if preset == SharePreset.local { return "computer-symbolic" }
        if preset == SharePreset.spend { return "tailscode-accounts-symbolic" }
        return "view-grid-symbolic"
    }

    private static func icon(_ module: ShareModule) -> String {
        switch module {
        case .hero: return "emblem-system-symbolic"
        case .activity: return "emblem-system-symbolic"
        case .daily: return "view-continuous-symbolic"
        case .week: return "x-office-calendar-symbolic"
        case .hours: return "alarm-symbolic"
        case .local: return "computer-symbolic"
        case .providers: return "network-server-symbolic"
        case .models: return "applications-engineering-symbolic"
        case .signature: return "avatar-default-symbolic"
        case .projects: return "folder-symbolic"
        case .tools: return "applications-utilities-symbolic"
        case .tokens: return "view-grid-symbolic"
        case .records: return "starred-symbolic"
        case .insights: return "dialog-information-symbolic"
        }
    }
}
