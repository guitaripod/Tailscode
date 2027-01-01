import CAdw
import CGtkShim
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The Your model page of Settings, for somebody who has never heard of one: who writes for them now and the one
/// thing to press, what it does shown on a real turn, and every choice under that for whoever wants one. Every
/// rule and every word is Core's (`YourModelRoom`); this draws a reading and calls back.
enum SettingsYourModelPage {
    /// Opens a new chat on a server with words in its box, never sent. Set by the main window.
    nonisolated(unsafe) static var askAgent: (@Sendable (ConnectionProfile, String) -> Void)?

    /// Opens Settings on this page, for a surface that uses the model. Set by the main window.
    nonisolated(unsafe) static var open: (@Sendable () -> Void)?

    nonisolated(unsafe) private static var watch: YourModelWatch?

    /// Keeps what hangs on the filed model in step with it, whichever surface filed it: the page, the
    /// setup, the Studio's own list or Shipped search's offer.
    static func follow() {
        watch = YourModelWatch {
            SettingsFile.capture()
            Gtk.onMain {
                guard let filed = YourModelStore.current() else { return }
                followPlainWords(filed, label: filed.label ?? filed.model)
            }
        }
    }

    /// Every machine a model is looked for on: this one, each a server was added for and the painter.
    static func places() async -> [YourModelSurvey.Place] {
        YourModelSurvey.places(
            profiles: await ServerDirectory.shared.servers(), painting: ImageGenDoor.current().endpoint, thisDevice: true)
    }

    /// Where a surface that misses a model sends somebody: to this page while Tailscode can set its own model up
    /// here with one press, otherwise through the setup.
    static func setUp(parent: UnsafeMutablePointer<GtkWidget>?) {
        switch OwnModelDesk.shared.state {
        case .unfit, .unknown: YourModelSetupDialog.present(parent: parent)
        default:
            guard let open else { return YourModelSetupDialog.present(parent: parent) }
            open()
        }
    }

    /// Plain words follows a newly filed model unless the person typed an address for it, so the
    /// wall and every other use ask the same model. Says whether it moved.
    @discardableResult
    static func followPlainWords(_ filed: ImageGenHelper, label: String) -> Bool {
        guard Preferences.plainWords, Preferences.plainWordsFound || Preferences.plainWordsAddress.isEmpty,
            YourModelStore.isPrivate(filed)
        else { return false }
        Preferences.setPlainWordsAddress(YourModelStore.plainWordsAddress(filed))
        Preferences.setPlainWordsModel(filed.model)
        Preferences.setPlainWordsFound(label: label)
        SettingsPlainWords.changed()
        return true
    }

    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        let panel = YourModelPanel()
        SettingsRows.keep(panel, alive: page)
        panel.build(on: page)
        Gtk.onMain { [weak panel] in panel?.opened() }
    }
}

final class YourModelPanel: @unchecked Sendable {
    private let room = YourModelRoom(device: .linux)
    private let hero = YourModelHero()
    private let show = YourModelShowCard()
    private var drawn: YourModelRoom.Reading?
    private var page: Gtk.WeakWidget?
    private var switches: [YourModelUse: Gtk.WeakWidget] = [:]
    private var suggest: Gtk.WeakWidget?
    private var suggestButton: Gtk.WeakWidget?
    private var ownGroup: Gtk.WeakWidget?
    private var lendRow: Gtk.WeakWidget?
    private var removeRow: Gtk.WeakWidget?
    private var writersGroup: Gtk.WeakWidget?
    private var writerRows: [Gtk.WeakWidget] = []
    private var lookRow: Gtk.WeakWidget?
    private var spinner: Gtk.WeakWidget?
    private var aboutRow: Gtk.WeakWidget?
    private var speedRow: Gtk.WeakWidget?
    private var speedButton: Gtk.WeakWidget?
    private var carryRow: Gtk.WeakWidget?
    private var carryButton: Gtk.WeakWidget?
    private weak var plainWords: PlainWordsSetup?
    private var cleanObserver: NSObjectProtocol?
    /// A switch is being set to what it already is, so it is not the person who turned it.
    private var isSetting = false

    /// Whether there is still a page to draw on. Settings can close in the moment between building this page and
    /// its first reading, and a reading can land after it: the hero and the show hold their parts directly, so
    /// either one would draw into widgets that are gone.
    private var isStanding: Bool { page?.widget != nil }

    deinit { cleanObserver.map(NotificationCenter.default.removeObserver) }

    func build(on page: UnsafeMutablePointer<GtkWidget>) {
        self.page = Gtk.WeakWidget(page)
        let top = SettingsRows.group(nil, on: page)
        SettingsRows.add(hero.widget, to: top)
        hero.onPress = { [weak self] action in self?.press(action) }

        let sample = SettingsRows.group(YourModelPageWords.showTitle, on: page)
        SettingsRows.add(show.widget, to: sample)
        show.onAgain = { [weak self] in self?.room.tellAgain() }

        let uses = SettingsRows.group(YourModelPageWords.usesTitle, on: page)
        for use in YourModelUse.allCases {
            let row = SettingsRows.switchRow(title: use.title, subtitle: use.body, value: use.isOn) { [weak self] on in
                Gtk.onMain { [weak self] in
                    guard let self, !self.isSetting else { return }
                    self.room.set(use, on)
                }
            }
            adw_action_row_set_subtitle_lines(ptr(row), 0)
            SettingsRows.add(row, to: uses)
            switches[use] = Gtk.WeakWidget(row)
        }

        buildOwn(on: page)
        buildPlaces(on: page)
        buildWriters(on: page)
        plainWords = SettingsPlainWords.add(to: page).setup
        buildCurious(on: page)
    }

    private func buildOwn(on page: UnsafeMutablePointer<GtkWidget>) {
        let own = SettingsRows.group(OwnModel.name, on: page)
        let lend = SettingsRows.switchRow(
            title: YourModelPageWords.lend, subtitle: YourModelPageWords.lendBody, value: false
        ) { [weak self] on in
            Gtk.onMain { [weak self] in
                guard let self, !self.isSetting else { return }
                self.room.setLends(on)
            }
        }
        adw_action_row_set_subtitle_lines(ptr(lend), 0)
        SettingsRows.add(lend, to: own)
        let remove = SettingsRows.buttonRow(YourModelPageWords.remove, label: YourModelPageWords.removeAction) { [weak self] in
            Gtk.onMain { [weak self] in self?.room.removeOwn() }
        }
        SettingsRows.add(remove, to: own)
        gtk_widget_set_visible(own, 0)
        ownGroup = Gtk.WeakWidget(own)
        lendRow = Gtk.WeakWidget(lend)
        removeRow = Gtk.WeakWidget(remove)
    }

    private func buildWriters(on page: UnsafeMutablePointer<GtkWidget>) {
        let writers = SettingsRows.group(YourModelPageWords.chooseTitle, on: page, description: YourModelPageWords.chooseBody)
        let suggest = Self.row(title: "", subtitle: YourModelWords.suggestBody)
        let use = Gtk.button("", css: ["suggested-action"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.room.useSuggestion() }
        }
        gtk_widget_set_valign(use, GTK_ALIGN_CENTER)
        adw_action_row_add_suffix(ptr(suggest), use)
        gtk_widget_set_visible(suggest, 0)
        SettingsRows.add(suggest, to: writers)
        let look = Self.row(title: YourModelPageWords.lookTitle, subtitle: "")
        let spinner = gtk_spinner_new()!
        gtk_widget_set_valign(spinner, GTK_ALIGN_CENTER)
        adw_action_row_add_suffix(ptr(look), spinner)
        let again = Gtk.button(YourModelWords.lookAgain, css: ["flat"]) { [weak self] in
            Gtk.onMain { [weak self] in _ = self?.room.press(.look) }
        }
        gtk_widget_set_valign(again, GTK_ALIGN_CENTER)
        adw_action_row_add_suffix(ptr(look), again)
        SettingsRows.add(look, to: writers)
        let other = SettingsRows.buttonRow(
            YourModelPageWords.openSetup, subtitle: YourModelPageWords.openSetupBody, label: Localized.text("Open")
        ) { [weak self] in
            Gtk.onMain { [weak self] in self?.press(.openSetup) }
        }
        SettingsRows.add(other, to: writers)
        self.suggest = Gtk.WeakWidget(suggest)
        suggestButton = Gtk.WeakWidget(use)
        writersGroup = Gtk.WeakWidget(writers)
        lookRow = Gtk.WeakWidget(look)
        self.spinner = Gtk.WeakWidget(spinner)
    }

    private func buildPlaces(on page: UnsafeMutablePointer<GtkWidget>) {
        let group = SettingsRows.group(YourModelPageWords.placesTitle, on: page)
        for place in room.reading.page.places {
            let row = Self.row(title: place.title, subtitle: place.detail)
            let tile = SettingsTile.make(icon: Self.icon(place.kind).name, hue: place.isThis ? .accent : .neutral, size: .result)
            adw_action_row_add_prefix(ptr(row), tile)
            if place.isThis {
                let here = Gtk.label(YourModelPageWords.thisOne, css: "your-model-here", selectable: false)
                gtk_widget_set_valign(here, GTK_ALIGN_CENTER)
                adw_action_row_add_suffix(ptr(row), here)
            }
            SettingsRows.add(row, to: group)
        }
    }

    private func buildCurious(on page: UnsafeMutablePointer<GtkWidget>) {
        let group = SettingsRows.group(nil, on: page)
        let fold = adw_expander_row_new()!
        adw_preferences_row_set_title(ptr(fold), YourModelPageWords.curiousTitle)
        adw_expander_row_set_subtitle(ptr(fold), YourModelPageWords.curiousBody)
        let about = Self.row(title: YourModelWords.title, subtitle: "")
        let speed = Self.row(title: YourModelPageWords.speedTitle, subtitle: YourModelPageWords.speedBody)
        let measure = Gtk.button(YourModelPageWords.speedAction, css: ["flat"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.room.measure() }
        }
        let agents = Self.row(title: YourModelWords.agentsTitle, subtitle: YourModelWords.agentsNone)
        let carry = Gtk.button(YourModelWords.carry, css: ["flat"]) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, let why = self.room.carry(), let row = self.carryRow?.widget else { return }
                adw_action_row_set_subtitle(ptr(row), why)
            }
        }
        for (row, button) in [(speed, measure), (agents, carry)] {
            gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
            adw_action_row_add_suffix(ptr(row), button)
        }
        for row in [about, speed, agents] { adw_expander_row_add_row(ptr(fold), row) }
        SettingsRows.add(fold, to: group)
        aboutRow = Gtk.WeakWidget(about)
        speedRow = Gtk.WeakWidget(speed)
        speedButton = Gtk.WeakWidget(measure)
        carryRow = Gtk.WeakWidget(agents)
        carryButton = Gtk.WeakWidget(carry)
    }

    func opened() {
        guard isStanding else { return }
        room.onChange = { [weak self] reading in Gtk.onMain { [weak self] in self?.draw(reading) } }
        cleanObserver = NotificationCenter.default.addObserver(
            forName: CleanSetting.didChange, object: nil, queue: nil
        ) { [weak self] note in
            guard CleanChange.key(note) == nil else { return }
            Gtk.onMain { [weak self] in self?.drawSwitches() }
        }
        draw(room.reading)
        Task { [weak self] in
            let profiles = await ServerDirectory.shared.servers()
            self?.room.look(await SettingsYourModelPage.places(), profiles: profiles)
        }
    }

    private func press(_ action: YourModelPage.Action) {
        guard !room.press(action), action == .openSetup else { return }
        YourModelSetupDialog.present(parent: writersGroup?.widget)
    }

    private func draw(_ next: YourModelRoom.Reading) {
        guard isStanding else { return }
        let last = drawn
        drawn = next
        if last?.page != next.page { hero.draw(next.page) }
        if last?.show != next.show { show.draw(next.show) }
        if last?.filed != next.filed || last?.uses != next.uses { drawSwitches() }
        if last?.filed != next.filed { plainWords?.opened() }
        if last?.own != next.own { drawOwn(next.own) }
        if last?.suggestion != next.suggestion { drawSuggestion(next.suggestion) }
        if last?.groups != next.groups { drawWriters(next.groups) }
        if last == nil || last?.isLooking != next.isLooking || last?.found != next.found { drawLook(next) }
        if last == nil || last?.about != next.about || last?.speed != next.speed || last?.carry != next.carry { drawCurious(next) }
    }

    private func drawSwitches() {
        isSetting = true
        defer { isSetting = false }
        let offered = drawn?.uses ?? YourModelUse.allCases
        for (use, held) in switches {
            guard let row = held.widget else { continue }
            let wanted: gboolean = use.isOn ? 1 : 0
            if adw_switch_row_get_active(OpaquePointer(row)) != wanted { adw_switch_row_set_active(OpaquePointer(row), wanted) }
            gtk_widget_set_visible(row, offered.contains(use) ? 1 : 0)
        }
    }

    private func drawOwn(_ own: YourModelRoom.Own?) {
        guard let group = ownGroup?.widget, let lend = lendRow?.widget, let remove = removeRow?.widget else { return }
        gtk_widget_set_visible(group, own == nil ? 0 : 1)
        guard let own else { return }
        isSetting = true
        gtk_widget_set_visible(lend, own.lends == nil ? 0 : 1)
        adw_switch_row_set_active(OpaquePointer(lend), own.lends == true ? 1 : 0)
        isSetting = false
        adw_action_row_set_subtitle(ptr(remove), YourModelPageWords.removeBody(own.bytes))
    }

    private func drawSuggestion(_ suggestion: YourModelCandidate?) {
        guard let row = suggest?.widget, let button = suggestButton?.widget else { return }
        gtk_widget_set_visible(row, suggestion == nil ? 0 : 1)
        guard let suggestion else { return }
        adw_preferences_row_set_title(ptr(row), YourModelWords.suggestTitle(suggestion))
        gtk_button_set_label(ptr(button), YourModelWords.suggestAction(suggestion))
    }

    private func drawLook(_ next: YourModelRoom.Reading) {
        guard let row = lookRow?.widget, let spinner = spinner?.widget else { return }
        adw_action_row_set_subtitle(ptr(row), next.isLooking ? YourModelWords.looking : next.found)
        gtk_widget_set_visible(spinner, next.isLooking ? 1 : 0)
        if next.isLooking { gtk_spinner_start(op(spinner)) } else { gtk_spinner_stop(op(spinner)) }
    }

    private func drawWriters(_ groups: [YourModelRoom.Group]) {
        guard let group = writersGroup?.widget else { return }
        Gtk.emptying(group) {
            for row in writerRows.compactMap(\.widget) { adw_preferences_group_remove(ptr(group), ptr(row)) }
        }
        writerRows = groups.map { server in
            let fold = adw_expander_row_new()!
            adw_preferences_row_set_use_markup(ptr(fold), 0)
            adw_preferences_row_set_title(ptr(fold), server.title)
            let chosen = server.writers.first(where: \.isChosen)
            adw_expander_row_set_subtitle(ptr(fold), chosen?.title ?? YourModelPageWords.models(server.writers.count))
            for writer in server.writers {
                let row = Self.row(title: writer.title, subtitle: writer.detail)
                let mark = Gtk.label(writer.isChosen ? "✓" : "", css: "accent", selectable: false)
                gtk_widget_set_valign(mark, GTK_ALIGN_CENTER)
                adw_action_row_add_suffix(ptr(row), mark)
                gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 1)
                Gtk.connect(UnsafeMutableRawPointer(row), "activated") { [weak self] in self?.room.choose(writer.id) }
                adw_expander_row_add_row(ptr(fold), row)
            }
            SettingsRows.add(fold, to: group)
            return Gtk.WeakWidget(fold)
        }
    }

    private func drawCurious(_ next: YourModelRoom.Reading) {
        guard let about = aboutRow?.widget, let speed = speedRow?.widget, let measure = speedButton?.widget,
            let agents = carryRow?.widget, let carry = carryButton?.widget
        else { return }
        for row in [about, speed, agents] { gtk_widget_set_visible(row, next.filed == nil ? 0 : 1) }
        guard let filed = next.filed else { return }
        adw_preferences_row_set_title(ptr(about), filed.label ?? filed.model)
        adw_action_row_set_subtitle(ptr(about), [next.about, YourModelWords.privacy(filed)].compactMap(\.self).joined(separator: "\n"))
        var isAsking = false
        switch next.speed {
        case .idle: adw_action_row_set_subtitle(ptr(speed), YourModelPageWords.speedBody)
        case .asking(let text):
            isAsking = true
            adw_action_row_set_subtitle(ptr(speed), text.isEmpty ? "…" : "“\(text)”")
        case .told(let line, let text): adw_action_row_set_subtitle(ptr(speed), line + "\n“\(text)”")
        case .failed(let reason): adw_action_row_set_subtitle(ptr(speed), YourModelWords.provingFailed(reason))
        }
        gtk_widget_set_sensitive(measure, isAsking ? 0 : 1)
        guard let offer = next.carry else { return }
        adw_action_row_set_subtitle(ptr(agents), offer.body)
        gtk_widget_set_visible(carry, offer.isCarried ? 0 : 1)
    }

    private static func icon(_ kind: YourModelPage.Place.Kind) -> AppIcon {
        switch kind {
        case .iPhone: .phone
        case .iPad: .tablet
        case .mac: .laptop
        case .linux: .desktop
        case .older: .hourglass
        }
    }

    static func row(title: String, subtitle: String) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_action_row_new()!
        adw_preferences_row_set_use_markup(ptr(row), 0)
        adw_preferences_row_set_title(ptr(row), title)
        adw_action_row_set_subtitle(ptr(row), subtitle)
        adw_action_row_set_subtitle_lines(ptr(row), 0)
        return row
    }
}
