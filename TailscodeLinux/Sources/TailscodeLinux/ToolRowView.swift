import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A tool call as the CLIs draw one: a dense monospace line — glyph, name, what it touched, what
/// it cost — with the body behind a disclosure. An error opens itself, because a failure folded
/// away reads as success.
enum ToolRowView {
    static func make(_ call: ToolCall, key: String, context: TranscriptContext)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let summary = call.summary
        let header = headerLine(call, summary, context: context)
        guard hasBody(call, summary) else {
            Gtk.margins(header, leading: 6)
            gtk_widget_set_size_request(
                header, -1, Int32(TranscriptGaps.metrics.activityRowHeight))
            return header
        }
        let expanded =
            (call.status == .error && !context.expanded.isClosed(key)) || context.isExpanded(key)
        let toggle = context.onToggle
        let reveal = context.revealRow
        return Gtk.disclosure(
            header: header, expanded: expanded,
            onToggle: { open, bits in
                toggle?(key, open)
                if open { reveal?(bits) }
            }
        ) {
            let body = bodyColumn(call, summary, context: context)
                ?? Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            Gtk.margins(body, leading: 26)
            return body
        }
    }

    /// A run of agent steps — thoughts and tool calls in the order they happened — as one line:
    /// what the tools were, how many, and the net diff, with the failures showing their glyph
    /// even when folded. Expanding in place opens the same rows compact mode folded away.
    static func makeRun(_ steps: [ActivityStep], key: String, context: TranscriptContext)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let calls = steps.compactMap { step -> ToolCall? in
            if case .tool(_, let call) = step { return call }
            return nil
        }
        let header = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        let worst: ToolStatus = calls.contains { $0.status == .error }
            ? .error : calls.contains { $0.status == .running } ? .running : .completed
        gtk_box_append(
            ptr(header), mark(worst, in: context))
        gtk_box_append(
            ptr(header),
            Gtk.label(
                calls.count == 1
                    ? Localized.text("1 tool") : Localized.text("%@ tools", "\(calls.count)"),
                css: "tool-name", selectable: false))

        var tally: [(String, Int)] = []
        for call in calls {
            if let index = tally.firstIndex(where: { $0.0 == call.name }) {
                tally[index].1 += 1
            } else {
                tally.append((call.name, 1))
            }
        }
        var names = tally.prefix(6).map { $0.1 > 1 ? "\($0.0)×\($0.1)" : $0.0 }
            .joined(separator: " ")
        let thoughts = steps.count - calls.count
        if thoughts > 0 {
            let word =
                thoughts == 1
                ? Localized.text("1 thought") : Localized.text("%@ thoughts", "\(thoughts)")
            names += " · " + word
        }
        let label = Gtk.label(names, css: "tool-detail", selectable: false)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
        gtk_label_set_single_line_mode(op(label), 1)
        gtk_widget_set_hexpand(label, 1)
        gtk_box_append(ptr(header), label)

        let (added, removed) = ToolDiff.tally(calls)
        if added > 0 {
            gtk_box_append(ptr(header), Gtk.label("+\(added)", css: "diff-add", selectable: false))
        }
        if removed > 0 {
            gtk_box_append(
                ptr(header), Gtk.label("−\(removed)", css: "diff-remove", selectable: false))
        }

        let toggle = context.onToggle
        let reveal = context.revealRow
        return Gtk.disclosure(
            header: header,
            expanded: context.isExpanded(key) || steps.contains { context.expanded.isOpen($0.key) },
            onToggle: { open, bits in
                toggle?(key, open)
                if open { reveal?(bits) }
            }
        ) {
            let body = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
            Gtk.margins(body, leading: 16)
            for step in steps {
                switch step {
                case .reasoning(let stepKey, let text):
                    gtk_box_append(
                        ptr(body),
                        TranscriptRow.reasoning(text, key: stepKey, context: context))
                case .tool(let stepKey, let call):
                    gtk_box_append(ptr(body), make(call, key: stepKey, context: context))
                }
            }
            return body
        }
    }

    /// Whether the disclosure would open onto anything — decided without building a single body
    /// widget, because nearly every row is collapsed and its body must cost nothing until opened.
    private static func hasBody(_ call: ToolCall, _ summary: ToolCallSummary) -> Bool {
        if call.asksUserQuestion, !call.recordedAnswers.isEmpty { return true }
        if summary.kind == .shell, summary.command != nil { return true }
        if let path = summary.filePath ?? summary.detail, !path.isEmpty { return true }
        if !summary.links.isEmpty { return true }
        if ToolDiff.lines(for: call) != nil { return true }
        if let output = displayableOutput(call, summary), !output.isEmpty { return true }
        return false
    }

    static func headerLine(_ call: ToolCall, _ summary: ToolCallSummary, context: TranscriptContext)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(row), mark(call.status, in: context))
        if let reading = PeerCallWords.reading(call) {
            let label = Gtk.label(reading, css: "tool-name", selectable: false)
            gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
            gtk_box_append(ptr(row), label)
            return row
        }
        gtk_box_append(ptr(row), Gtk.label(call.name, css: "tool-name", selectable: false))

        var detail = summary.title ?? call.title ?? ""
        if detail == call.name { detail = "" }
        if detail.isEmpty, let command = summary.command {
            detail = firstLine(command)
        }
        let label = Gtk.label(
            String(detail.replacingOccurrences(of: "\n", with: " ").prefix(140)),
            css: "tool-detail", selectable: false)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
        gtk_label_set_single_line_mode(op(label), 1)
        gtk_widget_set_hexpand(label, 1)
        gtk_box_append(ptr(row), label)

        if let stats = summary.diffStats {
            if stats.added > 0 {
                gtk_box_append(
                    ptr(row), Gtk.label("+\(stats.added)", css: "diff-add", selectable: false))
            }
            if stats.removed > 0 {
                gtk_box_append(
                    ptr(row), Gtk.label("−\(stats.removed)", css: "diff-remove", selectable: false))
            }
        } else if let metric = summary.metric {
            gtk_box_append(ptr(row), Gtk.label(metric, css: "tool-detail", selectable: false))
        }
        return row
    }

    /// What the disclosure opens onto, or nil when the line already says everything. The command
    /// line copies on a plain click while a drag still selects — the release only copies when
    /// nothing ended up selected, so both gestures keep their meaning.
    private static func bodyColumn(
        _ call: ToolCall, _ summary: ToolCallSummary, context: TranscriptContext
    ) -> UnsafeMutablePointer<GtkWidget>? {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        var hasContent = false

        if call.asksUserQuestion {
            for answered in call.recordedAnswers {
                let line = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
                gtk_box_append(
                    ptr(line), Gtk.label(answered.question, css: "tool-detail", wrap: true))
                gtk_box_append(
                    ptr(line), Gtk.label("→ \(answered.answer)", css: "tool-name", wrap: true))
                gtk_box_append(ptr(column), line)
                hasContent = true
            }
        }

        if summary.kind == .shell, let command = summary.command {
            let line = Gtk.label("$ \(command)", css: "code-body", wrap: true)
            Gtk.addClass(line, "command-line")
            gtk_widget_set_cursor_from_name(line, "copy")
            Tip.set(line, Localized.text("Click to copy"))
            let toast = context.toast
            let lineBits = UInt(bitPattern: line)
            Gtk.onRelease(line) {
                guard let raw = UnsafeMutableRawPointer(bitPattern: lineBits) else { return }
                let widget: UnsafeMutablePointer<GtkWidget> = ptr(raw)
                guard tailscode_label_has_selection(widget) == 0 else { return }
                Gtk.copyToClipboard(command)
                toast?(Localized.text("Command copied"))
            }
            gtk_box_append(ptr(column), line)
            hasContent = true
        }

        if let path = summary.filePath ?? summary.detail, !path.isEmpty {
            gtk_box_append(ptr(column), Gtk.label(path, css: "tree-path", selectable: true))
            hasContent = true
        }

        for link in summary.links.prefix(6) {
            gtk_box_append(
                ptr(column),
                Gtk.label("· \(link.title)", css: "tool-detail", wrap: true))
            hasContent = true
        }

        if let diff = ToolDiff.lines(for: call) {
            gtk_box_append(ptr(column), diffBlock(diff, language: ToolDiff.language(for: call)))
            hasContent = true
        }

        if let output = displayableOutput(call, summary), !output.isEmpty {
            gtk_box_append(ptr(column), outputBlock(output))
            if let full = fullOutput(call, summary), full.count > 1500 {
                let present = context.presentText
                let name = call.name
                let detail = summary.title ?? call.title
                let read = Gtk.button(
                    Localized.text("open full output"), css: ["flat", "seam-read"]
                ) {
                    present?(name, detail, full, true)
                }
                gtk_widget_set_halign(read, GTK_ALIGN_START)
                gtk_box_append(ptr(column), read)
            }
            hasContent = true
        }

        return hasContent ? column : nil
    }

    private static func fullOutput(_ call: ToolCall, _ summary: ToolCallSummary) -> String? {
        call.status == .error ? call.sanitizedOutput : summary.displayOutput
    }

    /// What a tool said, given room to be read: a wrapping label, whole when it is short, and
    /// under a long one the button that shows the rest — never a scroller inside the transcript.
    private static func outputBlock(_ output: String) -> UnsafeMutablePointer<GtkWidget> {
        let accent = MatrixTheme.palette.accent
        let state = TranscriptRow.FoldState(opened: false)
        let fold = TranscriptBlocks.fold(output, expanded: false)
        let label = Gtk.markupLabel(PangoMarkdown.plainWithLinks(fold.shown, accent: accent), css: "tool-output")
        gtk_label_set_xalign(op(label), 0)
        guard let title = fold.toggleLabel else { return label }
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        gtk_box_append(ptr(column), label)
        let labelBits = UInt(bitPattern: label)
        let slot = Gtk.Slot()
        let toggle = Gtk.button(title, css: ["flat", "code-fold"]) {
            state.opened.toggle()
            let fold = TranscriptBlocks.fold(output, expanded: state.opened)
            guard let label = UnsafeMutablePointer<GtkWidget>(bitPattern: labelBits),
                let toggle = UnsafeMutablePointer<GtkWidget>(bitPattern: slot.bits)
            else { return }
            gtk_label_set_markup(op(label), PangoMarkdown.plainWithLinks(fold.shown, accent: accent))
            gtk_button_set_label(ptr(toggle), fold.toggleLabel)
        }
        slot.bits = UInt(bitPattern: toggle)
        gtk_widget_set_halign(toggle, GTK_ALIGN_START)
        gtk_box_append(ptr(column), toggle)
        return column
    }

    private static func displayableOutput(_ call: ToolCall, _ summary: ToolCallSummary) -> String? {
        if call.status == .error {
            return call.sanitizedOutput.map { String($0.prefix(4000)) }
        }
        return summary.displayOutput.map { String($0.prefix(4000)) }
    }

    static func diffBlock(_ lines: [(prefix: String, text: String)], language: String?)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let block = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(block, "code-block")
        let palette = MatrixTheme.palette
        for line in lines.prefix(80) {
            let kind: DiffLineKind = line.prefix == "+" ? .added : .removed
            let markup = PangoSyntax.diffLine(
                prefix: line.prefix, body: line.text, kind: kind,
                language: language, palette: palette)
            let label = Gtk.markupLabel(markup, css: "diff-line", wrap: true)
            Gtk.addClass(label, kind == .added ? "diff-wash-add" : "diff-wash-remove")
            gtk_box_append(ptr(block), label)
        }
        if lines.count > 80 {
            gtk_box_append(
                ptr(block),
                Gtk.label(
                    Localized.text("… %@ more lines", "\(lines.count - 80)"), css: "dim",
                    selectable: false))
        }
        return block
    }

    /// The row's mark: a still glyph for work that is over, and the turning ring for work that is
    /// still out on the machine — the same ring the band shows, on the same clock, so a running
    /// row and the status above it turn together.
    static func mark(_ status: ToolStatus, in context: TranscriptContext)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let label = Gtk.label(glyph(status), css: glyphClass(status), selectable: false)
        ActivityPulse.apply(status.activityIcon(turnOpen: context.turnOpen), to: label)
        return label
    }

    static func glyph(_ status: ToolStatus) -> String {
        switch status {
        case .completed: return "⏺"
        case .error: return "✗"
        case .running: return "◐"
        case .pending: return "○"
        case .stopped: return "■"
        }
    }

    static func glyphClass(_ status: ToolStatus) -> String {
        switch status {
        case .completed: return "glyph-done"
        case .error: return "glyph-error"
        case .running: return "glyph-running"
        case .pending: return "glyph-pending"
        case .stopped: return "glyph-pending"
        }
    }

    static func firstLine(_ text: String) -> String {
        String(text.split(separator: "\n").first ?? "")
    }
}

/// A subagent is never its own chat: it renders inline at the tool call that spawned it, and
/// expanding it fetches the sidecar transcript into the same card.
///
/// The line a live card shows is the shared vocabulary's, read at the moment the pass stamped and
/// bounded by the call that spawned the agent. A sidecar goes on claiming it is working for as long
/// as its window lasts and nothing corrects it afterwards, so a clock read off that record and the
/// reader's own wall never stops: a four-minute errand under a Task call that ended last week would
/// read as seven days, and grow again every time the transcript is drawn. `AgentHold(call)` is what
/// says when the work stopped.
enum SubagentRowView {
    static func make(_ call: ToolCall, key: String, context: TranscriptContext)
        -> UnsafeMutablePointer<GtkWidget>
    {
        let header = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(header), ToolRowView.mark(call.status, in: context))
        gtk_box_append(
            ptr(header), Gtk.label(Localized.text("agent"), css: "tool-name", selectable: false))
        let title = call.summary.title ?? call.title ?? call.name
        let label = Gtk.label(
            String(title.replacingOccurrences(of: "\n", with: " ").prefix(140)),
            css: "tool-detail", selectable: false)
        gtk_widget_set_hexpand(label, 1)
        gtk_box_append(ptr(header), label)
        if let live = context.agentFacts[call.id], live.isActive {
            gtk_box_append(
                ptr(header),
                Gtk.label(
                    StatusFacts.liveDetail(live, at: context.liveNow, under: AgentHold(call)),
                    css: "agent-live", selectable: false))
        } else if call.status == .completed {
            gtk_box_append(
                ptr(header), Gtk.label(Localized.text("done"), css: "glyph-done", selectable: false))
        }

        let toggle = context.onToggle
        let reveal = context.revealRow
        let request = context.requestSubagent
        return Gtk.disclosure(
            header: header, expanded: context.isExpanded(key),
            onToggle: { open, bits in
                toggle?(key, open)
                if open { reveal?(bits) }
                if open, context.subagentRows[call.id] == nil { request?(call) }
            }
        ) {
            let body = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
            Gtk.addClass(body, "subagent-card")
            Gtk.margins(body, top: 4, bottom: 4, leading: 26, trailing: 4)
            if let rows = context.subagentRows[call.id] {
                if rows.isEmpty {
                    gtk_box_append(
                        ptr(body),
                        Gtk.label(
                            Localized.text("No transcript for this agent."), css: "dim",
                            selectable: false))
                }
                if rows.count > 160 {
                    gtk_box_append(
                        ptr(body),
                        Gtk.label(
                            Localized.text("… %@ earlier rows", "\(rows.count - 160)"),
                            css: "dim", selectable: false))
                }
                for row in rows.suffix(160) {
                    gtk_box_append(ptr(body), row.makeWidget(context: context))
                }
            } else {
                gtk_box_append(
                    ptr(body),
                    Gtk.label(
                        Localized.text("Loading transcript…"), css: "dim", selectable: false))
                if context.isExpanded(key) { context.requestSubagent?(call) }
            }
            return body
        }
    }

    /// A fan-out too wide to read card by card, as one line: how many agents, how many are out
    /// now. The cards are behind it, each exactly as it would be drawn on its own.
    static func makeGroup(
        _ members: [TranscriptRow.AgentMember], key: String, context: TranscriptContext
    ) -> UnsafeMutablePointer<GtkWidget> {
        let working = members.count { member in
            guard let live = context.agentFacts[member.call.id] else { return false }
            return SubagentPresence(agents: [live], hold: AgentHold(member.call)).hasLive
        }
        let header = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(
            ptr(header),
            Gtk.label(
                working > 0 ? ActivityKind.working.icon.glyph : "⏺",
                css: working > 0 ? "glyph-running" : "glyph-done", selectable: false))
        gtk_box_append(
            ptr(header),
            Gtk.label(
                Localized.text("%lld agents", members.count), css: "tool-name", selectable: false))
        if working > 0 {
            gtk_box_append(
                ptr(header),
                Gtk.label(
                    Localized.text("%lld working", working), css: "agent-live", selectable: false))
        }
        let toggle = context.onToggle
        let reveal = context.revealRow
        let request = context.requestSubagent
        return Gtk.disclosure(
            header: header, expanded: context.isExpanded(key),
            onToggle: { open, bits in
                toggle?(key, open)
                if open { reveal?(bits) }
            }
        ) {
            let body = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
            Gtk.margins(body, leading: 16)
            for member in members {
                gtk_box_append(ptr(body), make(member.call, key: member.key, context: context))
                if context.isExpanded(member.key), context.subagentRows[member.call.id] == nil {
                    request?(member.call)
                }
            }
            return body
        }
    }

    /// One reading of what a card's live line says the agent has been out for, for a harness that
    /// has to prove a row under a call that is over stops counting. A clock is a label like any
    /// other once it is on screen, so the only honest reading is the one taken off the widget
    /// rather than off the vocabulary that was asked to build it.
    static func liveReading(of card: UnsafeMutablePointer<GtkWidget>) -> String {
        guard let button = gtk_widget_get_first_child(card),
            let header = Gtk.disclosureHeader(button)
        else { return "live=none" }
        var child = gtk_widget_get_first_child(header)
        while let current = child {
            if gtk_widget_has_css_class(current, "agent-live") != 0 {
                return "live=" + (gtk_label_get_text(op(current)).map { String(cString: $0) } ?? "")
            }
            child = gtk_widget_get_next_sibling(current)
        }
        return "live=none"
    }
}
