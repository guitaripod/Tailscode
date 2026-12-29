import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The cards of the peer runs a lead started, standing where its `peer_start` call stood
/// (docs/model-swarm.md §7). Each card is one height while it works: a header and one line. More
/// than three runs from one call fold behind a group row, and a run that waits for the person
/// floats out of it, because a decision is never hidden behind a disclosure.
enum PeerCardView {
    /// Past this many runs from one call the cards fold behind one row.
    static let inlineLimit = 3

    /// The cards for one `peer_start` call, or the call's own row while no run has reported yet.
    static func seat(_ call: ToolCall, key: String, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let runs = context.peerSeating.byCall[call.id] ?? []
        guard !runs.isEmpty else { return ToolRowView.make(call, key: key, context: context) }
        return stack(runs, key: key, context: context)
    }

    /// The runs this page of the transcript has no call for: the ones begun in the turn a row stands
    /// at the end of, or after the last message.
    static func unseated(key: String, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        stack(unseatedRuns(key, in: context.peerSeating), key: key, context: context)
    }

    static let unseatedKey = "peers:unseated"

    static func unseatedRuns(_ key: String, in seating: PeerSeating) -> [PeerRun] {
        key == unseatedKey ? seating.unseated : seating.placed(at: key)
    }

    private static func stack(_ runs: [PeerRun], key: String, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let lines = runs.allSatisfy { PeerReading.isLine($0, open: context.isExpanded(key + ":" + $0.run)) }
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: lines ? 0 : 6)
        Gtk.addClass(column, "peer-stack")
        if !lines { Gtk.margins(column, top: 4, bottom: 4) }
        guard runs.count > inlineLimit else {
            for run in runs { gtk_box_append(ptr(column), card(run, key: key, context: context)) }
            return column
        }
        gtk_box_append(ptr(column), group(runs, key: key, context: context))
        for run in runs where PeerReading.floats(run) {
            gtk_box_append(ptr(column), card(run, key: key, context: context))
        }
        return column
    }

    /// One row for a crowd: their creatures, how many and how they stand, and the cards behind it.
    private static func group(_ runs: [PeerRun], key: String, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let header = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let faces = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 2)
        for run in runs.prefix(4) { gtk_box_append(ptr(faces), face(run)) }
        gtk_box_append(ptr(header), faces)
        let words = Gtk.label(PeerReading.group(runs), css: "peer-group-title", selectable: false)
        gtk_widget_set_hexpand(words, 1)
        gtk_box_append(ptr(header), words)
        let groupKey = key + ":group"
        let toggle = context.onToggle
        let reveal = context.revealRow
        let disclosure = Gtk.disclosure(
            header: header, expanded: context.isExpanded(groupKey),
            onToggle: { open, bits in
                toggle?(groupKey, open)
                if open { reveal?(bits) }
            }
        ) {
            let body = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
            Gtk.margins(body, top: 6)
            for run in runs where !PeerReading.floats(run) {
                gtk_box_append(ptr(body), card(run, key: key, context: context))
            }
            return body
        }
        Gtk.addClass(disclosure, "peer-group")
        return disclosure
    }

    /// One run: the header and its one line, opening to its last steps, its answer and its files.
    static func card(_ run: PeerRun, key: String, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        guard !run.state.isSettled else { return outcome(run, key: key, context: context) }
        let cardKey = key + ":" + run.run
        let box = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.addClass(box, "peer-card")
        if run.state == .waitsForPerson { Gtk.addClass(box, "peer-card-waits") }
        gtk_widget_set_name(box, "peer-card:" + run.run)
        let header = self.header(run, context: context)
        let toggle = context.onToggle
        let reveal = context.revealRow
        let request = context.requestPeerSteps
        let disclosure = Gtk.disclosure(
            header: header, expanded: context.isExpanded(cardKey),
            onToggle: { open, bits in
                toggle?(cardKey, open)
                if open { reveal?(bits) }
                if open, context.peerSteps[run.run] == nil { request?(run) }
            }
        ) {
            if context.isExpanded(cardKey), context.peerSteps[run.run] == nil { request?(run) }
            return body(run, context: context)
        }
        gtk_box_append(ptr(box), disclosure)
        if let question = run.question, !question.isEmpty { gtk_box_append(ptr(box), quoted(question)) }
        if let line = line(run, context: context) { gtk_box_append(ptr(box), line) }
        return box
    }

    /// A run that is over, in one flat line: its face, its name, what came of it and how long it took,
    /// with the change it handed in under that. Opened, it is the card again.
    private static func outcome(_ run: PeerRun, key: String, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let cardKey = key + ":" + run.run
        let expanded = context.isExpanded(cardKey)
        let box = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(box, "peer-card-settled")
        gtk_widget_set_name(box, "peer-card:" + run.run)
        let parts = outcomeHeader(run, context: context)
        let dress = OutcomeDress(box: UInt(bitPattern: box), folded: parts.folded, opened: parts.opened)
        dress.wear(open: expanded)
        let toggle = context.onToggle
        let reveal = context.revealRow
        let request = context.requestPeerSteps
        let disclosure = Gtk.disclosure(
            header: parts.row, expanded: expanded,
            onToggle: { open, bits in
                dress.wear(open: open)
                toggle?(cardKey, open)
                if open { reveal?(bits) }
                if open, context.peerSteps[run.run] == nil { request?(run) }
            }
        ) {
            if context.isExpanded(cardKey), context.peerSteps[run.run] == nil { request?(run) }
            let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
            if let question = run.question, !question.isEmpty { gtk_box_append(ptr(column), quoted(question)) }
            if let words = PeerReading.line(run, now: context.liveNow), !words.isEmpty {
                let label = Gtk.label(words, css: run.state == .failed ? "peer-failure" : "peer-headline", wrap: true)
                gtk_box_append(ptr(column), label)
            }
            gtk_box_append(ptr(column), body(run, context: context))
            return column
        }
        gtk_box_append(ptr(box), disclosure)
        if let facts = facts(run, context: context) {
            Gtk.margins(facts, leading: 42)
            gtk_box_append(ptr(box), facts)
        }
        return box
    }

    /// The parts of a finished run's line that change as it opens, by their addresses: the words that
    /// fold away and the machine and role a card has.
    private struct OutcomeDress: Sendable {
        let box: UInt
        let folded: [UInt]
        let opened: [UInt]

        func wear(open: Bool) {
            for (bits, shows) in folded.map({ ($0, !open) }) + opened.map({ ($0, open) }) {
                guard let raw = UnsafeMutableRawPointer(bitPattern: bits) else { continue }
                gtk_widget_set_visible(ptr(raw), shows ? 1 : 0)
            }
            guard let raw = UnsafeMutableRawPointer(bitPattern: box) else { return }
            if open {
                gtk_widget_add_css_class(ptr(raw), "peer-card")
            } else {
                gtk_widget_remove_css_class(ptr(raw), "peer-card")
            }
        }
    }

    private static func outcomeHeader(_ run: PeerRun, context: TranscriptContext) -> (
        row: UnsafeMutablePointer<GtkWidget>, folded: [UInt], opened: [UInt]
    ) {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(row), face(run))
        let name = Gtk.label(run.name, css: "peer-name", selectable: false)
        if run.chat != nil {
            gtk_label_set_max_width_chars(op(name), 36)
            Tip.set(name, run.name)
        }
        gtk_box_append(ptr(row), name)
        let away = run.server != context.peerHome
        var opened: [UInt] = []
        if away || run.chat == nil {
            let machine = Gtk.label(run.machine, css: "peer-machine", selectable: false)
            gtk_box_append(ptr(row), machine)
            if !away { opened.append(UInt(bitPattern: machine)) }
        }
        if run.chat == nil {
            let role = Gtk.label(PeerReading.role(run.role).uppercased(), css: "peer-role", selectable: false)
            gtk_widget_set_valign(role, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(row), role)
            opened.append(UInt(bitPattern: role))
        }
        let words = PeerReading.outcome(run, now: context.liveNow)
        let said = Gtk.label(words, css: "peer-outcome", selectable: false)
        if run.state == .failed { Gtk.addClass(said, "peer-outcome-failed") }
        gtk_widget_set_hexpand(said, 1)
        Tip.set(said, words)
        gtk_box_append(ptr(row), said)
        let spacer = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(spacer, 1)
        gtk_box_append(ptr(row), spacer)
        opened.append(UInt(bitPattern: spacer))
        gtk_box_append(ptr(row), Gtk.word(clockWords(run, now: context.liveNow), css: "peer-clock"))
        return (row, [UInt(bitPattern: said)], opened)
    }

    /// What was asked, set off by a rule: up to three lines, and the whole of it for a pointer that
    /// rests there.
    private static func quoted(_ question: String) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(question, css: "chat-ask-question", selectable: true)
        gtk_label_set_wrap(op(label), 1)
        gtk_label_set_lines(op(label), 3)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
        Tip.set(label, question)
        return label
    }

    /// Two chats joined by a thread: the one that asks, the one that is asked, and a light that runs
    /// between them while the question is out.
    private static func faces(_ run: PeerRun, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        let live = !run.state.isSettled
        gtk_box_append(ptr(row), PeerFace.widget(model: context.peerLeadModel, name: context.peerLead, side: 22))
        let thread = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(thread, "chat-thread")
        if live { Gtk.addClass(thread, "chat-thread-live") }
        gtk_widget_set_valign(thread, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(row), thread)
        gtk_box_append(
            ptr(row), PeerFace.chat(model: run.model, name: run.faceName, side: 22, working: live && run.state != .waitingForTurn))
        gtk_widget_set_valign(row, GTK_ALIGN_CENTER)
        return row
    }

    /// The house ball, the name, the machine, the role, the clock and the spend, and the square
    /// that stops this run alone while it goes. A question's has the two chats' faces, and no role,
    /// since asking is all there is.
    private static func header(_ run: PeerRun, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(row), run.chat == nil ? face(run) : faces(run, context: context))
        let name = Gtk.label(run.name, css: "peer-name", selectable: false)
        gtk_box_append(ptr(row), name)
        if run.chat == nil || run.server != context.peerHome {
            gtk_box_append(ptr(row), Gtk.label(run.machine, css: "peer-machine", selectable: false))
        }
        if run.chat == nil {
            let role = Gtk.label(PeerReading.role(run.role).uppercased(), css: "peer-role", selectable: false)
            gtk_widget_set_valign(role, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(row), role)
        } else {
            gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_END)
            Tip.set(name, run.name)
        }
        let spacer = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(spacer, 1)
        gtk_box_append(ptr(row), spacer)
        let clock = Gtk.label(clockWords(run, now: context.liveNow), css: "peer-clock", selectable: false)
        if run.state == .waitsForPerson { Gtk.addClass(clock, "peer-clock-waits") }
        gtk_widget_set_name(clock, "peer-clock:" + run.run)
        gtk_box_append(ptr(row), clock)
        if !run.state.isSettled {
            let stop = Gtk.button("■", css: ["peer-stop", "flat"]) {
                Gtk.onMain { context.stopPeerRun?(run) }
            }
            let words = PeerReading.stops(run)
            Tip.set(stop, words)
            tailscode_set_accessible_label(stop, words)
            gtk_widget_set_valign(stop, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(row), stop)
        }
        return row
    }

    /// "1:12 · ~$0.08", "waits for you", "3:40 · free".
    static func clockWords(_ run: PeerRun, now: Date) -> String {
        [PeerReading.clock(run, now: now), run.state == .waitsForPerson ? nil : PeerReading.spend(run)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// The ball in the house's color, breathing while the run is live.
    static func face(_ run: PeerRun) -> UnsafeMutablePointer<GtkWidget> {
        let face = PeerFace.widget(model: run.model, name: run.faceName, side: 18)
        if !run.state.isSettled { Gtk.addClass(face, "peer-face-live") }
        return face
    }

    /// The one line under the header, which is what the run is doing or what it came to.
    private static func line(_ run: PeerRun, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget>? {
        switch run.state {
        case .waitsForPerson:
            return ask(run, context: context)
        case .working:
            return working(run, context: context)
        default:
            return PeerReading.line(run, now: context.liveNow).map { Gtk.label($0, css: "peer-line", selectable: false) }
        }
    }

    /// The step, and under it the run's todo list as a bar while it keeps one.
    private static func working(_ run: PeerRun, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget>? {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        if let step = PeerReading.line(run, now: context.liveNow), !step.isEmpty {
            gtk_box_append(ptr(column), Gtk.label(step, css: "peer-line", selectable: false))
        }
        let summary = context.peerAgents[run.run]
        if let total = summary?.todosTotal, total > 0,
            let words = PeerReading.todos(done: summary?.todosDone, total: total, current: summary?.currentTodo)
        {
            let bar = gtk_level_bar_new_for_interval(0, Double(total))!
            gtk_level_bar_set_value(op(bar), Double(summary?.todosDone ?? 0))
            Gtk.addClass(bar, "peer-todo-bar")
            gtk_box_append(ptr(column), bar)
            gtk_box_append(ptr(column), Gtk.label(words, css: "peer-todo", selectable: false))
        }
        return gtk_widget_get_first_child(column) == nil ? nil : column
    }

    /// What the peer asks, whole, with Deny and Allow answered on the peer's own server; a question
    /// opens its chat, where it can be answered in full.
    private static func ask(_ run: PeerRun, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget>? {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        guard let ask = run.asks?.first else {
            gtk_box_append(ptr(column), Gtk.label(Localized.text("Waits for you"), css: "peer-line", selectable: false))
            return column
        }
        if ask.question == true {
            gtk_box_append(
                ptr(column), Gtk.label(PeerReading.line(run, now: context.liveNow) ?? ask.title, css: "peer-line", selectable: false))
            let open = Gtk.button(Localized.text("Open chat"), css: ["peer-allow"]) {
                Gtk.onMain { context.openPeerChat?(run) }
            }
            gtk_box_append(ptr(column), open)
            return column
        }
        let command = Gtk.label(ask.title, css: "peer-ask", selectable: true)
        gtk_label_set_wrap(op(command), 1)
        gtk_box_append(ptr(column), command)
        let buttons = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_set_homogeneous(ptr(buttons), 1)
        let deny = Gtk.button(Localized.text("Deny"), css: ["peer-deny"]) {
            Gtk.onMain { context.answerPeerAsk?(run, ask, false) }
        }
        let allow = Gtk.button(Localized.text("Allow"), css: ["peer-allow"]) {
            Gtk.onMain { context.answerPeerAsk?(run, ask, true) }
        }
        gtk_box_append(ptr(buttons), deny)
        gtk_box_append(ptr(buttons), allow)
        gtk_box_append(ptr(column), buttons)
        return column
    }

    /// The change, each check, and what applying it did, on one line; nil for a run with none of them.
    private static func facts(_ run: PeerRun, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget>? {
        let facts = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        if let files = run.files, !files.files.isEmpty {
            gtk_box_append(ptr(facts), Gtk.label("+\(files.added)", css: "peer-added", selectable: false))
            gtk_box_append(ptr(facts), Gtk.label("−\(files.removed)", css: "peer-removed", selectable: false))
            let count = files.files.count == 1 ? Localized.text("1 file") : Localized.text("%d files", files.files.count)
            gtk_box_append(ptr(facts), Gtk.label(count, css: "peer-line", selectable: false))
        }
        for check in run.checks ?? [] {
            let chip = Gtk.label(verdictMark(check) + " " + PeerReading.verdict(check), css: "peer-check", selectable: false)
            Gtk.addClass(chip, check.verdict == .pass ? "peer-check-pass" : check.verdict == .fail ? "peer-check-fail" : "peer-check-concerns")
            gtk_box_append(ptr(facts), chip)
        }
        if let applied = PeerReading.applied(run, lead: context.peerLead) {
            let label = Gtk.label(applied, css: "peer-applied", selectable: false)
            if run.applied?.refused != nil || run.applied?.conflicts.isEmpty == false { Gtk.addClass(label, "peer-applied-not") }
            gtk_box_append(ptr(facts), label)
        }
        if let ran = PeerReading.ran(run) {
            gtk_box_append(ptr(facts), Gtk.label(ran, css: "peer-line", selectable: false))
        }
        return gtk_widget_get_first_child(facts) == nil ? nil : facts
    }

    private static func verdictMark(_ check: PeerCheck) -> String {
        switch check.verdict {
        case .pass: "✓"
        case .fail: "✕"
        case .concerns: "!"
        case nil: "·"
        }
    }

    /// The card opened: the peer's last steps, every file it changed and the door to its chat.
    private static func body(_ run: PeerRun, context: TranscriptContext) -> UnsafeMutablePointer<GtkWidget> {
        let body = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        Gtk.addClass(body, "peer-card-body")
        Gtk.margins(body, top: 4, bottom: 2, leading: 22)
        if let rows = context.peerSteps[run.run] {
            for row in rows.suffix(12) { gtk_box_append(ptr(body), row.makeWidget(context: context)) }
        } else {
            gtk_box_append(ptr(body), Gtk.label(Localized.text("Loading transcript…"), css: "dim", selectable: false))
        }
        for file in run.files?.files ?? [] {
            let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            gtk_box_append(ptr(row), Gtk.label(file.path, css: "peer-file", selectable: true))
            gtk_box_append(ptr(row), Gtk.label("+\(file.added)", css: "peer-added", selectable: false))
            gtk_box_append(ptr(row), Gtk.label("−\(file.removed)", css: "peer-removed", selectable: false))
            gtk_box_append(ptr(body), row)
        }
        if run.sessionID != nil {
            let open = Gtk.button(Localized.text("Open chat"), css: ["flat", "peer-open"]) {
                Gtk.onMain { context.openPeerChat?(run) }
            }
            gtk_widget_set_halign(open, GTK_ALIGN_START)
            gtk_box_append(ptr(body), open)
        }
        return body
    }

    /// Restates every live clock under a card stack without rebuilding it, so a card that is
    /// being read or hovered keeps its widgets while its time climbs.
    static func tick(_ root: UnsafeMutablePointer<GtkWidget>, runs: [String: PeerRun], now: Date) {
        var stack = [root]
        while let widget = stack.popLast() {
            if let raw = gtk_widget_get_name(widget) {
                let name = String(cString: raw)
                if name.hasPrefix("peer-clock:"), let run = runs[String(name.dropFirst(11))], !run.state.isSettled {
                    gtk_label_set_text(op(widget), clockWords(run, now: now))
                }
            }
            var child = gtk_widget_get_first_child(widget)
            while let next = child {
                stack.append(next)
                child = gtk_widget_get_next_sibling(next)
            }
        }
    }
}
