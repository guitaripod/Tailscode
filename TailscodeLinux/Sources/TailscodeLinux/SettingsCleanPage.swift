import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Clean: one strip of five stops for how much reading a reply asks, a preview that rewrites the
/// person's own last long reply at the stop picked, what is never cut, their own rules, and the
/// switches behind them. Everything it changes is the one recipe in Core (`CleanSetting`).
enum SettingsCleanPage {
    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        let view = CleanPageView()
        view.build(on: page)
        SettingsRows.keep(view, alive: page)
    }
}

/// The page's live parts: the preview and the words about the stop change as the stop does.
final class CleanPageView: @unchecked Sendable {
    private var previewSource: UInt = 0
    private var previewText: UInt = 0
    private var previewQuestions: UInt = 0
    private var previewBar: UInt = 0
    private var stopRow: UInt = 0
    private var rename: UInt = 0
    private var teller: UInt = 0
    private var level = CleanSetting.current.level
    private var settleGeneration = 0
    private var observer: NSObjectProtocol?

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func build(on page: UnsafeMutablePointer<GtkWidget>) {
        let recipe = CleanSetting.current
        let top = SettingsRows.group(CleanSetting.title, on: page, description: CleanSetting.explanation)
        SettingsRows.add(previewCard(), to: top)
        let stops = SettingsRows.segmentedRow(
            title: recipe.name(of: level), subtitle: level.caption,
            options: CleanLevel.allCases.map { recipe.name(of: $0) }, selected: level.rawValue
        ) { [weak self] index in
            Gtk.onMain { [weak self] in self?.choose(CleanLevel(rawValue: index) ?? .edited) }
        }
        stopRow = UInt(bitPattern: stops)
        SettingsRows.add(stops, to: top)

        let keeps = SettingsRows.group(
            Localized.text("Always keep"), on: page,
            description: Localized.text("Questions are always kept"))
        for keep in CleanKeep.allCases {
            SettingsRows.add(
                SettingsRows.switchRow(title: keep.title, subtitle: nil, value: recipe.keeps.contains(keep)) {
                    [weak self] on in
                    Gtk.onMain { [weak self] in
                        CleanSetting.update { recipe in
                            if on { recipe.keeps.insert(keep) } else { recipe.keeps.remove(keep) }
                        }
                        self?.refresh(settled: true)
                    }
                }, to: keeps)
        }

        let rules = SettingsRows.group(
            Localized.text("Your rules"), on: page,
            description: Localized.text("The agent and the model that tidies both read this line."))
        let line = entryRow(Localized.text("Lead with the verdict. Never recap."), text: recipe.rules) {
            [weak self] text in
            CleanSetting.update { $0.rules = String(text.prefix(CleanRecipe.ruleLimit)) }
            self?.refresh(settled: true)
        }
        gtk_editable_set_max_width_chars(op(line), Int32(CleanRecipe.ruleLimit))
        SettingsRows.add(line, to: rules)

        let tune = SettingsRows.group(Localized.text("Fine-tune"), on: page)
        SettingsRows.add(
            switchRow(
                Localized.text("Ask the agent to write less"),
                Localized.text("Words nobody reads are never written, paid for or streamed."), recipe.tellsAgent
            ) { $0.tellsAgent = $1 }, to: tune)
        SettingsRows.add(
            switchRow(Localized.text("Tidy with a model"), nil, recipe.modelTidies) { $0.modelTidies = $1 }, to: tune)
        SettingsRows.add(
            switchRow(
                Localized.text("One stop shorter on a phone"), Localized.text("A small screen reads the next stop down."),
                recipe.smallerScreensShorter
            ) { $0.smallerScreensShorter = $1 }, to: tune)
        let tellerRow = SettingsRows.infoRow(Localized.text("Who tidies"), value: "")
        teller = UInt(bitPattern: tellerRow)
        SettingsRows.add(tellerRow, to: tune)
        let renameRow = entryRow(Localized.text("Rename this stop"), text: recipe.names[level.id] ?? "") {
            [weak self] text in
            guard let self else { return }
            let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let level = self.level
            CleanSetting.update { $0.names[level.id] = name.isEmpty ? nil : String(name.prefix(24)) }
            self.refresh(settled: true)
        }
        rename = UInt(bitPattern: renameRow)
        SettingsRows.add(renameRow, to: tune)
        if let receipt = CleanReceipt.line() {
            adw_preferences_group_set_description(ptr(tune), receipt)
        }

        observer = NotificationCenter.default.addObserver(
            forName: CleanSetting.didChange, object: nil, queue: nil
        ) { [weak self] note in
            guard CleanChange.key(note) == "preview" else { return }
            Gtk.onMain { [weak self] in self?.showPreview(settled: false) }
        }
        refresh(settled: true)
    }

    private func previewCard() -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.addClass(card, "card")
        Gtk.margins(card, top: 4, bottom: 8, leading: 0)
        let source = Gtk.label("", css: "dim-label", selectable: false)
        let text = Gtk.markupLabel("", css: "prose")
        gtk_label_set_wrap(op(text), 1)
        gtk_label_set_xalign(op(text), 0)
        let questions = Gtk.label("", css: "clean-question", wrap: true, selectable: false)
        let bar = Gtk.label("", css: "clean-line", selectable: false)
        for label in [source, questions, bar] { gtk_widget_set_halign(label, GTK_ALIGN_START) }
        for label in [source, text, questions, bar] { gtk_box_append(ptr(card), label) }
        previewSource = UInt(bitPattern: source)
        previewText = UInt(bitPattern: text)
        previewQuestions = UInt(bitPattern: questions)
        previewBar = UInt(bitPattern: bar)
        return card
    }

    private func switchRow(
        _ title: String, _ subtitle: String?, _ value: Bool,
        change: @escaping @Sendable (inout CleanRecipe, Bool) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        SettingsRows.switchRow(title: title, subtitle: subtitle, value: value) { [weak self] on in
            Gtk.onMain { [weak self] in
                CleanSetting.update { change(&$0, on) }
                self?.refresh(settled: true)
            }
        }
    }

    /// A line of text that is saved when Return is pressed or focus leaves it.
    private func entryRow(
        _ title: String, text: String, onCommit: @escaping @Sendable (String) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let row = adw_entry_row_new()!
        adw_preferences_row_set_use_markup(ptr(row), 0)
        adw_preferences_row_set_title(ptr(row), title)
        adw_entry_row_set_show_apply_button(ptr(UnsafeMutableRawPointer(row)), 1)
        gtk_editable_set_text(op(row), text)
        let bits = UInt(bitPattern: row)
        Gtk.connect(UnsafeMutableRawPointer(row), "apply") {
            guard let raw = UnsafeMutableRawPointer(bitPattern: bits) else { return }
            let value = gtk_editable_get_text(op(raw)).map { String(cString: $0) } ?? ""
            Gtk.onMain { onCommit(value) }
        }
        return row
    }

    private func choose(_ level: CleanLevel) {
        guard level != self.level else { return }
        self.level = level
        CleanSetting.update { $0.level = level }
        refresh(settled: true)
    }

    private func refresh(settled: Bool) {
        let recipe = CleanSetting.current
        if let raw = UnsafeMutableRawPointer(bitPattern: stopRow) {
            adw_preferences_row_set_title(ptr(raw), recipe.name(of: level))
            adw_action_row_set_subtitle(ptr(raw), "\(level.caption) \(level.explanation)")
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: rename) {
            gtk_editable_set_text(op(raw), recipe.names[level.id] ?? "")
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: teller) {
            adw_action_row_set_subtitle(
                ptr(raw), CleanTellerWords.line(CleanDesk.shared.teller(for: recipe), recipe: recipe))
        }
        showPreview(settled: false)
        settleGeneration += 1
        let generation = settleGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.settleGeneration == generation else { return }
                self.showPreview(settled: true)
            }
        }
    }

    private func showPreview(settled: Bool) {
        let source = CleanPreviewSource.text
        let shown = CleanTranscript.preview(source, level: level, settled: settled)
        let palette = MatrixTheme.palette
        if let raw = UnsafeMutableRawPointer(bitPattern: previewSource) {
            gtk_label_set_text(
                op(raw),
                (CleanPreviewSource.isSample
                    ? Localized.text("A sample reply") : Localized.text("Your last long reply")).uppercased())
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: previewText) {
            gtk_label_set_markup(
                op(raw),
                PangoMarkdown.render(
                    shown.text, dim: palette.textDim, code: palette.info, accent: palette.accent, cache: false))
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: previewQuestions) {
            let questions = shown.decisions.map { "\u{2192} " + $0.question }.joined(separator: "\n")
            gtk_label_set_text(op(raw), questions)
            gtk_widget_set_visible(ptr(raw), questions.isEmpty ? 0 : 1)
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: previewBar) {
            let line: String
            if let bar = shown.bar {
                line = bar.writing ? "\(bar.line) · " + Localized.text("tidying…") : bar.line
            } else {
                line = Localized.text("%ld words, as written", CleanText.words(source))
            }
            gtk_label_set_text(op(raw), line)
        }
    }
}
