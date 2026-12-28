import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore
import os

/// A probe against a machine that is down must fail in seconds, not sit on the URL loader's
/// two-minute connectivity grace: the racing deadline turns "still probing…" into a named
/// diagnosis while the person is still looking at the form.
enum ServerProbe {
    static func health(
        of backend: any CodingAgentBackend, within seconds: Int = 10
    ) async throws -> ServerHealth {
        try await withThrowingTaskGroup(of: ServerHealth.self) { group in
            group.addTask { try await backend.health() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw AgentError.connection("the server did not answer within \(seconds)s")
            }
            guard let first = try await group.next() else {
                throw AgentError.connection("no probe outcome")
            }
            group.cancelAll()
            return first
        }
    }
}

/// The servers this Mac knows, editable in place. Adding one probes it before saving — a typo
/// fails here, named, rather than becoming a row that never loads — and the failure names its
/// cause: the address didn't parse, the port didn't answer, the password was refused.
///
/// A machine is added from the first-run checklist (Add a machine…), which is the one place the link
/// way, the install command and the tailnet scan live. The typed address below it stays for the
/// person who knows it, and a probe that fails says why in Core's `ConnectDiagnosis` with the one
/// tap that fixes it, the same card and the same taps as the checklist.
///
/// Every address here is a tailnet address, so this Mac's own tailnet stands above the form as one
/// of five readings — up, signed out, not running, not installed, or unable to see — each with the
/// one press that changes it, re-taken while the window is open.
///
/// Keeping each server current is also this window's job: every tailscode-server row carries a
/// Software line that reads `/update`, offers the update with the commits it would bring, and
/// follows it through the server's own restart. A bridge too old to have the route says so and
/// hands over the one-line install command instead. Each claude profile also answers for its
/// account: signed in as whom, or signed out with the one button that fixes it.
///
/// It is the Servers page of Settings: `view` is what the page shows, and the work that only makes
/// sense while somebody is looking (the tailnet reading, the capability checks) starts when the
/// page lands in a window and stops when it leaves.
@MainActor
final class ServersWindow: NSObject {
    private static let log = Logger(subsystem: "com.guitaripod.tailscode", category: "persistence")
    private let onChanged: @MainActor () -> Void
    /// What to open when somebody reaches past the free copy's one server, handed what to carry on
    /// with once Pro is open.
    var onNeedsPro: (@MainActor (_ onAccess: (@MainActor () -> Void)?) -> Void)?
    /// What to open when somebody reaches past one server's own card to the whole picture.
    var onOpenUpdateCenter: (@MainActor () -> Void)?
    /// A machine's agent pressed in its Agents section: the hub opens the agent's card.
    var onOpenAgent: (@MainActor (ConnectionProfile, String) -> Void)?
    /// More agents… pressed: the hub opens the registry for that machine.
    var onOpenRegistry: (@MainActor (ConnectionProfile) -> Void)?
    /// A machine's Scheduled line pressed: the hub opens Scheduled.
    var onOpenScheduled: (@MainActor (String) -> Void)?
    var onToast: (@MainActor (String) -> Void)?
    /// How many conversations the sidebar's listing says are working on one server right now —
    /// what a restart of that server would stop, and so what the confirmation owes the reader.
    var workingTurns: (@MainActor (String) -> Int)?
    private let listColumn = FillingStack()
    /// Every tailscode-server row's embedded software card, by profile id — rewritten in place from
    /// the ledger rather than rebuilt, so a job landing a reading every couple of seconds does not
    /// throw away whatever section a person had open.
    private var softwareCards: [String: UpdateCardView] = [:]
    /// Every row's Capabilities section, kept so the desk is asked about them only while this window
    /// is on screen and let go of when it closes.
    private var capabilityViews: [SetupCapabilitiesView] = []
    /// Each machine's fold, by profile id, held while its row is on the page.
    private var folds: [String: MacSettingsFold.Disclosure] = [:]
    /// Every row's symbol stands in the same width, so the names under one another start together.
    private static let symbolWidth: CGFloat = 20
    private let listHeader = MacDialogs.sectionHeader(Localized.text("Servers"))
    private let tailnetHeader = MacDialogs.sectionHeader(Localized.text("This Mac"))
    private let tailnetCaption = NSTextField(labelWithString: Localized.text("Tailscale"))
    private let tailnetPill = MacDialogs.detailLabel("")
    private let tailnetRemedy = TailnetRemedyView()
    private let localChatsRow = LocalChatsRow()
    private var tailnet: TailscaleReading?
    private var watchingTailnet = false
    private var contentColumn: NSStackView?
    private var tailnetRow: NSStackView?
    private let addHeader = MacDialogs.sectionHeader(Localized.text("Add a server"))
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let diagnosisSlot = FillingStack(topDown: true)
    private let passwordHint = NSTextField(wrappingLabelWithString: ServerPasswordRule.summary)
    private let addressField = NSTextField()
    private let probeButton = NSButton()
    private var isProbing = false
    private let nameField = NSTextField()
    private let passwordField = NSSecureTextField()

    /// The page itself, made once and moved into each Settings window that shows it.
    private(set) lazy var view: NSView = {
        let host = ServersPageHost()
        let content = makeContent()
        content.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            content.topAnchor.constraint(equalTo: host.topAnchor),
            content.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        host.onWindow = { [weak self] window in
            if window == nil { self?.windowClosed() } else { self?.present() }
        }
        return host
    }()

    /// The Settings window the page is in, for the sheets and alerts a row opens over it.
    var window: NSWindow? { view.window }

    init(onChanged: @escaping @MainActor () -> Void) {
        self.onChanged = onChanged
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(repaint), name: MacTheme.Chrome.didRepaint, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(updatesChanged), name: MacUpdateWatch.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(serversChanged), name: ServerDirectory.didChange, object: nil)
    }

    @objc private func serversChanged() {
        renderList()
        localChatsRow.refresh()
    }

    private func windowClosed() {
        capabilityViews.forEach { $0.stop() }
    }

    /// An answer landed for some machine — possibly one of these, possibly from a sweep started
    /// elsewhere, and during an install every couple of seconds. Every open card rewrites itself in
    /// place rather than the row being rebuilt around it.
    @objc private func updatesChanged() {
        for (id, card) in softwareCards {
            guard let profile = ServerDirectory.shared.profiles.first(where: { $0.id == id }) else {
                continue
            }
            applySoftware(profile, into: card)
        }
    }

    /// Nothing outside the main window is reached by its restyle pass, and every colour and size
    /// here was resolved once at construction — so without this the servers list would sit beside
    /// the window that opened it wearing the palette and the type scale of a minute ago.
    @objc private func repaint() {
        applyTheme()
        renderList()
        if let tailnet { showTailnet(tailnet) }
    }

    private func applyTheme() {
        addressField.font = MacTheme.Ramp.font(.code)
        for header in [listHeader, tailnetHeader, addHeader] {
            header.font = MacTheme.Ramp.font(.sectionLabel)
            header.textColor = MacTheme.Color.secondaryLabel
        }
        tailnetCaption.font = MacTheme.Ramp.font(.panelLabel)
        tailnetCaption.textColor = MacTheme.Color.label
        tailnetPill.font = MacTheme.Ramp.font(.panelFootnote)
        statusLabel.font = MacTheme.Ramp.font(.panelFootnote)
        statusLabel.textColor = MacTheme.Color.secondaryLabel
        passwordHint.font = MacTheme.Ramp.font(.panelFootnote)
        passwordHint.textColor = MacTheme.Color.secondaryLabel
        localChatsRow.applyTheme()
    }

    /// What the page does each time it comes on screen: redraw the list and start asking.
    private func present() {
        renderList()
        localChatsRow.refresh()
        capabilityViews.forEach { $0.start() }
        pollTailnet()
        Task { await MachineDesk.shared.refresh() }
        Task {
            for profile in ServerDirectory.shared.servers where profile.backend == .claudeCode {
                await MacUpdateWatch.shared.check(.server(profileID: profile.id))
            }
        }
    }

    /// Every address in this window is a tailnet address, so this Mac's own tailnet is the first
    /// thing that has to be true — and it is one of five states rather than an address or nothing.
    /// The reading is re-taken while the window is on screen, so somebody who signs Tailscale in
    /// from here watches the line change without pressing anything.
    private func pollTailnet() {
        guard !watchingTailnet else { return }
        watchingTailnet = true
        Task { [weak self] in
            while let owner = self, owner.window?.isVisible == true {
                let status = await Task.detached(priority: .utility) { TailnetStatusMac.read() }
                    .value
                guard let owner = self, owner.window?.isVisible == true else { break }
                owner.showTailnet(status.reading)
                try? await Task.sleep(for: .seconds(5))
            }
            self?.watchingTailnet = false
        }
    }

    private func showTailnet(_ reading: TailscaleReading) {
        tailnet = reading
        tailnetPill.stringValue = reading.title
        tailnetPill.textColor = reading.tone.color
        tailnetRemedy.write(reading)
        guard let tailnetRow else { return }
        contentColumn?.setCustomSpacing(
            tailnetRemedy.isHidden ? MacTheme.Spacing.xl : MacTheme.Spacing.xs, after: tailnetRow)
    }

    nonisolated(unsafe) private static var columnKey: UInt8 = 0

    private func makeContent() -> NSView {
        listColumn.spacing = MacTheme.Spacing.m

        addressField.placeholderString = Localized.text(
            "Tailnet address — 100.x.y.z, name.tailnet.ts.net, host:port")
        nameField.placeholderString = Localized.text("Label (optional)")
        passwordField.placeholderString = Localized.text("Password")

        applyTheme()

        let probe = probeButton
        probe.title = Localized.text("Probe and save")
        probe.bezelStyle = .rounded
        probe.setButtonType(.momentaryPushIn)
        probe.target = self
        probe.action = #selector(probeAndSave)
        probe.keyEquivalent = "\r"
        let actions = NSStackView(views: [Self.spacer(), probe])
        actions.orientation = .horizontal
        actions.spacing = MacTheme.Spacing.s

        let tailnetRow = NSStackView(views: [tailnetCaption, Self.spacer(), tailnetPill])
        self.tailnetRow = tailnetRow
        tailnetRow.orientation = .horizontal
        tailnetRow.spacing = MacTheme.Spacing.s
        tailnetRemedy.isHidden = true

        let addMachine = RowKit.ActionButton(title: ConnectLinkReading.addMachine + "…") {
            FirstRunWindow.present(way: nil)
        }
        addMachine.setAccessibilityHelp(ConnectLinkReading.addMachineDetail)
        let addMachineRow = FirstRunBlocks.buttonRow([addMachine])
        let addMachineDetail = MacDialogs.detailLabel(ConnectLinkReading.addMachineDetail, wraps: true)
        diagnosisSlot.isHidden = true
        statusLabel.isHidden = true

        let column = FillingStack(views: [
            listHeader, listColumn, tailnetHeader, tailnetRow, tailnetRemedy, localChatsRow, addHeader,
            addMachineRow, addMachineDetail, addressField, nameField, passwordField, passwordHint,
            statusLabel, diagnosisSlot, actions,
        ])
        column.spacing = MacTheme.Spacing.m
        column.setCustomSpacing(MacTheme.Spacing.xs, after: addMachineRow)
        column.setCustomSpacing(MacTheme.Spacing.xl, after: addMachineDetail)
        column.setCustomSpacing(MacTheme.Spacing.xs, after: passwordField)
        column.setCustomSpacing(MacTheme.Spacing.xl, after: listColumn)
        column.setCustomSpacing(MacTheme.Spacing.xs, after: tailnetRow)
        column.setCustomSpacing(MacTheme.Spacing.l, after: tailnetRemedy)
        column.setCustomSpacing(MacTheme.Spacing.xl, after: localChatsRow)
        for field in [addressField, nameField, passwordField] { field.identifier = SettingsColumnsView.stretchID }
        for boundary in [tailnetHeader, addHeader] {
            guard let at = column.arrangedSubviews.firstIndex(of: boundary) else { continue }
            column.insertArrangedSubview(NSView(), at: at)
        }
        let sections = SettingsColumnsView.sections(of: column, folding: "servers")
        contentColumn = sections.first { $0.arrangedSubviews.contains(tailnetRow) }
        let flow = SettingsColumnsView(sections: sections)
        objc_setAssociatedObject(flow, &Self.columnKey, column, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return MacDialogs.scrollColumn(holding: flow)
    }

    private func renderList() {
        capabilityViews.forEach { $0.stop() }
        capabilityViews = []
        listColumn.arrangedSubviews.forEach { $0.removeFromSuperview() }
        softwareCards = [:]
        folds = [:]
        let profiles = ServerDirectory.shared.savedProfiles
        guard !profiles.isEmpty else {
            listColumn.addArrangedSubview(
                MacDialogs.detailLabel(Localized.text("No servers yet.")))
            return
        }
        for profile in profiles {
            listColumn.addArrangedSubview(row(for: profile))
        }
        if window?.isVisible == true { capabilityViews.forEach { $0.start() } }
    }

    private func row(for profile: ConnectionProfile) -> NSView {
        if profile.isFormer { return makeFormerRow(profile) }
        return ServerDirectory.shared.isResting(profile.id) ? makeRestingRow(profile) : makeRow(profile)
    }

    /// A saved entry that still names a former server (`opencode serve`, omp-bridge): not
    /// connected, with the move to one server one press away, or removed.
    private func makeFormerRow(_ profile: ConnectionProfile) -> NSView {
        let icon = NSImageView()
        icon.image = NSImage(
            systemSymbolName: MacTheme.brandSymbol(profile.backend),
            accessibilityDescription: ServerLabel.server(profile.backend))?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        icon.contentTintColor = .secondaryLabelColor
        icon.widthAnchor.constraint(equalToConstant: Self.symbolWidth).isActive = true
        let title = NSTextField(labelWithString: profile.name)
        title.font = MacTheme.Ramp.font(.cardTitle)
        title.textColor = .secondaryLabelColor
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let offer = BridgeMoveDesk.shared.board.offer(for: profile.id)
        let detail = MacDialogs.detailLabel(BridgeMoveReading.savedLine(offer), wraps: true)

        let lines = FillingStack(views: [title, detail])
        lines.setContentHuggingPriority(.init(1), for: .horizontal)
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = 2
        if let offer, !offer.movesByItself {
            lines.addArrangedSubview(
                makeInlineButton(BridgeMoveReading.title(offer)) {
                    BridgeMoveDesk.shared.reoffer(profile.id)
                    (NSApp.delegate as? AppDelegate)?.main?.window?.makeKeyAndOrderFront(nil)
                })
        }

        let remove = NSButton(title: Localized.text("Remove"), target: self, action: #selector(removeTapped))
        remove.bezelStyle = .inline
        remove.identifier = NSUserInterfaceItemIdentifier(profile.id)
        remove.setContentHuggingPriority(.required, for: .horizontal)

        let row = NSStackView(views: [icon, lines, remove])
        row.orientation = .horizontal
        row.distribution = .fill
        row.alignment = .firstBaseline
        row.spacing = MacTheme.Spacing.s
        return row
    }

    /// A tailscode-server row's embedded software card is floored to a real width below: every label
    /// inside it, and every label beside it in the same column, shares one required width once the
    /// column fills to its widest member, and a card built entirely from wrapping content has no
    /// opinion of its own to offer that fill — left unfloored, the whole row settles on whatever the
    /// card's tightest internal line can still lay out.
    private func makeRow(_ profile: ConnectionProfile) -> NSView {
        let icon = NSImageView()
        icon.image = NSImage(
            systemSymbolName: MacTheme.brandSymbol(profile.backend),
            accessibilityDescription: ServerLabel.server(profile.backend))?
            .withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        icon.contentTintColor = MacTheme.Color.brand(profile.backend)
        icon.widthAnchor.constraint(equalToConstant: Self.symbolWidth).isActive = true
        let title = NSTextField(labelWithString: profile.name)
        title.font = MacTheme.Ramp.font(.cardTitle)
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let detail = MacDialogs.detailLabel(
            "\(ServerLabel.server(profile.backend)) · \(ServerLabel.address(profile))")

        let lines = FillingStack(views: [title, detail])
        lines.setContentHuggingPriority(.init(1), for: .horizontal)
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = 2
        let body = FillingStack(views: [])
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = MacTheme.Spacing.m

        let capabilities = SetupCapabilitiesView(profileURL: profile.baseURL, profileID: profile.id)
        capabilities.openChecklist = { [weak self] target in
            if target.capability == SetupCapability.media {
                MediaSetupGate.present(endpoint: target.forgeEndpoint, focus: nil, on: self?.window)
                return
            }
            MacSetupGate.present(
                target, on: self?.window,
                reportLines: { MacVoiceCallGate.shared.reportLines(for: VoiceSetupSource.endpoint(of: target)) })
        }
        capabilityViews.append(capabilities)
        body.addArrangedSubview(capabilities)

        let machine = MachineAgentsSection(profile: profile)
        machine.onOpenAgent = { [weak self] profile, id in self?.onOpenAgent?(profile, id) }
        machine.onOpenRegistry = { [weak self] profile in self?.onOpenRegistry?(profile) }
        machine.onOpenScheduled = { [weak self] id in self?.onOpenScheduled?(id) }
        machine.onToast = { [weak self] text in self?.onToast?(text) }
        body.addArrangedSubview(machine)

        do {
            let card = UpdateCardView(style: .embedded)
            card.widthAnchor.constraint(greaterThanOrEqualToConstant: 320).isActive = true
            card.onAction = { [weak self] action in
                guard let self, let reading = self.softwareReading(profile) else { return }
                UpdatePress.perform(action, for: reading, from: self.window) { [weak self] text in
                    self?.setStatus(text)
                }
            }
            card.onAutomation = { [weak self, weak card] enabled in
                guard let self, let card, let reading = self.softwareReading(profile) else { return }
                UpdatePress.setAutomation(enabled, for: reading, card: card)
            }
            softwareCards[profile.id] = card
            body.addArrangedSubview(card)
            applySoftware(profile, into: card)

            let allUpdates = makeInlineButton(Localized.text("All software updates")) { [weak self] in
                self?.onOpenUpdateCenter?()
            }
            allUpdates.setContentHuggingPriority(.required, for: .horizontal)
            body.addArrangedSubview(NSStackView(views: [allUpdates, Self.spacer()]))

            let account = NSStackView()
            account.orientation = .vertical
            account.alignment = .leading
            account.spacing = 3
            body.addArrangedSubview(account)
            checkAccount(profile, into: account)

            let access = MacDialogs.detailLabel("")
            access.isHidden = true
            body.addArrangedSubview(access)
            checkAccess(profile, into: access)

            if let permissionsBackend = ServerDirectory.shared.backend(for: profile)
                as? any PermissionReportingBackend
            {
                body.addArrangedSubview(MachinePermissionsView(backend: permissionsBackend))
            }
            if let coresBackend = ServerDirectory.shared.backend(for: profile) as? any CoreYieldingBackend {
                body.addArrangedSubview(MachineCoresView(backend: coresBackend))
            }
        }

        let disclosure = MacSettingsFold.Disclosure(
            key: "servers.\(profile.id)", body: [body],
            foldedByDefault: ServerDirectory.shared.savedProfiles.count > 1)
        disclosure.pressable(title)
        folds[profile.id] = disclosure

        let remove = NSButton(title: Localized.text("Remove"), target: self, action: #selector(removeTapped))
        remove.bezelStyle = .inline
        remove.identifier = NSUserInterfaceItemIdentifier(profile.id)
        remove.setContentHuggingPriority(.required, for: .horizontal)

        var trailing: [NSView] = [icon, lines]
        let restart = NSButton(
            title: ServerRestart.title, target: self, action: #selector(restartTapped))
        restart.bezelStyle = .inline
        restart.identifier = NSUserInterfaceItemIdentifier(profile.id)
        restart.setContentHuggingPriority(.required, for: .horizontal)
        trailing.append(restart)
        trailing.append(remove)
        trailing.append(disclosure.button)

        let head = NSStackView(views: trailing)
        head.orientation = .horizontal
        head.distribution = .fill
        head.alignment = .firstBaseline
        head.spacing = MacTheme.Spacing.s
        let row = FillingStack(views: [head, body])
        row.spacing = MacTheme.Spacing.m
        return row
    }

    /// A server resting after the Pro week: still saved, not connected, with the three ways on — keep it connected in
    /// place of one that is, get Pro to keep every server connected, or remove it.
    private func makeRestingRow(_ profile: ConnectionProfile) -> NSView {
        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "moon.zzz", accessibilityDescription: ProWeek.restingTitle)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        icon.contentTintColor = .secondaryLabelColor
        icon.widthAnchor.constraint(equalToConstant: Self.symbolWidth).isActive = true
        let title = NSTextField(labelWithString: profile.name)
        title.font = MacTheme.Ramp.font(.cardTitle)
        title.textColor = .secondaryLabelColor
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let detail = MacDialogs.detailLabel(ProWeek.restingDetail, wraps: true)

        let connected = ServerDirectory.shared.servers.filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }
        var buttons: [NSView] = connected.map { other in
            makeInlineButton(connected.count == 1 ? ProWeek.useInsteadTitle : ProWeek.useInsteadOf(other.name)) {
                ServerDirectory.shared.keepConnected(profile.id, replacing: other.id)
            }
        }
        buttons.append(
            makeInlineButton(Localized.text("Get Tailscode Pro")) { [weak self] in
                self?.offerPro()
            })
        let actions = NSStackView(views: buttons)
        actions.orientation = .horizontal
        actions.spacing = MacTheme.Spacing.s

        let lines = FillingStack(views: [title, detail, actions])
        lines.setContentHuggingPriority(.init(1), for: .horizontal)
        lines.orientation = .vertical
        lines.alignment = .leading
        lines.spacing = 2

        let remove = NSButton(title: Localized.text("Remove"), target: self, action: #selector(removeTapped))
        remove.bezelStyle = .inline
        remove.identifier = NSUserInterfaceItemIdentifier(profile.id)
        remove.setContentHuggingPriority(.required, for: .horizontal)

        let row = NSStackView(views: [icon, lines, remove])
        row.orientation = .horizontal
        row.distribution = .fill
        row.alignment = .firstBaseline
        row.spacing = MacTheme.Spacing.s
        return row
    }

    /// The press states its cost first. The server waits for its machine to be idle and is
    /// followed by the driver, which the update window draws.
    @objc private func restartTapped(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue,
            let profile = ServerDirectory.shared.savedProfiles.first(where: { $0.id == id })
        else { return }
        MacDialogs.confirm(
            on: window,
            title: ServerRestart.confirmTitle(profile.name),
            body: ServerRestart.confirmBody(
                workingTurns: workingTurns?(profile.id) ?? 0, offersNow: true),
            confirmLabel: ServerRestart.action,
            alternative: (
                ServerRestart.nowAction,
                { [weak self] in
                    self?.setStatus(ServerRestart.underway)
                    Task { await MacUpdateWatch.shared.restart(.server(profileID: profile.id), now: true) }
                })
        ) { [weak self] in
            self?.setStatus(ServerRestart.underway)
            Task { await MacUpdateWatch.shared.restart(.server(profileID: profile.id)) }
        }
    }

    @objc private func removeTapped(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue,
            let profile = ServerDirectory.shared.savedProfiles.first(where: { $0.id == id })
        else { return }
        MacDialogs.confirm(
            on: window,
            title: Localized.text("Remove %@?", profile.name),
            body: Localized.text(
                "The saved address and password go away. Conversations stay on the server."),
            confirmLabel: Localized.text("Remove")
        ) { [weak self] in
            do {
                try ServerDirectory.shared.delete(id: id)
            } catch {
                Self.log.error("remove server \(id, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                self?.setStatus(Localized.text("%@ could not be removed.", profile.name))
                return
            }
            self?.onChanged()
            self?.renderList()
        }
    }

    @objc private func probeAndSave() {
        guard !isProbing else { return }
        let raw = addressField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var password = passwordField.stringValue
        if password.isEmpty, let pasted = BridgeInstall.password(in: raw) {
            password = pasted
            passwordField.stringValue = pasted
        }

        guard !raw.isEmpty else {
            setStatus(Localized.text("Type the server's tailnet address first."))
            return
        }
        guard
            case .address(let address) = HostAddress.read(raw, defaultPort: HostAddress.bridgePort)
        else {
            setStatus(Localized.text("“%@” does not read as an address.", raw))
            return
        }

        setStatus(Localized.text("Probing %@…", address.url.absoluteString))
        showDiagnosis(nil)
        setProbing(true)
        Task { [weak self] in
            let result = await FirstRunEnvironment.liveProbe(
                address, password.isEmpty ? nil : password, .claudeCode, true)
            guard let self else { return }
            defer { self.setProbing(false) }
            guard case .ok(let agent, let version) = result.outcome else {
                self.setStatus("")
                self.showDiagnosis(
                    self.diagnosis(of: result, for: address, sentPassword: !password.isEmpty))
                return
            }
            let profile = await LocalChats.adopting(
                ConnectionProfile(
                    id: UUID().uuidString,
                    name: label.isEmpty ? address.displayHost : label,
                    backend: agent,
                    baseURL: result.url,
                    username: ProbeSweep.username(for: agent)),
                watched: MacLocalChats.current, saved: ServerDirectory.shared.savedProfiles)
            do {
                try ServerDirectory.shared.save(profile, password: password.isEmpty ? nil : password)
                self.onChanged()
                self.setStatus(
                    Localized.text(
                        "Saved %@ — %@", profile.name, version ?? Localized.text("connected")))
                self.renderList()
                self.addressField.stringValue = ""
                self.nameField.stringValue = ""
                self.passwordField.stringValue = ""
            } catch is ServerDirectory.ProRequired {
                self.setStatus(ProOffer.requirement)
                self.offerPro { [weak self] in self?.probeAndSave() }
            } catch {
                self.setStatus(
                    Localized.text(
                        "Could not save: %@",
                        (error as? AgentError)?.errorDescription ?? error.localizedDescription))
            }
        }
    }

    /// What went wrong, in Core's words and with Core's one fix, for a probe that did not find an
    /// agent. A reading of this Mac's tailnet that is not up outranks whatever the machine did,
    /// because nothing over the tailnet answers until that is true.
    private func diagnosis(
        of result: FirstRunProbe, for address: HostAddress, sentPassword: Bool
    ) -> ConnectDiagnosis {
        let device = FirstRunPlatform.mac.thisDevice
        let alternate = address.probeCandidates().first { $0 != result.url }
        return ConnectDiagnosis.make(
            outcome: result.outcome, address: address,
            tailnetAddress: TailscaleReading.diagnosisAddress(tailnet), alternatePort: alternate,
            sentPassword: sentPassword, reachability: result.reachability, deviceName: device)
            ?? ConnectDiagnosis.offTailnet(deviceName: device)
    }

    func stage(_ diagnosis: ConnectDiagnosis) {
        showDiagnosis(diagnosis)
    }

    private func showDiagnosis(_ diagnosis: ConnectDiagnosis?) {
        diagnosisSlot.arrangedSubviews.forEach { $0.removeFromSuperview() }
        diagnosisSlot.isHidden = diagnosis == nil
        guard let diagnosis else { return }
        let card = RowKit.card(
            symbol: diagnosis.symbol, title: diagnosis.title, detail: diagnosis.detail,
            tint: MacTheme.Color.warning)
        if let title = diagnosis.actionTitle, diagnosis.fix != .none {
            card.addArrangedSubview(
                FirstRunBlocks.buttonRow([
                    RowKit.ActionButton(title: title) { [weak self] in self?.fix(diagnosis.fix) }
                ]))
        }
        diagnosisSlot.addArrangedSubview(card)
        if diagnosis.fix == .revealPassword { window?.makeFirstResponder(passwordField) }
    }

    private func fix(_ fix: ConnectDiagnosis.Fix) {
        MacConnectFix(
            remedy: tailnetRemedy, tailscale: { [weak self] in self?.tailnet },
            retry: { [weak self] in self?.probeAndSave() },
            retarget: { [weak self] url in
                self?.addressField.stringValue = url.absoluteString
                self?.probeAndSave()
            },
            revealPassword: { [weak self] in
                guard let self else { return }
                self.window?.makeFirstResponder(self.passwordField)
            },
            seePro: { [weak self] in self?.offerPro() }
        ).perform(fix)
    }

    /// A probe in flight owns the form: Return pressed twice, or Return and then the button, would
    /// otherwise save the same server twice under two fresh ids.
    private func setProbing(_ probing: Bool) {
        isProbing = probing
        probeButton.isEnabled = !probing
        addressField.isEnabled = !probing
    }

    private func softwareReading(_ profile: ConnectionProfile) -> UpdateReading? {
        UpdateLedger.remembered(.server(profileID: profile.id))
    }

    /// The card for this machine, drawn from the ledger — or, before anything has been asked, the
    /// card of a machine being asked. Every other client answers this the same way; the classifying
    /// of what a missing field means lives once, in Core's `UpdateReadings`.
    private func applySoftware(_ profile: ConnectionProfile, into card: UpdateCardView) {
        let component = UpdateComponent.server(profileID: profile.id)
        let remembered = UpdateLedger.remembered(component)
        let reading =
            remembered
            ?? UpdateReading(
                component: component, title: profile.name, installed: .unknown,
                verdict: .unverified(.neverChecked), product: UpdateProduct.name)
        let snapshot = MacUpdateWatch.shared.snapshot
        #if DEBUG
            if remembered == nil, let settled = Self.stagedCurrent(profile) {
                card.apply(UpdateCard(settled, acknowledged: false, busy: false))
                return
            }
        #endif
        card.apply(
            UpdateCard(
                reading, acknowledged: UpdateLedger.isAcknowledged(reading),
                busy: remembered == nil || snapshot.isBusy(component)))
    }

    #if DEBUG
        /// A picture of this window is taken with the update checks held back, so a machine nobody has
        /// asked would draw a spinner that never resolves; the picture shows the settled answer instead.
        private static func stagedCurrent(_ profile: ConnectionProfile) -> UpdateReading? {
            guard CommandLine.arguments.contains("--shot-live") else { return nil }
            let version = "1.2.0"
            return UpdateReading(
                component: .server(profileID: profile.id), title: profile.name,
                installed: VersionFact(text: version, provenance: .serverReported),
                verdict: .current(
                    checkedAt: Date(),
                    against: VersionFact(text: version, provenance: .gitHubRelease)),
                product: UpdateProduct.name)
        }
    #endif

    /// Which account this server's Claude answers as — or the warning that it answers as nobody,
    /// with the one button that fixes it from here.
    /// What let this Mac in, in the server's own words. A row that says nothing is a server that
    /// did not report it; a row that says "trusted through your tailnet" is the reason the form
    /// above never asked for a password.
    private func checkAccess(_ profile: ConnectionProfile, into label: NSTextField) {
        guard let backend = ServerDirectory.shared.backend(for: profile) else { return }
        Task { [weak label] in
            guard let health = try? await ServerProbe.health(of: backend),
                let line = ServerAccessReading.line(health.access), let label
            else { return }
            label.stringValue = line
            label.isHidden = false
        }
    }

    private func checkAccount(_ profile: ConnectionProfile, into box: NSStackView) {
        guard
            let backend = ServerDirectory.shared.backend(for: profile)
                as? any AuthenticatingBackend
        else { return }
        setSoftwareText(box, Localized.text("Checking the Claude account…"))
        Task { [weak self] in
            do {
                let auth = try await backend.authStatus()
                self?.renderAccount(auth, profile: profile, backend: backend, into: box)
            } catch {
                self?.setSoftwareText(
                    box,
                    Localized.text("Could not read the Claude account on %@.", profile.name))
            }
        }
    }

    private func renderAccount(
        _ auth: ServerAuth, profile: ConnectionProfile, backend: any AuthenticatingBackend,
        into box: NSStackView
    ) {
        box.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard !auth.loggedIn else {
            var line = Localized.text(
                "Claude account: %@", auth.accountLabel ?? Localized.text("signed in"))
            if let subscription = auth.subscription, !subscription.isEmpty {
                line += " · \(subscription)"
            }
            box.addArrangedSubview(MacDialogs.detailLabel(line))
            return
        }
        let warning = NSTextField(
            wrappingLabelWithString: Localized.text(
                "⚠ Claude is signed out — every turn will refuse until it signs in."))
        warning.font = MacTheme.Ramp.font(.panelFootnote)
        warning.textColor = MacTheme.Color.warning
        box.addArrangedSubview(warning)
        box.addArrangedSubview(
            makeInlineButton(Localized.text("Sign in")) { [weak self] in
                guard let self, let window = self.window else { return }
                SignInSheet.present(
                    on: window, serverName: profile.name, backend: backend
                ) { [weak self] in
                    guard let self else { return }
                    self.checkAccount(profile, into: box)
                }
            })
    }

    private func setSoftwareText(_ box: NSStackView, _ text: String) {
        box.arrangedSubviews.forEach { $0.removeFromSuperview() }
        box.addArrangedSubview(MacDialogs.detailLabel(text, wraps: true))
    }

    /// The gate does not just refuse — it opens the one window that answers it. A price stated
    /// with no way to pay it is a dead end, and this is the only place in the app that asks.
    private func offerPro(carryingOnWith onAccess: (@MainActor () -> Void)? = nil) {
        onNeedsPro?(onAccess)
    }

    private func setStatus(_ text: String) {
        statusLabel.stringValue = text
        statusLabel.isHidden = text.isEmpty
    }

    private func makeInlineButton(
        _ title: String, onClick: @escaping @MainActor () -> Void
    ) -> NSButton {
        let button = ClosureButton(title: title, onClick: onClick)
        button.bezelStyle = .inline
        return button
    }

    private static func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        return view
    }
}

/// A button whose action is a closure, for rows built per profile where a selector would need a
/// lookup table on the side.
@MainActor
private final class ClosureButton: NSButton {
    private let onClick: @MainActor () -> Void

    init(title: String, onClick: @escaping @MainActor () -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
        self.title = title
        setButtonType(.momentaryPushIn)
        bezelStyle = .rounded
        isBordered = true
        target = self
        action = #selector(fire)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func fire() {
        onClick()
    }
}

/// The page's outermost view, which says when it lands in a window and when it leaves one, so the
/// page starts asking its machines while it is shown and stops once it is not.
@MainActor
private final class ServersPageHost: NSView {
    var onWindow: ((NSWindow?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindow?(window)
    }
}
