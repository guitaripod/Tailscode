import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// What the move asks of the client it runs in: the saved servers and the ways to change them.
public struct BridgeMoveEnvironment: Sendable {
    /// How a saved bridge is brought up to date, by a client that can update a server.
    public struct Update: Sendable {
        public typealias Run =
            @Sendable (_ bridgeID: String, _ step: @escaping @Sendable (String) -> Void) async -> String?

        /// Brings the bridge up to date and follows the job, saying each step as it comes. Nil
        /// once it ended well, and nil once the machine has the update and holds it until
        /// nothing runs there (``isHeld``); the sentence of why it did not otherwise.
        public var run: Run
        /// Whether the machine has its update already and only waits for the work running on it
        /// to end. It installs it by itself then, so nobody is asked to press anything.
        public var isHeld: @Sendable (_ bridgeID: String) async -> Bool

        /// Whether the server on the machine installs new versions by itself, because somebody
        /// turned that on there. Such a server is updated for the move with no press: the person
        /// already said it may update unasked, and it still waits for the work running there.
        public var keepsItselfCurrent: @Sendable (_ bridgeID: String) async -> Bool

        public init(
            run: @escaping Run, isHeld: @escaping @Sendable (String) async -> Bool = { _ in false },
            keepsItselfCurrent: @escaping @Sendable (String) async -> Bool = { _ in false }
        ) {
            self.run = run
            self.isHeld = isHeld
            self.keepsItselfCurrent = keepsItselfCurrent
        }
    }

    public struct Server: Sendable, Equatable {
        public var profile: ConnectionProfile
        /// Saved and not connected: it rests after the Pro week.
        public var resting: Bool

        public init(profile: ConnectionProfile, resting: Bool = false) {
            self.profile = profile
            self.resting = resting
        }
    }

    /// Every saved server, the resting ones included.
    public var servers: @Sendable () async -> [Server]
    public var password: @Sendable (_ profileID: String) async -> String?
    /// Saves a server under its id with exactly this password, whether or not one is saved under
    /// that id already. Never a new connection as the Pro limit counts them: the id is one the
    /// device already holds.
    public var replace: @Sendable (ConnectionProfile, _ password: String?) async throws -> Void
    /// Forgets a saved server whose chats are now reached through `survivor`.
    public var remove: @Sendable (_ profileID: String, _ survivor: String) async throws -> Void
    /// The connection to a bridge, nil for an entry that names none.
    public var backend:
        @Sendable (ConnectionProfile, _ password: String?, _ features: [String]?) -> (any CodingAgentBackend)?
    /// A saved server of an agent's own as the move reads it, nil for an entry that names a bridge.
    public var former: @Sendable (ConnectionProfile, _ password: String?) -> (any FormerServer)?
    /// Nil for a client that cannot update a server, where a bridge too old to host an agent is
    /// only waited on.
    public var update: Update?
    /// How long after a look that found a machine holding its update the move looks again by
    /// itself, so the chats follow the update without a press. Nil never looks again.
    public var busyLook: Duration?
    /// Whether two hosts are one machine, nil when that cannot be told now.
    public var sameMachine: @Sendable (String, String) async -> Bool?
    public var pause: @Sendable (Duration) async -> Void
    /// How long a machine is given to answer when the move looks at it. One on the tailnet
    /// answers in well under a second; one that is asleep or out of reach answers nothing until
    /// a request gives up, and a window that has only this machine to show waits on the look.
    public var patience: Duration
    public var now: @Sendable () -> Date
    /// The board changed. Called off the main thread.
    public var changed: @Sendable (BridgeMoveBoard) -> Void
    /// A server's chats were moved, for a client that holds one of them open.
    public var moved: @Sendable (ChatRehoming) -> Void
    public var log: @Sendable (String) -> Void

    public init(
        servers: @escaping @Sendable () async -> [Server],
        password: @escaping @Sendable (String) async -> String?,
        replace: @escaping @Sendable (ConnectionProfile, String?) async throws -> Void,
        remove: @escaping @Sendable (String, String) async throws -> Void,
        backend: @escaping @Sendable (ConnectionProfile, String?, [String]?) -> (any CodingAgentBackend)? = {
            $0.makeBackend(password: $1, features: $2)
        },
        former: @escaping @Sendable (ConnectionProfile, String?) -> (any FormerServer)? = {
            $0.formerServer(password: $1)
        },
        update: Update? = nil,
        sameMachine: @escaping @Sendable (String, String) async -> Bool? = {
            await MachineAddresses.relation($0, $1)
        },
        pause: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
        patience: Duration = .seconds(6),
        busyLook: Duration? = .seconds(60),
        now: @escaping @Sendable () -> Date = { Date() },
        changed: @escaping @Sendable (BridgeMoveBoard) -> Void = { _ in },
        moved: @escaping @Sendable (ChatRehoming) -> Void = { _ in },
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.servers = servers
        self.password = password
        self.replace = replace
        self.remove = remove
        self.backend = backend
        self.former = former
        self.update = update
        self.sameMachine = sameMachine
        self.pause = pause
        self.patience = patience
        self.busyLook = busyLook
        self.now = now
        self.changed = changed
        self.moved = moved
        self.log = log
    }
}

/// The move to one server on a machine.
///
/// A machine used to run one server for each agent (`opencode serve`, omp-bridge, tailscode-server)
/// and the app saved one entry for each. The bridge hosts all three agents now and is the only
/// server the app talks to, so each saved server of an agent's own (a former server) is folded
/// into the bridge on its machine, and nobody is asked to set anything up again:
///
/// - **A bridge is saved for the same machine.** The agent is added to it, the device's pins,
///   drafts and marks follow the chats, and the agent's own entry goes. Nothing is asked. A
///   bridge too old to host the agent is offered its update first, one press that ends in the
///   move; one that installs new versions by itself is updated with no press at all.
/// - **A bridge answers on the machine and nobody saved it.** The agent's entry becomes the
///   bridge's, in place. Nothing is asked.
/// - **The machine has no bridge.** One offer: the app installs it through the terminal the
///   former server lends and reads the pairing link the installer prints, or shows the one
///   command where the former server lends no terminal or no longer answers.
///
/// A look never waits on a machine longer than ``BridgeMoveEnvironment/patience``, and where
/// the machine is all a person's window has to show it ends with the move or with something to
/// press: an offer, or the reason a bridge that is there could not take the chats yet.
///
/// A former server is asked only what the move needs (``FormerServer``). While it answers, its
/// entry is given up only once the bridge is seen to list the chats it lists. Until an entry is
/// moved it shows no chats, because no app reads a former server's any more.
///
/// Once an entry has moved, the bridge is asked to turn the former server's service off on the
/// machine (``MachineAgentHosting/retireFormerServer(of:)``): one server is left running there.
/// Another device of the same person that moves later needs nothing of the former server: a
/// bridge that wants a password this device does not hold gives it for the former server's own
/// (``MachineAgentHosting/key(provingFormerPassword:of:)``), so nobody walks to the machine for
/// a pairing link. A bridge that cannot turn the service off yet is asked again on later looks.
public actor BridgeMove {
    /// Why a machine was left as it is for now.
    public enum Wait: Sendable, Equatable {
        case unreachable
        case tooOld
        case agentNotFound
        case agentNotReady
        case otherChats
        case notSaved
        /// Nothing on the machine answers now, and whether a saved bridge is its own cannot be
        /// told: the next look that reaches it moves it.
        case away
        /// The machine's bridge has its update and holds it until the work running there ends.
        /// It installs it by itself, and the look after that moves the chats.
        case busy

        /// Whether the wait ends without anybody pressing or running anything.
        var endsByItself: Bool { self == .away || self == .busy }
    }

    enum Outcome: Sendable, Equatable {
        case moved
        case waiting(Wait)
    }

    private enum Probe: Sendable {
        case open
        case locked
        case absent
    }

    /// What a look at a machine with no saved bridge ended on.
    private enum Found: Sendable {
        case moved
        case offer(BridgeMoveOffer)
        case silent
    }

    /// Where a bridge listens unless somebody chose otherwise.
    public static let bridgePort = 4098
    /// The first bridge that takes over what omp-bridge knew and answers its former ids.
    static let oldestBridge = [1, 48, 0]
    /// How many of the old server's latest chats the bridge is asked to show, and how many of
    /// them it must: the old server lists a few the bridge leaves out on purpose (the chats its
    /// own readiness check made).
    static let sample = 40
    static let enough = 0.8
    static let listingTries = 15
    static let startTries = 30
    static let shownLines = 6
    /// How many looks a machine that just stopped holding its update is still said to be busy
    /// for: its bridge is restarting on the new build, and the look after that moves the chats.
    static let settlingLooks = 5

    private let environment: BridgeMoveEnvironment
    private let store: BridgeMoveMemoryStore
    private var memory: BridgeMoveMemory
    private var offers: [BridgeMoveOffer] = []
    private var stalled: [BridgeMoveOffer] = []
    private var passing = false
    private var again = false
    private var watching = false
    /// The servers whose bridge was last seen holding its update, with how many looks since
    /// found it neither holding nor moved.
    private var settling: [String: Int] = [:]
    /// The servers whose bridge the move updated with no press since launch: once each, so a
    /// machine that refuses is offered its press instead of being asked over and over.
    private var updatedUnasked: Set<String> = []
    /// What the last look said of each server's fold, so the log says a change and not every look.
    private var lastSaid: [String: String] = [:]
    /// The saved servers whose former server was turned off by a move not yet said in a notice.
    private var retired: Set<String> = []

    public init(environment: BridgeMoveEnvironment, memory store: BridgeMoveMemoryStore = .device) {
        self.environment = environment
        self.store = store
        memory = store.load()
    }

    public var board: BridgeMoveBoard {
        let now = environment.now()
        let isShown = { (offer: BridgeMoveOffer) in
            offer.isRunning || !offer.canWait || !self.memory.isDeclined(offer.id, now: now)
        }
        return BridgeMoveBoard(
            offers: offers.filter(isShown), putOff: offers.filter { !isShown($0) }, stalled: stalled,
            notices: memory.notices)
    }

    /// Looks at every saved server and does what needs nobody. Called at launch, when the saved
    /// servers change and when the app comes back to the front; a call made while one is under
    /// way is answered by one more pass after it.
    public func run() async {
        guard !passing else {
            again = true
            return
        }
        passing = true
        repeat {
            again = false
            await pass()
        } while again
        passing = false
    }

    /// The person took the offer: install through the terminal, or look again after they ran
    /// the command themselves.
    public func take(_ offerID: String) async {
        guard let offer = offers.first(where: { $0.id == offerID }), !offer.isRunning,
            let server = await environment.servers().first(where: { $0.profile.id == offerID })
        else { return }
        memory.declined[offerID] = nil
        set(.running(lines: []), for: offerID)
        let outcome: Outcome?
        switch offer.way {
        case .terminal: outcome = await install(server)
        case .command, .link: outcome = await lookAgain(server)
        case .update: outcome = await update(server)
        case .wait: return await passAgain(for: offerID)
        }
        guard let outcome else { return }
        settle(outcome, for: server)
    }

    /// The moving day's one press: every offer the app can carry out itself, one machine after
    /// another, with a look between them. Two servers on one machine are two offers, and the
    /// first one's install gives the second a bridge to be folded into instead of a second
    /// install beside the first.
    public func takeEverything() async {
        var tried: Set<String> = []
        while let next = offers.first(where: { $0.isPressable && !tried.contains($0.id) }) {
            tried.insert(next.id)
            await take(next.id)
            await settled()
        }
        if !stalled.isEmpty { await settled() }
    }

    /// Waits out a pass under way, then makes one more, so what follows reads the saved servers
    /// as the last move left them.
    private func settled() async {
        while passing {
            await environment.pause(.milliseconds(50))
            await Task.yield()
        }
        await run()
    }

    /// Every notice was read, on the one screen that shows them all.
    public func acknowledgeAll() {
        guard !memory.notices.isEmpty else { return }
        memory.notices = []
        persist()
        publish()
    }

    /// Another try at a move only a look can make: the reason held is let go, so what the next
    /// pass finds stands, whether that is the move, another reason or an offer.
    private func passAgain(for offerID: String) async {
        if let index = offers.firstIndex(where: { $0.id == offerID }) { offers[index].phase = .offered }
        await run()
    }

    public func decline(_ offerID: String) {
        guard offers.first(where: { $0.id == offerID })?.canWait != false else { return }
        memory.declined[offerID] = environment.now()
        persist()
        publish()
    }

    /// Brings back an offer "Not now" was said to, from the server's own settings.
    public func reoffer(_ offerID: String) {
        memory.declined[offerID] = nil
        persist()
        publish()
    }

    public func acknowledge(_ noticeID: String) {
        memory.notices.removeAll { $0.id == noticeID }
        persist()
        publish()
    }

    /// A pairing link was opened. When it is the bridge of a machine this device still reaches
    /// through an agent's own server, that entry becomes the bridge's and its id is the answer:
    /// the link is not a new server to add.
    public func accept(_ link: PairingLink) async -> String? {
        guard link.agent.agentType == .claudeCode else { return nil }
        let servers = await environment.servers().filter { !AgentChatsGate.isScripted($0.profile) }
        for bridge in servers where !bridge.profile.isFormer {
            if await environment.sameMachine(link.host, Self.host(bridge.profile)) == true { return nil }
        }
        for server in servers where AgentChatsGate.isAgentsOwn(server.profile) && !server.resting {
            guard await environment.sameMachine(link.host, Self.host(server.profile)) == true else { continue }
            let candidate = Self.bridgeProfile(replacing: server.profile, port: link.port)
            let outcome = await adopt(server, bridge: candidate, password: link.key, saved: nil)
            settle(outcome, for: server)
            return outcome == .moved ? server.profile.id : nil
        }
        return nil
    }

    private func pass() async {
        let servers = await environment.servers().filter { !AgentChatsGate.isScripted($0.profile) }
        let bridges = servers.filter { !$0.profile.isFormer }
        await settleDebts(with: bridges)
        let showsOtherChats = bridges.contains { !$0.resting }
        var open: [BridgeMoveOffer] = []
        var quiet: [BridgeMoveOffer] = []
        var unasked: [BridgeMoveEnvironment.Server] = []
        for server in servers where AgentChatsGate.isAgentsOwn(server.profile) {
            var partner: BridgeMoveEnvironment.Server?
            var undecided = false
            for bridge in bridges where partner == nil {
                switch await environment.sameMachine(Self.host(bridge.profile), Self.host(server.profile)) {
                case true?: partner = bridge
                case nil: undecided = true
                case false?: break
                }
            }
            if let partner {
                let outcome = await fold(server, into: partner)
                if outcome == .moved {
                    again = true
                    break
                }
                guard case .waiting(var reason) = outcome, !server.resting else { continue }
                if await isBusy(server, bridge: partner, leftFor: reason) { reason = .busy }
                if reason == .tooOld, environment.update != nil, !partner.resting {
                    var update = offer(server, way: .update)
                    update.canWait = showsOtherChats
                    if await updatesUnasked(server, bridge: partner) {
                        update.phase = .running(lines: [])
                        unasked.append(server)
                    }
                    open.append(update)
                } else if showsOtherChats {
                    quiet.append(stalled(server, reason))
                } else {
                    open.append(stalled(server, reason, canWait: false))
                }
            } else if !server.resting {
                switch await look(server, undecided: undecided && showsOtherChats) {
                case .moved: break
                case .silent: quiet.append(stalled(server, .away))
                case .offer(var found):
                    found.canWait = showsOtherChats
                    open.append(found)
                }
            }
        }
        stalled = quiet
        let live = Set(servers.map(\.profile.id))
        settling = settling.filter { live.contains($0.key) }
        lastSaid = lastSaid.filter { live.contains($0.key) }
        memory.declined = memory.declined.filter { live.contains($0.key) }
        offers = open.map { fresh in
            guard fresh.phase == .offered, let held = offers.first(where: { $0.id == fresh.id }),
                held.phase != .offered
            else { return fresh }
            var kept = fresh
            kept.phase = held.phase
            return kept
        }
        persist()
        await declare()
        publish()
        lookAgainWhileBusy()
        for server in unasked {
            Task { await self.updateUnasked(server) }
        }
    }

    /// Whether the move updates a too old bridge itself on this look instead of offering the
    /// press: the server there keeps itself current, no update of this server is under way or
    /// was refused, and the move has not done so since launch.
    private func updatesUnasked(
        _ server: BridgeMoveEnvironment.Server, bridge: BridgeMoveEnvironment.Server
    ) async -> Bool {
        let id = server.profile.id
        guard let update = environment.update, !updatedUnasked.contains(id),
            offers.first(where: { $0.id == id }).map({ $0.phase == .offered }) ?? true,
            await inTime({ await update.keepsItselfCurrent(bridge.profile.id) }) == true
        else { return false }
        updatedUnasked.insert(id)
        return true
    }

    /// The update a look started for a server that keeps itself current, ended the way a press
    /// on its offer ends: in the move, in a wait for the machine, or in the update's refusal
    /// with the press under it.
    private func updateUnasked(_ server: BridgeMoveEnvironment.Server) async {
        environment.log("bridge move: \(server.profile.name) keeps its server current, updating it with no press")
        guard let outcome = await update(server) else { return }
        settle(outcome, for: server)
    }

    /// Whether a server was left where it is only because its machine is busy: its bridge is
    /// too old to host the agent, has its update already and holds it until the work there
    /// ends. A bridge that just stopped holding is restarting on the new build, so for a few
    /// looks it is still read as busy instead of being offered a press nobody needs.
    private func isBusy(
        _ server: BridgeMoveEnvironment.Server, bridge: BridgeMoveEnvironment.Server, leftFor reason: Wait
    ) async -> Bool {
        let id = server.profile.id
        if reason == .tooOld, await holdsItsUpdate(bridge) {
            settling[id] = 0
            return true
        }
        guard let looks = settling[id], looks < Self.settlingLooks, reason == .tooOld || reason == .unreachable
        else {
            settling[id] = nil
            return false
        }
        settling[id] = looks + 1
        return true
    }

    /// Whether a connected bridge already has its update and only waits for the work on its
    /// machine to end, asked through the client's update desk.
    private func holdsItsUpdate(_ bridge: BridgeMoveEnvironment.Server) async -> Bool {
        guard let update = environment.update, !bridge.resting else { return false }
        let id = bridge.profile.id
        return await inTime { await update.isHeld(id) } ?? false
    }

    /// One more look a little later while a machine holds its update, and one after that for
    /// as long as it does: the update lands when the machine goes quiet, and the look that
    /// follows moves its chats with nobody pressing anything.
    private func lookAgainWhileBusy() {
        guard let wait = environment.busyLook, !watching,
            (offers + stalled).contains(where: { $0.wait == .busy })
        else { return }
        watching = true
        let pause = environment.pause
        Task { [weak self] in
            await pause(wait)
            await self?.lookAfterWaiting()
        }
    }

    private func lookAfterWaiting() async {
        watching = false
        await run()
    }

    /// A saved server of an agent's own with a saved bridge on its machine. The entry that
    /// stays is the bridge's, unless the bridge rests and the agent's does not: then the entry
    /// the person still uses becomes the bridge.
    private func fold(
        _ server: BridgeMoveEnvironment.Server, into bridge: BridgeMoveEnvironment.Server
    ) async -> Outcome {
        guard !(server.resting && bridge.resting) else { return .waiting(.unreachable) }
        let password = await environment.password(bridge.profile.id)
        let outcome = await adopt(server, bridge: bridge.profile, password: password, saved: bridge)
        say("\(server.profile.name) [\(server.profile.backend.rawValue)] into its bridge: \(outcome)", of: server)
        if outcome == .moved { note(server, on: bridge.resting ? server.profile : bridge.profile) }
        return outcome
    }

    /// Logs what a look found of a server only when it differs from what the look before found:
    /// a machine waited on for hours is looked at every minute, and says so once.
    private func say(_ line: String, of server: BridgeMoveEnvironment.Server) {
        guard lastSaid[server.profile.id] != line else { return }
        lastSaid[server.profile.id] = line
        environment.log("bridge move: \(line)")
    }

    /// A saved server of an agent's own with no saved bridge on its machine: a bridge that
    /// answers there without a password is taken, and anything else is an offer. The offer is
    /// one press where the former server still answers and lends a terminal, and the command to
    /// run on the machine otherwise. A bridge that answers and cannot take the chats yet (one
    /// still updating itself, an agent it has not found) is said as a move that did not happen,
    /// with its reason and another try. While a saved bridge that shows chats may yet turn out
    /// to be on this machine (`undecided`: the two addresses cannot be compared now) and the
    /// former server is silent, nothing is offered: the next pass folds it or offers it.
    private func look(_ server: BridgeMoveEnvironment.Server, undecided: Bool) async -> Found {
        let former = environment.former(server.profile, await environment.password(server.profile.id))
        if undecided, await inTime({ await former?.answers() }) != true { return .silent }
        async let lends = inTime { await former?.terminals() != nil }
        let candidate = Self.bridgeProfile(replacing: server.profile, port: Self.bridgePort)
        let beside = await probe(candidate, password: nil)
        let lendsTerminal = await lends ?? false
        switch beside {
        case .open:
            return await moveBeside(server, onto: candidate, password: nil)
        case .locked:
            if let key = await key(for: server, of: candidate) {
                return await moveBeside(server, onto: candidate, password: key)
            }
            return .offer(offer(server, way: lendsTerminal ? .terminal : .link))
        case .absent:
            return .offer(offer(server, way: lendsTerminal ? .terminal : .command))
        }
    }

    /// Moves a saved server onto the bridge that answers beside it and lets this device in.
    private func moveBeside(
        _ server: BridgeMoveEnvironment.Server, onto candidate: ConnectionProfile, password: String?
    ) async -> Found {
        let outcome = await adopt(server, bridge: candidate, password: password, saved: nil)
        environment.log("bridge move: \(server.profile.name) onto the bridge beside it: \(outcome)")
        guard case .waiting(let reason) = outcome else {
            note(server, on: server.profile)
            again = true
            return .moved
        }
        return .offer(stalled(server, reason))
    }

    /// The password of a bridge that wants one this device does not hold, given for the
    /// password the device holds for the agent's own server on that machine. Nil where the
    /// device holds none, the bridge takes no such proof or does not answer in time.
    private func key(for server: BridgeMoveEnvironment.Server, of candidate: ConnectionProfile) async -> String? {
        guard let agentID = server.profile.backend.hostedID,
            let held = await environment.password(server.profile.id), !held.isEmpty,
            let hosting = environment.backend(candidate, nil, nil) as? any MachineAgentHosting
        else { return nil }
        let key = await inTime { try? await hosting.key(provingFormerPassword: held, of: agentID) }
        environment.log(
            "bridge move: \(server.profile.name) \(key == nil ? "was given no key" : "was given the bridge's key") for its former password")
        return key
    }

    private func offer(_ server: BridgeMoveEnvironment.Server, way: BridgeMoveOffer.Way) -> BridgeMoveOffer {
        BridgeMoveOffer(
            id: server.profile.id, machine: server.profile.name, agent: server.profile.backend,
            way: way, phase: .offered)
    }

    /// A move a look could not make on a bridge that is there, said with its reason: the person
    /// has nothing to run, and the window may have nothing else to show.
    private func stalled(
        _ server: BridgeMoveEnvironment.Server, _ reason: Wait, canWait: Bool = true
    ) -> BridgeMoveOffer {
        BridgeMoveOffer(
            id: server.profile.id, machine: server.profile.name, agent: server.profile.backend,
            way: .wait,
            phase: .failed(reason: BridgeMoveReading.waiting(reason, agent: server.profile.backend), lines: []),
            canWait: canWait, wait: reason)
    }

    /// The answer of a machine that gives one in time, nil for one that does not. The question
    /// is dropped at the deadline, so nothing goes on waiting behind the look.
    private func inTime<Answer: Sendable>(_ ask: @escaping @Sendable () async -> Answer?) async -> Answer? {
        let patience = environment.patience
        return await withTaskGroup(of: Answer?.self) { group in
            group.addTask { await ask() }
            group.addTask {
                try? await Task.sleep(for: patience)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Runs the installer on the machine through the terminal its server lends, reads the
    /// pairing link, waits for the bridge to answer and moves onto it.
    private func install(_ server: BridgeMoveEnvironment.Server) async -> Outcome? {
        let id = server.profile.id
        let former = environment.former(server.profile, await environment.password(id))
        guard let terminal = await former?.terminals() else { return .waiting(.unreachable) }
        let ending: BridgeMoveCommands.Ending
        do {
            ending = try await telling(id) { said in
                try await TerminalCommand.run(
                    BridgeMoveCommands.installAndPair, through: terminal, timeout: .seconds(900), progress: said,
                    ending: BridgeMoveCommands.ending)
            }
        } catch let failure as TerminalCommand.Failure {
            let timedOut: Bool
            if case .timedOut = failure { timedOut = true } else { timedOut = false }
            fail(id, timedOut ? BridgeMoveReading.timedOut : BridgeMoveReading.noLink, lines: failure.lastLines)
            return nil
        } catch {
            fail(id, BridgeMoveReading.noLink, lines: [])
            return nil
        }
        guard case .link(let link) = ending else {
            fail(id, BridgeMoveReading.noLink, lines: shownLines(of: id))
            return nil
        }
        environment.log("bridge move: \(server.profile.name) installed, \(ConnectLink.logLine(link))")
        let candidate = Self.bridgeProfile(replacing: server.profile, port: link.port)
        guard await answers(candidate, password: link.key) else { return .waiting(.unreachable) }
        return await adopt(server, bridge: candidate, password: link.key, saved: nil)
    }

    /// Brings the bridge saved for the machine up to date through the client's own update desk,
    /// then lets a pass fold the server into it. A job that did not end well is said with the
    /// update's own sentence, and nothing was changed here.
    private func update(_ server: BridgeMoveEnvironment.Server) async -> Outcome? {
        let id = server.profile.id
        guard let install = environment.update, let bridge = await partner(of: server) else {
            return .waiting(.tooOld)
        }
        environment.log("bridge move: updating the bridge of \(server.profile.name)")
        let refusal = await telling(id) { await install.run(bridge.profile.id, $0) }
        if let refusal {
            fail(id, refusal, lines: [])
            return nil
        }
        await passAgain(for: id)
        return nil
    }

    /// The saved bridge on the machine of a saved server of an agent's own.
    private func partner(of server: BridgeMoveEnvironment.Server) async -> BridgeMoveEnvironment.Server? {
        let host = Self.host(server.profile)
        let bridges = await environment.servers().filter {
            !$0.profile.isFormer && !AgentChatsGate.isScripted($0.profile)
        }
        for bridge in bridges where await environment.sameMachine(Self.host(bridge.profile), host) == true {
            return bridge
        }
        return nil
    }

    /// The person says they ran the command on the machine themselves. The installer gives the
    /// bridge a password, so what is left to do is open the link it printed: the offer becomes
    /// that one, with the line that prints the link again.
    private func lookAgain(_ server: BridgeMoveEnvironment.Server) async -> Outcome? {
        let candidate = Self.bridgeProfile(replacing: server.profile, port: Self.bridgePort)
        switch await probe(candidate, password: nil) {
        case .open:
            return await adopt(server, bridge: candidate, password: nil, saved: nil)
        case .locked:
            if let key = await key(for: server, of: candidate) {
                return await adopt(server, bridge: candidate, password: key, saved: nil)
            }
            turn(server.profile.id, to: .link)
            return nil
        case .absent:
            return .waiting(.unreachable)
        }
    }

    private func settle(_ outcome: Outcome, for server: BridgeMoveEnvironment.Server) {
        switch outcome {
        case .moved:
            offers.removeAll { $0.id == server.profile.id }
            note(server, on: server.profile)
            Task { await self.run() }
        case .waiting(let reason):
            fail(
                server.profile.id, BridgeMoveReading.waiting(reason, agent: server.profile.backend),
                lines: shownLines(of: server.profile.id))
        }
    }

    /// Moves one saved server's chats onto a bridge, which is the heart of every road: the agent
    /// is added to the bridge, the bridge is seen to list the chats the former server lists, what
    /// this device kept about them follows, and the saved servers are changed last.
    private func adopt(
        _ server: BridgeMoveEnvironment.Server, bridge profile: ConnectionProfile, password: String?,
        saved: BridgeMoveEnvironment.Server?
    ) async -> Outcome {
        guard let agentID = server.profile.backend.hostedID else { return .waiting(.agentNotFound) }
        let features = Array(Set(ClientFeatures.declared + [ClientFeatures.agentSessions])).sorted()
        guard let bridge = environment.backend(profile, password, features),
            let health = await inTime({ try? await bridge.health() }), health.healthy
        else { return .waiting(.unreachable) }
        guard Self.isCurrent(health.version), bridge.capabilities.listsAgentSessions,
            let hosting = bridge as? any MachineAgentHosting
        else { return .waiting(.tooOld) }
        if let wait = await ready(agentID, on: hosting) { return .waiting(wait) }
        let former = (try? await hosting.formerIDs(of: agentID)) ?? [:]
        let old = environment.former(server.profile, await environment.password(server.profile.id))
        guard await lists(bridge, agentID: agentID, theChatsOf: old, former: former) else {
            return .waiting(.otherChats)
        }
        let models = (try? await bridge.availableModels()) ?? []
        let stays = saved.map { $0.resting && !server.resting ? server.profile.id : $0.profile.id }
            ?? server.profile.id
        var kept = saved.flatMap { stays == $0.profile.id ? $0.profile : nil } ?? profile
        kept.id = stays
        if stays == server.profile.id { kept.name = server.profile.name }
        let move = ChatRehoming(
            from: server.profile.id, to: stays, sessions: former, name: kept.name, agentID: agentID,
            models: models)
        do {
            if stays == server.profile.id { try await environment.replace(kept, password) }
            DeviceShelves.rehome(move)
            if let saved, saved.profile.id != stays {
                DeviceShelves.rehome(
                    ChatRehoming(
                        from: saved.profile.id, to: stays, name: kept.name, agentID: agentID, models: models))
                try await environment.remove(saved.profile.id, stays)
            }
            if stays != server.profile.id { try await environment.remove(server.profile.id, stays) }
        } catch {
            environment.log("bridge move: saving \(server.profile.name) failed: \(error.localizedDescription)")
            return .waiting(.notSaved)
        }
        MarkOffers.forget([stays])
        environment.moved(move)
        await retire(agentID, on: hosting, debt: BridgeMoveDebt(
            bridge: stays, agent: agentID, from: server.profile.id, since: environment.now()))
        return .moved
    }

    /// Asks the bridge to turn the agent's own server off on its machine, now that this device
    /// reaches the agent through the bridge. What could not be done now is owed.
    private func retire(_ agentID: String, on hosting: any MachineAgentHosting, debt: BridgeMoveDebt) async {
        memory.owed.removeAll { $0.bridge == debt.bridge && $0.agent == debt.agent }
        let state = await inTime { try? await hosting.retireFormerServer(of: agentID) }
        environment.log("bridge move: the former server of \(agentID): \(state.map(\.rawValue) ?? "not asked")")
        guard let state, state.isSettled else {
            memory.owed.append(debt)
            return
        }
        if state == .off, let from = debt.from { retired.insert(from) }
    }

    /// Asks again about every former server still to be turned off. A debt whose bridge is no
    /// longer saved, or that is a month old, is let go.
    private func settleDebts(with bridges: [BridgeMoveEnvironment.Server]) async {
        guard !memory.owed.isEmpty else { return }
        let now = environment.now()
        var left: [BridgeMoveDebt] = []
        for debt in memory.owed where now.timeIntervalSince(debt.since) < BridgeMoveMemory.owedFor {
            guard let bridge = bridges.first(where: { $0.profile.id == debt.bridge }) else { continue }
            let password = await environment.password(debt.bridge)
            guard !bridge.resting,
                let hosting = environment.backend(bridge.profile, password, nil) as? any MachineAgentHosting,
                let state = await inTime({ try? await hosting.retireFormerServer(of: debt.agent) }),
                state.isSettled
            else {
                left.append(debt)
                continue
            }
            environment.log("bridge move: the former server of \(debt.agent): \(state.rawValue)")
            guard state == .off, let index = memory.notices.firstIndex(where: { $0.from == debt.from }) else {
                continue
            }
            memory.notices[index].retired = true
        }
        memory.owed = left
    }

    /// Adds the agent to the bridge where it is not yet, and waits for the bridge's own check of
    /// it. Nil when it is ready.
    private func ready(_ agentID: String, on hosting: any MachineAgentHosting) async -> Wait? {
        guard
            var agent = (try? await hosting.machineAgents(refreshBrains: false))?.agents
                .first(where: { $0.id == agentID })
        else { return .agentNotFound }
        if !agent.added {
            guard let added = try? await hosting.addAgent(agentID) else { return .agentNotReady }
            agent = added
        }
        var tries = 0
        while agent.state == .checking || agent.state == .installing, tries < Self.startTries {
            await environment.pause(.seconds(1))
            agent = (try? await hosting.checkAgent(agentID)) ?? agent
            tries += 1
        }
        return agent.added && agent.state == .ready ? nil : .agentNotReady
    }

    /// Whether the bridge lists, as this agent's, the chats the former server lists. The bridge
    /// reads an agent's list when first asked, so the first answers may be short. A former
    /// server that no longer answers has nothing to compare: its entry shows no chats as it is,
    /// so it is moved onto what the bridge holds.
    private func lists(
        _ bridge: any CodingAgentBackend, agentID: String, theChatsOf old: (any FormerServer)?,
        former: [String: String]
    ) async -> Bool {
        guard let old, await old.answers() else { return true }
        guard let theirs = try? await old.newestChats(Self.sample) else { return false }
        let wanted = theirs.map { former[$0] ?? $0 }
        guard !wanted.isEmpty else { return true }
        for attempt in 0..<Self.listingTries {
            if attempt > 0 { await environment.pause(.seconds(1)) }
            guard let rows = try? await bridge.listSessions() else { continue }
            let shown = Set(rows.filter { $0.agentID == agentID }.map(\.id))
            let found = wanted.filter(shown.contains).count
            if Double(found) >= Double(wanted.count) * Self.enough { return true }
        }
        return false
    }

    private func probe(_ profile: ConnectionProfile, password: String?) async -> Probe {
        guard let bridge = environment.backend(profile, password, nil) else { return .absent }
        let answer: Probe? = await inTime {
            do {
                return try await bridge.health().healthy ? .open : .absent
            } catch AgentError.http(let status, _) where status == 401 || status == 403 {
                return .locked
            } catch {
                return .absent
            }
        }
        return answer ?? .absent
    }

    /// A service just installed takes a moment to listen.
    private func answers(_ profile: ConnectionProfile, password: String?) async -> Bool {
        for attempt in 0..<Self.startTries {
            if attempt > 0 { await environment.pause(.seconds(1)) }
            if await probe(profile, password: password) == .open { return true }
        }
        return false
    }

    /// Writes down that a server's chats moved, and takes its offer off the board with it: no
    /// board ever shows a machine as both moved and asking.
    private func note(_ server: BridgeMoveEnvironment.Server, on kept: ConnectionProfile) {
        memory.notices.removeAll { $0.id == kept.id && $0.agent == server.profile.backend }
        memory.notices.append(
            BridgeMoveNotice(
                id: kept.id, machine: kept.name, agent: server.profile.backend, from: server.profile.id,
                retired: retired.remove(server.profile.id) == nil ? nil : true))
        memory.declined[server.profile.id] = nil
        offers.removeAll { $0.id == server.profile.id }
        persist()
        publish()
    }

    /// Runs what says how far it has come. Its lines are shown in the order they were said, and all of them
    /// before its answer is looked at: the last line of an installer that failed is the reason it did.
    private func telling<Answer: Sendable>(
        _ id: String, _ run: (@escaping @Sendable (String) -> Void) async throws -> Answer
    ) async rethrows -> Answer {
        let (steps, said) = AsyncStream.makeStream(of: String.self)
        let showing = Task { [weak self] in
            for await step in steps { await self?.progress(step, for: id) }
        }
        do {
            let answer = try await run { said.yield($0) }
            said.finish()
            await showing.value
            return answer
        } catch {
            said.finish()
            await showing.value
            throw error
        }
    }

    private func progress(_ line: String, for id: String) {
        guard let index = offers.firstIndex(where: { $0.id == id }),
            case .running(let lines) = offers[index].phase, lines.last != line
        else { return }
        offers[index].phase = .running(lines: Array((lines + [line]).suffix(Self.shownLines)))
        publish()
    }

    private func shownLines(of id: String) -> [String] {
        guard case .running(let lines)? = offers.first(where: { $0.id == id })?.phase else { return [] }
        return lines
    }

    private func set(_ phase: BridgeMoveOffer.Phase, for id: String) {
        guard let index = offers.firstIndex(where: { $0.id == id }) else { return }
        offers[index].phase = phase
        publish()
    }

    private func turn(_ id: String, to way: BridgeMoveOffer.Way) {
        guard let index = offers.firstIndex(where: { $0.id == id }) else { return }
        offers[index].way = way
        offers[index].phase = .offered
        publish()
    }

    private func fail(_ id: String, _ reason: String, lines: [String]) {
        environment.log("bridge move: \(id) not moved: \(reason)")
        set(.failed(reason: reason, lines: lines), for: id)
    }

    private func persist() { store.save(memory) }

    private func publish() { environment.changed(board) }

    private func declare() async {
        AgentChatsGate.declare(for: await environment.servers().map(\.profile))
    }

    static func host(_ profile: ConnectionProfile) -> String { profile.baseURL.host ?? "" }

    /// The saved server as the bridge on the same machine: the same entry, name and host, with
    /// the bridge's port and the bridge's sign-in name.
    static func bridgeProfile(replacing profile: ConnectionProfile, port: Int) -> ConnectionProfile {
        var address = URLComponents()
        address.scheme = "http"
        address.host = profile.baseURL.host
        address.port = port
        return ConnectionProfile(
            id: profile.id, name: profile.name, backend: .claudeCode,
            baseURL: address.url ?? profile.baseURL, username: "claude")
    }

    /// Whether a bridge is new enough to be moved onto. A version that does not read as numbers
    /// (a build from a working tree) is taken as current.
    static func isCurrent(_ version: String?) -> Bool {
        guard let version else { return false }
        let numbers = version.split(whereSeparator: { !$0.isNumber && $0 != "." }).first ?? ""
        let parts = numbers.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3 else { return true }
        return !parts.lexicographicallyPrecedes(oldestBridge)
    }
}
