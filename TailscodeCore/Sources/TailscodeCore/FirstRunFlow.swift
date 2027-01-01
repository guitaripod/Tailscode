import CodingAgentKit
import CodingAgentKitApple
import Foundation

public struct FirstRunProbe: Sendable {
    public let url: URL
    public let outcome: ConnectionProbe.Outcome
    public let reachability: PortReachability.Verdict?

    public init(
        url: URL, outcome: ConnectionProbe.Outcome, reachability: PortReachability.Verdict? = nil
    ) {
        self.url = url
        self.outcome = outcome
        self.reachability = reachability
    }
}

public enum FirstRunSave: Sendable, Equatable {
    case saved
    case needsPro
    case failed(String)
}

/// What a saved machine's server says it runs: whether Claude Code is on the machine, and every
/// other agent the server knows there, added or only found.
public struct FirstRunMachine: Sendable, Equatable {
    public var hasClaudeCode: Bool
    public var agents: [MachineAgent]

    public init(hasClaudeCode: Bool = true, agents: [MachineAgent] = []) {
        self.hasClaudeCode = hasClaudeCode
        self.agents = agents
    }
}

/// The four things first run needs from the client that it cannot do itself: where servers are
/// kept, how a server is saved (the phone's save can refuse a second one without Pro), and the
/// logger. Probing, the Claude sign-in read and the read of a machine's agents have defaults,
/// because they are the same everywhere, and a test replaces them to put a machine in any state.
public struct FirstRunEnvironment: Sendable {
    public var offersTailnetScan: Bool
    public var offersDemo: Bool
    public var profiles: @Sendable () async -> [ConnectionProfile]
    public var save: @Sendable (ConnectionProfile, String?) async -> FirstRunSave
    public var probe:
        @Sendable (_ address: HostAddress, _ password: String?, _ agent: AgentType, _ interactive: Bool)
            async -> FirstRunProbe
    public var account: @Sendable (_ profile: ConnectionProfile, _ password: String?) async -> ServerAuth?
    /// What the saved machine's server runs, nil when it did not say in time.
    public var machine: @Sendable (_ profile: ConnectionProfile, _ password: String?) async -> FirstRunMachine?
    /// Adds agents the server found on its machine and answers each as it stands afterwards.
    /// The server opens a real chat with an agent before it calls it ready, so this takes as
    /// long as the agent takes to answer.
    public var addAgents:
        @Sendable (_ profile: ConnectionProfile, _ password: String?, _ agents: [MachineAgent]) async
            -> [MachineAgent]
    /// A link for the bridge of a machine this device still reaches through an agent's own
    /// server: that saved server becomes the bridge and its id is the answer (``BridgeMove``).
    public var move: @Sendable (PairingLink) async -> String?
    public var log: @Sendable (String) -> Void
    public var typingDelay: Duration

    public init(
        offersTailnetScan: Bool = true,
        offersDemo: Bool = true,
        profiles: @escaping @Sendable () async -> [ConnectionProfile],
        save: @escaping @Sendable (ConnectionProfile, String?) async -> FirstRunSave,
        probe: @escaping @Sendable (HostAddress, String?, AgentType, Bool) async -> FirstRunProbe =
            FirstRunEnvironment.liveProbe,
        account: @escaping @Sendable (ConnectionProfile, String?) async -> ServerAuth? =
            FirstRunEnvironment.liveAccount,
        machine: @escaping @Sendable (ConnectionProfile, String?) async -> FirstRunMachine? =
            FirstRunEnvironment.liveMachine,
        addAgents: @escaping @Sendable (ConnectionProfile, String?, [MachineAgent]) async -> [MachineAgent] =
            FirstRunEnvironment.liveAddAgents,
        move: @escaping @Sendable (PairingLink) async -> String? = { _ in nil },
        log: @escaping @Sendable (String) -> Void = { _ in },
        typingDelay: Duration = .milliseconds(900)
    ) {
        self.offersTailnetScan = offersTailnetScan
        self.offersDemo = offersDemo
        self.profiles = profiles
        self.save = save
        self.probe = probe
        self.account = account
        self.machine = machine
        self.addAgents = addAgents
        self.move = move
        self.log = log
        self.typingDelay = typingDelay
    }

    public static let liveProbe:
        @Sendable (HostAddress, String?, AgentType, Bool) async -> FirstRunProbe = {
            address, password, agent, interactive in
            let verdict = await ProbeSweep.best(
                address: address, password: password, preferring: agent,
                policy: interactive ? ProbeSweep.interactivePolicy : ProbeSweep.typingPolicy,
                retryUnreachable: interactive)
            var reachability: PortReachability.Verdict?
            if case .unreachable = verdict.outcome, let host = verdict.url.host,
                let port = verdict.url.port.flatMap({ UInt16(exactly: $0) })
            {
                reachability = await PortReachability.check(host: host, port: port)
            }
            return FirstRunProbe(url: verdict.url, outcome: verdict.outcome, reachability: reachability)
        }

    public static let liveAccount: @Sendable (ConnectionProfile, String?) async -> ServerAuth? = {
        profile, password in
        guard let backend = profile.makeBackend(password: password) as? any AuthenticatingBackend
        else { return nil }
        return await answer(within: .seconds(8)) { try? await backend.authStatus() }
    }

    public static let liveMachine: @Sendable (ConnectionProfile, String?) async -> FirstRunMachine? = {
        profile, password in
        guard let backend = profile.makeBackend(password: password) else { return nil }
        return await answer(within: .seconds(8)) {
            guard let health = try? await backend.health() else { return nil }
            let report = try? await (backend as? any MachineAgentHosting)?.machineAgents(refreshBrains: false)
            return FirstRunMachine(hasClaudeCode: health.hasClaudeCode, agents: report?.agents ?? [])
        }
    }

    /// Added agents are never said again as news: the person watched them arrive.
    public static let liveAddAgents:
        @Sendable (ConnectionProfile, String?, [MachineAgent]) async -> [MachineAgent] = {
            profile, password, agents in
            guard let hosting = profile.makeBackend(password: password) as? any MachineAgentHosting
            else { return agents }
            AgentNewsStore.markSeen(agents, profileID: profile.id)
            let added = await answer(within: .seconds(90)) { () -> [MachineAgent]? in
                var added: [MachineAgent] = []
                for agent in agents { added.append((try? await hosting.addAgent(agent.id)) ?? agent) }
                return added
            }
            return added ?? agents
        }

    /// What `work` answers, or nil once `limit` has passed without it.
    private static func answer<Answer: Sendable>(
        within limit: Duration, _ work: @escaping @Sendable () async -> Answer?
    ) async -> Answer? {
        await withTaskGroup(of: Answer?.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

/// First run as one machine that three clients draw. It holds the checklist's state, runs the
/// probe, holds back a link's key until the person has pressed Connect, saves, and straight
/// after reads which agents the machine runs, adds the ones its server found and reads Claude's
/// sign-in, publishing a `FirstRunPlan` after each change. A client forwards what the person
/// does and draws the plan; it keeps no state of its own about where the person is.
///
/// It asks nothing about agents: one command sets up a machine whichever of them it runs.
///
/// Never `@MainActor`: a client hops to its own main thread when it draws.
public actor FirstRunFlow {
    private var state: FirstRunState
    private let environment: FirstRunEnvironment
    private var continuations: [UUID: AsyncStream<FirstRunPlan>.Continuation] = [:]
    private var probeTask: Task<Void, Never>?
    private var generation = 0
    private var provenPassword: String?
    private var savedProfile: ConnectionProfile?
    private var savedSecret: String?

    public init(
        platform: FirstRunPlatform, mode: FirstRunState.Mode = .firstRun,
        environment: FirstRunEnvironment
    ) {
        var state = FirstRunState(platform: platform, mode: mode)
        state.offersTailnetScan = environment.offersTailnetScan
        state.offersDemo = environment.offersDemo
        self.state = state
        self.environment = environment
    }

    public var snapshot: FirstRunState { state }
    public var plan: FirstRunPlan { FirstRunPlan.make(state) }

    public var saved: (profile: ConnectionProfile, password: String?)? {
        savedProfile.map { ($0, savedSecret) }
    }

    public var landing: FirstRunLanding? {
        savedProfile.map(FirstRunLanding.make(profile:))
    }

    public func plans() -> AsyncStream<FirstRunPlan> {
        let id = UUID()
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            continuation.yield(FirstRunPlan.make(state))
            continuations[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.drop(id) }
            }
        }
    }

    private func drop(_ id: UUID) {
        continuations[id] = nil
    }

    private func publish() {
        let plan = FirstRunPlan.make(state)
        for continuation in continuations.values { continuation.yield(plan) }
    }

    public func tailscale(_ reading: TailscaleReading) {
        let wasBlocked = state.tailscale.map(\.blocksReaching) ?? true
        guard state.tailscale != reading else { return }
        state.tailscale = reading
        if reading.blocksReaching { state.tailnetWasMissing = true }
        publish()
        guard wasBlocked, !reading.blocksReaching, hasTarget else { return }
        switch state.machine {
        case .idle, .failed: startProbe(userInitiated: false)
        case .looking, .found, .holdsKey: break
        }
    }

    public func clipboard(_ text: String?) {
        let link = text.flatMap(ConnectLink.firstLink(in:))
        guard link != state.clipboard else { return }
        state.clipboard = link
        publish()
    }

    public func useClipboardLink() async {
        guard let link = state.clipboard else { return }
        await accept(link)
    }

    /// Anything that arrives as text: a paste, an opened URL, a scanned code. A link goes to the
    /// checklist; anything else is read as an address, the way it always has been.
    public func paste(_ text: String) async {
        guard !state.hasLiveConnection else { return }
        switch ConnectLink.read(text) {
        case .link(let link):
            await accept(link)
        case .rejected(.empty):
            typeAddress(text)
        case .rejected(.notALink):
            if let password = BridgeInstall.password(in: text) {
                setSecret(password, note: Localized.text("Password taken from what you pasted."))
            }
            typeAddress(text)
        case .rejected(let rejection):
            environment.log(ConnectLink.logLine(rejection: rejection))
            state.way = .paste
            state.link = nil
            state.typed = text
            state.machine = .idle
            state.notice = ConnectLinkReading.rejection(rejection)
            publish()
        }
    }

    public func typeAddress(_ text: String) {
        guard !state.hasLiveConnection else { return }
        probeTask?.cancel()
        state.way = .paste
        state.link = nil
        state.typed = text
        state.notice = nil
        state.machine = .idle
        publish()
        guard case .address = HostAddress.read(text, defaultPort: HostAddress.port(for: state.agent)) else {
            return
        }
        startProbe(userInitiated: false, after: environment.typingDelay)
    }

    public func choose(_ kind: FirstRunPlan.Way.Kind) {
        switch kind {
        case .link:
            state.way = .paste
            state.notice = nil
        case .install:
            state.way = .install
        case .known:
            return alreadySetUp()
        case .scan, .tailnet:
            return
        }
        publish()
    }

    /// Whether this device is up for computers to call now.
    public func listens(_ listens: Bool) {
        guard state.listens != listens else { return }
        state.listens = listens
        publish()
    }

    /// The person wants the computer's step while Tailscale is still missing here.
    public func lookAhead() {
        guard !state.looksAhead else { return }
        state.looksAhead = true
        publish()
    }

    public func remind(at date: Date?) {
        guard state.reminder != date else { return }
        state.reminder = date
        publish()
    }

    /// A computer introduced itself. It comes on screen the way a scanned one does, and only where the page is waiting
    /// for one: it never takes the place of something the person is in the middle of. One this device already has, or
    /// that was sent away, is told it was taken so that it stops calling, and nothing on screen changes.
    public func call(from link: PairingLink) async -> PairingCall.Answer {
        guard isWaitingForACall else { return .busy }
        let profiles = await environment.profiles()
        let plan = ConnectLinkPlan.make(link: link, profiles: profiles)
        guard isWaitingForACall else { return .busy }
        guard !plan.opensExisting, !state.dismissed.contains(link.host),
            !profiles.contains(where: { $0.isFormer && $0.baseURL.host == link.host })
        else { return .taken }
        environment.log("a computer called: \(ConnectLink.logLine(link))")
        show(plan, called: true)
        return .taken
    }

    private var isWaitingForACall: Bool {
        guard state.listens, !state.hasLiveConnection, state.outcome == nil else { return false }
        switch state.machine {
        case .idle, .failed: return state.way == .install || state.way == .choosing
        case .looking, .found, .holdsKey: return false
        }
    }

    /// The person holds a code or a link, or knows their machine answers: the ways in lead from
    /// here on instead of the command that sets a machine up.
    public func alreadySetUp() {
        guard !state.alreadySetUp else { return }
        let wasHome = state.way == state.home
        state.alreadySetUp = true
        if wasHome { state.way = state.home }
        publish()
    }

    public func back() {
        probeTask?.cancel()
        if state.wasCalled, let link = state.link { state.dismissed.insert(link.link.host) }
        state.wasCalled = false
        state.way = state.home
        state.link = nil
        state.typed = ""
        state.notice = nil
        state.machine = .idle
        state.password = ""
        state.passwordShown = false
        state.passwordNote = nil
        publish()
    }

    public func setPassword(_ text: String) {
        state.password = text
        publish()
        guard hasTarget else { return }
        startProbe(userInitiated: false, after: environment.typingDelay)
    }

    public func revealPassword() {
        guard !state.passwordShown else { return }
        state.passwordShown = true
        state.passwordNote = state.way == .install
            ? ServerPasswordRule.line : ServerPasswordRule.summary
        publish()
    }

    public func retry() {
        guard hasTarget else { return }
        startProbe(userInitiated: true)
    }

    public func confirmOffTailnet() {
        state.offTailnetConfirmed = true
        publish()
        startProbe(userInitiated: true)
    }

    /// A machine the tailnet scan found, taken as it stands: nothing is typed and nothing is probed
    /// again, because the scan already asked it.
    public func adopt(_ suggestion: TailnetScanner.Suggestion) {
        guard !state.hasLiveConnection else { return }
        probeTask?.cancel()
        state.agent = suggestion.backend
        state.way = .paste
        state.link = nil
        state.typed = suggestion.baseURL.absoluteString
        state.notice = nil
        if suggestion.tailnetOnly {
            state.machineFailureIsSettled = true
            state.machine = .failed(
                ConnectDiagnosis.make(
                    outcome: .authFailed(.tailnetOnly), address: address(for: suggestion.baseURL),
                    tailnetAddress: tailnetAddress, alternatePort: nil, sentPassword: false,
                    reachability: nil, deviceName: state.platform.thisDevice)
                    ?? ConnectDiagnosis.offTailnet(deviceName: state.platform.thisDevice))
        } else if suggestion.requiresAuth {
            revealPassword()
            startProbe(userInitiated: true)
        } else {
            provenPassword = nil
            state.machine = .found(
                FirstRunState.Found(
                    agent: suggestion.backend, version: suggestion.version, url: suggestion.baseURL,
                    label: suggestion.recommendedProfileName))
        }
        publish()
    }

    public func connect() async {
        guard !state.hasLiveConnection else { return }
        guard let (found, credential) = await confirmedMachine() else { return }
        state.connection = .saving
        publish()
        let name = state.link?.link.name ?? FirstRunReading.profileName(for: found.url)
        let profile = await LocalChats.adopting(
            ConnectionProfile(
                id: UUID().uuidString, name: name, backend: found.agent, baseURL: found.url,
                username: ProbeSweep.username(for: found.agent)),
            saved: environment.profiles())
        environment.log("first run saving \(found.agent.rawValue) at \(found.url.absoluteString)")
        switch await environment.save(profile, credential) {
        case .saved:
            savedProfile = profile
            savedSecret = credential
            state.connection = .saved(name: name)
            publish()
            await readMachine(profile: profile, password: credential)
        case .needsPro:
            state.connection = .failed(Self.needsPro)
            publish()
        case .failed(let message):
            state.connection = .failed(Self.couldNotSave(message))
            publish()
        }
    }

    public func signInFinished(account: String?) {
        state.claude = .signedIn(account: account)
        state.finished = true
        publish()
    }

    public func skipSignIn() {
        state.finished = true
        publish()
    }

    /// Asks a saved machine that had no agent again, once the person has installed one.
    public func recheck() async {
        guard let savedProfile, state.claude == .absent, !state.hostsAnAgent, !state.isAddingAgents
        else { return }
        await readMachine(profile: savedProfile, password: savedSecret)
    }

    public func acknowledgeOutcome() {
        state.outcome = nil
        publish()
    }

    private var hasTarget: Bool { target() != nil }

    private var tailnetAddress: String? { TailscaleReading.diagnosisAddress(state.tailscale) }

    private func address(for url: URL) -> HostAddress {
        HostAddress(url: url, portWasInferred: false)
    }

    private func target() -> (address: HostAddress, label: String)? {
        if let plan = state.link {
            return (address(for: plan.baseURL), plan.displayName)
        }
        guard case .address(let address) = HostAddress.read(
            state.typed, defaultPort: HostAddress.port(for: state.agent))
        else { return nil }
        return (address, address.displayHost)
    }

    private func setSecret(_ password: String, note: String) {
        state.password = password
        state.passwordShown = true
        state.passwordNote = note
    }

    private func accept(_ link: PairingLink) async {
        guard !state.hasLiveConnection else { return }
        if let moved = await environment.move(link) {
            environment.log("connect link was the bridge of a saved machine, which moved onto it")
            probeTask?.cancel()
            state.outcome = .moved(profileID: moved)
            publish()
            return
        }
        let plan = ConnectLinkPlan.make(link: link, profiles: await environment.profiles())
        environment.log(plan.logLine)
        probeTask?.cancel()
        if case .openExisting(let id) = plan.destination {
            state.outcome = .openExisting(profileID: id)
            publish()
            return
        }
        show(plan, called: false)
    }

    /// Puts the machine a link names on screen and asks it whether it is there.
    private func show(_ plan: ConnectLinkPlan, called: Bool) {
        probeTask?.cancel()
        state.wasCalled = called
        state.link = plan
        state.agent = plan.agent
        state.way = .link
        state.typed = ""
        state.notice = nil
        state.password = ""
        state.passwordShown = false
        state.passwordNote = nil
        state.machine = .idle
        state.connection = .notYet
        state.offTailnetConfirmed = false
        provenPassword = nil
        publish()
        if plan.probesAutomatically { startProbe(userInitiated: false) }
    }

    private func startProbe(userInitiated: Bool, after delay: Duration = .zero) {
        probeTask?.cancel()
        guard let (address, label) = target() else { return }
        if let plan = state.link, !plan.probesAutomatically, !state.offTailnetConfirmed,
            !userInitiated
        {
            return
        }
        if let reading = state.tailscale, reading.blocksReaching, !address.isReachableOffTailnet {
            state.machineFailureIsSettled = true
            state.machine = userInitiated ? .failed(offTailnet) : .idle
            publish()
            return
        }
        generation += 1
        let mine = generation
        let credential = state.password.isEmpty ? nil : state.password
        let agent = state.agent
        let settled = userInitiated || state.link != nil || delay == .zero
        state.machine = .looking(label: label)
        publish()
        probeTask = Task { [environment] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            let result = await environment.probe(address, credential, agent, userInitiated)
            guard !Task.isCancelled else { return }
            self.consume(
                result, address: address, label: label, credential: credential, settled: settled, generation: mine)
        }
    }

    private var offTailnet: ConnectDiagnosis {
        ConnectDiagnosis.offTailnet(deviceName: state.platform.thisDevice)
    }

    private func consume(
        _ result: FirstRunProbe, address: HostAddress, label: String, credential: String?, settled: Bool,
        generation mine: Int
    ) {
        guard mine == generation else { return }
        state.machineFailureIsSettled = settled
        environment.log("first run probe \(address.displayHost): \(Self.describe(result.outcome))")
        switch result.outcome {
        case .ok(let agent, let version):
            state.agent = agent
            provenPassword = credential
            state.machine = .found(
                FirstRunState.Found(agent: agent, version: version, url: result.url, label: label))
        case .authFailed(.password) where holdsUnusedKey(credential):
            state.machine = .holdsKey(label: label, agent: state.agent, url: result.url)
        case .authFailed(.password):
            revealPassword()
            state.machine = .failed(diagnosis(result, address: address, sentPassword: credential != nil))
        default:
            state.machine = .failed(diagnosis(result, address: address, sentPassword: credential != nil))
        }
        publish()
    }

    private func holdsUnusedKey(_ credential: String?) -> Bool {
        state.link?.carriesKey == true && credential == nil
    }

    private func diagnosis(_ result: FirstRunProbe, address: HostAddress, sentPassword: Bool)
        -> ConnectDiagnosis
    {
        let alternate = state.link == nil ? address.probeCandidates().first { $0 != result.url } : nil
        return ConnectDiagnosis.make(
            outcome: result.outcome, address: address, tailnetAddress: tailnetAddress,
            alternatePort: alternate, sentPassword: sentPassword, reachability: result.reachability,
            deviceName: state.platform.thisDevice,
            offersLocalNetworkSettings: state.platform.isPhone) ?? offTailnet
    }

    private func confirmedMachine() async -> (FirstRunState.Found, String?)? {
        switch state.machine {
        case .found(let found):
            return (found, provenPassword)
        case .holdsKey(let label, let agent, let url):
            let key = state.link?.key(confirmed: true)
            state.connection = .saving
            publish()
            let result = await environment.probe(address(for: url), key, agent, true)
            switch result.outcome {
            case .ok(let agent, let version):
                return (FirstRunState.Found(agent: agent, version: version, url: result.url, label: label), key)
            default:
                state.connection = .notYet
                state.machineFailureIsSettled = true
                state.machine = .failed(
                    diagnosis(result, address: address(for: url), sentPassword: true))
                publish()
                return nil
            }
        case .idle, .looking, .failed:
            return nil
        }
    }

    /// What the saved machine runs, read once it is saved. A server that says Claude Code is not
    /// on its machine is never asked for Claude's sign-in: the agents it found are added, and
    /// first run ends once a chat can start on one. Where Claude Code is there, found agents are
    /// added behind the person's back while the sign-in is read, and nothing waits for them.
    private func readMachine(profile: ConnectionProfile, password: String?) async {
        guard profile.backend == .claudeCode else {
            state.claude = .cannotSay
            state.finished = true
            publish()
            return
        }
        state.claude = .checking
        publish()
        let machine = await environment.machine(profile, password)
        let found = AgentNewsStore.found(machine?.agents ?? [])
        state.hosted = (machine?.agents ?? []).compactMap { agent in
            if found.contains(where: { $0.id == agent.id }) {
                return FirstRunState.Hosted(agent: agent, isBeingAdded: true)
            }
            return agent.added ? FirstRunState.Hosted(agent: agent) : nil
        }
        environment.log(
            "first run machine: claude \(machine.map { $0.hasClaudeCode ? "there" : "absent" } ?? "unread"), "
                + "\(state.hosted.count) agents, \(found.count) to add")
        guard machine?.hasClaudeCode != false else {
            state.claude = .absent
            publish()
            await add(found, to: profile, password: password)
            state.finished = state.hostsAnAgent
            publish()
            return
        }
        if !found.isEmpty {
            Task { await self.add(found, to: profile, password: password) }
        }
        let auth = await environment.account(profile, password)
        switch auth {
        case .none:
            state.claude = .cannotSay
            state.finished = true
        case .some(let auth) where auth.loggedIn:
            state.claude = .signedIn(account: auth.accountLabel)
            state.finished = true
        case .some:
            state.claude = .signedOut
        }
        publish()
    }

    private func add(_ found: [MachineAgent], to profile: ConnectionProfile, password: String?) async {
        guard !found.isEmpty else { return }
        let added = await environment.addAgents(profile, password, found)
        for index in state.hosted.indices {
            guard let now = added.first(where: { $0.id == state.hosted[index].agent.id }) else { continue }
            state.hosted[index] = FirstRunState.Hosted(agent: now)
        }
        state.hosted.removeAll { !$0.agent.added }
        environment.log("first run added \(added.filter(\.added).map(\.id).joined(separator: ", "))")
        publish()
    }

    private static func describe(_ outcome: ConnectionProbe.Outcome) -> String {
        switch outcome {
        case .ok(let agent, let version): return "\(agent.rawValue) \(version ?? "")"
        case .authFailed(let challenge): return "auth failed (\(challenge))"
        case .unreachable: return "unreachable"
        case .notAnAgentServer: return "not an agent server"
        }
    }

    private static var needsPro: ConnectDiagnosis {
        ConnectDiagnosis(
            symbol: "star.circle", title: Localized.text("A second server needs Pro"),
            detail: Localized.text(
                "Tailscode Pro lifts the one-server limit. Your first server keeps working either way."),
            fix: .seePro, actionTitle: Localized.text("See Pro"), cause: .needsPro)
    }

    private static func couldNotSave(_ message: String) -> ConnectDiagnosis {
        ConnectDiagnosis(
            symbol: "exclamationmark.triangle", title: Localized.text("Couldn't save that server"),
            detail: message, fix: .none, actionTitle: nil, cause: .saveFailed)
    }
}
