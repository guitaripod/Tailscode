import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore

/// The cards of the runs one `peer_start` call began, or of the question one `chat_ask` put to another
/// chat, standing where the call was made (docs/model-swarm.md §7.1, docs/chat-links.md §4.3). More than three runs fold behind one group row, and a run that waits
/// for the person floats out of it, so a decision is never hidden.
@MainActor
enum PeerRowView {
    /// The id of the row the runs no call names stand in.
    static let unseatedID = "peers:unseated"

    static func make(_ call: ToolCall, key: String, context: TranscriptContext) -> NSView {
        let runs = self.runs(of: call.id, in: context.peerSeating)
        if runs.isEmpty, PeerSeat.tool(call.name) == nil { return ToolRowView.make(call, key: key, context: context) }
        let stack = FillingStack()
        stack.spacing = MacTheme.Spacing.xs
        stack.translatesAutoresizingMaskIntoConstraints = false
        guard !runs.isEmpty else {
            stack.addArrangedSubview(starting(call))
            return stack
        }
        for view in cards(runs, groupKey: call.id, context: context) { stack.addArrangedSubview(view) }
        return stack
    }

    private static func runs(of id: String, in seating: PeerSeating) -> [PeerRun] {
        id == unseatedID ? seating.unseated : seating.byCall[id] ?? seating.placed(at: id)
    }

    /// The cards in their order, the group row standing for the ones that do not float when there
    /// are more than ``SubagentFanout/inlineLimit``.
    static func cards(_ runs: [PeerRun], groupKey: String, context: TranscriptContext) -> [NSView] {
        guard runs.count > SubagentFanout.inlineLimit else {
            return runs.map { PeerCardView(run: $0, context: context) }
        }
        let floating = runs.filter(PeerReading.floats)
        let open = context.openPeerGroups.contains(groupKey)
        var views: [NSView] = floating.map { PeerCardView(run: $0, context: context) }
        views.append(PeerGroupView(runs: runs, key: groupKey, open: open, context: context))
        if open {
            for run in runs where !PeerReading.floats(run) {
                views.append(RowKit.inset(PeerCardView(run: run, context: context), leading: 14))
            }
        }
        return views
    }

    /// A call whose runs have not reported yet: the call's own line, so the place is held.
    private static func starting(_ call: ToolCall) -> NSView {
        let words = call.status == .running ? Localized.text("Starting peers…") : (call.title ?? Localized.text("Peers"))
        return RowKit.label(words, font: MacTheme.Ramp.font(.toolDetail), color: MacTheme.Color.secondaryLabel)
    }
}

/// The colour a peer's bar wears and the creature that stands for it, from its model.
@MainActor
enum PeerInk {
    static func hue(model: String, name: String) -> NSColor {
        let bare = model.split(separator: "/").last.map(String.init) ?? model
        return MacTheme.Color.modelIdentity(
            ModelChip(name: name, family: ModelTint.family(bare) ?? ModelTint.family(model), effort: nil))
    }

    static func hue(_ run: PeerRun) -> NSColor { hue(model: run.model, name: run.faceName) }

    /// The creature of the maker of `model`, held at `side`.
    static func mark(model: String, name: String, known: MarkLook? = nil, side: CGFloat, away: Bool = false) -> PartyMarkView {
        let mark = PartyMarkView()
        mark.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: side), mark.heightAnchor.constraint(equalToConstant: side),
        ])
        mark.show(known ?? MarkLook.maker(id: model, name: name), away: away)
        return mark
    }
}

/// The row that stands for more than three runs of one call: their creatures in a row, the count and
/// what they are doing, and a press that opens them.
@MainActor
final class PeerGroupView: NSView {
    init(runs: [PeerRun], key: String, open: Bool, context: TranscriptContext) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let marks = NSStackView()
        marks.orientation = .horizontal
        marks.spacing = 2
        for run in runs.prefix(5) {
            marks.addArrangedSubview(PeerInk.mark(model: run.model, name: run.faceName, side: 16, away: run.state.isSettled))
        }
        let title = RowKit.label(
            "\(ToolRowView.disclosureGlyph(open)) " + PeerReading.group(runs), font: MacTheme.Ramp.font(.cardTitle),
            color: MacTheme.Color.label)
        let spend = PeerReading.peersSpend(runs).map { $0.replacingOccurrences(of: "+ ", with: "") }
        let meta = RowKit.label(spend ?? "", font: MacTheme.Ramp.font(.rowMeta), color: MacTheme.Color.secondaryLabel)
        let line = NSStackView(views: [marks, title, NSView(), meta])
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = MacTheme.Spacing.s
        line.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        line.translatesAutoresizingMaskIntoConstraints = false
        let card = GroundView(
            around: line, cornerRadius: CGFloat(ChatChrome.Radius.card), fill: MacTheme.Color.subagentBackground)
        let press = PressSurface(content: card)
        press.onPress = { [weak context] in
            guard let context else { return }
            if context.openPeerGroups.contains(key) {
                context.openPeerGroups.remove(key)
            } else {
                context.openPeerGroups.insert(key)
            }
            context.peerToggled?(key)
        }
        press.translatesAutoresizingMaskIntoConstraints = false
        addSubview(press)
        NSLayoutConstraint.activate([
            press.leadingAnchor.constraint(equalTo: leadingAnchor),
            press.trailingAnchor.constraint(equalTo: trailingAnchor),
            press.topAnchor.constraint(equalTo: topAnchor),
            press.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(PeerReading.group(runs))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

/// One run's card: who it is and where, what it is doing in one line, and what came of it, at one
/// height while it works so the transcript does not jump (docs/model-swarm.md §7.1). A question to
/// another of the person's chats is the same card, with both chats' faces joined by a thread and the
/// question over its line (docs/chat-links.md §4.3). A run that is over is one flat line, its face,
/// its name and what came of it, and opens to the card.
@MainActor
final class PeerCardView: NSView {
    let run: PeerRun
    private weak var context: TranscriptContext?
    private let mark: PartyMarkView
    private let clock = NSTextField(labelWithString: "")
    private var ticker: Timer?

    init(run: PeerRun, context: TranscriptContext) {
        self.run = run
        self.context = context
        mark = PeerInk.mark(model: run.model, name: run.faceName, side: Self.side)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(spoken)
        if PeerReading.isLine(run, open: context.openPeers.contains(run.run)) {
            hold(outcome())
        } else {
            hold(card(in: context))
        }
    }

    private func hold(_ view: NSView) {
        addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    /// The run in one flat line, and under it the change it handed in, where it did.
    private func outcome() -> NSView {
        let name = RowKit.label(run.name, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label)
        name.toolTip = run.name
        let words = PeerReading.outcome(run, now: Date())
        let said = RowKit.label(
            words, font: MacTheme.Ramp.font(.cardBody),
            color: run.state == .failed ? MacTheme.Color.danger : MacTheme.Color.secondaryLabel)
        said.toolTip = words
        said.setContentHuggingPriority(.defaultLow - 1, for: .horizontal)
        said.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
        clock.stringValue = clockWords
        clock.font = MacTheme.Ramp.font(.rowMeta)
        clock.textColor = MacTheme.Color.tertiaryLabel
        var views: [NSView] = [mark, name]
        if run.server != context?.peerHome {
            views.append(RowKit.label(run.machine, font: MacTheme.Ramp.font(.rowMeta), color: MacTheme.Color.secondaryLabel))
        }
        let line = NSStackView(views: views + [said, clock])
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = MacTheme.Spacing.s
        line.translatesAutoresizingMaskIntoConstraints = false
        if run.chat != nil { name.widthAnchor.constraint(lessThanOrEqualTo: line.widthAnchor, multiplier: 0.45).isActive = true }
        let press = PressSurface(content: line, minHeight: Self.lineHeight)
        press.onPress = { [weak self] in self?.toggle() }
        guard let facts = factsLine() else { return press }
        let column = FillingStack()
        column.spacing = 0
        column.addArrangedSubview(press)
        column.addArrangedSubview(RowKit.inset(facts, leading: Self.side + MacTheme.Spacing.s))
        return column
    }

    private static let side: CGFloat = 18
    private static let lineHeight: CGFloat = 26

    private func card(in context: TranscriptContext) -> NSView {
        let body = FillingStack()
        body.spacing = 6
        body.edgeInsets = NSEdgeInsets(top: 9, left: 11, bottom: 10, right: 11)
        body.translatesAutoresizingMaskIntoConstraints = false
        body.addArrangedSubview(header())
        if let question = run.question, !question.isEmpty { body.addArrangedSubview(Self.quoted(question)) }
        for line in lines() { body.addArrangedSubview(line) }
        if context.openPeers.contains(run.run) {
            for view in expansion() { body.addArrangedSubview(view) }
        }
        let waits = run.state == .waitsForPerson
        let card = GroundView(
            around: body, cornerRadius: CGFloat(ChatChrome.Radius.card), fill: MacTheme.Color.subagentBackground,
            edge: waits ? MacTheme.Color.warning : nil)
        if waits { card.layer?.borderWidth = 1.5 }
        return card
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// What a screen reader says for the card: name, machine, role, the line, or for a question whom
    /// it is to and what it asks.
    var spoken: String {
        guard run.chat == nil else {
            return [PeerReading.asking(run), run.question, PeerReading.line(run, now: Date())].compactMap { $0 }
                .joined(separator: ". ")
        }
        return [run.name, run.machine, PeerReading.role(run.role), PeerReading.line(run, now: Date())].compactMap { $0 }
            .joined(separator: ", ")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        ticker?.invalidate()
        ticker = nil
        guard window != nil, !run.state.isSettled, run.state != .waitsForPerson else { return }
        if run.chat == nil { breathe() }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        clock.stringValue = clockWords
    }

    private var clockWords: String {
        let time = PeerReading.clock(run, now: Date())
        guard let spend = PeerReading.spend(run) else { return time }
        return time + " · " + spend
    }

    /// A working run's creature breathes, a settled one is still, and nothing moves for a reader who
    /// asked for less motion.
    private func breathe() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let layer = mark.layer else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        pulse.fromValue = 1
        pulse.toValue = 0.45
        pulse.duration = 1.1
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(pulse, forKey: "breathe")
    }

    private func header() -> NSView {
        let name = RowKit.label(run.name, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label)
        name.font = NSFont.systemFont(ofSize: name.font?.pointSize ?? 14, weight: .semibold)
        let machine = RowKit.label(run.machine, font: MacTheme.Ramp.font(.rowMeta), color: MacTheme.Color.secondaryLabel)
        machine.toolTip = run.sessionID.map { Localized.text("Chat %@ on %@", $0, run.machine) }
        let waits = run.state == .waitsForPerson
        clock.stringValue = clockWords
        clock.font = MacTheme.Ramp.font(.rowMeta)
        clock.textColor = waits ? MacTheme.Color.warning : MacTheme.Color.secondaryLabel
        clock.translatesAutoresizingMaskIntoConstraints = false
        var views: [NSView] = [mark, name, machine]
        if run.chat == nil {
            views.append(Self.tag(PeerReading.role(run.role).uppercased()))
        } else {
            views[0] = ChatPairView(run, lead: context?.peerLead ?? "", leadModel: context?.peerLeadModel ?? "")
            machine.isHidden = run.server == context?.peerHome
            name.lineBreakMode = .byTruncatingTail
            name.toolTip = run.name
            name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        views += [NSView(), clock]
        if !run.state.isSettled { views.append(stopButton()) }
        let line = NSStackView(views: views)
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = MacTheme.Spacing.s
        line.translatesAutoresizingMaskIntoConstraints = false
        let press = PressSurface(content: line)
        press.onPress = { [weak self] in self?.toggle() }
        return press
    }

    private func toggle() {
        guard let context else { return }
        if context.openPeers.contains(run.run) {
            context.openPeers.remove(run.run)
        } else {
            context.openPeers.insert(run.run)
        }
        context.peerToggled?(run.run)
        if context.openPeers.contains(run.run), context.subagentRows[Self.stepsKey(run)] == nil {
            context.requestPeerSteps?(Self.stepsKey(run))
        }
    }

    /// The key the peer's own conversation is fetched and kept under: its summary's id.
    static func stepsKey(_ run: PeerRun) -> String { "peer:" + run.run }

    /// The peer's last steps and its answer, read from its own conversation through the lead's
    /// bridge the way an ordinary agent's card reads its transcript.
    private func steps() -> [NSView] {
        guard let context else { return [] }
        guard let rows = context.subagentRows[Self.stepsKey(run)] else {
            context.requestPeerSteps?(Self.stepsKey(run))
            return [quiet(Localized.text("Loading transcript…"))]
        }
        let shown = rows.suffix(Self.stepLimit)
        var views: [NSView] = []
        if rows.count > shown.count {
            views.append(quiet(Localized.text("… %@ earlier rows", "\(rows.count - shown.count)")))
        }
        views += shown.map { $0.makeView(context: context) }
        return views
    }

    private static let stepLimit = 8

    private func stopButton() -> NSView {
        let button = NSButton(
            image: NSImage(systemSymbolName: "stop.fill", accessibilityDescription: PeerReading.stops(run))
                ?? NSImage(),
            target: self, action: #selector(stop))
        button.bezelStyle = .circular
        button.controlSize = .small
        button.isBordered = false
        button.contentTintColor = MacTheme.Color.secondaryLabel
        button.toolTip = PeerReading.stops(run)
        return button
    }

    @objc private func stop() {
        context?.stopPeerRun?(run)
    }

    /// The role tag: small capitals in a hairline box.
    static func tag(_ words: String) -> NSView {
        let label = RowKit.label(words, font: MacTheme.Ramp.font(.badge), color: MacTheme.Color.secondaryLabel)
        let box = NSView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 4
        box.layer?.borderWidth = 1
        box.layer?.borderColor = MacTheme.Color.separator.cgColor
        box.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 5),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -5),
            label.topAnchor.constraint(equalTo: box.topAnchor, constant: 1),
            label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -1),
        ])
        return box
    }

    private func lines() -> [NSView] {
        let now = Date()
        switch run.state {
        case .working:
            var views: [NSView] = [quiet(PeerReading.line(run, now: now) ?? Localized.text("Working…"))]
            if let bar = todoBar() { views.append(bar) }
            return views
        case .waitsForPerson:
            return asking()
        case .done:
            var views: [NSView] = []
            if let headline = PeerReading.headline(run) {
                let label = RowKit.wrapping(headline, font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.label)
                label.maximumNumberOfLines = 2
                label.lineBreakMode = .byTruncatingTail
                views.append(label)
            }
            if let facts = factsLine() { views.append(facts) }
            return views
        case .failed:
            let label = RowKit.wrapping(
                PeerReading.line(run, now: now) ?? "", font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.danger)
            return [label]
        case .starting, .waitingForMachine, .waitingForTurn, .waitingForChange, .checking, .stopped:
            var views: [NSView] = [quiet(PeerReading.line(run, now: now) ?? "")]
            if run.state == .stopped, let facts = factsLine() { views.append(facts) }
            return views
        }
    }

    /// What was asked, set off by a rule: at most three lines of it, and all of it for a pointer that
    /// rests there.
    private static func quoted(_ question: String) -> NSView {
        let label = RowKit.wrapping(question, font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.secondaryLabel)
        label.maximumNumberOfLines = 3
        label.lineBreakMode = .byTruncatingTail
        label.cell?.truncatesLastVisibleLine = true
        label.toolTip = question
        let rule = GroundView(cornerRadius: 1, fill: MacTheme.Color.separator)
        let quote = NSView()
        quote.translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        quote.addSubview(rule)
        quote.addSubview(label)
        NSLayoutConstraint.activate([
            rule.leadingAnchor.constraint(equalTo: quote.leadingAnchor),
            rule.topAnchor.constraint(equalTo: quote.topAnchor),
            rule.bottomAnchor.constraint(equalTo: quote.bottomAnchor),
            rule.widthAnchor.constraint(equalToConstant: 2),
            label.leadingAnchor.constraint(equalTo: rule.trailingAnchor, constant: MacTheme.Spacing.s),
            label.trailingAnchor.constraint(equalTo: quote.trailingAnchor),
            label.topAnchor.constraint(equalTo: quote.topAnchor),
            label.bottomAnchor.constraint(equalTo: quote.bottomAnchor),
        ])
        return quote
    }

    private func quiet(_ words: String) -> NSTextField {
        let label = RowKit.label(words, font: MacTheme.Ramp.font(.toolDetail), color: MacTheme.Color.secondaryLabel)
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    /// The todo bar in the house tint, with "3 of 7 · current todo" under it, for a peer that keeps
    /// a list.
    private func todoBar() -> NSView? {
        guard let summary = context?.peerSummaries[run.run],
            let words = PeerReading.todos(done: summary.todosDone, total: summary.todosTotal, current: summary.currentTodo),
            let total = summary.todosTotal, total > 0
        else { return nil }
        let track = NSView()
        track.wantsLayer = true
        track.layer?.backgroundColor = MacTheme.Color.separator.cgColor
        track.layer?.cornerRadius = 1.5
        track.translatesAutoresizingMaskIntoConstraints = false
        let fill = NSView()
        fill.wantsLayer = true
        fill.layer?.backgroundColor = PeerInk.hue(run).cgColor
        fill.layer?.cornerRadius = 1.5
        fill.translatesAutoresizingMaskIntoConstraints = false
        track.addSubview(fill)
        let share = CGFloat(min(summary.todosDone ?? 0, total)) / CGFloat(total)
        NSLayoutConstraint.activate([
            track.heightAnchor.constraint(equalToConstant: 3),
            fill.leadingAnchor.constraint(equalTo: track.leadingAnchor),
            fill.topAnchor.constraint(equalTo: track.topAnchor),
            fill.bottomAnchor.constraint(equalTo: track.bottomAnchor),
            fill.widthAnchor.constraint(equalTo: track.widthAnchor, multiplier: max(share, 0.001)),
        ])
        let stack = FillingStack()
        stack.spacing = 4
        stack.addArrangedSubview(track)
        stack.addArrangedSubview(quiet(words))
        return stack
    }

    /// What the run asks: the whole command, and Deny and Allow answered on the run's own server;
    /// a question opens the peer's chat, where it can be answered in full.
    private func asking() -> [NSView] {
        guard let ask = run.asks?.first else { return [quiet(PeerReading.line(run, now: Date()) ?? "")] }
        if ask.question == true {
            let open = NSButton(title: Localized.text("Open chat"), target: self, action: #selector(openChat))
            open.bezelStyle = .push
            return [quiet(PeerReading.line(run, now: Date()) ?? ""), open]
        }
        let command = RowKit.wrapping(ask.title, font: MacTheme.Ramp.font(.code), color: MacTheme.Color.label)
        command.isSelectable = true
        let box = GroundView(around: RowKit.inset(command, leading: 8, top: 0), cornerRadius: 7, fill: MacTheme.Color.separator.withAlphaComponent(0.35))
        let deny = NSButton(title: Localized.text("Deny"), target: self, action: #selector(deny))
        deny.bezelStyle = .push
        deny.controlSize = .large
        let allow = NSButton(title: Localized.text("Allow"), target: self, action: #selector(allow))
        allow.bezelStyle = .push
        allow.controlSize = .large
        allow.keyEquivalent = ""
        allow.bezelColor = MacTheme.Color.accent
        let buttons = NSStackView(views: [deny, allow])
        buttons.orientation = .horizontal
        buttons.distribution = .fillEqually
        buttons.spacing = MacTheme.Spacing.s
        buttons.translatesAutoresizingMaskIntoConstraints = false
        return [box, buttons]
    }

    @objc private func deny() {
        guard let ask = run.asks?.first else { return }
        context?.answerPeer?(run, ask, false)
    }

    @objc private func allow() {
        guard let ask = run.asks?.first else { return }
        context?.answerPeer?(run, ask, true)
    }

    @objc private func openChat() {
        context?.openPeerChat?(run)
    }

    /// The settled run's facts on one line: the patch, each check as a chip, and the apply state.
    private func factsLine() -> NSView? {
        var views: [NSView] = []
        if let files = run.files, !files.files.isEmpty {
            views.append(RowKit.label("+\(files.added)", font: MacTheme.Ramp.font(.rowMeta), color: MacTheme.Color.success))
            views.append(RowKit.label("−\(files.removed)", font: MacTheme.Ramp.font(.rowMeta), color: MacTheme.Color.danger))
            let count = files.files.count == 1 ? Localized.text("1 file") : Localized.text("%d files", files.files.count)
            views.append(RowKit.label(count, font: MacTheme.Ramp.font(.rowMeta), color: MacTheme.Color.secondaryLabel))
        }
        for check in run.checks ?? [] {
            views.append(Self.checkChip(check))
        }
        if let applied = PeerReading.applied(run, lead: context?.peerLead ?? "") {
            let done = run.applied?.refused == nil && (run.applied?.conflicts.isEmpty ?? false)
            views.append(
                RowKit.label(applied, font: MacTheme.Ramp.font(.rowMeta), color: done ? MacTheme.Color.success : MacTheme.Color.secondaryLabel))
        }
        if let ran = PeerReading.ran(run) {
            views.append(RowKit.label(ran, font: MacTheme.Ramp.font(.rowMeta), color: MacTheme.Color.tertiaryLabel))
        }
        guard !views.isEmpty else { return nil }
        let line = NSStackView(views: views)
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = MacTheme.Spacing.s
        line.translatesAutoresizingMaskIntoConstraints = false
        return line
    }

    static func checkChip(_ check: PeerCheck) -> NSView {
        let tint: NSColor
        let mark: String
        switch check.verdict {
        case .pass: tint = MacTheme.Color.success; mark = "✓"
        case .concerns: tint = MacTheme.Color.warning; mark = "!"
        case .fail: tint = MacTheme.Color.danger; mark = "✕"
        case nil: tint = MacTheme.Color.secondaryLabel; mark = "?"
        }
        let label = RowKit.label(mark + " " + PeerReading.verdict(check), font: MacTheme.Ramp.font(.rowMeta), color: tint)
        let capsule = NSView()
        capsule.wantsLayer = true
        capsule.layer?.backgroundColor = tint.withAlphaComponent(0.14).cgColor
        capsule.layer?.cornerRadius = 6
        capsule.translatesAutoresizingMaskIntoConstraints = false
        capsule.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: capsule.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: capsule.trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: capsule.topAnchor, constant: 1),
            label.bottomAnchor.constraint(equalTo: capsule.bottomAnchor, constant: -1),
        ])
        return capsule
    }

    /// The card opened: the lead's calls about the run, the files, the answer and Open chat.
    private func expansion() -> [NSView] {
        var views: [NSView] = steps()
        for call in context?.peerCalls[run.run] ?? [] {
            let words = call.title ?? PeerSeat.tool(call.name) ?? call.name
            let output = call.output.map { " · " + $0.replacingOccurrences(of: "\n", with: " ").prefix(120) } ?? ""
            views.append(quiet("⤷ " + words + output))
        }
        for file in run.files?.files ?? [] {
            views.append(
                RowKit.label(
                    "\(file.path)  +\(file.added) −\(file.removed)", font: MacTheme.Ramp.font(.toolOutput),
                    color: MacTheme.Color.secondaryLabel))
        }
        if run.sessionID != nil {
            let open = NSButton(title: Localized.text("Open chat"), target: self, action: #selector(openChat))
            open.bezelStyle = .push
            open.controlSize = .small
            views.append(open)
        }
        return views
    }
}
