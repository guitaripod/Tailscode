import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Clean: one dial of five stops for how much reading a reply asks, a preview that rewrites the
/// person's own last long reply at the stop picked with a meter of what is left to read, what is
/// never cut, their own rules, and the switches behind them. Everything it changes is the one
/// recipe in Core (`CleanSetting`).
enum SettingsCleanPage {
    static func fill(_ page: UnsafeMutablePointer<GtkWidget>, _ context: SettingsContext) {
        let view = CleanPageView()
        view.build(on: page)
        SettingsRows.keep(view, alive: page)
    }

    static func icon(_ level: CleanLevel) -> AppIcon {
        switch level {
        case .everyWord: .cleanEveryWord
        case .edited: .cleanEdited
        case .briefing: .cleanBriefing
        case .telegram: .cleanTelegram
        case .grunt: .cleanGrunt
        }
    }

    static func icon(_ keep: CleanKeep) -> AppIcon {
        switch keep {
        case .code: .keepCode
        case .numbers: .keepNumbers
        case .files: .keepFiles
        case .links: .keepLinks
        case .errors: .warning
        }
    }
}

/// The page's live parts, held as addresses because GTK owns the widgets.
final class CleanPageView: @unchecked Sendable {
    private var stopIcon: UInt = 0
    private var stopTitle: UInt = 0
    private var stopCaption: UInt = 0
    private var stopExplanation: UInt = 0
    private var stops: [UInt] = []
    private var stopNames: [UInt] = []
    private var stopShares: [UInt] = []
    private var previewSource: UInt = 0
    private var previewCredit: UInt = 0
    private var previewText: UInt = 0
    private var previewQuestions: UInt = 0
    private var meterCut: UInt = 0
    private var meterWords: UInt = 0
    private var meterTime: UInt = 0
    private var meterBar: UInt = 0
    private var chips: [UInt] = []
    private var rulesCount: UInt = 0
    private var rename: UInt = 0
    private var teller: UInt = 0
    private var receipt: UInt = 0
    private var receiptWords: UInt = 0
    private var receiptLine: UInt = 0
    private var level = CleanSetting.current.level
    private var shownText: String?
    private var quiet = false
    private var settleGeneration = 0
    private var observer: NSObjectProtocol?

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func build(on page: UnsafeMutablePointer<GtkWidget>) {
        let recipe = CleanSetting.current
        let top = SettingsRows.group(CleanSetting.title, on: page, description: CleanSetting.explanation)
        SettingsRows.add(stopHeader(), to: top)
        SettingsRows.add(dial(), to: top)
        SettingsRows.add(previewCard(), to: top)

        let keeps = SettingsRows.group(
            Localized.text("Always keep"), on: page,
            description: Localized.text("Questions to you are never cut, at any stop."))
        SettingsRows.add(keepChips(recipe), to: keeps)

        let rules = SettingsRows.group(
            Localized.text("Your rules"), on: page,
            description: Localized.text("The agent and the model that tidies both read this line."))
        let line = entryRow(Localized.text("Lead with the verdict. Never recap."), text: recipe.rules) {
            [weak self] text in
            CleanSetting.update { $0.rules = String(text.prefix(CleanRecipe.ruleLimit)) }
            self?.refresh(settled: true)
        }
        adw_entry_row_add_prefix(ptr(line), glyph(.quote, css: "accent"))
        let counter = Gtk.label("", css: "clean-meter-time", selectable: false)
        gtk_widget_set_valign(counter, GTK_ALIGN_CENTER)
        adw_entry_row_add_suffix(ptr(line), counter)
        rulesCount = UInt(bitPattern: counter)
        let lineBits = UInt(bitPattern: line)
        Gtk.connect(UnsafeMutableRawPointer(line), "changed") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let raw = UnsafeMutableRawPointer(bitPattern: lineBits) else { return }
                var text = gtk_editable_get_text(op(raw)).map { String(cString: $0) } ?? ""
                if text.count > CleanRecipe.ruleLimit {
                    text = String(text.prefix(CleanRecipe.ruleLimit))
                    gtk_editable_set_text(op(raw), text)
                }
                self?.showCount(text)
            }
        }
        showCount(recipe.rules)
        SettingsRows.add(line, to: rules)

        let tune = SettingsRows.group(Localized.text("Fine-tune"), on: page)
        SettingsRows.add(
            switchRow(
                Localized.text("Ask the agent to write less"),
                Localized.text("Words nobody reads are never written, paid for or streamed."), recipe.tellsAgent,
                tile: (.conversation, "clean-tile-info")
            ) { $0.tellsAgent = $1 }, to: tune)
        let tidies = switchRow(
            Localized.text("Tidy with a model"), "", recipe.modelTidies, tile: (.yourModel, "clean-tile-special")
        ) { $0.modelTidies = $1 }
        teller = UInt(bitPattern: tidies)
        SettingsRows.add(tidies, to: tune)
        SettingsRows.add(
            switchRow(
                Localized.text("One stop shorter on a phone"), Localized.text("A small screen reads the next stop down."),
                recipe.smallerScreensShorter, tile: (.phone, "clean-tile-accent")
            ) { $0.smallerScreensShorter = $1 }, to: tune)
        let renameRow = entryRow(Localized.text("Rename this stop"), text: recipe.names[level.id] ?? "") {
            [weak self] text in
            guard let self else { return }
            let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let level = self.level
            CleanSetting.update { $0.names[level.id] = name.isEmpty ? nil : String(name.prefix(24)) }
            self.refresh(settled: true)
        }
        adw_entry_row_add_prefix(ptr(renameRow), tile(.rename, css: "clean-tile-gray"))
        rename = UInt(bitPattern: renameRow)
        SettingsRows.add(renameRow, to: tune)

        let tally = SettingsRows.group(nil, on: page)
        SettingsColumns.follow(tally)
        SettingsRows.add(receiptCard(), to: tally)

        observer = NotificationCenter.default.addObserver(
            forName: CleanSetting.didChange, object: nil, queue: nil
        ) { [weak self] note in
            guard CleanChange.key(note) == "preview" else { return }
            Gtk.onMain { [weak self] in self?.showPreview(settled: false) }
        }
        refresh(settled: true)
    }

    private func stopHeader() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        Gtk.margins(column, top: 4, bottom: 14, leading: 2)
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let icon = gtk_image_new_from_icon_name(AppIcon.cleanEdited.name)!
        gtk_image_set_pixel_size(op(icon), 24)
        Gtk.addClass(icon, "accent")
        let title = Gtk.label("", css: "clean-stop-title", selectable: false)
        gtk_box_append(ptr(row), icon)
        gtk_box_append(ptr(row), title)
        let caption = Gtk.label("", css: "clean-stop-caption", wrap: true, selectable: false)
        let explanation = Gtk.label("", css: "dim-label", wrap: true, selectable: false)
        Gtk.margins(explanation, top: 6, bottom: 0, leading: 0)
        for label in [caption, explanation] {
            gtk_widget_set_halign(label, GTK_ALIGN_FILL)
            gtk_widget_set_hexpand(label, 1)
            gtk_label_set_xalign(op(label), 0)
        }
        for child in [row, caption, explanation] { gtk_box_append(ptr(column), child) }
        stopIcon = UInt(bitPattern: icon)
        stopTitle = UInt(bitPattern: title)
        stopCaption = UInt(bitPattern: caption)
        stopExplanation = UInt(bitPattern: explanation)
        return column
    }

    /// The five stops as one pill, each wearing its glyph and name, with what it keeps of the
    /// preview beneath it. A press picks; the arrow keys walk the group as any toggle set does.
    private func dial() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.margins(column, top: 0, bottom: 14, leading: 0)
        let strip = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_box_set_homogeneous(ptr(strip), 1)
        Gtk.addClass(strip, "clean-dial")
        let shares = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_box_set_homogeneous(ptr(shares), 1)
        Gtk.margins(shares, leading: 4, trailing: 4)
        var first: UnsafeMutablePointer<GtkWidget>?
        for stop in CleanLevel.allCases {
            let button = gtk_toggle_button_new()!
            Gtk.addClass(button, "clean-stop")
            if let first { gtk_toggle_button_set_group(ptr(button), ptr(first)) } else { first = button }
            let inner = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
            let icon = gtk_image_new_from_icon_name(SettingsCleanPage.icon(stop).name)!
            gtk_image_set_pixel_size(op(icon), 18)
            let name = Gtk.label(stop.title, css: "clean-stop-name", selectable: false)
            gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_END)
            gtk_widget_set_halign(name, GTK_ALIGN_CENTER)
            gtk_label_set_xalign(op(name), 0.5)
            gtk_box_append(ptr(inner), icon)
            gtk_box_append(ptr(inner), name)
            gtk_button_set_child(ptr(button), inner)
            gtk_widget_set_tooltip_text(button, stop.caption)
            let bits = UInt(bitPattern: button)
            Gtk.onNotify(UnsafeMutableRawPointer(button), property: "active") { [weak self] in
                guard let raw = UnsafeMutableRawPointer(bitPattern: bits),
                    gtk_toggle_button_get_active(ptr(raw)) != 0
                else { return }
                Gtk.onMain { [weak self] in self?.choose(stop) }
            }
            gtk_box_append(ptr(strip), button)
            let share = Gtk.label("", css: "clean-stop-share", selectable: false)
            gtk_widget_set_halign(share, GTK_ALIGN_CENTER)
            gtk_label_set_xalign(op(share), 0.5)
            gtk_box_append(ptr(shares), share)
            stops.append(bits)
            stopNames.append(UInt(bitPattern: name))
            stopShares.append(UInt(bitPattern: share))
        }
        gtk_box_append(ptr(column), strip)
        gtk_box_append(ptr(column), shares)
        return column
    }

    private func previewCard() -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 12)
        Gtk.addClass(card, "card")
        Gtk.margins(card, top: 0, bottom: 4, leading: 0)
        let inner = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 12)
        Gtk.margins(inner, 18)
        gtk_box_append(ptr(card), inner)
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let source = Gtk.label("", css: "dim-label", selectable: false)
        gtk_widget_set_hexpand(source, 1)
        gtk_widget_set_halign(source, GTK_ALIGN_START)
        let credit = Gtk.label("", css: "clean-credit", selectable: false)
        gtk_box_append(ptr(head), source)
        gtk_box_append(ptr(head), credit)
        let text = Gtk.markupLabel("", css: "prose")
        gtk_label_set_wrap(op(text), 1)
        gtk_label_set_xalign(op(text), 0)
        gtk_label_set_lines(op(text), 14)
        gtk_label_set_ellipsize(op(text), PANGO_ELLIPSIZE_END)
        let questions = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        for child in [head, text, questions, Gtk.hairline(), meter()] { gtk_box_append(ptr(inner), child) }
        previewSource = UInt(bitPattern: source)
        previewCredit = UInt(bitPattern: credit)
        previewText = UInt(bitPattern: text)
        previewQuestions = UInt(bitPattern: questions)
        return card
    }

    private func meter() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 14)
        let cut = Gtk.label("", css: "clean-cut", selectable: false)
        let words = Gtk.label("", css: "clean-meter-words", selectable: false)
        let time = Gtk.label("", css: "clean-meter-time", selectable: false)
        for label in [words, time] { gtk_widget_set_halign(label, GTK_ALIGN_START) }
        let figures = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        gtk_widget_set_valign(figures, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(figures), words)
        gtk_box_append(ptr(figures), time)
        gtk_box_append(ptr(row), cut)
        gtk_box_append(ptr(row), figures)
        let bar = gtk_level_bar_new_for_interval(0, 1)!
        for offset in ["low", "high", "full"] { gtk_level_bar_remove_offset_value(op(bar), offset) }
        Gtk.addClass(bar, "clean-meter")
        gtk_box_append(ptr(column), row)
        gtk_box_append(ptr(column), bar)
        meterCut = UInt(bitPattern: cut)
        meterWords = UInt(bitPattern: words)
        meterTime = UInt(bitPattern: time)
        meterBar = UInt(bitPattern: bar)
        return column
    }

    private func keepChips(_ recipe: CleanRecipe) -> UnsafeMutablePointer<GtkWidget> {
        var children: [UnsafeMutablePointer<GtkWidget>] = []
        for keep in CleanKeep.allCases {
            let chip = chipButton(keep.title, icon: SettingsCleanPage.icon(keep))
            gtk_toggle_button_set_active(ptr(chip), recipe.keeps.contains(keep) ? 1 : 0)
            let bits = UInt(bitPattern: chip)
            Gtk.onNotify(UnsafeMutableRawPointer(chip), property: "active") { [weak self] in
                guard let raw = UnsafeMutableRawPointer(bitPattern: bits) else { return }
                let on = gtk_toggle_button_get_active(ptr(raw)) != 0
                Gtk.onMain { [weak self] in
                    guard let self, !self.quiet else { return }
                    CleanSetting.update { recipe in
                        if on { recipe.keeps.insert(keep) } else { recipe.keeps.remove(keep) }
                    }
                    self.refresh(settled: true)
                }
            }
            chips.append(bits)
            children.append(chip)
        }
        let questions = chipButton(Localized.text("Questions"), icon: .lock)
        gtk_widget_set_sensitive(questions, 0)
        gtk_widget_set_tooltip_text(questions, Localized.text("Questions are always kept"))
        children.append(questions)
        let flow = Gtk.wrapRow(children, spacing: 8)
        Gtk.margins(flow, top: 2, bottom: 2, leading: 0)
        return flow
    }

    private func chipButton(_ title: String, icon: AppIcon) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_toggle_button_new()!
        Gtk.addClass(button, "clean-chip")
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let image = gtk_image_new_from_icon_name(icon.name)!
        gtk_image_set_pixel_size(op(image), 14)
        gtk_box_append(ptr(row), image)
        gtk_box_append(ptr(row), Gtk.label(title, selectable: false))
        gtk_button_set_child(ptr(button), row)
        return button
    }

    private func receiptCard() -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 14)
        Gtk.addClass(card, "clean-receipt")
        let icon = gtk_image_new_from_icon_name(AppIcon.hourglass.name)!
        gtk_image_set_pixel_size(op(icon), 26)
        Gtk.addClass(icon, "clean-receipt-icon")
        let words = Gtk.label("", css: "clean-receipt-words", selectable: false)
        let line = Gtk.label("", css: "dim-label", wrap: true, selectable: false)
        for label in [words, line] {
            gtk_widget_set_halign(label, GTK_ALIGN_START)
            gtk_label_set_xalign(op(label), 0)
        }
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        gtk_widget_set_valign(column, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(column), words)
        gtk_box_append(ptr(column), line)
        gtk_box_append(ptr(card), icon)
        gtk_box_append(ptr(card), column)
        receipt = UInt(bitPattern: card)
        receiptWords = UInt(bitPattern: words)
        receiptLine = UInt(bitPattern: line)
        return card
    }

    private func glyph(_ icon: AppIcon, css: String) -> UnsafeMutablePointer<GtkWidget> {
        let image = gtk_image_new_from_icon_name(icon.name)!
        Gtk.addClass(image, css)
        return image
    }

    private func tile(_ icon: AppIcon, css: String) -> UnsafeMutablePointer<GtkWidget> {
        let holder = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(holder, "clean-tile")
        Gtk.addClass(holder, css)
        gtk_widget_set_valign(holder, GTK_ALIGN_CENTER)
        gtk_widget_set_halign(holder, GTK_ALIGN_CENTER)
        gtk_widget_set_hexpand(holder, 0)
        gtk_widget_set_size_request(holder, 28, 28)
        let image = gtk_image_new_from_icon_name(icon.name)!
        gtk_image_set_pixel_size(op(image), 15)
        gtk_widget_set_halign(image, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(image, GTK_ALIGN_CENTER)
        gtk_box_set_homogeneous(ptr(holder), 1)
        gtk_box_append(ptr(holder), image)
        return holder
    }

    private func switchRow(
        _ title: String, _ subtitle: String?, _ value: Bool, tile: (AppIcon, String),
        change: @escaping @Sendable (inout CleanRecipe, Bool) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let row = SettingsRows.switchRow(title: title, subtitle: subtitle, value: value) { [weak self] on in
            Gtk.onMain { [weak self] in
                CleanSetting.update { change(&$0, on) }
                self?.refresh(settled: true)
            }
        }
        adw_action_row_add_prefix(ptr(row), self.tile(tile.0, css: tile.1))
        return row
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

    private func showCount(_ text: String) {
        guard let raw = UnsafeMutableRawPointer(bitPattern: rulesCount) else { return }
        gtk_label_set_text(op(raw), text.isEmpty ? "" : "\(text.count)/\(CleanRecipe.ruleLimit)")
    }

    private func choose(_ level: CleanLevel) {
        guard level != self.level else { return }
        self.level = level
        CleanSetting.update { $0.level = level }
        refresh(settled: true)
    }

    private func refresh(settled: Bool) {
        let recipe = CleanSetting.current
        let rungs = CleanLadder.rungs(CleanPreviewSource.text, recipe: recipe)
        if let raw = UnsafeMutableRawPointer(bitPattern: stopIcon) {
            gtk_image_set_from_icon_name(op(raw), SettingsCleanPage.icon(level).name)
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: stopTitle) { gtk_label_set_text(op(raw), recipe.name(of: level)) }
        if let raw = UnsafeMutableRawPointer(bitPattern: stopCaption) { gtk_label_set_text(op(raw), level.caption) }
        if let raw = UnsafeMutableRawPointer(bitPattern: stopExplanation) { gtk_label_set_text(op(raw), level.explanation) }
        quiet = true
        for (index, stop) in CleanLevel.allCases.enumerated() {
            if let raw = UnsafeMutableRawPointer(bitPattern: stops[index]), stop == level,
                gtk_toggle_button_get_active(ptr(raw)) == 0
            {
                gtk_toggle_button_set_active(ptr(raw), 1)
            }
            if let raw = UnsafeMutableRawPointer(bitPattern: stopNames[index]) {
                gtk_label_set_text(op(raw), recipe.name(of: stop))
            }
            if let raw = UnsafeMutableRawPointer(bitPattern: stopShares[index]) {
                let kept = rungs.first { $0.level == stop }?.kept ?? 1
                gtk_label_set_text(op(raw), "\(Int((kept * 100).rounded()))%")
                if stop == level {
                    gtk_widget_add_css_class(ptr(raw), "clean-stop-share-on")
                } else {
                    gtk_widget_remove_css_class(ptr(raw), "clean-stop-share-on")
                }
            }
        }
        for (index, keep) in CleanKeep.allCases.enumerated() {
            guard let raw = UnsafeMutableRawPointer(bitPattern: chips[index]) else { continue }
            let on: Int32 = recipe.keeps.contains(keep) ? 1 : 0
            if gtk_toggle_button_get_active(ptr(raw)) != on { gtk_toggle_button_set_active(ptr(raw), on) }
        }
        quiet = false
        if let raw = UnsafeMutableRawPointer(bitPattern: rename) {
            adw_preferences_row_set_title(ptr(raw), Localized.text("Rename this stop") + " · " + level.title)
            gtk_editable_set_text(op(raw), recipe.names[level.id] ?? "")
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: teller) {
            adw_action_row_set_subtitle(
                ptr(raw), CleanTellerWords.line(CleanDesk.shared.teller(for: recipe), recipe: recipe))
        }
        let saved = CleanReceipt.week()
        if let raw = UnsafeMutableRawPointer(bitPattern: receipt) { gtk_widget_set_visible(ptr(raw), saved == 0 ? 0 : 1) }
        if let raw = UnsafeMutableRawPointer(bitPattern: receiptWords) {
            gtk_label_set_text(
                op(raw),
                Localized.text("%@ words", NumberFormatter.localizedString(from: NSNumber(value: saved), number: .decimal)))
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: receiptLine) {
            gtk_label_set_text(
                op(raw), Localized.text("you didn’t have to read this week, about %ld minutes", CleanReceipt.weekMinutes()))
        }
        showPreview(settled: false)
        settleGeneration += 1
        let generation = settleGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + (settled ? 0.25 : 0.6)) { [weak self] in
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
        if shown.text != shownText, let raw = UnsafeMutableRawPointer(bitPattern: previewText) {
            shownText = shown.text
            gtk_label_set_markup(
                op(raw),
                PangoMarkdown.render(
                    shown.text, dim: palette.textDim, code: palette.info, accent: palette.accent, cache: false))
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: previewQuestions) {
            while let child = gtk_widget_get_first_child(ptr(raw)) { gtk_box_remove(ptr(raw), child) }
            for decision in shown.decisions { gtk_box_append(ptr(raw), question(decision.question)) }
            gtk_widget_set_visible(ptr(raw), shown.decisions.isEmpty ? 0 : 1)
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: previewCredit) {
            let credit: String
            if let bar = shown.bar, bar.writing {
                credit = "✦ " + Localized.text("tidying…")
            } else if let writer = shown.bar?.writer {
                credit = "✦ " + writer
            } else {
                credit = ""
            }
            gtk_label_set_text(op(raw), credit)
        }
        let whole = CleanText.words(source)
        showMeter(before: shown.bar?.wordsBefore ?? whole, after: shown.bar?.wordsAfter ?? whole)
    }

    private func showMeter(before: Int, after: Int) {
        let share = before == 0 ? 1 : min(1, Double(after) / Double(before))
        let percent = Int(((1 - share) * 100).rounded())
        if let raw = UnsafeMutableRawPointer(bitPattern: meterCut) {
            gtk_label_set_text(op(raw), percent == 0 ? "0%" : "\u{2212}\(percent)%")
            if percent == 0 {
                gtk_widget_add_css_class(ptr(raw), "clean-cut-none")
            } else {
                gtk_widget_remove_css_class(ptr(raw), "clean-cut-none")
            }
        }
        let number = NumberFormatter.localizedString(from: NSNumber(value: after), number: .decimal)
        let whole = NumberFormatter.localizedString(from: NSNumber(value: before), number: .decimal)
        if let raw = UnsafeMutableRawPointer(bitPattern: meterWords) {
            gtk_label_set_text(
                op(raw),
                after == before ? Localized.text("%@ words", whole) : Localized.text("%@ of %@ words", number, whole))
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: meterTime) {
            gtk_label_set_text(
                op(raw),
                after == before
                    ? Localized.text("%@ to read", CleanReceipt.duration(reading: before))
                    : Localized.text(
                        "%@ to read instead of %@", CleanReceipt.duration(reading: after),
                        CleanReceipt.duration(reading: before)))
        }
        if let raw = UnsafeMutableRawPointer(bitPattern: meterBar) { gtk_level_bar_set_value(op(raw), share) }
    }

    private func question(_ text: String) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(row, "clean-question-card")
        let arrow = Gtk.label("\u{21B3}", css: "accent", selectable: false)
        gtk_widget_set_valign(arrow, GTK_ALIGN_START)
        let label = Gtk.label(text, css: "clean-question", wrap: true, selectable: false)
        gtk_label_set_xalign(op(label), 0)
        gtk_widget_set_hexpand(label, 1)
        gtk_box_append(ptr(row), arrow)
        gtk_box_append(ptr(row), label)
        return row
    }
}
