import AppKit
import CodingAgentKit
import TailscodeCore

/// A tool call as the CLIs draw one: a dense monospace line — glyph, name, what it touched, what
/// it cost — with the body behind a disclosure. An error opens itself, because a failure folded
/// away reads as success.
@MainActor
enum ToolRowView {
    /// How tall a one-line activity row is at the least: the table's height for the reader's
    /// density, so a run of one, a run of many and a thought are all the same line.
    static var lineHeight: CGFloat { CGFloat(ChatLayout.metrics.activityRowHeight) }

    /// A header on a line of its own, centred in a row as tall as the table says. The row is what
    /// a run of one is when there is nothing behind it to open.
    static func flatLine(_ header: NSView, height: CGFloat) -> NSView {
        guard height > 0 else { return header }
        let line = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        header.translatesAutoresizingMaskIntoConstraints = false
        line.addSubview(header)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: line.leadingAnchor),
            header.trailingAnchor.constraint(lessThanOrEqualTo: line.trailingAnchor),
            header.centerYAnchor.constraint(equalTo: line.centerYAnchor),
            header.topAnchor.constraint(greaterThanOrEqualTo: line.topAnchor),
            header.bottomAnchor.constraint(lessThanOrEqualTo: line.bottomAnchor),
            line.heightAnchor.constraint(greaterThanOrEqualToConstant: height),
        ])
        return line
    }

    static func make(
        _ call: ToolCall, key: String, context: TranscriptContext, lineHeight: CGFloat = ToolRowView.lineHeight
    ) -> NSView {
        let summary = call.summary
        let header = headerLine(call, summary, context: context)
        guard hasBody(call, summary) else {
            let blank = disclosureMark(false)
            blank.alphaValue = 0
            blank.setAccessibilityElement(false)
            header.insertArrangedSubview(blank, at: 0)
            return flatLine(header, height: lineHeight)
        }
        let expanded =
            (call.status == .error && !context.expanded.isClosed(key)) || context.isExpanded(key)
        let mark = disclosureMark(expanded)
        header.insertArrangedSubview(mark, at: 0)
        let toggle = context.onToggle
        let reveal = context.revealRow
        return DisclosureRow(
            header: header, expanded: expanded, lineHeight: lineHeight,
            onToggle: { open, row in
                mark.stringValue = ToolRowView.disclosureGlyph(open)
                toggle?(key, open)
                if open { reveal?(row) }
            }
        ) {
            RowKit.inset(bodyColumn(call, summary, key: key, context: context) ?? NSView(), leading: 26)
        }
    }

    /// A run of agent steps — thoughts and tool calls in the order they happened — as one line:
    /// what the tools were, how many, and the net diff, with the failures showing their glyph
    /// even when folded. Expanding in place opens the same rows compact mode folded away.
    static func makeRun(_ steps: [ActivityStep], key: String, context: TranscriptContext) -> NSView {
        let calls = steps.compactMap { step -> ToolCall? in
            if case .tool(_, let call) = step { return call }
            return nil
        }
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .firstBaseline
        header.spacing = MacTheme.Spacing.s
        let worst: ToolStatus =
            calls.contains { $0.status == .error }
            ? .error : calls.contains { $0.status == .running } ? .running : .completed
        let expanded =
            !context.expanded.isClosed(key)
            && (context.isExpanded(key) || steps.contains { context.expanded.isOpen($0.key) })
        let mark = disclosureMark(expanded)
        header.addArrangedSubview(mark)
        header.addArrangedSubview(glyphLabel(worst, in: context))
        header.addArrangedSubview(
            RowKit.label(
                calls.count == 1
                    ? Localized.text("1 tool") : Localized.text("%@ tools", "\(calls.count)"),
                font: MacTheme.Ramp.font(.toolName), color: MacTheme.Color.label))

        var tally: [(String, Int)] = []
        for call in calls {
            if let index = tally.firstIndex(where: { $0.0 == call.name }) {
                tally[index].1 += 1
            } else {
                tally.append((call.name, 1))
            }
        }
        let names = tally.prefix(6).map { $0.1 > 1 ? "\($0.0)×\($0.1)" : $0.0 }
            .joined(separator: " ")
        let thoughts = steps.count - calls.count
        header.addArrangedSubview(
            detailLabel(
                thoughts == 0
                    ? names
                    : "\(names) · "
                        + (thoughts == 1
                            ? Localized.text("1 thought")
                            : Localized.text("%@ thoughts", "\(thoughts)"))))

        let (added, removed) = ToolDiff.tally(calls)
        if added > 0 {
            header.addArrangedSubview(
                RowKit.label(
                    "+\(added)", font: MacTheme.Ramp.font(.diff), color: MacTheme.Color.success))
        }
        if removed > 0 {
            header.addArrangedSubview(
                RowKit.label(
                    "−\(removed)", font: MacTheme.Ramp.font(.diff), color: MacTheme.Color.danger))
        }

        let toggle = context.onToggle
        let reveal = context.revealRow
        return DisclosureRow(
            header: header,
            expanded: expanded,
            lineHeight: ToolRowView.lineHeight,
            onToggle: { open, row in
                mark.stringValue = ToolRowView.disclosureGlyph(open)
                toggle?(key, open)
                if open { reveal?(row) }
            }
        ) {
            let body = FillingStack()
            body.spacing = 2
            body.translatesAutoresizingMaskIntoConstraints = false
            for step in steps {
                switch step {
                case .reasoning(let stepKey, let text):
                    body.addArrangedSubview(
                        reasoning(text, key: stepKey, context: context, lineHeight: 0))
                case .tool(let stepKey, let call):
                    body.addArrangedSubview(
                        make(call, key: stepKey, context: context, lineHeight: 0))
                }
            }
            return RowKit.inset(body, leading: 16)
        }
    }

    /// Reasoning folded to its size, because the thought is the agent's scratch work: worth a
    /// glance, never worth the screen the answer needs.
    static func reasoning(
        _ text: String, key: String, context: TranscriptContext,
        lineHeight: CGFloat = ToolRowView.lineHeight
    ) -> NSView {
        context.liveReasoning[key] = text
        let header = RowKit.label(
            Self.thoughtHeader(text), font: MacTheme.Ramp.font(.thoughtLabel),
            color: MacTheme.Color.secondaryLabel)
        let toggle = context.onToggle
        let reveal = context.revealRow
        return DisclosureRow(
            header: header, expanded: context.isExpanded(key), lineHeight: lineHeight,
            onToggle: { open, row in
                toggle?(key, open)
                if open { reveal?(row) }
            }
        ) { [weak context] in
            RowKit.inset(
                RowKit.wrapping(
                    context?.liveReasoning[key] ?? text, font: MacTheme.Ramp.font(.thought),
                    color: MacTheme.Color.secondaryLabel),
                leading: 14)
        }
    }

    /// The thought's line is restated from its words alone while the thinking streams, so the mark
    /// it carries has to be one that survives being written again: the shut chevron, which says the
    /// line opens rather than claiming which way it currently is. The count is taken over every
    /// whitespace, because reasoning arrives in paragraphs and splitting on spaces alone counted a
    /// six-hundred-word thought as a couple of hundred.
    static func thoughtHeader(_ text: String) -> String {
        Localized.text(
            "▸ Thought · %@ words", "\(text.split(whereSeparator: \.isWhitespace).count)")
    }

    /// The mark that says a line opens, which is otherwise the one thing a clickable header on this
    /// desk never said — both peers have drawn an expander since the beginning. Both glyphs are one
    /// advance wide, so flipping one re-measures nothing.
    static func disclosureMark(_ expanded: Bool) -> NSTextField {
        RowKit.label(
            disclosureGlyph(expanded), font: MacTheme.Ramp.font(.toolOutput),
            color: MacTheme.Color.tertiaryLabel)
    }

    static func disclosureGlyph(_ expanded: Bool) -> String {
        expanded ? "▾" : "▸"
    }

    /// Whether the disclosure would open onto anything — decided without building a single body
    /// view, because nearly every row is collapsed and its body must cost nothing until opened.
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
        -> NSStackView
    {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = MacTheme.Spacing.s
        row.addArrangedSubview(glyphLabel(call.status, in: context))
        if let reading = PeerCallWords.reading(call) {
            let label = RowKit.label(reading, font: MacTheme.Ramp.font(.toolName), color: MacTheme.Color.label)
            label.lineBreakMode = .byTruncatingTail
            row.addArrangedSubview(label)
            return row
        }
        row.addArrangedSubview(
            RowKit.label(
                call.name, font: MacTheme.Ramp.font(.toolName), color: MacTheme.Color.label))

        var detail = summary.title ?? call.title ?? ""
        if detail == call.name { detail = "" }
        if detail.isEmpty, let command = summary.command {
            detail = firstLine(command)
        }
        row.addArrangedSubview(
            detailLabel(String(detail.replacingOccurrences(of: "\n", with: " ").prefix(140))))

        if let stats = summary.diffStats {
            if stats.added > 0 {
                row.addArrangedSubview(
                    RowKit.label(
                        "+\(stats.added)", font: MacTheme.Ramp.font(.diff),
                        color: MacTheme.Color.success))
            }
            if stats.removed > 0 {
                row.addArrangedSubview(
                    RowKit.label(
                        "−\(stats.removed)", font: MacTheme.Ramp.font(.diff),
                        color: MacTheme.Color.danger))
            }
        } else if let metric = summary.metric {
            row.addArrangedSubview(
                RowKit.label(
                    metric, font: MacTheme.Ramp.font(.toolOutput), color: MacTheme.Color.secondaryLabel))
        }
        return row
    }

    /// What the disclosure opens onto, or nil when the line already says everything.
    private static func bodyColumn(
        _ call: ToolCall, _ summary: ToolCallSummary, key: String, context: TranscriptContext
    ) -> NSView? {
        let column = FillingStack()
        column.spacing = 4
        column.translatesAutoresizingMaskIntoConstraints = false
        var hasContent = false

        if call.asksUserQuestion {
            for answered in call.recordedAnswers {
                let line = FillingStack()
                line.spacing = 0
                line.addArrangedSubview(
                    RowKit.wrapping(
                        answered.question, font: MacTheme.Ramp.font(.toolOutput),
                        color: MacTheme.Color.secondaryLabel))
                line.addArrangedSubview(
                    RowKit.wrapping(
                        "→ \(answered.answer)", font: MacTheme.Ramp.font(.code),
                        color: MacTheme.Color.label))
                column.addArrangedSubview(line)
                hasContent = true
            }
        }

        if summary.kind == .shell, let command = summary.command {
            let toast = context.toast
            let line = ClickToCopyLabel(text: "$ \(command)") {
                RowKit.copyToClipboard(command)
                toast?(Localized.text("Command copied"))
            }
            column.addArrangedSubview(line)
            hasContent = true
        }

        if let path = summary.filePath ?? summary.detail, !path.isEmpty {
            column.addArrangedSubview(
                RowKit.wrapping(
                    path, font: MacTheme.Ramp.font(.toolOutput), color: MacTheme.Color.secondaryLabel))
            hasContent = true
        }

        for link in summary.links.prefix(6) {
            column.addArrangedSubview(
                RowKit.wrapping(
                    "· \(link.title)", font: MacTheme.Ramp.font(.toolOutput),
                    color: MacTheme.Color.secondaryLabel))
            hasContent = true
        }

        if let diff = ToolDiff.lines(for: call) {
            column.addArrangedSubview(diffBlock(diff, language: ToolDiff.language(for: call)))
            hasContent = true
        }

        if let output = displayableOutput(call, summary), !output.isEmpty {
            let foldKey = "\(key)#output"
            let foldToggle = context.onToggle
            column.addArrangedSubview(
                RowKit.foldedOutput(
                    output, opened: context.isExpanded(foldKey),
                    onToggle: { foldToggle?(foldKey, $0) }
                ) { shown in
                    MacMarkdown.plainWithLinks(
                        shown, font: MacTheme.Ramp.font(.toolOutput),
                        color: MacTheme.Color.secondaryLabel)
                })
            let full = fullOutput(call, summary)
            if let full, full.count > output.count {
                column.addArrangedSubview(
                    RowKit.label(
                        Localized.text("… %@ more characters", "\(full.count - output.count)"),
                        font: MacTheme.Ramp.font(.panelFootnote),
                        color: MacTheme.Color.tertiaryLabel))
            }
            if let full, full.count > 1500 {
                let present = context.presentText
                let name = call.name
                let detail = summary.title ?? call.title
                let read = RowKit.linkButton(Localized.text("open full output")) {
                    present?(name, detail, full, true)
                }
                let row = NSStackView(views: [read, RowKit.spacer()])
                row.orientation = .horizontal
                column.addArrangedSubview(row)
            }
            hasContent = true
        }

        return hasContent ? column : nil
    }

    private static func fullOutput(_ call: ToolCall, _ summary: ToolCallSummary) -> String? {
        call.status == .error ? call.sanitizedOutput : summary.displayOutput
    }

    private static func displayableOutput(_ call: ToolCall, _ summary: ToolCallSummary) -> String? {
        if call.status == .error {
            return call.sanitizedOutput.map { String($0.prefix(4000)) }
        }
        return summary.displayOutput.map { String($0.prefix(4000)) }
    }

    /// An Edit rendered the way a reviewer reads it: washed added/removed lines carrying the
    /// file's own syntax — the same treatment a fenced patch gets — cut at eighty lines with the
    /// remainder counted rather than drawn.
    ///
    /// The budget is spent per side rather than off the top, because a diff arrives as every
    /// removed line and then every added one: a cut taken off the front of that spends the whole
    /// allowance on what the file used to say and shows not one line of what the agent wrote.
    /// Neither side is held to half of it, though — a Write is nothing but additions, and a rigid
    /// half left forty lines of the allowance unspent while the file it wrote ran off the bottom.
    static func diffBlock(_ lines: [(prefix: String, text: String)], language: String?) -> NSView {
        let block = FillingStack()
        block.spacing = 0
        block.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        block.translatesAutoresizingMaskIntoConstraints = false
        let removed = lines.filter { $0.prefix == "-" }
        let added = lines.filter { $0.prefix != "-" }
        let budget = 80
        let removals = min(removed.count, max(budget / 2, budget - added.count))
        let additions = min(added.count, budget - removals)
        let shown = Array(removed.prefix(removals)) + Array(added.prefix(additions))
        for line in shown {
            let text = RowKit.diffAttributed(
                "\(line.prefix) \(line.text)", language: language, font: MacTheme.Ramp.font(.toolOutput))
            let label = NSTextField(wrappingLabelWithString: "")
            label.attributedStringValue = text
            label.isSelectable = true
            label.drawsBackground = true
            label.backgroundColor = MacTheme.Color.diffBackground(
                line.prefix == "+" ? .added : .removed)
            label.translatesAutoresizingMaskIntoConstraints = false
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            block.addArrangedSubview(label)
        }
        if lines.count > shown.count {
            block.addArrangedSubview(
                RowKit.label(
                    Localized.text("… %@ more lines", "\(lines.count - shown.count)"),
                    font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel))
        }
        return GroundView(around: block, cornerRadius: CGFloat(ChatChrome.Radius.control), fill: MacTheme.Color.codeBackground)
    }

    /// The row's mark: still for work that is over, turning for work still out on the machine —
    /// the same ring the status band turns, on the same clock.
    static func glyphLabel(_ status: ToolStatus, in context: TranscriptContext) -> NSTextField {
        let label = ActivityMarkLabel(frame: .zero)
        label.stringValue = glyph(status)
        label.font = MacTheme.Ramp.font(.toolOutput)
        label.textColor = tint(status)
        label.mark(status.activityIcon(turnOpen: context.turnOpen))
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

    static func tint(_ status: ToolStatus) -> NSColor {
        switch status {
        case .completed: return MacTheme.Color.success
        case .error: return MacTheme.Color.danger
        case .running: return MacTheme.Color.accent
        case .pending: return MacTheme.Color.tertiaryLabel
        case .stopped: return MacTheme.Color.tertiaryLabel
        }
    }

    /// The middle column of a dense line: truncates from the middle and soaks up the width the
    /// glyph and the stats do not need.
    static func detailLabel(_ text: String) -> NSTextField {
        let label = RowKit.label(
            text, font: MacTheme.Ramp.font(.toolDetail), color: MacTheme.Color.secondaryLabel)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentHuggingPriority(.init(1), for: .horizontal)
        label.setContentCompressionResistancePriority(.init(249), for: .horizontal)
        return label
    }

    static func firstLine(_ text: String) -> String {
        String(text.split(separator: "\n").first ?? "")
    }
}

/// A command line that copies itself on a plain click while a drag still selects — both gestures
/// keep their meaning, and the tooltip says which one is on offer.
@MainActor
final class ClickToCopyLabel: NSTextField {
    private let onCopy: () -> Void

    init(text: String, onCopy: @escaping () -> Void) {
        self.onCopy = onCopy
        super.init(frame: .zero)
        stringValue = text
        isEditable = false
        isBordered = false
        drawsBackground = false
        isSelectable = true
        font = MacTheme.Ramp.font(.code)
        textColor = MacTheme.Color.label
        cell?.wraps = true
        cell?.isScrollable = false
        lineBreakMode = .byCharWrapping
        maximumNumberOfLines = 0
        toolTip = Localized.text("Click to copy")
        translatesAutoresizingMaskIntoConstraints = false
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        HoverPlate.attach(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        DispatchQueue.main.async { [weak self] in
            guard let self, (self.currentEditor()?.selectedRange.length ?? 0) == 0 else { return }
            self.onCopy()
        }
    }
}

/// The ground under a card, asked for again whenever the desk changes colour.
///
/// A `CGColor` handed to a layer is not a token, it is the answer the token gave under whichever
/// face was in force when the row was built — and nothing rebuilds a settled transcript when macOS
/// flips at sunset, so a code block born in daylight kept its near-white ground under white-on-dark
/// code. The token is held here instead and resolved again on every appearance change, which is the
/// one moment AppKit offers to ask.
@MainActor
final class GroundView: NSView {
    private let fill: NSColor
    private let edge: NSColor?

    init(cornerRadius: CGFloat, fill: NSColor, edge: NSColor? = nil) {
        self.fill = fill
        self.edge = edge
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.borderWidth = edge == nil ? 0 : 1
        paint()
    }

    convenience init(
        around content: NSView, cornerRadius: CGFloat, fill: NSColor, edge: NSColor? = nil
    ) {
        self.init(cornerRadius: cornerRadius, fill: fill, edge: edge)
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = fill.cgColor
            if let edge { layer?.borderColor = edge.cgColor }
        }
    }
}

/// A subagent is never its own chat: it renders inline at the tool call that spawned it, and
/// expanding it fetches the sidecar transcript into the same card.
@MainActor
enum SubagentRowView {
    static func make(_ call: ToolCall, key: String, context: TranscriptContext) -> NSView {
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .firstBaseline
        header.spacing = MacTheme.Spacing.s
        let expanded = context.isExpanded(key)
        header.addArrangedSubview(ToolRowView.glyphLabel(call.status, in: context))
        let word = RowKit.label(
            "\(ToolRowView.disclosureGlyph(expanded)) \(Localized.text("agent"))", font: MacTheme.Ramp.font(.toolName),
            color: MacTheme.Color.label)
        header.addArrangedSubview(word)
        let title = call.summary.title ?? call.title ?? call.name
        header.addArrangedSubview(
            ToolRowView.detailLabel(
                String(title.replacingOccurrences(of: "\n", with: " ").prefix(140))))
        if let live = context.agentFacts[call.id],
            let detail = liveDetail(of: live, under: call, at: context.agentReadAt)
        {
            header.addArrangedSubview(
                RowKit.label(
                    detail, font: MacTheme.Ramp.font(.panelFootnote),
                    color: MacTheme.Color.accent))
        } else if call.status == .completed {
            header.addArrangedSubview(
                RowKit.label(
                    Localized.text("done"), font: MacTheme.Ramp.font(.panelFootnote),
                    color: MacTheme.Color.success))
        }

        let toggle = context.onToggle
        let reveal = context.revealRow
        let request = context.requestSubagent
        return DisclosureRow(
            header: header, expanded: expanded,
            onToggle: { [weak context] open, row in
                word.stringValue = "\(ToolRowView.disclosureGlyph(open)) \(Localized.text("agent"))"
                toggle?(key, open)
                if open { reveal?(row) }
                if open, context?.subagentRows[call.id] == nil { request?(call) }
            }
        ) { [weak context] in
            let body = FillingStack()
            body.spacing = 6
            body.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
            body.translatesAutoresizingMaskIntoConstraints = false
            let card = GroundView(
                around: body, cornerRadius: CGFloat(ChatChrome.Radius.card),
                fill: MacTheme.Color.subagentBackground)
            ProjectionView.install(
                in: card, slot: \.info, cornerRadius: CGFloat(ChatChrome.Radius.card))
            guard let context else { return RowKit.inset(card, leading: 26) }
            if let rows = context.subagentRows[call.id] {
                if rows.isEmpty {
                    body.addArrangedSubview(
                        RowKit.label(
                            Localized.text("No transcript for this agent."),
                            font: MacTheme.Ramp.font(.panelFootnote),
                            color: MacTheme.Color.secondaryLabel))
                }
                if rows.count > 160 {
                    body.addArrangedSubview(
                        RowKit.label(
                            Localized.text("… %@ earlier rows", "\(rows.count - 160)"),
                            font: MacTheme.Ramp.font(.panelFootnote),
                            color: MacTheme.Color.secondaryLabel))
                }
                for row in rows.suffix(160) {
                    body.addArrangedSubview(row.makeView(context: context))
                }
            } else {
                body.addArrangedSubview(
                    RowKit.label(
                        Localized.text("Loading transcript…"), font: MacTheme.Ramp.font(.panelFootnote),
                        color: MacTheme.Color.secondaryLabel))
                if context.isExpanded(key) { context.requestSubagent?(call) }
            }
            return RowKit.inset(card, leading: 26)
        }
    }

    /// What this agent is doing, or nothing at all once the work that holds it is over.
    ///
    /// A sidecar goes on calling itself active — and its own record is the only thing that ever
    /// said so — for as long as its reporting window lasts, which outlives the call by up to half
    /// an hour. Gated on that record alone the line stayed lit beside a settled mark, under a call
    /// that had already reported and in place of the ending this row would otherwise have shown;
    /// and its clock, read against whoever was looking, never stopped: a four-minute errand
    /// reopened a week later read as seven days and grew again every time the transcript was
    /// drawn. The call that spawned the agent is what says when the work stopped, which is what
    /// ``AgentHold`` decides once for all three clients — so it both gates the line and bounds the
    /// clock the shared vocabulary prints, and an agent that reported finishing under a call still
    /// running keeps its own length rather than counting on.
    private static func liveDetail(of agent: SubagentSummary, under call: ToolCall, at now: Date)
        -> String?
    {
        let hold = AgentHold(call)
        guard agent.isActive, hold == .going else { return nil }
        return StatusFacts.liveDetail(agent, at: now, under: hold)
    }

    /// One reading of what an agent row says beside its title, for a harness that has to prove a
    /// row under a call that is over reads the same whenever the transcript is opened. The word is
    /// taken as drawn — empty where the row shows none — because a line nobody can see is not a
    /// line this row claimed.
    static func reading(of row: NSView) -> String {
        guard let header = (row as? DisclosureRow)?.headerView as? NSStackView,
            let label = header.arrangedSubviews.dropFirst(3).first as? NSTextField
        else { return "" }
        return label.stringValue
    }
}


/// A fan-out too wide to read card by card, behind one row: the count in the name's voice, how
/// many are still working in the quiet one, and the cards themselves inside when it is opened. The
/// agents are counted by `SubagentPresence`, so a finished fan-out never claims to be working
/// because a sidecar's record says so.
enum SubagentGroupView {
    @MainActor
    static func live(in fanout: SubagentFanout, context: TranscriptContext) -> Int {
        fanout.members.count { member in
            guard let agent = context.agentFacts[member.call.id] else {
                return member.call.status == .running
            }
            return SubagentPresence(agents: [agent], hold: AgentHold(member.call)).hasLive
        }
    }

    static func title(total: Int) -> String { Localized.text("%lld agents", total) }

    static func detail(live: Int, expanded: Bool) -> String {
        if expanded { return Localized.text("click to collapse") }
        return live > 0
            ? Localized.text("%lld working · click to see them all", live)
            : Localized.text("click to see them all")
    }

    @MainActor
    static func make(_ fanout: SubagentFanout, key: String, context: TranscriptContext) -> NSView {
        let working = live(in: fanout, context: context)
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .firstBaseline
        header.spacing = MacTheme.Spacing.s
        let expanded = context.isExpanded(key)
        header.addArrangedSubview(
            ToolRowView.glyphLabel(working > 0 ? .running : .completed, in: context))
        let name = title(total: fanout.members.count)
        let word = RowKit.label(
            "\(ToolRowView.disclosureGlyph(expanded)) \(name)",
            font: MacTheme.Ramp.font(.toolName), color: MacTheme.Color.label)
        header.addArrangedSubview(word)
        let words = ToolRowView.detailLabel(detail(live: working, expanded: expanded))
        header.addArrangedSubview(words)

        let toggle = context.onToggle
        let reveal = context.revealRow
        let row = DisclosureRow(
            header: header, expanded: expanded,
            onToggle: { open, row in
                word.stringValue = "\(ToolRowView.disclosureGlyph(open)) \(name)"
                words.stringValue = detail(live: working, expanded: open)
                row.setAccessibilityLabel(spoken(name: name, live: working, expanded: open))
                toggle?(key, open)
                if open { reveal?(row) }
            }
        ) { [weak context] in
            let body = FillingStack()
            body.spacing = MacTheme.Spacing.xs
            body.translatesAutoresizingMaskIntoConstraints = false
            guard let context else { return body }
            for member in fanout.members {
                body.addArrangedSubview(
                    TranscriptRow(key: member.key, kind: .subagent(member.call))
                        .makeView(context: context))
            }
            return RowKit.inset(body, leading: 14)
        }
        row.setAccessibilityLabel(spoken(name: name, live: working, expanded: expanded))
        return row
    }

    /// What a screen reader says for the row: the count and what a press does now, without the
    /// disclosure glyph the header draws, and said again whenever the row opens or closes.
    static func spoken(name: String, live: Int, expanded: Bool) -> String {
        "\(name), \(detail(live: live, expanded: expanded))"
    }
}

/// A turn's workflows that are over, behind one row: how many, how many agents they ran and for
/// how long, and their cards inside when it is opened. The words are Core's
/// (`WorkflowGroupReading`), and a card opened before its run ended holds the row open.
enum WorkflowGroupView {
    @MainActor
    static func make(_ folded: FoldedWorkflows, key: String, context: TranscriptContext) -> NSView {
        let reading = folded.reading(context.workflowRuns)
        let expanded = folded.isOpen(context.isExpanded)
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .firstBaseline
        header.spacing = MacTheme.Spacing.s
        header.addArrangedSubview(WorkflowCardView.markLabel(reading.icon))
        let word = RowKit.label(
            "\(ToolRowView.disclosureGlyph(expanded)) \(reading.title)",
            font: MacTheme.Ramp.font(.toolName), color: MacTheme.Color.label)
        header.addArrangedSubview(word)
        header.addArrangedSubview(ToolRowView.detailLabel(reading.detail))

        let toggle = context.onToggle
        let reveal = context.revealRow
        let row = DisclosureRow(
            header: header, expanded: expanded,
            onToggle: { open, row in
                word.stringValue = "\(ToolRowView.disclosureGlyph(open)) \(reading.title)"
                toggle?(key, open)
                if open {
                    reveal?(row)
                } else {
                    for member in folded.members { toggle?(member.key, false) }
                }
            }
        ) { [weak context] in
            let body = FillingStack()
            body.spacing = MacTheme.Spacing.xs
            body.translatesAutoresizingMaskIntoConstraints = false
            guard let context else { return body }
            for member in folded.members {
                body.addArrangedSubview(
                    TranscriptRow(key: member.key, kind: .workflow(member.call))
                        .makeView(context: context))
            }
            return RowKit.inset(body, leading: 14)
        }
        row.toolTip = reading.names
        row.setAccessibilityLabel(reading.spoken)
        return row
    }
}
