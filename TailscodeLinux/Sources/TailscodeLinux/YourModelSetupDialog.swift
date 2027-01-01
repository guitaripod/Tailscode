import CAdw
import CGtkShim
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The setup Ironwit's offer opens: Find, Try, Use. Every page is `YourModelSetup`'s state drawn
/// again, so the dialog holds no decisions of its own; the footer keeps the way forward pinned
/// below whatever the page grew to.
final class YourModelSetupDialog: @unchecked Sendable {
    nonisolated(unsafe) private static var open: YourModelSetupDialog?

    private let setup = YourModelSetup()
    private let window: Gtk.WeakWidget
    private let content: Gtk.WeakWidget
    private let actions: Gtk.WeakWidget
    private var profiles: [ConnectionProfile] = []
    private var drawn: YourModelSetup.State?
    private var addressEntry: Gtk.WeakWidget?
    private var modelEntry: Gtk.WeakWidget?

    /// Opens the setup, or raises the one already open.
    static func present(parent: UnsafeMutablePointer<GtkWidget>?) {
        if let open, let window = open.window.widget {
            gtk_window_present(ptr(window))
            return
        }
        let dialog = YourModelSetupDialog(parent: parent)
        open = dialog
        dialog.start()
    }

    private init(parent: UnsafeMutablePointer<GtkWidget>?) {
        let (window, content, actions) = Dialogs.windowWithActions(
            title: YourModelSetupWords.windowTitle, parent: parent, width: 560)
        gtk_window_set_default_size(ptr(window), 560, 640)
        self.window = Gtk.WeakWidget(window)
        self.content = Gtk.WeakWidget(content)
        self.actions = Gtk.WeakWidget(actions)
        SettingsRows.keep(self, alive: window)
        Gtk.connect(UnsafeMutableRawPointer(window), "destroy") {
            Gtk.onMain { YourModelSetupDialog.open = nil }
        }
        setup.onChange = { [weak self] state in
            Gtk.onMain { [weak self] in self?.draw(state) }
        }
        gtk_window_present(ptr(window))
    }

    private func start() {
        draw(setup.state)
        look()
    }

    private func look() {
        Task { [weak self] in
            let profiles = await ServerDirectory.shared.servers()
            let places = await SettingsYourModelPage.places()
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.profiles = profiles
                self.setup.look(places)
            }
        }
    }

    private func close() {
        if let window = window.widget { gtk_window_destroy(ptr(window)) }
    }

    private func draw(_ state: YourModelSetup.State) {
        guard let content = content.widget, let actions = actions.widget else { return }
        if let drawn, drawn.page == .manual, state.page == .manual, drawn.check == state.check {
            self.drawn = state
            return
        }
        drawn = state
        releaseDefault()
        Gtk.removeChildren(of: content)
        Gtk.removeChildren(of: actions)
        gtk_box_append(ptr(content), stages(state.page))
        switch state.page {
        case .looking: drawLooking(state, content, actions)
        case .pick: drawPick(state, content, actions)
        case .getOne: drawGetOne(state, content, actions)
        case .manual: drawManual(state, content, actions)
        case .trying: drawTrying(state, content, actions)
        case .done: close()
        }
    }

    /// The window lets go of the page's primary button before the page is taken down: it keeps the
    /// button it was handed without a reference of its own, and setting the next page's primary
    /// reached into the freed one and took the app down (Back from Try).
    private func releaseDefault() {
        guard let window = window.widget else { return }
        gtk_window_set_default_widget(ptr(window), nil)
    }

    private func stages(_ page: YourModelSetup.Page) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let current = YourModelSetupWords.stage(page)
        for (index, name) in YourModelSetupWords.stageNames.enumerated() {
            if index > 0 { gtk_box_append(ptr(row), Gtk.label("›", css: "dim", selectable: false)) }
            let label = Gtk.label("\(index + 1)  \(name)", css: index == current ? "heading" : "dim", selectable: false)
            gtk_box_append(ptr(row), label)
        }
        tailscode_set_accessible_label(
            row, YourModelSetupWords.stageNames[current])
        return row
    }

    private func heading(_ title: String, _ body: String?, into content: UnsafeMutablePointer<GtkWidget>) {
        let title = Gtk.label(title, css: "title-2", wrap: true, selectable: false)
        gtk_label_set_xalign(op(title), 0)
        gtk_box_append(ptr(content), title)
        guard let body, !body.isEmpty else { return }
        let words = Gtk.label(body, css: "dim", wrap: true, selectable: false)
        gtk_label_set_xalign(op(words), 0)
        gtk_label_set_max_width_chars(op(words), 64)
        gtk_box_append(ptr(content), words)
    }

    private func note(_ text: String, css: String = "dim", into content: UnsafeMutablePointer<GtkWidget>) {
        let label = Gtk.label(text, css: css, wrap: true, selectable: false)
        gtk_label_set_xalign(op(label), 0)
        gtk_label_set_max_width_chars(op(label), 64)
        gtk_box_append(ptr(content), label)
    }

    private func list(into content: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget> {
        let list = gtk_list_box_new()!
        gtk_list_box_set_selection_mode(op(list), GTK_SELECTION_NONE)
        Gtk.addClass(list, "boxed-list")
        gtk_box_append(ptr(content), list)
        return list
    }

    private func button(
        _ title: String, primary: Bool = false, into actions: UnsafeMutablePointer<GtkWidget>,
        _ action: @escaping @Sendable (YourModelSetupDialog) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = Gtk.button(title, css: primary ? ["suggested-action"] : ["flat"]) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                action(self)
            }
        }
        gtk_box_append(ptr(actions), button)
        if primary, let root = gtk_widget_get_root(actions) {
            button.answers(to: "enter")
            gtk_window_set_default_widget(ptr(UnsafeMutableRawPointer(root)), button)
        }
        return button
    }

    private func drawLooking(
        _ state: YourModelSetup.State, _ content: UnsafeMutablePointer<GtkWidget>,
        _ actions: UnsafeMutablePointer<GtkWidget>
    ) {
        heading(YourModelSetupWords.lookingTitle, YourModelSetupWords.lookingBody(state.machines), into: content)
        let spinner = gtk_spinner_new()!
        gtk_spinner_start(op(spinner))
        gtk_widget_set_size_request(spinner, 32, 32)
        gtk_widget_set_margin_top(spinner, 24)
        gtk_box_append(ptr(content), spinner)
        button(YourModelSetupWords.cancel, into: actions) { $0.close() }.closesItsWindow()
    }

    private func candidateRow(_ candidate: YourModelCandidate, chosen: Bool) -> UnsafeMutablePointer<GtkWidget> {
        let row = YourModelPanel.row(
            title: candidate.label, subtitle: YourModelWords.detail(candidate) + "\n" + YourModelWords.place(candidate))
        let mark = Gtk.label(chosen ? "✓" : "", css: "accent", selectable: false)
        gtk_widget_set_valign(mark, GTK_ALIGN_CENTER)
        adw_action_row_add_suffix(ptr(row), mark)
        return row
    }

    private func drawPick(
        _ state: YourModelSetup.State, _ content: UnsafeMutablePointer<GtkWidget>,
        _ actions: UnsafeMutablePointer<GtkWidget>
    ) {
        guard let chosen = state.chosen else { return }
        heading(
            YourModelSetupWords.pickTitle(tookDefault: state.tookDefault),
            state.tookDefault ? YourModelSetupWords.pickBody(chosen) : nil, into: content)
        let top = list(into: content)
        gtk_list_box_append(op(top), candidateRow(chosen, chosen: true))
        if let caution = YourModelWords.caution(chosen) { note(caution, into: content) }
        if YourModelSetup.tooSmall(chosen) { note(YourModelSetupWords.tooSmall, css: "warning", into: content) }
        if state.fetchesInto != nil { fetchRow(state, into: content) }
        note(YourModelSetupWords.privacy(chosen), into: content)
        if state.showsAll {
            let all = list(into: content)
            for candidate in state.ranked {
                let row = candidateRow(candidate, chosen: candidate == chosen)
                gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 1)
                Gtk.connect(UnsafeMutableRawPointer(row), "activated") { [weak self] in
                    Gtk.onMain { [weak self] in self?.setup.choose(candidate) }
                }
                gtk_list_box_append(op(all), row)
            }
        }
        button(YourModelSetupWords.cancel, into: actions) { $0.close() }.closesItsWindow()
        _ = button(YourModelSetupWords.typeAddress, into: actions) { $0.setup.openManual() }
        if state.ranked.count > 1 {
            _ = button(state.showsAll ? YourModelSetupWords.back : YourModelSetupWords.chooseAnother, into: actions) {
                $0.setup.showAll(!state.showsAll)
            }
        }
        _ = button(YourModelSetupWords.use(chosen), primary: true, into: actions) { $0.setup.useChosen() }
    }

    private func fetchRow(_ state: YourModelSetup.State, into content: UnsafeMutablePointer<GtkWidget>) {
        let group = list(into: content)
        let row = YourModelPanel.row(title: YourModelSetupWords.fetchTitle, subtitle: YourModelSetupWords.fetchBody)
        switch state.fetch {
        case .idle:
            let fetch = Gtk.button(YourModelSetupWords.fetchAction, css: []) { [weak self] in
                Gtk.onMain { [weak self] in self?.setup.fetchRecommended() }
            }
            gtk_widget_set_valign(fetch, GTK_ALIGN_CENTER)
            adw_action_row_add_suffix(ptr(row), fetch)
        case .fetching(let fraction, let status):
            adw_action_row_set_subtitle(ptr(row), status)
            let bar = gtk_progress_bar_new()!
            if let fraction { gtk_progress_bar_set_fraction(op(bar), fraction) } else { gtk_progress_bar_pulse(op(bar)) }
            gtk_widget_set_size_request(bar, 120, -1)
            gtk_widget_set_valign(bar, GTK_ALIGN_CENTER)
            adw_action_row_add_suffix(ptr(row), bar)
            let stop = Gtk.button(YourModelSetupWords.cancel, css: ["flat"]) { [weak self] in
                Gtk.onMain { [weak self] in self?.setup.cancelFetch() }
            }
            gtk_widget_set_valign(stop, GTK_ALIGN_CENTER)
            adw_action_row_add_suffix(ptr(row), stop)
        case .failed(let reason):
            adw_action_row_set_subtitle(ptr(row), reason)
            let again = Gtk.button(YourModelSetupWords.tryAgain, css: []) { [weak self] in
                Gtk.onMain { [weak self] in self?.setup.fetchRecommended() }
            }
            gtk_widget_set_valign(again, GTK_ALIGN_CENTER)
            adw_action_row_add_suffix(ptr(row), again)
        }
        gtk_list_box_append(op(group), row)
    }

    private func drawGetOne(
        _ state: YourModelSetup.State, _ content: UnsafeMutablePointer<GtkWidget>,
        _ actions: UnsafeMutablePointer<GtkWidget>
    ) {
        heading(YourModelSetupWords.noneTitle, YourModelSetupWords.noneBody(state), into: content)
        if state.fetchesInto != nil { fetchRow(state, into: content) }
        let roads = list(into: content)
        for profile in YourModelGetOne.askable(profiles) {
            let row = YourModelPanel.row(
                title: YourModelSetupWords.agentTitle + " · " + profile.name,
                subtitle: YourModelSetupWords.agentBody(profile.name))
            let go = Gtk.button(YourModelSetupWords.agentAction, css: []) { [weak self] in
                Gtk.onMain { [weak self] in
                    SettingsYourModelPage.askAgent?(profile, YourModelGetOne.brief)
                    self?.close()
                }
            }
            gtk_widget_set_valign(go, GTK_ALIGN_CENTER)
            adw_action_row_add_suffix(ptr(row), go)
            gtk_list_box_append(op(roads), row)
        }
        if state.ollamas.isEmpty {
            let row = YourModelPanel.row(title: YourModelSetupWords.ollamaTitle, subtitle: YourModelSetupWords.ollamaBody)
            let get = Gtk.button(YourModelSetupWords.ollamaAction, css: []) {
                SignInDialog.openInBrowser(YourModelSetupWords.ollamaPage)
            }
            gtk_widget_set_valign(get, GTK_ALIGN_CENTER)
            adw_action_row_add_suffix(ptr(row), get)
            gtk_list_box_append(op(roads), row)
        }
        let typed = YourModelPanel.row(title: YourModelSetupWords.manualTitle, subtitle: YourModelSetupWords.manualBody)
        let type = Gtk.button(YourModelSetupWords.typeAddress, css: []) { [weak self] in
            Gtk.onMain { [weak self] in self?.setup.openManual() }
        }
        gtk_widget_set_valign(type, GTK_ALIGN_CENTER)
        adw_action_row_add_suffix(ptr(typed), type)
        gtk_list_box_append(op(roads), typed)
        button(YourModelSetupWords.cancel, into: actions) { $0.close() }.closesItsWindow()
        _ = button(YourModelSetupWords.lookAgain, primary: true, into: actions) { $0.look() }
    }

    private func drawManual(
        _ state: YourModelSetup.State, _ content: UnsafeMutablePointer<GtkWidget>,
        _ actions: UnsafeMutablePointer<GtkWidget>
    ) {
        heading(YourModelSetupWords.manualTitle, YourModelSetupWords.manualBody, into: content)
        let fields = list(into: content)
        let address = adw_entry_row_new()!
        adw_preferences_row_set_title(ptr(address), YourModelSetupWords.addressLabel)
        gtk_editable_set_text(op(address), state.address)
        let model = adw_entry_row_new()!
        adw_preferences_row_set_title(ptr(model), YourModelSetupWords.modelLabel)
        gtk_editable_set_text(op(model), state.model)
        let check = Gtk.button(YourModelSetupWords.check, css: ["flat"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.setup.check() }
        }
        gtk_widget_set_valign(check, GTK_ALIGN_CENTER)
        adw_entry_row_add_suffix(ptr(address), check)
        Tip.set(address, YourModelSetupWords.addressPlaceholder)
        Tip.set(model, YourModelSetupWords.modelPlaceholder)
        gtk_list_box_append(op(fields), address)
        gtk_list_box_append(op(fields), model)
        let addressBits = UInt(bitPattern: address)
        let modelBits = UInt(bitPattern: model)
        Gtk.connect(UnsafeMutableRawPointer(address), "changed") { [weak self] in
            guard let raw = UnsafeMutableRawPointer(bitPattern: addressBits) else { return }
            self?.setup.setAddress(Dialogs.entryText(ptr(raw)))
        }
        Gtk.connect(UnsafeMutableRawPointer(model), "changed") { [weak self] in
            guard let raw = UnsafeMutableRawPointer(bitPattern: modelBits) else { return }
            self?.setup.setModel(Dialogs.entryText(ptr(raw)))
        }
        Gtk.connect(UnsafeMutableRawPointer(address), "entry-activated") { [weak self] in
            Gtk.onMain { [weak self] in self?.setup.check() }
        }
        addressEntry = Gtk.WeakWidget(address)
        modelEntry = Gtk.WeakWidget(model)
        switch state.check {
        case .idle:
            break
        case .checking:
            note(YourModelSetupWords.checking, into: content)
        case .refused(let reason):
            note(reason, css: "warning", into: content)
        case .listed(let listed):
            note(YourModelSetupWords.listed(listed.count), into: content)
            let found = list(into: content)
            for candidate in listed.prefix(12) {
                let row = candidateRow(candidate, chosen: candidate.model == state.model)
                gtk_list_box_row_set_activatable(ptr(UnsafeMutableRawPointer(row)), 1)
                Gtk.connect(UnsafeMutableRawPointer(row), "activated") { [weak self] in
                    Gtk.onMain { [weak self] in
                        guard let self else { return }
                        self.setup.setModel(candidate.model)
                        if let entry = self.modelEntry?.widget { gtk_editable_set_text(op(entry), candidate.model) }
                        self.drawn = nil
                        self.draw(self.setup.state)
                    }
                }
                gtk_list_box_append(op(found), row)
            }
        }
        _ = button(YourModelSetupWords.back, into: actions) { $0.setup.back() }
        _ = button(YourModelSetupWords.useThis, primary: true, into: actions) { $0.setup.useTyped() }
    }

    private func drawTrying(
        _ state: YourModelSetup.State, _ content: UnsafeMutablePointer<GtkWidget>,
        _ actions: UnsafeMutablePointer<GtkWidget>
    ) {
        guard let chosen = state.chosen else { return }
        heading(YourModelSetupWords.tryingTitle, nil, into: content)
        note(YourModelSetupWords.rulesSay + ": " + NeuralGistSample.rulesWords, into: content)
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.addClass(card, "card")
        Gtk.margins(card, top: 0, bottom: 0, leading: 0, trailing: 0)
        let inner = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.margins(inner, 14)
        gtk_box_append(ptr(card), inner)
        var ready = false
        switch state.trial {
        case .idle, .asking:
            let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
            let spinner = gtk_spinner_new()!
            gtk_spinner_start(op(spinner))
            gtk_box_append(ptr(line), spinner)
            gtk_box_append(
                ptr(line),
                Gtk.label(YourModelSetupWords.asking(chosen.label, steps: NeuralGistSample.stepCount), css: "dim", selectable: false))
            gtk_box_append(ptr(inner), line)
        case .told(let gist, let seconds):
            ready = true
            let title = Gtk.label("\(NeuralGistWords.mark) \(gist.title)".uppercased(), css: "accent", wrap: true, selectable: false)
            gtk_label_set_xalign(op(title), 0)
            let now = Gtk.label(gist.now, css: "title-4", wrap: true, selectable: false)
            gtk_label_set_xalign(op(now), 0)
            BrainUI.add(inner, title, now)
            for stage in gist.stages {
                let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
                let says = Gtk.label("✓  " + stage.says, wrap: true, selectable: false)
                gtk_label_set_xalign(op(says), 0)
                gtk_widget_set_hexpand(says, 1)
                let range = Gtk.label(NeuralGistWords.range(stage.from, stage.to), css: "dim", selectable: false)
                BrainUI.add(line, says, range)
                gtk_box_append(ptr(inner), line)
            }
            let took = Gtk.label(
                YourModelSetupWords.told(seconds: seconds) + " · " + NeuralGistWords.byline(writer: chosen.label, place: ""),
                css: "dim", selectable: false)
            gtk_label_set_xalign(op(took), 0)
            gtk_box_append(ptr(inner), took)
        case .failed:
            let failed = Gtk.label(YourModelSetupWords.failed(chosen.label), css: "warning", wrap: true, selectable: false)
            gtk_label_set_xalign(op(failed), 0)
            gtk_box_append(ptr(inner), failed)
            let again = Gtk.button(YourModelSetupWords.tryAgain, css: []) { [weak self] in
                Gtk.onMain { [weak self] in self?.setup.tryAgain() }
            }
            gtk_widget_set_halign(again, GTK_ALIGN_START)
            gtk_box_append(ptr(inner), again)
        }
        gtk_box_append(ptr(content), card)

        let usesTitle = Gtk.label(YourModelSetupWords.usesTitle, css: "heading", selectable: false)
        gtk_label_set_xalign(op(usesTitle), 0)
        gtk_widget_set_margin_top(usesTitle, 6)
        gtk_box_append(ptr(content), usesTitle)
        let uses = list(into: content)
        let current = state.uses
        let rows: [(String, String, Bool, @Sendable (inout YourModelSetup.Uses, Bool) -> Void)] = [
            (YourModelSetupWords.useInShort, YourModelSetupWords.useInShortBody, current.inShort, { $0.inShort = $1 }),
            (
                CleanTellerWords.useTitle, CleanTellerWords.line(.yours(chosen.helper(chosenByHand: true)), recipe: .standard),
                current.clean, { $0.clean = $1 }
            ),
            (YourModelSetupWords.useStudio, YourModelSetupWords.useStudioBody, current.studio, { $0.studio = $1 }),
            (YourModelSetupWords.useShipped, YourModelSetupWords.useShippedBody, current.shipped, { $0.shipped = $1 }),
        ]
        for (title, subtitle, value, apply) in rows {
            let row = SettingsRows.switchRow(title: title, subtitle: subtitle, value: value) { [weak self] on in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    var uses = self.setup.state.uses
                    apply(&uses, on)
                    self.drawn = nil
                    self.setup.setUses(uses)
                }
            }
            adw_preferences_row_set_use_markup(ptr(row), 0)
            gtk_list_box_append(op(uses), row)
        }
        note(YourModelSetupWords.privacy(chosen), into: content)
        _ = button(YourModelSetupWords.back, into: actions) { $0.setup.back() }
        let finish = button(YourModelSetupWords.finish, primary: ready, into: actions) { $0.finish() }
        if case .asking = state.trial { gtk_widget_set_sensitive(finish, 0) }
    }

    private func finish() {
        guard let filed = setup.finish() else { return }
        SettingsFile.capture()
        AppLog.write(.ui, "YOUR-MODEL setup filed \(filed.model) default=\(setup.state.tookDefault)")
    }
}
