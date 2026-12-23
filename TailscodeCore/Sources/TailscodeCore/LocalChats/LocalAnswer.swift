import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// What a client gives the answer to a watched chat: which machine is watched, where the line's
/// password is kept, and how a server is saved. Probing has a default, and a test replaces it.
public struct LocalAnswerEnvironment: Sendable {
    public var platform: FirstRunPlatform
    /// The watched machine, nil once it is watched no longer.
    public var watched: @Sendable () async -> LocalChats?
    /// The password the line carries, kept where the servers' own are and under the machine's id, so
    /// a line pasted after the app was closed still ends in a connection.
    public var password: @Sendable (_ id: String) async -> String?
    public var keepPassword: @Sendable (_ password: String, _ id: String) async -> Void
    /// This computer on the person's tailnet, where its server admits them with no password.
    public var tailnetAddress: @Sendable () async -> String?
    public var probe: @Sendable (_ server: URL, _ password: String?) async -> ConnectionProbe.Outcome
    /// Saves the server under the watched machine's id, which it takes the place of.
    public var save: @Sendable (ConnectionProfile, String?) async -> FirstRunSave
    public var changed: @Sendable (LocalAnswer.Phase) -> Void
    public var log: @Sendable (String) -> Void
    /// Between two looks for the server while somebody may be pasting the line.
    public var pace: Duration
    /// Between two looks beneath a card that has stood for longer than ``patience``.
    public var restingPace: Duration
    /// How long the first look may take before it is said: said for the few milliseconds this computer's
    /// own port takes to answer, it would only flicker.
    public var quiet: Duration
    /// How long the server is looked for at the first pace after somebody asked for it, and at all once
    /// the line was copied and nothing shows it.
    public var patience: Duration

    public init(
        platform: FirstRunPlatform,
        watched: @escaping @Sendable () async -> LocalChats? = { LocalChatsStore.current },
        password: @escaping @Sendable (String) async -> String?,
        keepPassword: @escaping @Sendable (String, String) async -> Void,
        tailnetAddress: @escaping @Sendable () async -> String?,
        probe: @escaping @Sendable (URL, String?) async -> ConnectionProbe.Outcome =
            LocalAnswerEnvironment.liveProbe,
        save: @escaping @Sendable (ConnectionProfile, String?) async -> FirstRunSave,
        changed: @escaping @Sendable (LocalAnswer.Phase) -> Void,
        log: @escaping @Sendable (String) -> Void = { _ in },
        pace: Duration = .seconds(1), restingPace: Duration = .seconds(15),
        quiet: Duration = .milliseconds(150), patience: Duration = .seconds(900)
    ) {
        self.platform = platform
        self.watched = watched
        self.password = password
        self.keepPassword = keepPassword
        self.tailnetAddress = tailnetAddress
        self.probe = probe
        self.save = save
        self.changed = changed
        self.log = log
        self.pace = pace
        self.restingPace = restingPace
        self.quiet = quiet
        self.patience = patience
    }

    /// Asks this computer and no other, which refuses a port nobody listens on at once. A request sent
    /// there waits out its whole deadline for the port to open, so the port is tried first.
    public static let liveProbe: @Sendable (URL, String?) async -> ConnectionProbe.Outcome = { server, password in
        guard let host = server.host, let port = server.port.flatMap(UInt16.init(exactly:)),
            await PortReachability.check(host: host, port: port, timeout: .seconds(1)) == .listening
        else { return .unreachable("") }
        return await ProbeSweep.probe(
            baseURL: server, password: password, preferring: .claudeCode, policy: ProbeSweep.typingPolicy,
            retryUnreachable: false)
    }
}

/// From reading this computer's chats to answering them: one server on this computer, installed with
/// one line the person pastes themselves.
///
/// Asked for when somebody answers a watched chat, and never before. It looks for a server that is
/// already here, which needs no line at all; shows the line otherwise, with a password in it that
/// this app already holds; and connects by itself the moment the server answers. The server takes
/// the watched machine's place under the same id, so the words that were waiting go to the chat
/// they were typed in.
///
/// Never `@MainActor`: a client hops to its own main thread when it draws.
public actor LocalAnswer {
    public enum Phase: Sendable, Equatable {
        /// Nothing is looked for, the first look has only begun, or the server is here and was saved.
        case idle
        case looking
        /// No server here yet: the line that installs one, and whether it was copied.
        case line(String, copied: Bool)
        /// A server is here and has its own password: the line that prints its link, and whether
        /// what was pasted was not that link.
        case locked(String, refused: Bool)
        case connecting
        /// The server answered and could not be saved, in words, or because another one takes Pro.
        case failed(String?)
    }

    private enum Finding {
        case server(URL, String?)
        case locked
        case nothing
    }

    public private(set) var phase: Phase = .idle
    private let environment: LocalAnswerEnvironment
    private var seats: Set<UUID> = []
    /// Seats given back before they were taken.
    private var returned: Set<UUID> = []
    private var copiedAt: ContinuousClock.Instant?
    /// When somebody last asked for the server or did something about it.
    private var stirredAt = ContinuousClock.now
    private var looking: Task<Void, Never>?

    public init(environment: LocalAnswerEnvironment) { self.environment = environment }

    /// Something on screen shows what is missing. The server is looked for while anything does.
    public func open(_ seat: UUID) {
        guard returned.remove(seat) == nil else { return }
        seats.insert(seat)
        look()
    }

    /// Whatever showed it is gone. A client takes a seat and gives it back in two hops to this actor,
    /// which may arrive in either order, and a seat nobody is left to give back looks forever.
    public func close(_ seat: UUID) {
        if seats.remove(seat) == nil { returned.insert(seat) }
    }

    /// The line was copied: whoever pastes it leaves for a terminal, so the look for the server
    /// outlives the card.
    public func copied() {
        copiedAt = .now
        if case .line(let line, copied: false) = phase { set(.line(line, copied: true)) }
        look()
    }

    /// A failed save is tried again from the look on.
    public func retry() {
        guard case .failed = phase else { return }
        set(.looking)
        look()
    }

    /// The link this computer's own server prints. It proves itself: its password must open the
    /// server here, whatever address the link names.
    public func paste(_ text: String) async {
        guard case .locked(let line, _) = phase else { return }
        guard let link = ConnectLink.firstLink(in: text), let key = link.key,
            Self.isServer(await environment.probe(Self.loopback, key))
        else {
            if case .locked = phase { set(.locked(line, refused: true)) }
            return
        }
        await connect(to: Self.loopback, password: key)
    }

    /// The app came back or was opened: a line that was handed out earlier may have been pasted
    /// since, and then the server is connected without a word about it.
    public func wake() async {
        guard looking == nil, let watched = await environment.watched(),
            await environment.password(watched.id) != nil,
            case .server(let url, let password) = await onLoopback(for: watched)
        else { return }
        environment.log("local answer: this computer's server was installed while nobody looked")
        await connect(to: url, password: password)
    }

    static let loopback = URL(string: "http://127.0.0.1:\(HostAddress.bridgePort)")!

    /// Any program may say that it is up. Claude Code's server says which version of it is.
    private static func isServer(_ answer: ConnectionProbe.Outcome) -> Bool {
        if case .ok(agentType: .claudeCode, version: .some) = answer { return true }
        return false
    }

    private var isWanted: Bool {
        if !seats.isEmpty { return true }
        return copiedAt.map { .now - $0 < environment.patience } ?? false
    }

    private func look() {
        stirredAt = .now
        guard looking == nil else { return }
        looking = Task { [weak self] in
            while let pause = await self?.step() { try? await Task.sleep(for: pause) }
        }
        let quiet = environment.quiet
        Task { [weak self] in
            try? await Task.sleep(for: quiet)
            await self?.sayLooking()
        }
    }

    private func sayLooking() {
        if looking != nil, phase == .idle { set(.looking) }
    }

    /// One look for the server, and how long until the next; nil once there is no more to look for.
    private func step() async -> Duration? {
        guard isWanted, let watched = await environment.watched() else { return rest() }
        if case .failed = phase { return rest() }
        switch await find(for: watched) {
        case .server(let url, let password):
            await connect(to: url, password: password)
            return rest()
        case .locked:
            if case .locked = phase { break }
            set(.locked(BridgeInstall.linkCommand(on: environment.platform), refused: false))
        case .nothing:
            if case .line = phase { break }
            let line = BridgeInstall.installCommand(
                carrying: await self.password(for: watched),
                claudeFolder: LocalChatsFolder.moved(URL(fileURLWithPath: watched.path, isDirectory: true)))
            set(.line(line, copied: copiedAt != nil))
        }
        return .now - stirredAt < environment.patience ? environment.pace : environment.restingPace
    }

    private func rest() -> Duration? {
        looking = nil
        if case .failed = phase { return nil }
        set(.idle)
        return nil
    }

    private func find(for watched: LocalChats) async -> Finding {
        let here = await onLoopback(for: watched)
        if case .server = here { return here }
        if let address = await environment.tailnetAddress(),
            let url = URL(string: "http://\(address):\(HostAddress.bridgePort)"),
            Self.isServer(await environment.probe(url, nil))
        {
            return .server(url, nil)
        }
        return here
    }

    /// What answers at this computer's own port. The line's password goes only to what asks for one.
    private func onLoopback(for watched: LocalChats) async -> Finding {
        let answer = await environment.probe(Self.loopback, nil)
        if Self.isServer(answer) { return .server(Self.loopback, nil) }
        guard case .authFailed = answer else { return .nothing }
        if let password = await environment.password(watched.id),
            Self.isServer(await environment.probe(Self.loopback, password))
        {
            return .server(Self.loopback, password)
        }
        return .locked
    }

    private func password(for watched: LocalChats) async -> String {
        if let kept = await environment.password(watched.id) { return kept }
        let made = BridgeInstall.mintPassword()
        await environment.keepPassword(made, watched.id)
        return made
    }

    private func connect(to server: URL, password: String?) async {
        guard phase != .connecting, let watched = await environment.watched() else { return }
        set(.connecting)
        var profile = watched.profile(on: environment.platform)
        profile.baseURL = server
        switch await environment.save(profile, password) {
        case .saved:
            environment.log("local answer: this computer's server took the place of its folder")
            set(.idle)
        case .needsPro:
            set(.failed(nil))
        case .failed(let reason):
            environment.log("local answer: the server was not saved: \(reason)")
            set(.failed(reason))
        }
        copiedAt = nil
    }

    private func set(_ next: Phase) {
        guard phase != next else { return }
        phase = next
        environment.changed(next)
    }
}
