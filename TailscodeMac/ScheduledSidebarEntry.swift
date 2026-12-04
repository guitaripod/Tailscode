import AppKit
import CodingAgentKit
import TailscodeCore

/// The sidebar's way to the schedules every machine keeps: the Scheduled tile beside Agents, whose
/// tooltip is the one line Home wears on the phone — what asks next, when and where. It is there
/// only while some machine keeps schedules, and a press opens the Scheduled window.
@MainActor
final class ScheduledSidebarEntry: SidebarPlaceTile {
    private var line = ""
    var onOpen: (() -> Void)?

    /// What the entry says about the next schedule, for a harness.
    var lineText: String { line }

    init() {
        super.init(symbol: "clock", caption: ScheduleWords.title)
        onPress = { [weak self] in self?.onOpen?() }
        render()
        NotificationCenter.default.addObserver(
            forName: MachineDesk.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.render() }
        }
    }

    /// Shown while any machine keeps schedules; the line is Home's, or nothing to say yet.
    func render() {
        let desk = MachineDesk.shared
        isHidden = !desk.anyKeepsSchedules && desk.board.isEmpty
        line = desk.board.homeLine() ?? ScheduleWords.empty
        toolTip = line
        setAccessibilityLabel(ScheduleWords.title + ", " + line)
    }
}

/// The one thing the sidebar says about a machine without being asked (`MachineNews`), under its
/// entries: a machine it can move to one server, a machine it just moved, or agents a machine has
/// that nobody was told about. A title, a sentence, the line to run where the person has to run
/// one, and at most two answers; an answer is remembered, so nothing is said twice.
@MainActor
final class MachineNewsView: NSView {
    private let headline = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let command = NSTextField(labelWithString: "")
    private let copy = NSButton()
    private let primary = NSButton()
    private let secondary = NSButton()
    private let spinner = NSProgressIndicator()
    private let commandRow = NSStackView()
    private let buttons = NSStackView()
    private var showing: MachineNews?
    var isDrawnByTheWelcome: (() -> Bool)?
    var onAdded: ((String) -> Void)?
    var onCopied: (() -> Void)?

    var headlineText: String { isHidden ? "" : headline.stringValue }
    var detailText: String { isHidden ? "" : detail.stringValue }
    var commandText: String { isHidden || commandRow.isHidden ? "" : command.stringValue }
    var answers: [String] { isHidden ? [] : [primary, secondary].filter { !$0.isHidden }.map(\.title) }
    var isBusy: Bool { !isHidden && !spinner.isHidden }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = MacTheme.Radius.control
        headline.font = MacTheme.Ramp.font(.rowTitleStrong)
        headline.textColor = MacTheme.Color.label
        headline.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detail.font = MacTheme.Ramp.font(.rowMeta)
        detail.textColor = MacTheme.Color.secondaryLabel
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        command.font = MacTheme.Font.mono(11)
        command.textColor = MacTheme.Color.label
        command.isSelectable = true
        command.lineBreakMode = .byTruncatingMiddle
        command.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        copy.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
        copy.isBordered = false
        copy.toolTip = Localized.text("Copy command")
        copy.setAccessibilityLabel(Localized.text("Copy command"))
        copy.target = self
        copy.action = #selector(copyTapped)
        copy.setContentHuggingPriority(.required, for: .horizontal)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        for (button, action) in [(primary, #selector(primaryTapped)), (secondary, #selector(secondaryTapped))] {
            button.bezelStyle = .push
            button.controlSize = .small
            button.target = self
            button.action = action
        }
        primary.keyEquivalent = ""
        commandRow.orientation = .horizontal
        commandRow.spacing = MacTheme.Spacing.xs
        commandRow.addArrangedSubview(command)
        commandRow.addArrangedSubview(copy)
        buttons.orientation = .horizontal
        buttons.spacing = MacTheme.Spacing.xs
        buttons.detachesHiddenViews = true
        buttons.addArrangedSubview(primary)
        buttons.addArrangedSubview(secondary)
        buttons.addArrangedSubview(spinner)
        buttons.setHuggingPriority(.required, for: .horizontal)
        let column = NSStackView(views: [headline, detail, commandRow, buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 3
        column.detachesHiddenViews = true
        column.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.s, left: MacTheme.Spacing.m, bottom: MacTheme.Spacing.s, right: MacTheme.Spacing.m)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        for line in [headline, detail, commandRow] as [NSView] {
            line.widthAnchor.constraint(
                lessThanOrEqualTo: column.widthAnchor, constant: -2 * MacTheme.Spacing.m
            ).isActive = true
        }
        isHidden = true
        paint()
        NotificationCenter.default.addObserver(
            forName: MachineDesk.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.render() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    private func paint() {
        layer?.backgroundColor = MacTheme.Color.accent.withAlphaComponent(0.10).cgColor
    }

    /// An offer that cannot be put off is drawn by the empty window's welcome when there is one,
    /// and is not said a second time beside it.
    func render() {
        let news = MachineDesk.shared.newsCard
        show(news.flatMap { $0.staysUntilAnswered && isDrawnByTheWelcome?() == true ? nil : $0 })
    }

    func show(_ news: MachineNews?) {
        showing = news
        guard let news else {
            spinner.stopAnimation(nil)
            isHidden = true
            return
        }
        headline.stringValue = news.title
        detail.stringValue = news.detail
        detail.maximumNumberOfLines = news.isBusy ? 2 : 0
        detail.lineBreakMode = news.isBusy ? .byTruncatingMiddle : .byWordWrapping
        command.stringValue = news.command ?? ""
        command.toolTip = news.command
        commandRow.isHidden = news.command == nil
        primary.title = news.primary ?? ""
        primary.isHidden = news.primary == nil
        secondary.title = news.secondary ?? ""
        secondary.isHidden = news.secondary == nil
        spinner.isHidden = !news.isBusy
        if news.isBusy { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        buttons.isHidden = news.primary == nil && news.secondary == nil && !news.isBusy
        isHidden = false
    }

    @objc private func copyTapped() {
        guard let line = showing?.command else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(line, forType: .string)
        onCopied?()
    }

    @objc private func primaryTapped() {
        guard let showing else { return }
        if BridgeMoveDesk.shared.primary(showing) { return }
        guard case .agents(let profileID, let agents) = showing.subject else { return }
        AgentNewsStore.markSeen(agents, profileID: profileID)
        isHidden = true
        let ids = agents.map(\.id)
        onAdded?(profileID)
        Task {
            guard let hosting = MachineDesk.shared.hosting(for: profileID) else { return }
            for id in ids { _ = try? await hosting.addAgent(id) }
            await MachineDesk.shared.refreshAgents(profileID: profileID)
        }
    }

    @objc private func secondaryTapped() {
        guard let showing else { return }
        if BridgeMoveDesk.shared.secondary(showing) { return }
        guard case .agents(let profileID, let agents) = showing.subject else { return }
        AgentNewsStore.markSeen(agents, profileID: profileID)
        render()
    }
}
