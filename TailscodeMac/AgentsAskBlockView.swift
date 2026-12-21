import AppKit
import CodingAgentKit
import TailscodeCore

/// What an agent asks and the answer in place: the command or the question word for word in a
/// monospaced block that wraps and can be selected, then Deny and Approve, or one button per
/// option. The card in the list and the peek in the inspector both hold one, so the two always
/// agree about what has been pressed.
@MainActor
final class AgentsAskBlockView: NSView {
    var onDecide: ((Bool) -> Void)?
    var onOption: ((String) -> Void)?

    private let column = FillingStack(topDown: false, stretches: true)
    private let commandBox = NSView()
    private let command = NSTextField(wrappingLabelWithString: "")
    private let commandScroll = NSScrollView()
    /// How tall the command may stand before it scrolls inside the card instead of pushing it down.
    static let commandCeiling: CGFloat = 220
    private let deny = NSButton(title: "", target: nil, action: nil)
    private let approve = NSButton(title: "", target: nil, action: nil)
    private let decisions = NSStackView()
    private let options = FillingStack(topDown: false, stretches: true)
    private let status = NSTextField(wrappingLabelWithString: "")
    private var optionButtons: [AgentsOptionButton] = []
    private(set) var ask: AgentAsk?

    var buttons: [NSControl] {
        optionButtons.isEmpty ? [deny, approve] : optionButtons
    }

    var statusText: String { status.isHidden ? "" : status.stringValue }
    var commandText: String { command.stringValue }
    var commandHeight: CGFloat { command.frame.height }
    var commandBoxHeight: CGFloat { commandBox.frame.height }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        command.font = MacTheme.Ramp.font(.code)
        command.textColor = MacTheme.Color.label
        command.isSelectable = true
        command.lineBreakMode = .byWordWrapping
        command.maximumNumberOfLines = 0
        command.translatesAutoresizingMaskIntoConstraints = false
        command.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        commandBox.translatesAutoresizingMaskIntoConstraints = false
        let document = NSView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(command)
        let clip = RowKit.FlippedClip()
        clip.drawsBackground = false
        commandScroll.contentView = clip
        commandScroll.documentView = document
        commandScroll.drawsBackground = false
        commandScroll.hasVerticalScroller = true
        commandScroll.scrollerStyle = .overlay
        commandScroll.autohidesScrollers = true
        commandScroll.translatesAutoresizingMaskIntoConstraints = false
        commandBox.addSubview(commandScroll)
        RowKit.ground(
            behind: commandBox, fill: MacTheme.Color.codeBackground, stroke: nil,
            radius: MacTheme.Radius.control)
        let inset = MacTheme.Spacing.s
        let fits = commandScroll.heightAnchor.constraint(equalTo: document.heightAnchor)
        fits.priority = NSLayoutConstraint.Priority(749)
        command.setContentCompressionResistancePriority(.required, for: .vertical)
        NSLayoutConstraint.activate([
            command.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: inset),
            command.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -inset),
            command.topAnchor.constraint(equalTo: document.topAnchor, constant: inset),
            command.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -inset),
            document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            document.topAnchor.constraint(equalTo: clip.topAnchor),
            commandScroll.leadingAnchor.constraint(equalTo: commandBox.leadingAnchor),
            commandScroll.trailingAnchor.constraint(equalTo: commandBox.trailingAnchor),
            commandScroll.topAnchor.constraint(equalTo: commandBox.topAnchor),
            commandScroll.bottomAnchor.constraint(equalTo: commandBox.bottomAnchor),
            commandScroll.heightAnchor.constraint(lessThanOrEqualToConstant: Self.commandCeiling),
            fits,
        ])

        for (button, action) in [(deny, #selector(denied)), (approve, #selector(approved))] {
            button.bezelStyle = .rounded
            button.controlSize = .large
            button.target = self
            button.action = action
            button.translatesAutoresizingMaskIntoConstraints = false
            button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        approve.bezelColor = MacTheme.Color.accent
        approve.tintProminence = .primary
        decisions.orientation = .horizontal
        decisions.distribution = .fillEqually
        decisions.spacing = MacTheme.Spacing.s
        decisions.translatesAutoresizingMaskIntoConstraints = false
        decisions.addArrangedSubview(deny)
        decisions.addArrangedSubview(approve)

        options.spacing = MacTheme.Spacing.xs
        status.font = MacTheme.Ramp.font(.panelFootnote)
        status.isSelectable = true
        status.translatesAutoresizingMaskIntoConstraints = false
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        column.spacing = MacTheme.Spacing.s
        column.addArrangedSubview(commandBox)
        column.addArrangedSubview(decisions)
        column.addArrangedSubview(options)
        column.addArrangedSubview(status)
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    /// - Parameters:
    ///   - away: the machine stopped answering, so no button may be pressed.
    ///   - note: the line that says why, when it is `away`.
    func configure(ask: AgentAsk, phase: AgentsActions.Phase, away: Bool, note: String?) {
        self.ask = ask
        if command.stringValue != (ask.object ?? "") { command.stringValue = ask.object ?? "" }
        commandBox.isHidden = (ask.object ?? "").isEmpty
        let isApproval = ask.isApproval
        decisions.isHidden = !isApproval
        options.isHidden = isApproval || ask.options.isEmpty
        if !isApproval { syncOptions(ask.options) }
        let busy: Bool
        switch phase {
        case .inFlight, .sent: busy = true
        case .idle, .failed: busy = false
        }
        let live = !busy && !away
        deny.isEnabled = live
        approve.isEnabled = live
        for button in optionButtons { button.isEnabled = live }
        deny.title = title(for: .deny, phase: phase, rest: Localized.text("Deny"))
        approve.title = title(for: .approve, phase: phase, rest: Localized.text("Approve"))
        for button in optionButtons {
            let verb = AgentsActions.Verb.option(button.title)
            button.chosen = phase == .inFlight(verb) || phase == .sent(verb)
        }
        var line: String?
        var tint = MacTheme.Color.secondaryLabel
        switch phase {
        case .failed(let why):
            line = Localized.text("Could not send it: %@", why)
            tint = MacTheme.Color.danger
        case .inFlight(.option):
            line = Localized.text("Sending…")
        case .sent(.option):
            line = Localized.text("Sent")
        default:
            break
        }
        if away, let note { line = note }
        status.stringValue = line ?? ""
        status.textColor = tint
        status.isHidden = line == nil
    }

    private func title(for verb: AgentsActions.Verb, phase: AgentsActions.Phase, rest: String) -> String {
        switch phase {
        case .inFlight(verb):
            return verb == .approve ? Localized.text("Approving…") : Localized.text("Denying…")
        case .sent(verb):
            return verb == .approve ? Localized.text("Approved") : Localized.text("Denied")
        default:
            return rest
        }
    }

    private func syncOptions(_ titles: [String]) {
        guard optionButtons.map(\.title) != titles else { return }
        for button in optionButtons {
            options.removeArrangedSubview(button)
            button.removeFromSuperview()
        }
        optionButtons = titles.map { title in
            let button = AgentsOptionButton(title: title)
            button.target = self
            button.action = #selector(optionPressed(_:))
            options.addArrangedSubview(button)
            return button
        }
    }

    @objc private func denied() { onDecide?(false) }
    @objc private func approved() { onDecide?(true) }

    @objc private func optionPressed(_ sender: AgentsOptionButton) {
        onOption?(sender.title)
    }
}
