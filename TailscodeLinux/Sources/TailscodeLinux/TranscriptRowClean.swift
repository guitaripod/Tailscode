import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension CleanReading {
    /// What follows a tidied reply's words: its mark on its last run of prose, even with code or a
    /// table after it, or its line when it has no prose or an offer to make, then its questions.
    func append(_ shown: CleanShown, key: String, to rows: inout [TranscriptRow]) {
        if let bar = shown.bar, !Self.mark(bar, lastOf: key, in: &rows) {
            rows.append(TranscriptRow(key: "\(key):clean", kind: .cleanBar(bar)))
        }
        if let asking = asking(shown, key: key) {
            rows.append(TranscriptRow(key: "\(key):asking", kind: .cleanAsking(asking)))
        }
    }

    /// Hangs the mark on the reply's last run of prose, so it costs no line of its own.
    private static func mark(_ bar: CleanBar, lastOf key: String, in rows: inout [TranscriptRow]) -> Bool {
        guard CleanMark.fits(bar),
            let last = rows.indices.reversed().prefix(while: { rows[$0].key.hasPrefix("\(key):s") }).first(where: {
                if case .agentProse = rows[$0].kind { return true } else { return false }
            }),
            case .agentProse(let text, let markup) = rows[last].kind
        else { return false }
        _ = linkHookInstalled
        rows[last] = TranscriptRow(key: rows[last].key, kind: .agentProse(text: text, markup: markup + Self.markup(bar)))
        return true
    }

    /// The mark as a link after the last word: Pango draws no symbol images, so it is a glyph in the
    /// dimmest ink unless a model wrote the short version, faded while a model is still writing,
    /// its tooltip saying what it is and what a press does (`CleanMark`).
    private static func markup(_ bar: CleanBar) -> String {
        let palette = MatrixTheme.palette
        let ink = bar.writer == nil ? MatrixTheme.quietInk(for: palette) : palette.special
        let fade = bar.writing ? " alpha=\"45%\"" : ""
        let address = PangoMarkdown.escape(CleanMark.address(bar).absoluteString)
        let title = PangoMarkdown.escape(CleanMark.spoken(bar))
        return "\u{00A0}<a href=\"\(address)\" title=\"\(title)\"><span foreground=\"\(ink)\"\(fade) underline=\"none\">"
            + CleanMark.glyph(bar) + "</span></a>"
    }

    /// A mark's press toggles its reply instead of reaching the browser; set once, before the
    /// first mark is drawn.
    private static let linkHookInstalled: Void = {
        tailscode_label_set_link_hook { uri in
            guard let uri, let address = URL(string: String(cString: uri)), CleanMark.owns(address) else { return 0 }
            CleanMark.press(address)
            return 1
        }
    }()
}

extension TranscriptRow {
    /// The line under a reply Clean tidied, in the dimmest ink the transcript has unless a model
    /// wrote the short version, with Show all and, once the person keeps opening this chat's
    /// replies whole, the offer of the fuller stop.
    static func cleanBar(_ bar: CleanBar, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.groupBox(GTK_ORIENTATION_HORIZONTAL, spacing: 8, spoken: bar.credit)
        Gtk.addClass(row, "clean-bar")
        gtk_widget_set_halign(row, GTK_ALIGN_START)
        let words = bar.writing ? "\(bar.line) · " + Localized.text("tidying…") : bar.line
        let line = Gtk.label(words, css: bar.writer == nil ? "clean-line" : "clean-line-model", selectable: false)
        Tip.set(line, bar.credit)
        gtk_box_append(ptr(row), line)
        gtk_box_append(
            ptr(row),
            ChatChips.plain(bar.toggleTitle) {
                Gtk.onMain { CleanUnfold.toggle(bar.key, chat: bar.chat, level: bar.level) }
            })
        if let offer = bar.suggestionTitle, let chat = bar.chat {
            let toast = context.toast
            gtk_box_append(
                ptr(row),
                ChatChips.plain(offer) {
                    Gtk.onMain {
                        CleanUnfold.accept(chat, surface: .regular)
                        if let level = CleanChatLevels.level(for: chat) {
                            toast?("\(CleanSetting.current.name(of: level)) · \(level.caption)")
                        }
                    }
                })
            gtk_box_append(
                ptr(row), ChatChips.plain(Localized.text("Not here")) { Gtk.onMain { CleanUnfold.decline(chat) } })
        }
        return row
    }

    /// The questions a tidied reply asks. The newest settled reply's are a question card like the
    /// one an agent's own question tool raises, made compact: each question's topic in a capsule,
    /// the question in small strong type and its answers as pills that wrap, one press sending a
    /// lone question's answer at once and several waiting for the Send under them. An older reply's are
    /// read-only lines, so a question is never lost to a shorter stop.
    static func cleanAsking(_ asking: CleanAsking, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        guard asking.active else { return Self.askedBefore(asking) }
        let card = Gtk.groupBox(
            GTK_ORIENTATION_VERTICAL, spacing: 10,
            spoken: ActivityKind.needsAnswer.spoken + ". " + asking.decisions.map(\.question).joined(separator: " "))
        Gtk.addClass(card, "card")
        Gtk.addClass(card, "card-question")
        Gtk.addClass(card, "clean-asking-card")
        let send = context.askAgain
        let deliver: @Sendable (String) -> Void = { text in
            send?(text)
            CleanPicks.clear(asking.key)
        }
        let picks = asking.picks
        for (index, decision) in asking.decisions.enumerated() {
            let section = Self.askedSection(decision, index: index, asking: asking, picks: picks, deliver: deliver)
            gtk_box_append(ptr(card), section)
        }
        gtk_box_append(ptr(card), Self.askingActions(asking, deliver: deliver))
        return card
    }

    /// One question: its topic, the question in small strong type, and its answers as pills that
    /// wrap. A pick redraws the card, so a pill takes no focus from a click: a focused widget torn
    /// down hands focus to the transcript's first selectable line, which then reads as selected.
    private static func askedSection(
        _ decision: CleanDecision, index: Int, asking: CleanAsking, picks: [Int: String],
        deliver: @escaping @Sendable (String) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let section = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        if let topic = decision.topic {
            let capsule = Gtk.label(topic.uppercased(), css: "question-topic", selectable: false)
            gtk_label_set_ellipsize(op(capsule), PANGO_ELLIPSIZE_NONE)
            gtk_widget_set_halign(capsule, GTK_ALIGN_START)
            gtk_box_append(ptr(section), capsule)
        }
        let asked = Gtk.label(decision.asked, css: "clean-question-compact", wrap: true, selectable: true)
        gtk_widget_set_halign(asked, GTK_ALIGN_START)
        gtk_label_set_xalign(op(asked), 0)
        gtk_box_append(ptr(section), asked)
        guard !decision.options.isEmpty else { return section }
        let pills = gtk_flow_box_new()!
        gtk_flow_box_set_selection_mode(op(pills), GTK_SELECTION_NONE)
        gtk_flow_box_set_homogeneous(op(pills), 0)
        gtk_flow_box_set_max_children_per_line(op(pills), 8)
        gtk_flow_box_set_column_spacing(op(pills), 6)
        gtk_flow_box_set_row_spacing(op(pills), 6)
        gtk_widget_set_halign(pills, GTK_ALIGN_START)
        Gtk.addClass(pills, "clean-pills")
        for option in decision.options {
            let answer = option.answer
            let pill = Gtk.button(option.label, css: ["answer-option", "clean-pill"]) {
                Gtk.onMain {
                    if asking.sendsOnPick {
                        deliver(CleanDecisions.answer([index: answer], to: asking.decisions))
                    } else {
                        CleanPicks.pick(answer, question: index, in: asking.key)
                    }
                }
            }
            let chosen = picks[index] == answer
            gtk_widget_set_focus_on_click(pill, 0)
            if chosen { Gtk.addClass(pill, "answer-selected") }
            if !asking.sendsOnPick { tailscode_set_accessible_pressed(pill, chosen ? 1 : 0) }
            Tip.set(pill, CleanAsking.accessibilityHint)
            gtk_flow_box_append(op(pills), pill)
        }
        gtk_box_append(ptr(section), pills)
        return section
    }

    /// Send under several questions, lit once one has an answer, and Your call, which hands every
    /// question back to the agent.
    private static func askingActions(
        _ asking: CleanAsking, deliver: @escaping @Sendable (String) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let actions = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        if !asking.sendsOnPick {
            let button = Gtk.button(asking.sendTitle, css: ["btn-primary", "clean-send"]) {
                Gtk.onMain {
                    guard let answer = asking.answer else { return }
                    deliver(answer)
                }
            }
            gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
            gtk_widget_set_sensitive(button, asking.picks.isEmpty ? 0 : 1)
            gtk_box_append(ptr(actions), button)
        }
        let yourCall = Gtk.button(CleanDecisions.yourCall, css: ["btn-quiet"]) {
            Gtk.onMain { deliver(CleanDecisions.yourCallAnswer) }
        }
        gtk_widget_set_valign(yourCall, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(actions), yourCall)
        return actions
    }

    /// An older reply's questions, as the lines they were: the conversation has moved past them.
    private static func askedBefore(_ asking: CleanAsking) -> UnsafeMutablePointer<GtkWidget> {
        let lines = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.addClass(lines, "clean-asking")
        for decision in asking.decisions {
            let line = Gtk.label(
                CleanAsking.heading(decision), css: "clean-question-past", wrap: true, selectable: true)
            gtk_widget_set_halign(line, GTK_ALIGN_START)
            gtk_box_append(ptr(lines), line)
        }
        return lines
    }
}
