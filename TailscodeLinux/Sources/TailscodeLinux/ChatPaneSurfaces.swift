import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension ChatPane {
    /// An empty pane asks which server rather than captioning itself. The chooser owns the
    /// transcript area until something fills it, and every re-render keeps the person's place.
    func showChooser(_ model: PaneChooser) {
        leaveSlots()
        chooser = model
        renderChooser()
    }

    var chooserShown: Bool { chooser != nil }

    var chooserServerID: String? { chooser?.serverID }

    /// A pane holding an unanswered question or a slot is not an empty pane looking for a chat:
    /// the listing may refresh under it, but nothing may fill it except the person who opened it.
    var isAnswering: Bool {
        chooser != nil || isSlot
    }

    /// One line describing the chooser, for the headless driver: the question, then the rows with
    /// the cursor marked.
    var chooserSummary: String? {
        guard let chooser else { return nil }
        let rows = chooser.rows.enumerated().map { index, row in
            let badge = row.badge.map { " (\($0.text))" } ?? ""
            return "\(index == chooser.cursor ? "*" : "")\(row.title)\(badge) — \(row.detail)"
        }
        return "\(chooser.heading) [\(rows.joined(separator: " | "))]"
    }

    /// A fresh listing under an open chooser: the same question, answered with what is true now.
    func restateChooser(
        servers: [PaneChooserServer], entries: [SessionEntry], watching: WatchSummary? = nil
    ) {
        guard let current = chooser else { return }
        var next = current.restated(servers: servers, entries: entries)
        if let watching { next.watchSummary = watching }
        chooser = next
        renderChooser()
    }

    /// The terminal moved: the row that offers its folder says the folder it is in now.
    func followTerminal(_ folder: String?, on server: String?) {
        guard var model = chooser, folder != model.terminalFolder || server != model.terminalServer
        else { return }
        model.setTerminalFolder(folder, on: server)
        chooser = model
        renderChooser()
    }

    /// The chooser answers the keyboard before the shortcut table does — but only for the keys it
    /// binds, so `ctrl+w` verbs, `?` and everything else still reach the window.
    func handleChooserChord(_ chord: KeyChord) -> Bool {
        guard var model = chooser, let command = PaneChooser.command(for: chord) else {
            return false
        }
        let (handled, action) = model.handle(command)
        guard handled else { return false }
        chooser = model
        if let action {
            host?.pane(self, chose: action)
        } else {
            renderChooser()
        }
        return true
    }

    func renderChooser() {
        guard let model = chooser else { return }
        Gtk.removeChildren(of: transcriptBox)
        forgetRowWidgets()
        placeholderShown = true
        currentPlaceholder = nil
        pendingReveal = false
        gtk_widget_set_opacity(transcriptBox, 1)
        gtk_box_append(
            ptr(transcriptBox),
            ChooserView.make(model) { [weak self] index in
                Gtk.onMain { [weak self] in self?.activateChooserRow(index) }
            })
    }

    func activateChooserRow(_ index: Int) {
        guard var model = chooser else { return }
        host?.paneClicked(self)
        model.focus(index)
        let action = model.rows.indices.contains(index) ? model.rows[index].action : nil
        guard let action else { return }
        let outcome = model.activate(action)
        chooser = model
        if let outcome {
            host?.pane(self, chose: outcome)
        } else {
            renderChooser()
        }
    }

    static let startersKey = "starters"

    /// A chat with nothing in it asks what it should do, and offers four ways to begin. A starter
    /// fills the composer and sends nothing: the words are the person's to change.
    func showStarters() {
        chooser = nil
        if placeholderShown, currentPlaceholder == Self.startersKey { return }
        currentPlaceholder = Self.startersKey
        Gtk.removeChildren(of: transcriptBox)
        forgetRowWidgets()
        placeholderShown = true
        pendingReveal = false
        gtk_widget_set_opacity(transcriptBox, 1)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.addClass(column, "empty-chat")
        gtk_box_append(
            ptr(column), Gtk.label(ChatSuggestion.headline, css: "empty-headline", selectable: false))
        for suggestion in ChatSuggestion.all {
            let words = suggestion.prompt
            let parts = ChatChips.control(
                glyph: suggestion.glyph, word: suggestion.title, tone: .live, label: suggestion.title
            ) { [weak self] in
                Gtk.onMain { [weak self] in self?.addWordsToComposer(words, announcing: false) }
            }
            gtk_widget_set_halign(parts.button, GTK_ALIGN_START)
            gtk_box_append(ptr(column), parts.button)
        }
        gtk_box_append(ptr(transcriptBox), column)
    }

    static let welcomeKey = "welcome"

    /// The pane with no conversation and no server to hold one draws Core's welcome rather than a
    /// blank page: the title, the sentence, the one step standing in the way and the buttons that
    /// open the checklist. A pane that holds a chat or is asking which server keeps what it has.
    func showWelcome(_ welcome: EmptyWelcome, onAction: @escaping @Sendable (EmptyWelcome.Intent) -> Void) {
        guard sessionID == nil, chooser == nil, video == nil, page == nil, preview == nil else { return }
        if shownWelcome == welcome { return }
        let answer = welcome.step.answer
        if let answer, let welcomeAnswer, welcome.movesOnlyTheAnswer(since: shownWelcome) {
            drawnWelcome = welcome
            welcomeAnswer.show(answer)
            return
        }
        drawnWelcome = welcome
        currentPlaceholder = Self.welcomeKey
        noteLooseKeyboard()
        Gtk.removeChildren(of: transcriptBox)
        forgetRowWidgets()
        placeholderShown = true
        pendingReveal = false
        gtk_widget_set_opacity(transcriptBox, 1)
        welcomeAnswer = answer.map(LocalAnswerCardView.init(showing:))
        gtk_box_append(
            ptr(transcriptBox), Self.welcomeView(welcome, answer: welcomeAnswer, onAction: onAction))
        if let scroller = transcriptScroller, let place = gtk_scrolled_window_get_vadjustment(op(scroller)) {
            gtk_adjustment_set_value(place, gtk_adjustment_get_lower(place))
        }
    }

    /// The welcome stands in the middle of the pane it fills, centred the way the Mac's is: a mark,
    /// the title, the sentence, the one step in the way and the presses, each on the pane's axis.
    /// - Parameter answer: the step drawn by its own card, where that is what answering takes.
    static func welcomeView(
        _ welcome: EmptyWelcome, answer: LocalAnswerCardView? = nil,
        onAction: @escaping @Sendable (EmptyWelcome.Intent) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 12)
        Gtk.addClass(column, "empty-chat")
        gtk_widget_set_halign(column, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(column, GTK_ALIGN_CENTER)
        gtk_widget_set_vexpand(column, 1)
        let emblem = Gtk.label("◎", css: "welcome-emblem", selectable: false)
        tailscode_set_accessible_hidden(emblem, 1)
        let title = Gtk.label(welcome.title, css: "empty-headline", selectable: false)
        let detail = welcomeText(welcome.detail, css: "dim")
        gtk_label_set_justify(op(detail), GTK_JUSTIFY_CENTER)
        for part in [emblem, title, detail] {
            gtk_label_set_xalign(op(part), 0.5)
            gtk_widget_set_halign(part, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(column), part)
        }
        if !welcome.agents.isEmpty {
            let marks = FirstRunDialog.agentMarks(welcome.agents)
            gtk_widget_set_halign(marks, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(column), marks)
        }
        if let answer {
            Gtk.addClass(answer.widget, "card")
            Gtk.addClass(answer.widget, "welcome-step")
        }
        gtk_box_append(ptr(column), answer?.widget ?? welcomeStep(welcome.step, onAction: onAction))
        let buttons = welcomeButtons(welcome, onAction: onAction)
        gtk_widget_set_halign(buttons, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(column), buttons)
        for choice in [WelcomeAvatarTable.welcomeAvatarTable(), WelcomeLookRow.welcomeLookRow()] {
            gtk_widget_set_halign(choice, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(column), choice)
        }
        return column
    }

    func clearWelcome() {
        guard welcomeShown else { return }
        currentPlaceholder = nil
        drawnWelcome = nil
        noteLooseKeyboard()
        Gtk.removeChildren(of: transcriptBox)
    }

    /// Remembers that the keyboard is on something of the welcome's that is about to go.
    private func noteLooseKeyboard() {
        if transcriptHoldsTheKeyboard { welcomeLostTheKeyboard = true }
    }

    /// Whether a chat that opens where the welcome stood gets the keyboard for its box: it was on one of
    /// the welcome's presses. GTK would hand it to the next thing it finds, which is a prompt's own
    /// words, every one of them selected.
    func takesTheWelcomesKeyboard() -> Bool {
        defer { welcomeLostTheKeyboard = false }
        guard entry == nil else { return false }
        return transcriptHoldsTheKeyboard || (welcomeLostTheKeyboard && focusedWidget == nil)
    }

    private var transcriptHoldsTheKeyboard: Bool {
        focusedWidget.map { gtk_widget_is_ancestor($0, transcriptBox) != 0 } == true
    }

    private var focusedWidget: UnsafeMutablePointer<GtkWidget>? {
        host?.windowWidget.flatMap { tailscode_focused_widget($0) }
    }

    var welcomeShown: Bool { currentPlaceholder == Self.welcomeKey }

    static func welcomeText(_ text: String, css: String) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(text, css: css, wrap: true, selectable: false)
        gtk_label_set_max_width_chars(op(label), 64)
        return label
    }

    static func welcomeStep(
        _ step: EmptyWelcome.Step, onAction: @escaping @Sendable (EmptyWelcome.Intent) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.groupBox(
            GTK_ORIENTATION_VERTICAL, spacing: 6, spoken: "\(step.title). \(step.detail)")
        Gtk.addClass(card, "card")
        Gtk.addClass(card, "welcome-step")
        gtk_box_append(ptr(card), Gtk.label(step.title, css: "step-title", selectable: false))
        gtk_box_append(ptr(card), welcomeText(step.detail, css: "fr-prose"))
        if let command = step.command {
            let line = Gtk.label(command, css: "tool-line", wrap: true, selectable: true)
            Gtk.addClass(line, "fr-command")
            gtk_label_set_wrap_mode(op(line), PANGO_WRAP_WORD_CHAR)
            gtk_label_set_max_width_chars(op(line), 64)
            gtk_label_set_xalign(op(line), 0)
            gtk_box_append(ptr(card), line)
        }
        if let fix = step.fix {
            let button = welcomeButton(fix, css: [step.offers ? "suggested-action" : "flat"], onAction: onAction)
            gtk_widget_set_halign(button, GTK_ALIGN_START)
            gtk_box_append(ptr(card), button)
        }
        return card
    }

    static func welcomeButtons(
        _ welcome: EmptyWelcome, onAction: @escaping @Sendable (EmptyWelcome.Intent) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        if let primary = welcome.primary {
            gtk_box_append(ptr(row), welcomeButton(primary, css: ["suggested-action"], onAction: onAction))
        }
        for action in welcome.secondary {
            gtk_box_append(ptr(row), welcomeButton(action, css: ["flat"], onAction: onAction))
        }
        return row
    }

    static func welcomeButton(
        _ action: EmptyWelcome.Action, css: [String],
        onAction: @escaping @Sendable (EmptyWelcome.Intent) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let intent = action.intent
        let button = Gtk.button(action.title, css: css) { Gtk.onMain { onAction(intent) } }
        Tip.set(button, action.help)
        return button
    }

    func showPlaceholder(_ text: String) {
        chooser = nil
        if placeholderShown, currentPlaceholder == text { return }
        currentPlaceholder = text
        openTimer.note("placeholder \(text)")
        Gtk.removeChildren(of: transcriptBox)
        forgetRowWidgets()
        placeholderShown = true
        pendingReveal = false
        gtk_widget_set_opacity(transcriptBox, 1)
        let label = Gtk.label(text, css: "dim", selectable: false)
        Gtk.margins(label, top: 24, bottom: 24)
        gtk_box_append(ptr(transcriptBox), label)
    }

    /// A sentence for a screen reader, spoken once and only for the pane the reader is working
    /// in: a turn ending, an approval and a question are news nobody sees if they are not looking
    /// at the screen. A toolkit older than the call has nothing to say it with, and says nothing.
    func announce(_ words: String) {
        guard tailscode_can_announce() != 0, host?.activePane === self, !words.isEmpty else {
            return
        }
        tailscode_accessible_announce(root, words, 0)
    }

    /// Closing the search gives the keyboard back to where it was called from.
    func setFindShown(_ shown: Bool) {
        let hasTheKeyboard = findHasTheKeyboard
        if shown, !hasTheKeyboard { findCameFromTheBox = composerHasFocus() }
        gtk_widget_set_visible(findBar, shown ? 1 : 0)
        if shown {
            gtk_widget_grab_focus(findEntry)
            readTurnsForFind()
            runFind()
        } else {
            gtk_editable_set_text(op(findEntry), "")
            clearFindHighlight()
            findMatches = []
            gtk_label_set_text(op(findCountLabel), "")
            guard hasTheKeyboard else { return }
            if findCameFromTheBox { focusComposer() } else { leaveComposer() }
        }
    }

    private var findHasTheKeyboard: Bool {
        guard let window = host?.windowWidget, let focused = tailscode_focused_widget(window) else { return false }
        return gtk_widget_is_ancestor(focused, findBar) != 0
    }

    var findShown: Bool { gtk_widget_get_visible(findBar) != 0 }

    func findQuery() -> String {
        guard let raw = gtk_editable_get_text(op(findEntry)) else { return "" }
        return String(cString: raw)
    }

    /// Looks through what the rows say now. New words begin at the first place they are found and bring
    /// it into sight; the same words in a conversation that has moved on keep the place they were at.
    func runFind() {
        let words = findQuery()
        let isNew = words != foundWords
        foundWords = words
        let needle = TextNeedle(words)
        clearFindHighlight()
        guard !needle.isEmpty else {
            findMatches = []
            gtk_label_set_text(op(findCountLabel), "")
            return
        }
        readTurnsForFind()
        findMatches = renderedRows.indices.filter { needle.isIn(wordsForFind(of: renderedRows[$0])) }
        if isNew { findCursor = 0 }
        if findCursor >= findMatches.count { findCursor = max(0, findMatches.count - 1) }
        updateFindCount()
        guard !findMatches.isEmpty else { return }
        applyFindHighlight(scroll: isNew)
    }

    /// What Find reads in a row now: a turn nobody has read into steps says nothing until
    /// `readTurnsForFind` has.
    private func wordsForFind(of row: TranscriptRow) -> String {
        if case .brain(let brain) = row.kind { return brain.slot.findWordsIfRead ?? "" }
        return row.searchText
    }

    /// Reads the turns Find has not been able to look in yet, off the main loop and newest first,
    /// and looks again once they are read: a long conversation is thousands of steps, and the
    /// first key would otherwise wait for all of them.
    private func readTurnsForFind() {
        guard !isReadingForFind else { return }
        let unread = renderedRows.reversed().compactMap { row -> NeuralTurnSlot? in
            guard case .brain(let brain) = row.kind, !brain.slot.isRead else { return nil }
            return brain.slot
        }
        guard !unread.isEmpty else { return }
        isReadingForFind = true
        Task.detached(priority: .userInitiated) { [weak self] in
            for slot in unread { _ = slot.findWords }
            Gtk.onMain { [weak self] in self?.finishReadingForFind() }
        }
    }

    /// The turns are read: the search is made again with the reader kept on the match they are on,
    /// and taken to the first one if there was none before.
    private func finishReadingForFind() {
        isReadingForFind = false
        guard findShown, !isParked else { return }
        let place = findMatches.indices.contains(findCursor) ? findMatches[findCursor] : -1
        let current = renderedRows.indices.contains(place) ? renderedRows[place].key : nil
        runFind()
        guard !findMatches.isEmpty else { return }
        findCursor = findMatches.firstIndex { renderedRows[$0].key == current } ?? 0
        updateFindCount()
        applyFindHighlight(scroll: current == nil)
    }

    func stepFind(by delta: Int) {
        if findQuery() != foundWords { runFind() }
        guard !findMatches.isEmpty else { return }
        let count = findMatches.count
        findCursor = ((findCursor + delta) % count + count) % count
        updateFindCount()
        applyFindHighlight(scroll: true)
    }

    func updateFindCount() {
        gtk_label_set_text(
            op(findCountLabel),
            findMatches.isEmpty
                ? Localized.text("No matches") : "\(findCursor + 1)/\(findMatches.count)")
    }

    /// Marks the current match, and on an explicit jump scrolls it to the upper third so the eye
    /// lands on the hit rather than hunting for it.
    func applyFindHighlight(scroll: Bool) {
        guard findMatches.indices.contains(findCursor) else { return }
        let index = findMatches[findCursor]
        guard index < rowWidgets.count,
            let raw = UnsafeMutableRawPointer(bitPattern: rowWidgets[index])
        else { return }
        clearFindHighlight()
        let widget: UnsafeMutablePointer<GtkWidget> = ptr(raw)
        Gtk.addClass(widget, "find-hit")
        highlightedRow = rowWidgets[index]
        guard scroll else { return }
        let offset = tailscode_widget_offset_y(widget, canvasBox ?? transcriptBox)
        guard offset >= 0, let scroller = transcriptScroller,
            let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller))
        else { return }
        let page = gtk_adjustment_get_page_size(adjustment)
        let ceiling = max(0, gtk_adjustment_get_upper(adjustment) - page)
        gtk_adjustment_set_value(adjustment, min(max(0, offset - page * 0.3), ceiling))
    }

    func clearFindHighlight() {
        guard highlightedRow != 0,
            let raw = UnsafeMutableRawPointer(bitPattern: highlightedRow)
        else { return }
        gtk_widget_remove_css_class(ptr(raw) as UnsafeMutablePointer<GtkWidget>, "find-hit")
        highlightedRow = 0
    }

    func popupCommandPalette() { commandMenu?.open() }

    /// The keyboard goes into the box, or in a pane that holds no chat into whatever that is typed into.
    func focusComposer() {
        guard !enterSlot() else { return }
        gtk_widget_grab_focus(entryView)
    }

    /// Puts a quote of what the agent said into the box at the caret and leaves the caret under
    /// it, in insert mode: nothing is sent, and the reply goes out through the ordinary send.
    func replyWithQuote(_ quote: String) {
        editor.insertReplyQuote(quote)
        updateVimBadge()
    }

    /// The row under a turn's brain, which is its answer, put at the top of the window.
    func revealAnswer(afterBrain turnID: String) {
        guard let scroller = transcriptScroller, let canvas = canvasBox,
            gtk_scrolled_window_get_vadjustment(op(scroller)) != nil
        else { return }
        var found: Int?
        for (index, row) in renderedRows.enumerated() {
            if case .brain(let brain) = row.kind, brain.turn.id == turnID {
                found = index
                break
            }
        }
        guard let found else { return }
        let target = min(found + 1, rowWidgets.count - 1)
        guard target >= 0, let raw = UnsafeMutableRawPointer(bitPattern: rowWidgets[target]) else { return }
        var x = 0.0
        var y = 0.0
        var width = 0.0
        var height = 0.0
        guard tailscode_widget_bounds_in(ptr(raw), canvas, &x, &y, &width, &height) != 0 else { return }
        followsBottom = false
        adjust { _ in y - 8 }
    }

    /// A scrolled window conjures its own viewport, and a conjured one scrolls to whatever takes
    /// focus. Every row in a transcript is a button: a rebuild that destroys the row holding focus
    /// — which is every arrival of a running turn — and the close of a sibling pane both re-home
    /// focus inside this list, and the viewport answered by animating the transcript to the top
    /// under a reader who was mid-conversation. The sidebar paid this debt already
    /// (`makeSidebarViewport`); nothing had paid it here. What genuinely wants the transcript to
    /// move — find, a disclosure opening — scrolls by hand and is unaffected.
    func makeTranscriptViewport(
        _ child: UnsafeMutablePointer<GtkWidget>
    ) -> UnsafeMutablePointer<GtkWidget> {
        let viewport = gtk_viewport_new(nil, nil)!
        gtk_viewport_set_scroll_to_focus(op(viewport), 0)
        gtk_viewport_set_child(op(viewport), child)
        return viewport
    }

    /// The transcript box is a plain `GtkBox` and cannot hold focus, so grabbing it moved nothing
    /// and `ctrl+w` left the keyboard wherever it happened to be — often on a disclosure inside
    /// the transcript it had just left. The composer is what a person types into when a pane takes
    /// the keyboard, so that is what takes it.
    /// A pane that is asking which server, and which folder, owns the keyboard: its keys are the
    /// answers (↑↓, j/k, 1–9, Enter), so the composer must not hold the focus, or every one of them
    /// would be typed into a message nobody started. The same goes for a hand that got here with a
    /// command while vim is on: its next key is a command too.
    func focusTranscript() {
        if chooser != nil || host?.isCommanding == true { rest() } else { focusComposer() }
    }

    /// Everything the settings window can change that is not a colour, applied to this pane.
    /// Compact and dense change what a row *is*, so the transcript is rebuilt rather than
    /// restyled.
    func applyLayoutPreferences() {
        syncBrainSettings()
        editor.applyPreferences()
        if let canvasBox {
            gtk_box_set_spacing(ptr(canvasBox), Int32(TranscriptGaps.metrics.proseToFurnitureGap))
        }
        windowLimit = max(windowLimit, Preferences.transcriptWindow)
        updateVimBadge()
        queueLaneFit()
        tearDownAllRows()
        placeholderShown = true
        rebuildTranscriptRows()
        for view in brains.liveViews { view.panelsChanged() }
    }

    /// What a cost is said in moved: the day's rate, the person's unit, or what a full week of the
    /// plan is worth, which is read again with every poll of the limits. Only the words that state
    /// money are said again, where they stand. No row is a different row for it, so the page is
    /// neither emptied nor hidden nor moved.
    func restateMoney() {
        lastStatusSignature = ""
        updateStatus()
        replaceRows(where: \.statesMoney)
        rebuildTranscriptRows()
        for view in brains.liveViews { view.refreshContext() }
    }

    func retheme() {
        preview?.retheme()
        syncBrainSettings()
        rebuildTranscriptRows()
        for view in brains.liveViews { view.rethemed() }
    }

    /// Hands the row builder what the brains need to be built with: the style, the head the person
    /// opened, the turns that list their rows and the palette the stage is painted in.
    func syncBrainSettings() {
        rowBuilder.setBrains(brains.settings())
    }

    /// A choice about a brain changed: build the rows again with it. A pane showing a scripted
    /// conversation has no stream to rebuild from, so its rows are built where it stands.
    func brainSettingsChanged() {
        syncBrainSettings()
        guard let state = lastState else { return }
        if lease != nil {
            feed.rebuild(state)
        } else if !isParked {
            apply(state: state, rows: paneRows(for: state))
        }
    }

    /// What the conversation says about the head being written, as Core's brain model reads it.
    func brainContext(activity: ActivityKind?, fill: ContextFill?) -> NeuralBrainContext {
        NeuralBrainContext(
            activity: activity, fill: fill, providerID: activeSelection?.providerID,
            effortOptions: effortOptions(), effort: resolvedEffort())
    }

    /// A Task node, opened: the card of that call is expanded in the transcript and brought into
    /// view, which is what pressing its own row does.
    func openSubagentCard(_ key: String) {
        context.expanded.set(key, open: true)
        followsBottom = false
        if let index = renderedRows.firstIndex(where: { $0.key == key }),
            index < rowWidgets.count
        {
            rebuildRow(at: index)
            if let raw = UnsafeMutableRawPointer(bitPattern: rowWidgets[index]) {
                revealDisclosure(UInt(bitPattern: raw))
            }
        }
    }

    /// Rows for the current state, folded off the GLib main context — a ten-thousand-message
    /// conversation must never be re-parsed where the frame clock lives.
    func rebuildTranscriptRows() {
        guard let state = lastState else { return }
        if lease == nil, !isParked, entry == nil || isScripted {
            apply(state: state, rows: paneRows(for: state))
        } else {
            feed.rebuild(state)
        }
    }

    /// A pane showing a conversation the harness wrote, which has no stream behind it.
    var isScripted: Bool { brains.sessionKey == "demo" || brains.sessionKey == "live" }

    /// A fire-and-forget fetch for the open conversation, ended with it.
    @discardableResult
    func track(_ task: Task<Void, Never>) -> Task<Void, Never> {
        chatLife.add { task.cancel() }
        return task
    }
}
