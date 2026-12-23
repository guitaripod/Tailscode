import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The cards a turn stops on, docked at the end of the transcript where the CLI would be sitting
/// at a prompt: an approval with its three answers on keys, and a question as a form. Both are
/// states of the conversation, not messages in it.
enum PendingCards {
    /// The keys the three answers are on right now, read from the shortcut set the person has — a
    /// hint for a chord they rebound to something else would be a lie printed on a button.
    struct Hints: Sendable {
        var once: String?
        var always: String?
        var deny: String?

        init(once: String? = nil, always: String? = nil, deny: String? = nil) {
            self.once = once
            self.always = always
            self.deny = deny
        }

        init(_ shortcuts: ShortcutSet) {
            self.init(
                once: shortcuts.effective["approve.once"]?.first, always: shortcuts.effective["approve.always"]?.first,
                deny: shortcuts.effective["approve.deny"]?.first)
        }
    }

    /// A decisive button: a word, and after it the key that does the same thing, quiet.
    private static func decisive(
        _ word: String, hint: String?, css: String, onClick: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, css)
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let label = Gtk.label(word, selectable: false)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(row), label)
        if let hint {
            let key = Gtk.label("· " + hint, css: "btn-hint", selectable: false)
            gtk_label_set_ellipsize(op(key), PANGO_ELLIPSIZE_NONE)
            gtk_box_append(ptr(row), key)
        }
        gtk_button_set_child(ptr(button), row)
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(button, word)
        if let hint {
            tailscode_set_accessible_description(button, Localized.text("Key: %@", hint))
            KeyLayer.shared.writes(hint, on: button)
        }
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked", onClick)
        return button
    }

    static func permission(
        _ request: PermissionRequest, hints: Hints = Hints(),
        respond: @escaping @Sendable (PermissionDecision) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let what = request.title ?? request.toolName ?? Localized.text("a tool")
        let card = Gtk.groupBox(
            GTK_ORIENTATION_VERTICAL, spacing: 8,
            spoken: ActivityKind.needsApproval.spoken + ". " + Localized.text("Allow %@?", what))
        Gtk.addClass(card, "card")
        Gtk.addClass(card, "card-permission")

        let heading = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(
            ptr(heading), Gtk.label("⏸", css: "glyph-running", selectable: false))
        let title = Gtk.label(
            Localized.text("Allow %@?", what), css: "card-title", wrap: true)
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(heading), title)
        gtk_box_append(ptr(card), heading)

        if let tool = request.toolName, request.title != nil, tool != request.title {
            gtk_box_append(ptr(card), Gtk.label(tool, css: "tool-detail", selectable: false))
        }

        let once = decisive(Localized.text("Allow once"), hint: hints.once, css: "btn-primary") {
            respond(.once)
        }
        let always = decisive(Localized.text("Always"), hint: hints.always, css: "btn-quiet") {
            respond(.always)
        }
        let deny = decisive(Localized.text("Deny"), hint: hints.deny, css: "btn-danger") {
            respond(.reject)
        }
        for button in [once, always] { tailscode_pad_set_ground(button, TAILSCODE_PAD_GROUND_HELD) }
        tailscode_pad_set_asking(card, deny)
        let buttons = Gtk.wrapRow([once, always, deny])
        gtk_box_append(ptr(card), buttons)
        return card
    }

    /// A question outlives a restart because it is derived from the transcript, so a free-typed
    /// answer half-written for it does too — keyed by the ask and which of its questions.
    private static func draftScope(
        of request: QuestionRequest, question: Int, profileID: String, sessionID: String
    ) -> DraftScope {
        .answer(profileID: profileID, sessionID: sessionID, questionID: "\(request.id)#\(question)")
    }

    /// The answer went out, so nothing typed for it is a draft any more.
    static func forgetDrafts(of request: QuestionRequest, in entry: SessionEntry?) {
        for index in request.questions.indices {
            DraftStore.clear(
                draftScope(
                    of: request, question: index, profileID: entry?.profileID ?? "",
                    sessionID: entry?.session.id ?? request.sessionID))
        }
    }

    /// One question item at a time, which keeps the single-select fast path a single click. The
    /// collected answers go out through the caller, which routes them by message or by API as the
    /// backend demands.
    static func question(
        _ request: QuestionRequest, in entry: SessionEntry?,
        submit: @escaping @Sendable ([[String]]) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.groupBox(
            GTK_ORIENTATION_VERTICAL, spacing: 10,
            spoken: ActivityKind.needsAnswer.spoken + ". "
                + request.questions.map(\.question).joined(separator: " "))
        Gtk.addClass(card, "card")
        Gtk.addClass(card, "card-question")
        tailscode_pad_set_asking(card, nil)

        let collector = AnswerCollector(
            request: request, profileID: entry?.profileID ?? "",
            sessionID: entry?.session.id ?? request.sessionID, submit: submit)

        gtk_box_append(ptr(card), badgeRow())

        for (index, item) in request.questions.enumerated() {
            let section = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
            if !item.header.isEmpty {
                let topic = Gtk.label(item.header.uppercased(), css: "question-topic", selectable: false)
                gtk_label_set_ellipsize(op(topic), PANGO_ELLIPSIZE_NONE)
                gtk_widget_set_halign(topic, GTK_ALIGN_START)
                gtk_box_append(ptr(section), topic)
            }
            let asked = Gtk.label(item.question, css: "card-title", wrap: true)
            capWidth(asked)
            gtk_widget_set_margin_bottom(asked, 4)
            gtk_box_append(ptr(section), asked)

            let single = !item.multiple && request.questions.count == 1
            let tiles = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
            for option in item.options {
                let tile = optionTile(
                    option.label, detail: option.description, multiple: item.multiple, showsMark: !single
                ) {
                    if single {
                        collector.submitSingle(option.label)
                    } else {
                        collector.toggle(question: index, option: option.label)
                    }
                }
                if !single { tailscode_set_accessible_pressed(tile.button, 0) }
                gtk_box_append(ptr(tiles), tile.button)
                collector.register(
                    question: index, option: option.label, widget: tile.button, mark: tile.mark)
            }

            if !item.options.isEmpty { gtk_box_append(ptr(section), scrolling(tiles)) }

            if item.custom || item.options.isEmpty {
                let entry = gtk_entry_new()!
                gtk_entry_set_placeholder_text(
                    ptr(entry), Localized.text("Your own answer…"))
                Gtk.addClass(entry, "answer-entry")
                let scope = collector.draftScope(question: index)
                gtk_editable_set_text(op(entry), DraftStore.text(for: scope))
                let entryBits = UInt(bitPattern: entry)
                tailscode_set_accessible_label(entry, item.question)
                Gtk.connect(UnsafeMutableRawPointer(entry), "changed") {
                    guard let raw = UnsafeMutableRawPointer(bitPattern: entryBits),
                        let text = gtk_editable_get_text(op(raw))
                    else { return }
                    let typed = String(cString: text)
                    DraftStore.record(typed, for: scope)
                    collector.typing(question: index, text: typed)
                }
                collector.typing(question: index, text: DraftStore.text(for: scope))
                Gtk.connect(UnsafeMutableRawPointer(entry), "activate") {
                    guard let raw = UnsafeMutableRawPointer(bitPattern: entryBits),
                        let text = gtk_editable_get_text(op(raw))
                    else { return }
                    let answer = String(cString: text).trimmingCharacters(
                        in: .whitespacesAndNewlines)
                    guard !answer.isEmpty else { return }
                    if single {
                        collector.submitSingle(answer)
                    } else {
                        collector.setCustom(question: index, answer: answer)
                    }
                }
                gtk_box_append(ptr(section), entry)
            }
            gtk_box_append(ptr(card), section)
        }

        if request.questions.count > 1 || request.questions.contains(where: \.multiple) {
            let submitRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            let submit = Gtk.button(Localized.text("Answer"), css: ["btn-primary"]) {
                collector.submitAll()
            }
            gtk_widget_set_valign(submit, GTK_ALIGN_CENTER)
            tailscode_set_accessible_label(submit, Localized.text("Answer"))
            collector.attachSubmit(submit)
            gtk_box_append(ptr(submitRow), submit)
            gtk_box_append(ptr(card), submitRow)
        }
        return card
    }

    /// A wrapping label asks for the width of its text on one line unless told otherwise, so a long
    /// answer pushed the whole card wider than the transcript. Capped, it asks for a readable
    /// measure and wraps to whatever the card is given.
    private static func capWidth(_ label: UnsafeMutablePointer<GtkWidget>) {
        gtk_label_set_max_width_chars(op(label), 48)
        gtk_widget_set_hexpand(label, 1)
    }

    /// The answers of one question in a box that grows to fit them and then scrolls, so any number
    /// of options, with any amount of text, never makes a card taller than the window or wider
    /// than the transcript.
    private static func scrolling(_ content: UnsafeMutablePointer<GtkWidget>)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_propagate_natural_height(op(scroller), 1)
        gtk_scrolled_window_set_max_content_height(op(scroller), 360)
        gtk_scrolled_window_set_child(op(scroller), content)
        gtk_widget_set_hexpand(scroller, 1)
        return scroller
    }

    /// The card's own mark: a tinted badge with a question in it and the words that say who is asking.
    static func badgeRow() -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let badge = Gtk.label("?", css: "question-badge", selectable: false)
        gtk_label_set_xalign(op(badge), 0.5)
        gtk_label_set_yalign(op(badge), 0.5)
        gtk_widget_set_halign(badge, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(badge, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(row), badge)
        let words = Gtk.label(
            Localized.text("The agent has a question"), css: "dim-label", selectable: false)
        gtk_box_append(ptr(row), words)
        return row
    }

    /// One answer as a tile: a tick or a dot that says how many it takes, the answer in words and
    /// what it means under them. The tick is the tile's own state made visible; the tile alone is
    /// what takes the click.
    static func optionTile(
        _ label: String, detail: String, multiple: Bool, showsMark: Bool,
        onClick: @escaping @Sendable () -> Void
    ) -> (button: UnsafeMutablePointer<GtkWidget>, mark: UnsafeMutablePointer<GtkWidget>?) {
        let button = gtk_button_new()!
        Gtk.addClass(button, "answer-option")
        gtk_widget_set_hexpand(button, 1)
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        var mark: UnsafeMutablePointer<GtkWidget>?
        if showsMark {
            let check = gtk_check_button_new()!
            gtk_widget_set_can_target(check, 0)
            gtk_widget_set_can_focus(check, 0)
            gtk_widget_set_valign(check, GTK_ALIGN_CENTER)
            if !multiple { Gtk.addClass(check, "selection-mode") }
            gtk_box_append(ptr(row), check)
            mark = check
        }
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_hexpand(words, 1)
        gtk_widget_set_valign(words, GTK_ALIGN_CENTER)
        let title = Gtk.label(label, css: "answer-title", wrap: true, selectable: false)
        capWidth(title)
        gtk_widget_set_halign(title, GTK_ALIGN_START)
        gtk_box_append(ptr(words), title)
        if !detail.isEmpty {
            let meaning = Gtk.label(detail, css: "answer-detail", wrap: true, selectable: false)
            capWidth(meaning)
            gtk_widget_set_halign(meaning, GTK_ALIGN_START)
            gtk_box_append(ptr(words), meaning)
            tailscode_set_accessible_description(button, detail)
        }
        gtk_box_append(ptr(row), words)
        gtk_button_set_child(ptr(button), row)
        tailscode_set_accessible_label(button, label)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked", onClick)
        return (button, mark)
    }

    /// The minutes-long summarize as a card docked where the turn would be: the sweeping glyph
    /// says something is being turned over, the words say what and for how long. The elapsed line
    /// is handed back so the pane's own one-second clock can keep it honest without rebuilding the
    /// card.
    static func compacting(
        startedAt: Date, waiting: Bool,
        elapsedLabel: (UnsafeMutablePointer<GtkWidget>) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let story = CompactionStory.running(startedAt: startedAt, waiting: waiting)
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.addClass(card, "card")
        Gtk.addClass(card, "card-compaction")

        let heading = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let glyph = Gtk.label("◐", css: "glyph-running", selectable: false)
        let glyphBits = UInt(bitPattern: glyph)
        ActivityPulse.apply(ActivityKind.compacting.icon, to: glyph, text: "◐") { text in
            guard let raw = UnsafeMutableRawPointer(bitPattern: glyphBits) else { return }
            gtk_label_set_text(op(raw), text)
        }
        gtk_box_append(ptr(heading), glyph)
        let title = Gtk.label(story.title, css: "card-title", wrap: true, selectable: false)
        gtk_widget_set_hexpand(title, 1)
        gtk_widget_set_halign(title, GTK_ALIGN_START)
        gtk_box_append(ptr(heading), title)
        gtk_box_append(ptr(card), heading)

        let detail = Gtk.label(story.detail, css: "tool-detail", wrap: true, selectable: false)
        gtk_widget_set_halign(detail, GTK_ALIGN_START)
        gtk_box_append(ptr(card), detail)

        if let footnote = story.footnote {
            let elapsed = Gtk.label(footnote, css: "seam-footnote", selectable: false)
            gtk_widget_set_halign(elapsed, GTK_ALIGN_START)
            gtk_box_append(ptr(card), elapsed)
            elapsedLabel(elapsed)
        }
        return card
    }

    /// A refused compaction leads with the reason and ends on the one fact that matters: nothing
    /// was lost.
    static func compactionFailure(_ reason: String) -> UnsafeMutablePointer<GtkWidget> {
        let story = CompactionStory.failed(reason)
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.addClass(card, "card")
        Gtk.addClass(card, "card-compaction-failed")

        let heading = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(heading), Gtk.label("✗", css: "glyph-error", selectable: false))
        let title = Gtk.label(story.title, css: "card-title", wrap: true, selectable: false)
        gtk_widget_set_hexpand(title, 1)
        gtk_widget_set_halign(title, GTK_ALIGN_START)
        gtk_box_append(ptr(heading), title)
        gtk_box_append(ptr(card), heading)

        let detail = Gtk.label(story.detail, css: "agent-text", wrap: true)
        gtk_widget_set_halign(detail, GTK_ALIGN_START)
        gtk_box_append(ptr(card), detail)

        if let footnote = story.footnote {
            let label = Gtk.label(footnote, css: "seam-footnote", wrap: true, selectable: false)
            gtk_widget_set_halign(label, GTK_ALIGN_START)
            gtk_box_append(ptr(card), label)
        }
        return card
    }

    /// Selections for a multi-question or multi-select ask, kept next to the widgets that show
    /// them. Lives as long as its card does; the card is rebuilt when the ask resolves.
    private final class AnswerCollector: @unchecked Sendable {
        private let request: QuestionRequest
        private let profileID: String
        private let sessionID: String
        private let submit: @Sendable ([[String]]) -> Void
        private var chosen: [Int: [String]] = [:]
        private var custom: [Int: String] = [:]
        private var options: [String: UInt] = [:]
        private var marks: [String: UInt] = [:]
        private var submitBits: UInt = 0

        init(
            request: QuestionRequest, profileID: String, sessionID: String,
            submit: @escaping @Sendable ([[String]]) -> Void
        ) {
            self.request = request
            self.profileID = profileID
            self.sessionID = sessionID
            self.submit = submit
        }

        func draftScope(question: Int) -> DraftScope {
            PendingCards.draftScope(of: request, question: question, profileID: profileID, sessionID: sessionID)
        }

        func register(
            question: Int, option: String, widget: UnsafeMutablePointer<GtkWidget>,
            mark: UnsafeMutablePointer<GtkWidget>?
        ) {
            options["\(question):\(option)"] = UInt(bitPattern: widget)
            if let mark { marks["\(question):\(option)"] = UInt(bitPattern: mark) }
        }

        /// The Answer button waits until there is an answer to give: an option picked or words
        /// typed. A button that sends "(no answer)" on a bare press is a mistake with a label.
        func attachSubmit(_ button: UnsafeMutablePointer<GtkWidget>) {
            submitBits = UInt(bitPattern: button)
            refreshSubmit()
        }

        private var hasAnswer: Bool {
            chosen.values.contains { !$0.isEmpty }
                || custom.values.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        }

        private func refreshSubmit() {
            guard let raw = UnsafeMutableRawPointer(bitPattern: submitBits) else { return }
            gtk_widget_set_sensitive(ptr(raw), hasAnswer ? 1 : 0)
        }

        /// Words typed into a question's own field count the moment they are typed, not only when
        /// Enter is pressed; for a question that takes one answer they replace an option picked.
        func typing(question: Int, text: String) {
            let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
            custom[question] = words.isEmpty ? nil : words
            if !words.isEmpty, request.questions.indices.contains(question),
                !request.questions[question].multiple, !(chosen[question] ?? []).isEmpty
            {
                chosen[question] = []
                restyle(question)
            }
            refreshSubmit()
        }

        func submitSingle(_ answer: String) { submit([[answer]]) }

        func toggle(question: Int, option: String) {
            var current = chosen[question] ?? []
            let multiple = request.questions.indices.contains(question)
                && request.questions[question].multiple
            if let index = current.firstIndex(of: option) {
                current.remove(at: index)
            } else {
                if !multiple { current = [] }
                current.append(option)
            }
            chosen[question] = current
            restyle(question)
        }

        func setCustom(question: Int, answer: String) {
            custom[question] = answer
            if !request.questions[question].multiple { chosen[question] = [] }
            restyle(question)
            refreshSubmit()
        }

        func submitAll() {
            var answers: [[String]] = []
            for index in request.questions.indices {
                var selected = chosen[index] ?? []
                if let extra = custom[index], !extra.isEmpty { selected.append(extra) }
                if selected.isEmpty { selected = [Localized.text("(no answer)")] }
                answers.append(selected)
            }
            submit(answers)
        }

        private func restyle(_ question: Int) {
            guard request.questions.indices.contains(question) else { return }
            let selected = Set(chosen[question] ?? [])
            for option in request.questions[question].options {
                guard let bits = options["\(question):\(option.label)"],
                    let raw = UnsafeMutableRawPointer(bitPattern: bits)
                else { continue }
                let widget: UnsafeMutablePointer<GtkWidget> = ptr(raw)
                let on = selected.contains(option.label)
                if on {
                    gtk_widget_add_css_class(widget, "answer-selected")
                } else {
                    gtk_widget_remove_css_class(widget, "answer-selected")
                }
                tailscode_set_accessible_pressed(widget, on ? 1 : 0)
                if let markBits = marks["\(question):\(option.label)"],
                    let markRaw = UnsafeMutableRawPointer(bitPattern: markBits)
                {
                    gtk_check_button_set_active(ptr(markRaw), on ? 1 : 0)
                }
            }
            refreshSubmit()
        }
    }
}
