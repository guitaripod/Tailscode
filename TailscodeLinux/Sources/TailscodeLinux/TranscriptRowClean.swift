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
            Gtk.onMain { CleanMark.press(address) }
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
    /// one an agent's own question tool raises: its badge, each question's topic in a capsule and
    /// its answers as tiles, one press sending a lone question's answer at once and a radio mark
    /// on each tile when several questions wait for the Send under them. An older reply's are
    /// read-only lines, so a question is never lost to a shorter stop.
    static func cleanAsking(_ asking: CleanAsking, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        guard asking.active else { return Self.askedBefore(asking) }
        let card = Gtk.groupBox(
            GTK_ORIENTATION_VERTICAL, spacing: 14,
            spoken: ActivityKind.needsAnswer.spoken + ". " + asking.decisions.map(\.question).joined(separator: " "))
        Gtk.addClass(card, "card")
        Gtk.addClass(card, "card-question")
        Gtk.addClass(card, "clean-asking-card")
        let send = context.askAgain
        let deliver: @Sendable (String) -> Void = { text in
            send?(text)
            CleanPicks.clear(asking.key)
        }
        gtk_box_append(ptr(card), PendingCards.badgeRow())
        let picks = asking.picks
        for (index, decision) in asking.decisions.enumerated() {
            let section = Self.askedSection(decision, index: index, asking: asking, picks: picks, deliver: deliver)
            gtk_box_append(ptr(card), section)
        }
        gtk_box_append(ptr(card), Self.askingActions(asking, deliver: deliver))
        return card
    }

    /// One question: its topic, the question itself, and its answers as tiles, side by side when
    /// they are a few short words each and stacked otherwise. A pick redraws the card, so a tile
    /// takes no focus from a click: a focused widget torn down hands focus to the transcript's
    /// first selectable line, which then reads as selected.
    private static func askedSection(
        _ decision: CleanDecision, index: Int, asking: CleanAsking, picks: [Int: String],
        deliver: @escaping @Sendable (String) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let section = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        if let topic = decision.topic {
            let capsule = Gtk.label(topic.uppercased(), css: "question-topic", selectable: false)
            gtk_label_set_ellipsize(op(capsule), PANGO_ELLIPSIZE_NONE)
            gtk_widget_set_halign(capsule, GTK_ALIGN_START)
            gtk_box_append(ptr(section), capsule)
        }
        let asked = Gtk.label(decision.asked, css: "card-title", wrap: true, selectable: true)
        gtk_widget_set_halign(asked, GTK_ALIGN_START)
        gtk_label_set_xalign(op(asked), 0)
        gtk_widget_set_margin_bottom(asked, 4)
        gtk_box_append(ptr(section), asked)
        guard !decision.options.isEmpty else { return section }
        let short = decision.options.count <= 3 && decision.options.allSatisfy { $0.label.count <= 16 }
        let tiles = Gtk.box(short ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL, spacing: 8)
        if short { gtk_box_set_homogeneous(ptr(tiles), 1) }
        for option in decision.options {
            let answer = option.answer
            let tile = PendingCards.optionTile(
                option.label, detail: "", multiple: false, showsMark: !asking.sendsOnPick
            ) {
                Gtk.onMain {
                    if asking.sendsOnPick {
                        deliver(CleanDecisions.answer([index: answer], to: asking.decisions))
                    } else {
                        CleanPicks.pick(answer, question: index, in: asking.key)
                    }
                }
            }
            let chosen = picks[index] == answer
            gtk_widget_set_focus_on_click(tile.button, 0)
            if chosen { Gtk.addClass(tile.button, "answer-selected") }
            if let mark = tile.mark { gtk_check_button_set_active(ptr(mark), chosen ? 1 : 0) }
            if !asking.sendsOnPick { tailscode_set_accessible_pressed(tile.button, chosen ? 1 : 0) }
            Tip.set(tile.button, CleanAsking.accessibilityHint)
            gtk_box_append(ptr(tiles), tile.button)
        }
        gtk_box_append(ptr(section), tiles)
        return section
    }

    /// Send under several questions, lit once one has an answer, and Your call, which hands every
    /// question back to the agent.
    private static func askingActions(
        _ asking: CleanAsking, deliver: @escaping @Sendable (String) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let actions = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        if !asking.sendsOnPick {
            let button = Gtk.button(asking.sendTitle, css: ["btn-primary"]) {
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
