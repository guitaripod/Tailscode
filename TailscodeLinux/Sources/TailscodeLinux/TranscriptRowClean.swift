import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension CleanReading {
    /// The rows that follow a tidied reply's words: its line, then its questions.
    func rows(_ shown: CleanShown, key: String) -> [TranscriptRow] {
        var rows: [TranscriptRow] = []
        if let bar = shown.bar { rows.append(TranscriptRow(key: "\(key):clean", kind: .cleanBar(bar))) }
        if let asking = asking(shown, key: key) {
            rows.append(TranscriptRow(key: "\(key):asking", kind: .cleanAsking(asking)))
        }
        return rows
    }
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

    /// The questions a tidied reply asks. The newest settled reply's are answers to press, one
    /// press sending a lone question's answer at once; an older reply's are read-only lines, so a
    /// question is never lost to a shorter stop.
    static func cleanAsking(_ asking: CleanAsking, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.addClass(card, "clean-asking")
        let send = context.askAgain
        let deliver: @Sendable (String) -> Void = { text in
            send?(text)
            CleanPicks.clear(asking.key)
        }
        let picks = asking.picks
        for (index, decision) in asking.decisions.enumerated() {
            let question = Gtk.label(
                CleanAsking.heading(decision), css: asking.active ? "clean-question" : "clean-question-past",
                wrap: true, selectable: true)
            gtk_widget_set_halign(question, GTK_ALIGN_START)
            gtk_box_append(ptr(card), question)
            guard asking.active, !decision.options.isEmpty else { continue }
            let oneLine = decision.options.count <= 3 && decision.options.allSatisfy { $0.label.count <= 16 }
            let options = Gtk.box(oneLine ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL, spacing: 6)
            gtk_widget_set_halign(options, GTK_ALIGN_START)
            for option in decision.options {
                let chosen = picks[index] == option.answer
                let answer = option.answer
                let button = gtk_button_new()!
                Gtk.addClass(button, "clean-option")
                if !oneLine { Gtk.addClass(button, "clean-option-long") }
                if chosen { Gtk.addClass(button, "clean-option-chosen") }
                let words = Gtk.label(option.label, wrap: true, selectable: false)
                gtk_label_set_xalign(op(words), 0)
                gtk_label_set_max_width_chars(op(words), 64)
                gtk_button_set_child(ptr(button), words)
                Gtk.connect(UnsafeMutableRawPointer(button), "clicked") {
                    Gtk.onMain {
                        if asking.sendsOnPick {
                            deliver(CleanDecisions.answer([index: answer], to: asking.decisions))
                        } else {
                            CleanPicks.pick(answer, question: index, in: asking.key)
                        }
                    }
                }
                tailscode_set_accessible_label(button, option.label)
                Tip.set(button, CleanAsking.accessibilityHint)
                gtk_box_append(ptr(options), button)
            }
            gtk_box_append(ptr(card), options)
        }
        guard asking.active else { return card }
        let actions = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        if !asking.sendsOnPick {
            let answer = asking.answer
            let button = Gtk.button(asking.sendTitle, css: ["suggested-action"]) {
                guard let answer else { return }
                Gtk.onMain { deliver(answer) }
            }
            gtk_widget_set_sensitive(button, answer == nil ? 0 : 1)
            gtk_box_append(ptr(actions), button)
        }
        let yourCall = Gtk.button(CleanDecisions.yourCall, css: ["clean-option"]) {
            Gtk.onMain { deliver(CleanDecisions.yourCallAnswer) }
        }
        gtk_widget_set_valign(yourCall, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(actions), yourCall)
        gtk_box_append(ptr(card), actions)
        return card
    }
}
