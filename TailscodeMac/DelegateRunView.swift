import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

/// One run read on the right, drawn from its `DelegateRunReading`: the headline and its facts, the
/// one thing that matters now with exactly one primary action beside the rest, the patch's files, the
/// ladder, what the packet said, and one timeline. Each part is rebuilt only when its own slice of the reading changed, so
/// a run streaming its story in grows its timeline without redrawing the screen above it.
@MainActor
final class DelegateRunView: NSView {
    var onAction: ((DelegateRunAction.Kind, String) -> Void)?
    var onFile: ((String, String) -> Void)?
    private let column = NSStackView()
    private let headerSlot = NSStackView()
    private let leadSlot = NSStackView()
    private let ladder = DelegateRailView()
    private let ladderSlot = NSStackView()
    private let packetSlot = NSStackView()
    private let facts = NSTextField(wrappingLabelWithString: "")
    private var clock: Timer?
    private var live: DelegateRunReading?
    private var packetIsOpen = false
    private let actionsSlot = NSStackView()
    private let filesSlot = NSStackView()
    private let timelineSlot = NSStackView()
    private let nothing = NSTextField(wrappingLabelWithString: "")
    private var scroll: NSScrollView!
    private var drawn: Drawn?
    private var replayTiers: [String] = []

    private struct Drawn: Equatable {
        var scale: CGFloat
        var runID: String
        var header: [String?]
        var tone: ActivityTone
        var lead: DelegateRunReading.Lead?
        var rail: [DelegateRailRung]
        var primary: DelegateRunAction?
        var secondary: [DelegateRunAction]
        var replay: [String]
        var filesTitle: String?
        var files: [DelegateFileRow]
        var packet: [DelegatePacketFact]
        var timeline: [DelegateStoryLine]
    }

    init() {
        super.init(frame: .zero)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = MacTheme.Spacing.l
        column.edgeInsets = NSEdgeInsets(top: MacTheme.Spacing.l, left: MacTheme.Spacing.xl, bottom: MacTheme.Spacing.xl, right: MacTheme.Spacing.xl)
        for slot in [headerSlot, leadSlot, actionsSlot, filesSlot, ladderSlot, packetSlot, timelineSlot] {
            slot.orientation = .vertical
            slot.alignment = .leading
            slot.spacing = 2
            slot.isHidden = true
        }
        actionsSlot.orientation = .horizontal
        actionsSlot.alignment = .centerY
        actionsSlot.spacing = MacTheme.Spacing.s
        headerSlot.spacing = MacTheme.Spacing.xs
        timelineSlot.spacing = 3
        ladderSlot.spacing = MacTheme.Spacing.s
        packetSlot.spacing = MacTheme.Spacing.s
        facts.font = MacTheme.Ramp.font(.rowMeta)
        facts.textColor = MacTheme.Color.secondaryLabel
        facts.isSelectable = false
        for view in [headerSlot, leadSlot, actionsSlot, filesSlot, ladderSlot, packetSlot, timelineSlot] {
            column.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -2 * MacTheme.Spacing.xl).isActive = true
        }
        scroll = MacDialogs.scrollColumn(holding: column)
        addSubview(scroll)
        nothing.font = MacTheme.Ramp.font(.panelLabel)
        nothing.textColor = MacTheme.Color.secondaryLabel
        nothing.alignment = .center
        nothing.translatesAutoresizingMaskIntoConstraints = false
        addSubview(nothing)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            nothing.centerXAnchor.constraint(equalTo: centerXAnchor),
            nothing.centerYAnchor.constraint(equalTo: centerYAnchor),
            nothing.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Drops what was drawn, so the next reading rebuilds every part in the new theme or scale.
    func forget() {
        drawn = nil
        ladder.forget()
        facts.font = MacTheme.Ramp.font(.rowMeta)
        facts.textColor = MacTheme.Color.secondaryLabel
    }

    func showNothing(_ text: String) {
        scroll.isHidden = true
        nothing.isHidden = false
        nothing.stringValue = text
        drawn = nil
        live = nil
        runClock()
    }

    func show(_ reading: DelegateRunReading, board: DelegateBoard) {
        scroll.isHidden = false
        nothing.isHidden = true
        let names = board.rail.reduce(into: [String: String]()) { $0[$1.tier] = $1.title }
        let next = Drawn(
            scale: MacTheme.UIScale.factor, runID: reading.runID,
            header: [reading.headline, reading.badge, reading.teaching], tone: reading.tone,
            lead: reading.lead, rail: reading.rail, primary: reading.primary,
            secondary: reading.secondary, replay: reading.replayTiers.map { names[$0] ?? $0 },
            filesTitle: reading.filesTitle, files: reading.files, packet: reading.packet, timeline: reading.timeline)
        let last = drawn?.scale == next.scale && drawn?.runID == next.runID ? drawn : nil
        drawn = next
        replayTiers = reading.replayTiers
        if last == nil { packetIsOpen = false }
        live = reading.isLive ? reading : nil
        facts.stringValue = reading.facts(now: Date())
        facts.isHidden = facts.stringValue.isEmpty
        runClock()
        func changed<Part: Equatable>(_ part: KeyPath<Drawn, Part>) -> Bool {
            guard let last else { return true }
            return last[keyPath: part] != next[keyPath: part]
        }
        if changed(\.header) || changed(\.tone) { drawHeader(reading) }
        if changed(\.lead) { drawLead(reading.lead) }
        if changed(\.rail) { drawLadder(reading.rail) }
        if changed(\.primary) || changed(\.secondary) || changed(\.replay) {
            drawActions(reading, replayTitles: next.replay)
        }
        if changed(\.filesTitle) || changed(\.files) { drawFiles(reading) }
        if changed(\.packet) { drawPacket(reading.packet) }
        if changed(\.timeline) { drawTimeline(reading.timeline) }
        if last == nil { scroll.contentView.scroll(to: .zero) }
    }

    private func refill(_ slot: NSStackView, with views: [NSView], fill: Bool = true) {
        slot.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for view in views {
            slot.addArrangedSubview(view)
            if fill { view.widthAnchor.constraint(equalTo: slot.widthAnchor).isActive = true }
        }
        slot.isHidden = views.isEmpty
    }

    private func drawHeader(_ reading: DelegateRunReading) {
        let headline = NSTextField(wrappingLabelWithString: reading.headline)
        headline.font = MacTheme.Ramp.font(.paneHeadline)
        headline.textColor = MacTheme.Color.label
        headline.isSelectable = false
        headline.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var top: [NSView] = [headline]
        if let badge = reading.badge { top.append(DelegatePill(badge, tone: reading.tone)) }
        let titleRow = NSStackView(views: top)
        titleRow.orientation = .horizontal
        titleRow.distribution = .fill
        titleRow.alignment = .top
        titleRow.spacing = MacTheme.Spacing.m
        var views: [NSView] = [titleRow]
        views.append(facts)
        if let teaching = reading.teaching {
            views.append(RowKit.wrapping(teaching, font: MacTheme.Ramp.font(.rowTitle), color: MacTheme.Color.mark))
        }
        refill(headerSlot, with: views)
    }

    /// A run that is out carries the time it has taken so far, counted only while its window is up.
    private func runClock() {
        guard live != nil, window != nil else {
            clock?.invalidate()
            clock = nil
            return
        }
        guard clock == nil else { return }
        let ticking = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let live = self.live, self.window?.isVisible == true else { return }
                self.facts.stringValue = live.facts(now: Date())
            }
        }
        ticking.tolerance = 0.2
        RunLoop.main.add(ticking, forMode: .common)
        clock = ticking
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        runClock()
    }

    private func drawLadder(_ rail: [DelegateRailRung]) {
        ladder.show(rail)
        guard ladderSlot.arrangedSubviews.isEmpty || rail.isEmpty else { return }
        refill(ladderSlot, with: rail.isEmpty ? [] : [
            MacDialogs.sectionHeader(DelegateComposerWords.ladderLabel.uppercased()), ladder,
        ])
    }

    /// What was asked, folded to its title: the run is judged against it, and most looks at a run do
    /// not need it.
    private func drawPacket(_ packet: [DelegatePacketFact]) {
        guard !packet.isEmpty else {
            refill(packetSlot, with: [])
            return
        }
        let toggle = NSButton(title: "", target: self, action: #selector(packetToggled))
        toggle.bezelStyle = .disclosure
        toggle.setButtonType(.pushOnPushOff)
        toggle.state = packetIsOpen ? .on : .off
        toggle.setAccessibilityLabel(DelegateRunReading.packetTitle)
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        let title = MacDialogs.sectionHeader(DelegateRunReading.packetTitle.uppercased())
        title.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(packetToggled)))
        let head = NSStackView(views: [toggle, title])
        head.orientation = .horizontal
        head.alignment = .centerY
        head.spacing = MacTheme.Spacing.xs
        var views: [NSView] = [head]
        for fact in packetIsOpen ? packet : [] {
            let name = RowKit.label(fact.title, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
            let text = RowKit.wrapping(
                fact.text, font: MacTheme.Ramp.font(fact.isCode ? .code : .cardBody), color: MacTheme.Color.label)
            text.isSelectable = true
            let pair = NSStackView(views: [name, text])
            pair.orientation = .vertical
            pair.alignment = .leading
            pair.spacing = 2
            text.widthAnchor.constraint(equalTo: pair.widthAnchor).isActive = true
            views.append(pair)
        }
        refill(packetSlot, with: views)
    }

    @objc private func packetToggled() {
        packetIsOpen.toggle()
        drawPacket(drawn?.packet ?? [])
    }

    private func drawLead(_ lead: DelegateRunReading.Lead?) {
        refill(leadSlot, with: lead.map { [DelegateLeadCard($0)] } ?? [])
    }

    private func drawActions(_ reading: DelegateRunReading, replayTitles: [String]) {
        var views: [NSView] = []
        let runID = reading.runID
        if let primary = reading.primary { views.append(button(primary, runID: runID)) }
        for action in reading.secondary { views.append(button(action, runID: runID)) }
        if !replayTitles.isEmpty {
            let popup = NSPopUpButton(frame: .zero, pullsDown: true)
            popup.addItem(withTitle: DelegateRunReading.replayMenuTitle)
            popup.addItems(withTitles: replayTitles)
            popup.target = self
            popup.action = #selector(replayPicked(_:))
            popup.setContentHuggingPriority(.required, for: .horizontal)
            views.append(popup)
        }
        refill(actionsSlot, with: views, fill: false)
        if !views.isEmpty {
            let spacer = NSView()
            spacer.setContentHuggingPriority(.init(1), for: .horizontal)
            actionsSlot.addArrangedSubview(spacer)
        }
    }

    private func button(_ action: DelegateRunAction, runID: String) -> NSButton {
        let kind = action.kind
        let button = RowKit.ActionButton(title: action.title) { [weak self] in self?.onAction?(kind, runID) }
        switch action.role {
        case .primary:
            button.bezelColor = MacTheme.Color.accent
        case .normal:
            break
        case .destructive:
            button.hasDestructiveAction = true
            button.contentTintColor = MacTheme.Color.danger
        }
        button.toolTip = action.detail
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    @objc private func replayPicked(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem - 1
        guard let runID = drawn?.runID, let tier = replayTiers.element(at: index) else { return }
        onAction?(.replay(tier: tier), runID)
    }

    private func drawFiles(_ reading: DelegateRunReading) {
        guard let title = reading.filesTitle, !reading.files.isEmpty else {
            refill(filesSlot, with: [])
            return
        }
        let runID = reading.runID
        var views: [NSView] = [MacDialogs.sectionHeader(title.uppercased())]
        for file in reading.files {
            let row = DelegateFileRowView(file)
            let path = file.path
            row.onClick = { [weak self] in self?.onFile?(path, runID) }
            views.append(row)
        }
        refill(filesSlot, with: views)
    }

    private func drawTimeline(_ lines: [DelegateStoryLine]) {
        var views: [NSView] = [MacDialogs.sectionHeader(DelegateRunReading.timelineTitle.uppercased())]
        if lines.isEmpty {
            views.append(RowKit.wrapping(Localized.text("Nothing yet."), font: MacTheme.Ramp.font(.rowNote), color: MacTheme.Color.tertiaryLabel))
        }
        for line in lines {
            let label = RowKit.wrapping(
                line.text, font: MacTheme.Ramp.font(line.isProgress ? .rowMeta : .rowDetail),
                color: line.isProgress || line.tone == .quiet ? MacTheme.Color.secondaryLabel : line.tone.color)
            views.append(line.isProgress ? Self.indented(label, rule: false) : label)
            if let detail = line.detail, !detail.isEmpty {
                let tail = RowKit.wrapping(detail, font: MacTheme.Ramp.font(.code), color: MacTheme.Color.secondaryLabel)
                views.append(Self.indented(tail, rule: true))
            }
        }
        refill(timelineSlot, with: views)
    }

    /// A line set in under the one it belongs to — a worker's progress, or a failed attempt's own
    /// output behind a faint rule.
    private static func indented(_ view: NSView, rule: Bool) -> NSView {
        let box = NSView()
        box.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(view)
        var constraints = [
            view.topAnchor.constraint(equalTo: box.topAnchor, constant: rule ? 2 : 0),
            view.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: rule ? -4 : 0),
            view.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: MacTheme.Spacing.l + (rule ? MacTheme.Spacing.s : 0)),
            view.trailingAnchor.constraint(equalTo: box.trailingAnchor),
        ]
        if rule {
            let bar = RowKit.Ground(frame: .zero)
            bar.fill = MacTheme.Color.separator
            box.addSubview(bar)
            constraints += [
                bar.topAnchor.constraint(equalTo: view.topAnchor),
                bar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                bar.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: MacTheme.Spacing.l),
                bar.widthAnchor.constraint(equalToConstant: 2),
            ]
        }
        NSLayoutConstraint.activate(constraints)
        return box
    }
}
