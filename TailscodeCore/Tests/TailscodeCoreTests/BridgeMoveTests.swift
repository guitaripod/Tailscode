import AgentTestSupport
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Testing

@testable import TailscodeCore

/// The saved servers of one device and the machines behind them, scripted: what the move may
/// read and change, and a record of what it did.
final class MoveWorld: @unchecked Sendable {
    static let studio = "studio.example.ts.net"
    static let studioAddress = "100.64.0.7"
    static let attic = "attic.example.ts.net"

    private let lock = NSLock()
    private var saved: [BridgeMoveEnvironment.Server] = []
    private var passwords: [String: String] = [:]
    private var backends: [String: MockBackend] = [:]
    private var doors: [String: (key: String, door: MockBackend)] = [:]
    private var machines = [studio: "studio", studioAddress: "studio", attic: "attic"]
    private var memory = BridgeMoveMemory()
    private var boardsSeen: [BridgeMoveBoard] = []
    private var movesMade: [ChatRehoming] = []
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var savingFails = false
    private var updater: BridgeMoveEnvironment.Update?

    var servers: [BridgeMoveEnvironment.Server] { lock.withLock { saved } }
    var profiles: [ConnectionProfile] { servers.map(\.profile) }
    var moves: [ChatRehoming] { lock.withLock { movesMade } }
    var kept: BridgeMoveMemory { lock.withLock { memory } }

    func profile(_ id: String) -> ConnectionProfile? { profiles.first { $0.id == id } }
    func password(_ id: String) -> String? { lock.withLock { passwords[id] } }

    func save(
        _ id: String, _ backend: AgentType, host: String, port: Int, name: String = "Studio",
        password: String? = nil, resting: Bool = false
    ) {
        let profile = ConnectionProfile(
            id: id, name: name, backend: backend, baseURL: URL(string: "http://\(host):\(port)")!,
            username: backend == .claudeCode ? "claude" : "opencode")
        lock.withLock {
            saved.append(BridgeMoveEnvironment.Server(profile: profile, resting: resting))
            passwords[id] = password
        }
    }

    func serve(_ backend: MockBackend, at host: String, _ port: Int) {
        lock.withLock { backends["\(host):\(port)"] = backend }
    }

    /// Puts what is served at an address behind a password: a device that does not hold `key`
    /// is answered by `door`, which says nothing of the machine.
    func lock(_ host: String, _ port: Int, with key: String, door: MockBackend) {
        lock.withLock { doors["\(host):\(port)"] = (key, door) }
    }

    func stopServing(_ host: String, _ port: Int) { lock.withLock { backends["\(host):\(port)"] = nil } }

    func forget(machine host: String) { lock.withLock { machines[host] = nil } }
    func advance(days: Double) { lock.withLock { clock = clock.addingTimeInterval(days * 86_400) } }
    func failSaving() { lock.withLock { savingFails = true } }
    /// Gives the world an update desk: what a press on an update does, whether the bridge is
    /// asked to be holding its update until its machine is free, and whether it updates itself.
    func update(
        held: @escaping @Sendable (String) async -> Bool = { _ in false },
        keepsItselfCurrent: Bool = false,
        with run: @escaping BridgeMoveEnvironment.Update.Run
    ) {
        lock.withLock {
            updater = BridgeMoveEnvironment.Update(
                run: run, isHeld: held, keepsItselfCurrent: { _ in keepsItselfCurrent })
        }
    }
    var boards: [BridgeMoveBoard] { lock.withLock { boardsSeen } }

    var store: BridgeMoveMemoryStore {
        BridgeMoveMemoryStore(
            load: { [self] in lock.withLock { memory } },
            save: { [self] next in lock.withLock { memory = next } })
    }

    func engine() -> BridgeMove {
        BridgeMove(environment: environment(), memory: store)
    }

    func environment() -> BridgeMoveEnvironment {
        BridgeMoveEnvironment(
            servers: { [self] in servers },
            password: { [self] id in password(id) },
            replace: { [self] profile, password in
                try lock.withLock {
                    if savingFails { throw AgentError.server("the keychain is locked") }
                    passwords[profile.id] = password
                    if let index = saved.firstIndex(where: { $0.profile.id == profile.id }) {
                        saved[index].profile = profile
                    } else {
                        saved.append(BridgeMoveEnvironment.Server(profile: profile))
                    }
                }
            },
            remove: { [self] id, _ in
                try lock.withLock {
                    if savingFails { throw AgentError.server("the keychain is locked") }
                    saved.removeAll { $0.profile.id == id }
                    passwords[id] = nil
                }
            },
            backend: { [self] profile, password, _ in
                profile.isFormer ? nil : answering(at: profile, holding: password)
            },
            former: { [self] profile, _ in
                profile.isFormer ? DialectFormerServer(answering(at: profile, holding: nil)) : nil
            },
            update: lock.withLock { updater },
            sameMachine: { [self] host, other in
                lock.withLock {
                    guard let one = machines[host], let two = machines[other] else { return nil }
                    return one == two
                }
            },
            pause: { _ in },
            busyLook: nil,
            now: { [self] in lock.withLock { clock } },
            changed: { [self] board in lock.withLock { boardsSeen.append(board) } },
            moved: { [self] move in lock.withLock { movesMade.append(move) } })
    }

    /// What answers at a saved entry's address: the scripted server there, or nothing.
    private func answering(at profile: ConnectionProfile, holding password: String?) -> MockBackend {
        let address = "\(profile.baseURL.host ?? ""):\(profile.baseURL.port ?? 0)"
        return lock.withLock {
            if let door = doors[address], door.key != password { return door.door }
            return backends[address]
        } ?? MockBackend(healthFailure: .connection("Could not connect to the server."))
    }

    /// The door of a bridge that wants a password: it answers nothing but the one question
    /// asked before signing in, the bridge's key for an agent's former password.
    static func door(key: String, forFormerPassword password: String, of agent: String = "opencode") -> MockBackend {
        let door = bridge(agent: agent, chats: [], failure: .http(status: 401, body: ""))
        door.hold(key: key, forFormerPassword: password, of: agent)
        return door
    }

    static func wait<Value: Sendable>(_ read: @Sendable () -> Value?) async -> Value? {
        for _ in 0..<600 {
            if let value = read() { return value }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return nil
    }

    static func chat(_ id: String, _ type: AgentType = .openCode, agent: String? = nil, minutes: Double = 0) -> AgentSession {
        AgentSession(
            id: id, agentType: type, title: "Chat \(id)",
            createdAt: Date(timeIntervalSince1970: 1_799_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_799_000_000 + minutes * 60),
            agentID: agent, isImported: agent == nil ? nil : true)
    }

    /// An agent's own server holding these chats, lending a terminal that answers the
    /// installer's line with `installer` when it lends one.
    static func ownServer(
        _ type: AgentType = .openCode, chats: [String], installer: String? = nil, terminal: Bool = true
    ) -> MockBackend {
        MockBackend(
            agentType: type, sessions: chats.enumerated().map { chat($1, type, minutes: Double($0)) },
            terminals: terminal
                ? MockTerminalWorld(answers: installer.map { [BridgeMoveCommands.installAndPair: $0] } ?? [:])
                : nil)
    }

    /// A bridge that found an agent on its machine and lists these chats as that agent's.
    static func bridge(
        agent: String = "opencode", added: Bool = false, state: MachineAgent.State = .notAdded,
        chats: [String], own: [String] = ["claude-1"], version: String = "1.48.0", found: Bool = true,
        former: [String: String] = [:], failure: AgentError? = nil
    ) -> MockBackend {
        let hosted = MachineAgent(
            id: agent, name: agent == "omp" ? "Oh My Pi" : "opencode", source: "found", added: added,
            state: state,
            models: [MachineAgent.Choice(id: "anthropic/claude-sonnet-5", name: "anthropic/Claude Sonnet 5")])
        let backend = MockBackend(
            agentType: .claudeCode,
            sessions: own.map { chat($0, .claudeCode) } + chats.map { chat($0, .claudeCode, agent: agent) },
            models: [ModelInfo(id: "fable", name: "Fable", providerID: "claude")],
            health: ServerHealth(healthy: true, version: version), healthFailure: failure,
            capabilities: BackendCapabilities(
                supportsFileBrowsing: true, supportsDiffs: false, supportsPermissions: true,
                supportsMultipleSessions: true, supportsModelSelection: true, supportsAttachments: true,
                supportsSessionMarks: true, supportsMachineAgents: true, listsAgentSessions: true,
                supportsTerminals: true),
            machineAgents: MachineAgentsReport(agents: found ? [hosted] : [], brains: []))
        backend.hold(formerIDs: former, of: agent)
        return backend
    }

    static func link(port: Int = 4198, key: String? = "k3y-from-the-installer") -> PairingLink {
        PairingLink(host: studio, port: port, agent: .claude, name: "Studio", key: key)!
    }
}

/// An agent's own server on a machine that is asleep or out of reach: every question hangs
/// until whoever asked gives up.
struct SilentFormerServer: FormerServer {
    func answers() async -> Bool {
        try? await Task.sleep(for: .seconds(60))
        return false
    }

    func newestChats(_ limit: Int) async throws -> [String] {
        try await Task.sleep(for: .seconds(60))
        return []
    }

    func terminals() async -> (any TerminalHost)? {
        try? await Task.sleep(for: .seconds(60))
        return nil
    }
}

/// Every road from a server per agent to one bridge, one test for each kind of setup a person
/// may have saved (docs/one-bridge.md §4), and what must never happen on any of them: a chat
/// listed twice, an entry given up before the bridge shows its chats, a pin or a draft left
/// behind.
extension DeviceStores {
    @Suite("The move to one server on a machine")
    struct BridgeMoveTests {
        private func world() -> MoveWorld {
            ChatRehomingTests.fresh()
            ClientFeatures.declare([], to: [])
            return MoveWorld()
        }

        private func asksForAgentChats(_ profile: ConnectionProfile?) -> Bool {
            guard let profile else { return false }
            return ClientFeatures.declared(to: profile.baseURL).contains(ClientFeatures.agentSessions)
        }

        @Test("A bridge and opencode saved for one machine: opencode is folded into the bridge and nothing is asked")
        func foldsOpencode() async throws {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098, password: "bridge-key")
            world.save("oc", .openCode, host: MoveWorld.studioAddress, port: 4096, name: "studio opencode")
            let bridge = MoveWorld.bridge(chats: ["ses_a", "ses_b"])
            world.serve(bridge, at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a", "ses_b"]), at: MoveWorld.studioAddress, 4096)
            SessionPinStore.adopt(order: ["oc/ses_a"], stamps: ["oc/ses_a": 10])
            DraftStore.record("half a thought", for: .chat(profileID: "oc", sessionID: "ses_b"))
            ModelPreferenceStore.setGlobalModel(
                ModelSelection(providerID: "anthropic", modelID: "claude-sonnet-5"), forContextID: "oc")
            MarkOffers.record(["bridge"])

            let move = world.engine()
            await move.run()

            #expect(world.profiles.map(\.id) == ["bridge"])
            #expect(world.password("bridge") == "bridge-key")
            let agent = try #require(try await bridge.machineAgents(refreshBrains: false)?.agents.first)
            #expect(agent.added)
            #expect(SessionPinStore.all() == ["bridge/ses_a"])
            #expect(DraftStore.text(for: .chat(profileID: "bridge", sessionID: "ses_b")) == "half a thought")
            #expect(
                ModelPreferenceStore.globalModel(forContextID: "bridge")
                    == ModelSelection(providerID: "opencode", modelID: "anthropic/claude-sonnet-5"))
            #expect(!MarkOffers.made().contains("bridge"))
            #expect(asksForAgentChats(world.profile("bridge")))
            let board = await move.board
            #expect(board.offers.isEmpty)
            #expect(board.notices == [BridgeMoveNotice(id: "bridge", machine: "Studio", agent: .openCode, from: "oc")])
            #expect(world.moves.map(\.from) == ["oc"])
        }

        @Test("A bridge and omp-bridge saved for one machine: what was kept under omp-bridge's ids follows to Oh My Pi's")
        func foldsOmpBridge() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("pi", .omp, host: MoveWorld.studio, port: 4099, password: "omp-key")
            let former = ["A1B2-RECORD": "0199-session"]
            world.serve(
                MoveWorld.bridge(agent: "omp", chats: ["0199-session", "0200-session"], former: former),
                at: MoveWorld.studio, 4098)
            world.serve(
                MoveWorld.ownServer(.omp, chats: ["A1B2-RECORD", "0200-session"]), at: MoveWorld.studio, 4099)
            DraftStore.record("to the pi", for: .chat(profileID: "pi", sessionID: "A1B2-RECORD"))
            ArchivedChatStore.adopt(add: ["pi/A1B2-RECORD"], remove: [])

            await world.engine().run()

            #expect(world.profiles.map(\.id) == ["bridge"])
            #expect(DraftStore.text(for: .chat(profileID: "bridge", sessionID: "0199-session")) == "to the pi")
            #expect(ArchivedChatStore.all() == ["bridge/0199-session"])
        }

        @Test("A bridge that answers on the machine and nobody saved: the opencode entry becomes the bridge's, in place")
        func takesTheUnsavedBridge() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096, password: "opencode-key")
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            SessionPinStore.adopt(order: ["oc/ses_a"], stamps: ["oc/ses_a": 10])

            let move = world.engine()
            await move.run()

            let now = try #require(world.profile("oc"))
            #expect(world.profiles.count == 1)
            #expect(now.backend == .claudeCode)
            #expect(now.baseURL.absoluteString == "http://studio.example.ts.net:4098")
            #expect(now.username == "claude")
            #expect(now.name == "Studio")
            #expect(world.password("oc") == nil)
            #expect(SessionPinStore.all() == ["oc/ses_a"])
            #expect(asksForAgentChats(now))
            #expect(await move.board.notices.map(\.id) == ["oc"])
        }

        @Test("A machine with no bridge: one press installs it through the old server's terminal and moves onto it")
        func installsThroughTheTerminal() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096, password: "opencode-key")
            let printed = "Checking this computer:\n  Tailscale: connected\nInstalled tailscode-server 1.48.0\n\nTAILSCODE-PAIR \(MoveWorld.link().url.absoluteString)"
            world.serve(MoveWorld.ownServer(chats: ["ses_a"], installer: printed), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4198)
            DraftStore.record("half a thought", for: .chat(profileID: "oc", sessionID: "ses_a"))

            let move = world.engine()
            await move.run()
            let offer = try #require(await move.board.offers.first)
            #expect(offer.id == "oc")
            #expect(offer.way == .terminal)
            #expect(offer.phase == .offered)
            #expect(world.profile("oc")?.backend == .openCode)

            await move.take("oc")

            let now = try #require(world.profile("oc"))
            #expect(now.backend == .claudeCode)
            #expect(now.baseURL.absoluteString == "http://studio.example.ts.net:4198")
            #expect(world.password("oc") == "k3y-from-the-installer")
            #expect(DraftStore.text(for: .chat(profileID: "oc", sessionID: "ses_a")) == "half a thought")
            let board = await move.board
            #expect(board.offers.isEmpty)
            #expect(board.notices.map(\.agent) == [.openCode])
        }

        @Test("An installer that does not end on a pairing link leaves everything as it was, and says so")
        func installFails() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(
                MoveWorld.ownServer(chats: ["ses_a"], installer: "curl: (6) Could not resolve host\n\nTAILSCODE-FAILED"),
                at: MoveWorld.studio, 4096)

            let move = world.engine()
            await move.run()
            await move.take("oc")

            #expect(world.profile("oc")?.backend == .openCode)
            let offer = try #require(await move.board.offers.first)
            guard case .failed(let reason, let lines) = offer.phase else {
                Issue.record("expected a failed offer, got \(offer.phase)")
                return
            }
            #expect(reason == BridgeMoveReading.noLink)
            #expect(lines.contains("curl: (6) Could not resolve host"))
            #expect(BridgeMoveReading.primary(offer) == "Try again")
        }

        @Test("A server that lends no terminal: the offer is the command, and the move follows once the person ran it")
        func commandWhereNoTerminal() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"], terminal: false), at: MoveWorld.studio, 4096)

            let move = world.engine()
            await move.run()
            var offer = try #require(await move.board.offers.first)
            #expect(offer.way == .command)
            #expect(BridgeMoveReading.command(offer) == BridgeInstall.installCommand)

            await move.take("oc")
            offer = try #require(await move.board.offers.first)
            #expect(offer.phase == .failed(reason: BridgeMoveReading.notAnswering, lines: []))
            #expect(world.profile("oc")?.backend == .openCode)

            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            await move.take("oc")
            #expect(world.profile("oc")?.backend == .claudeCode)
            #expect(await move.board.offers.isEmpty)
        }

        @Test("The installer gives the bridge a password: I ran it turns the offer into the link to open, and the link moves the entry")
        func commandThenItsLink() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"], terminal: false), at: MoveWorld.studio, 4096)

            let move = world.engine()
            await move.run()
            world.serve(
                MoveWorld.bridge(chats: ["ses_a"], failure: .http(status: 401, body: "")),
                at: MoveWorld.studio, 4098)
            await move.take("oc")
            let offer = try #require(await move.board.offers.first)
            #expect(offer.way == .link)
            #expect(offer.phase == .offered)
            #expect(BridgeMoveReading.command(offer) == BridgeMoveCommands.pair)
            #expect(world.profile("oc")?.backend == .openCode)

            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            #expect(await move.accept(MoveWorld.link(port: 4098, key: "paired-key")) == "oc")
            #expect(world.profile("oc")?.backend == .claudeCode)
            #expect(world.password("oc") == "paired-key")
            #expect(await move.board.offers.isEmpty)
        }

        @Test("A bridge that wants a password this device does not hold, and no terminal: its pairing link moves the entry")
        func lockedBridgeTakesItsLink() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studioAddress, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"], terminal: false), at: MoveWorld.studioAddress, 4096)
            world.serve(
                MoveWorld.bridge(chats: ["ses_a"], failure: .http(status: 401, body: "")),
                at: MoveWorld.studioAddress, 4098)

            let move = world.engine()
            await move.run()
            let offer = try #require(await move.board.offers.first)
            #expect(offer.way == .link)
            #expect(BridgeMoveReading.command(offer) == BridgeMoveCommands.pair)
            #expect(BridgeMoveReading.primary(offer) == nil)

            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studioAddress, 4098)
            let taken = await move.accept(MoveWorld.link(port: 4098, key: "paired-key"))

            #expect(taken == "oc")
            #expect(world.profile("oc")?.backend == .claudeCode)
            #expect(world.profile("oc")?.baseURL.host == MoveWorld.studioAddress)
            #expect(world.password("oc") == "paired-key")
        }

        @Test("A pairing link for a machine with nothing to move is an ordinary link")
        func otherLinksAreLeftAlone() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.attic, port: 4096)
            let move = world.engine()
            #expect(await move.accept(MoveWorld.link()) == nil)
            #expect(world.profiles.map(\.backend) == [.claudeCode, .openCode])
        }

        @Test("A bridge on another machine is not the opencode server's bridge, and is asked for its own agents' chats")
        func bridgeElsewhere() async throws {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.attic, port: 4098, name: "Attic")
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_z"]), at: MoveWorld.attic, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)

            let move = world.engine()
            await move.run()

            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
            #expect(asksForAgentChats(world.profile("bridge")))
            #expect(await move.board.offers.map(\.id) == ["oc"])
        }

        @Test("While it cannot be told whether two servers share a machine and the former one is silent, nothing is folded and nothing is offered")
        func machineUnknown() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: "studio", port: 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)

            let move = world.engine()
            await move.run()

            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
            #expect(await move.board.isEmpty)
        }

        @Test("A former server that answers where the machines cannot be compared is offered its move")
        func machineUnknownButAnswering() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: "studio", port: 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: "studio", 4096)

            let move = world.engine()
            await move.run()

            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
            let offer = await move.board.offers.first
            #expect(offer?.id == "oc")
            #expect(offer?.canWait == true)
        }

        @Test("An entry is kept while the bridge has not found the agent")
        func agentNotFound() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.bridge(chats: [], found: false), at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            SessionPinStore.adopt(order: ["oc/ses_a"], stamps: [:])

            let move = world.engine()
            await move.run()

            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
            #expect(SessionPinStore.all() == ["oc/ses_a"])
            #expect(await move.board.isEmpty)
        }

        @Test("An entry is kept while the agent is not ready on the bridge")
        func agentNotReady() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(
                MoveWorld.bridge(added: true, state: .needsSignIn, chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            await world.engine().run()
            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
        }

        @Test("An entry is kept when the bridge's agent holds other chats than the server the device talks to")
        func otherChats() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_x", "ses_y"]), at: MoveWorld.studio, 4098)
            world.serve(
                MoveWorld.ownServer(chats: ["ses_a", "ses_b", "ses_c"]), at: MoveWorld.studio, 4096)
            await world.engine().run()
            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
            #expect(world.moves.isEmpty)
        }

        @Test("A few chats the bridge leaves out on purpose do not hold the move back")
        func nearlyAllChats() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            let chats = (0..<10).map { "ses_\($0)" }
            world.serve(MoveWorld.bridge(chats: Array(chats.dropLast(2))), at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: chats), at: MoveWorld.studio, 4096)
            await world.engine().run()
            #expect(world.profiles.map(\.id) == ["bridge"])
        }

        @Test("A bridge too old to take an agent's chats over is waited for")
        func bridgeTooOld() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"], version: "1.44.0"), at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            await world.engine().run()
            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
            #expect(BridgeMove.isCurrent("1.48.0"))
            #expect(BridgeMove.isCurrent("1.48.0-dirty"))
            #expect(BridgeMove.isCurrent("2.0.0"))
            #expect(!BridgeMove.isCurrent("1.47.9"))
            #expect(!BridgeMove.isCurrent(nil))
        }

        @Test("A resting bridge and the opencode entry still in use: the entry in use becomes the bridge")
        func restingBridge() async throws {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098, password: "bridge-key", resting: true)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096, name: "studio opencode", password: "opencode-key")
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            SessionPinStore.adopt(order: ["bridge/claude-1", "oc/ses_a"], stamps: [:])

            await world.engine().run()

            let now = try #require(world.profile("oc"))
            #expect(world.profiles.count == 1)
            #expect(now.backend == .claudeCode)
            #expect(now.baseURL.port == 4098)
            #expect(now.name == "studio opencode")
            #expect(world.password("oc") == "bridge-key")
            #expect(SessionPinStore.all() == ["oc/claude-1", "oc/ses_a"])
        }

        @Test("A resting opencode entry is folded into the bridge beside it without a word asked")
        func restingOwnServer() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096, resting: true)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            await world.engine().run()
            #expect(world.profiles.map(\.id) == ["bridge"])
        }

        @Test("opencode and omp-bridge beside one bridge are both folded in one run")
        func twoAgentsOneBridge() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.save("pi", .omp, host: MoveWorld.studio, port: 4099)
            let bridge = MockBackend(
                agentType: .claudeCode,
                sessions: [MoveWorld.chat("ses_a", .claudeCode, agent: "opencode"), MoveWorld.chat("0199", .claudeCode, agent: "omp")],
                health: ServerHealth(healthy: true, version: "1.48.0"),
                capabilities: BackendCapabilities(
                    supportsFileBrowsing: true, supportsDiffs: false, supportsPermissions: true,
                    supportsMultipleSessions: true, supportsModelSelection: true, supportsAttachments: true,
                    supportsMachineAgents: true, listsAgentSessions: true),
                machineAgents: MachineAgentsReport(
                    agents: ["opencode", "omp"].map {
                        MachineAgent(
                            id: $0, name: $0, source: "found", added: false, state: .notAdded,
                            models: [MachineAgent.Choice(id: "m", name: "M")])
                    }, brains: []))
            world.serve(bridge, at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.ownServer(.omp, chats: ["0199"]), at: MoveWorld.studio, 4099)

            let move = world.engine()
            await move.run()

            #expect(world.profiles.map(\.id) == ["bridge"])
            #expect(await move.board.notices.map(\.agent) == [.openCode, .omp])
        }

        @Test("A machine that is away is still offered the command: its chats show nowhere until it moves")
        func machineAway() async {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            let move = world.engine()
            await move.run()
            let offers = await move.board.offers
            #expect(offers.map(\.id) == ["oc"])
            #expect(offers.first?.way == .command)
            #expect(world.profile("oc")?.backend == .openCode)
        }

        @Test("A machine that answers nothing is given a moment, not a request's whole timeout, and is offered the command")
        func silentMachineIsNotWaitedOn() async {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MockBackend(agentType: .claudeCode, healthDelay: .seconds(60)), at: MoveWorld.studio, 4098)
            var environment = world.environment()
            environment.patience = .milliseconds(60)
            environment.former = { _, _ in SilentFormerServer() }
            let move = BridgeMove(environment: environment, memory: world.store)

            let started = ContinuousClock.now
            await move.run()
            let took = ContinuousClock.now - started

            #expect(took < .seconds(5), "the look took \(took)")
            let offers = await move.board.offers
            #expect(offers.map(\.id) == ["oc"])
            #expect(offers.first?.way == .command)
            #expect(offers.first?.canWait == false)
            #expect(world.profile("oc")?.backend == .openCode)
        }

        @Test("A bridge beside the old server that is too old says so with nothing to run, and another try moves the entry once it has updated")
        func bridgeBesideTooOld() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"], version: "1.44.0"), at: MoveWorld.studio, 4098)
            let move = world.engine()
            await move.run()

            let stalled = try #require(await move.board.offers.first)
            #expect(stalled.way == .wait)
            #expect(stalled.phase == .failed(reason: BridgeMoveReading.waiting(.tooOld, agent: .openCode), lines: []))
            #expect(!stalled.canWait)
            let card = try #require(MachineNews.first(board: await move.board))
            #expect(card.title == "Studio was not moved")
            #expect(card.primary == "Try again")
            #expect(card.secondary == nil)
            #expect(card.command == nil)
            #expect(world.profile("oc")?.backend == .openCode)

            await move.take("oc")
            #expect(await move.board.offers.first?.phase == stalled.phase)

            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            await move.take("oc")
            #expect(world.profile("oc")?.backend == .claudeCode)
            #expect(await move.board.offers.isEmpty)
            #expect(await move.board.notices.map(\.id) == ["oc"])
        }

        @Test("A resting bridge that cannot take the chats yet: the entry in use says why, and follows once it can")
        func restingBridgeNotReady() async throws {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098, password: "bridge-key", resting: true)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"], version: "1.44.0"), at: MoveWorld.studio, 4098)
            let move = world.engine()
            await move.run()

            let stalled = try #require(await move.board.offers.first)
            #expect(stalled.id == "oc")
            #expect(stalled.way == .wait)
            #expect(!stalled.canWait)
            #expect(world.profiles.map(\.id) == ["bridge", "oc"])

            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            await move.take("oc")
            #expect(world.profiles.map(\.id) == ["oc"])
            #expect(world.profile("oc")?.backend == .claudeCode)
            #expect(world.password("oc") == "bridge-key")
            #expect(await move.board.offers.isEmpty)
        }

        @Test("A bridge that shows chats and cannot take the old server's yet is waited for in silence")
        func connectedBridgeNotReadySaysNothing() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"], version: "1.44.0"), at: MoveWorld.studio, 4098)
            let move = world.engine()
            await move.run()
            #expect(await move.board.isEmpty)
            let stalled = await move.board.stalled
            #expect(stalled.map(\.id) == ["oc"])
            #expect(stalled.first?.phase == .failed(reason: BridgeMoveReading.waiting(.tooOld, agent: .openCode), lines: []))
            #expect(await move.board.offer(for: "oc") != nil)
        }

        @Test("Where only a resting bridge might share the machine and the old server is silent, the entry in use is still offered its move")
        func machineUnknownAndNothingElseToShow() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.attic, port: 4098, resting: true)
            world.save("oc", .openCode, host: "studio", port: 4096)
            let move = world.engine()
            await move.run()

            let offer = await move.board.offers.first
            #expect(offer?.id == "oc")
            #expect(offer?.way == .command)
            #expect(offer?.canWait == false)
            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
        }

        @Test("Where the machine is all there is, the offer cannot be put off")
        func onlyMachineCannotWait() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            let move = world.engine()
            await move.run()
            let offer = try #require(await move.board.offers.first)
            #expect(!offer.canWait)
            #expect(MachineNews.first(board: await move.board)?.secondary == nil)
            await move.decline("oc")
            #expect(await move.board.offers.map(\.id) == ["oc"])
            #expect(await move.board.putOff.isEmpty)
        }

        @Test("Not now keeps an offer away for two weeks, and it is told again after")
        func declined() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.attic, port: 4098, name: "Attic")
            world.serve(MoveWorld.bridge(chats: []), at: MoveWorld.attic, 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            let move = world.engine()
            await move.run()
            await move.decline("oc")
            #expect(await move.board.offers.isEmpty)
            await world.engine().run()
            #expect(await world.engine().board.offers.isEmpty)
            world.advance(days: 15)
            let later = world.engine()
            await later.run()
            #expect(await later.board.offers.map(\.id) == ["oc"])
        }

        @Test("An offer that was put off stays in the server's own settings and comes back when asked for there")
        func putOffStaysReachable() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.attic, port: 4098, name: "Attic")
            world.serve(MoveWorld.bridge(chats: []), at: MoveWorld.attic, 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            let move = world.engine()
            await move.run()
            await move.decline("oc")
            var board = await move.board
            #expect(board.offers.isEmpty)
            #expect(board.putOff.map(\.id) == ["oc"])
            #expect(board.offer(for: "oc")?.way == .terminal)
            #expect(MachineNews.first(board: board) == nil)

            await move.reoffer("oc")
            board = await move.board
            #expect(board.offers.map(\.id) == ["oc"])
            #expect(board.putOff.isEmpty)
            #expect(MachineNews.first(board: board)?.subject == .offer(board.offers[0]))
        }

        @Test("The desk a client holds: the card's answers reach the engine and the board it holds follows")
        func deskForwardsTheCard() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(
                MoveWorld.ownServer(
                    chats: ["ses_a"], installer: "TAILSCODE-PAIR \(MoveWorld.link().url.absoluteString)"),
                at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4198)
            let desk = BridgeMoveDesk()
            #expect(!desk.hasLooked)
            desk.start(world.environment(), profiles: world.profiles, memory: world.store)
            let offered = await MoveWorld.wait { desk.board.offers.first }
            #expect(desk.hasLooked)
            let offer = try #require(offered)
            let card = try #require(MachineNews.first(board: desk.board))
            #expect(card.subject == .offer(offer))
            #expect(card.primary == "Move")

            #expect(desk.primary(card))
            let notice = await MoveWorld.wait { desk.board.notices.first }
            #expect(notice?.id == "oc")
            #expect(world.profile("oc")?.backend == .claudeCode)

            let said = try #require(MachineNews.first(board: desk.board))
            #expect(desk.primary(said))
            let cleared = await MoveWorld.wait { desk.board.isEmpty ? true : nil }
            #expect(cleared == true)
        }

        @Test("Every fixture of the board is a card, and a desk stood on one changes nothing")
        func fixtures() {
            for name in BridgeMoveFixtures.names {
                let news = BridgeMoveFixtures.board(named: name).flatMap { MachineNews.first(board: $0) }
                #expect(news?.title.isEmpty == false, "\(name)")
                #expect(news?.detail.isEmpty == false, "\(name)")
            }
            #expect(BridgeMoveFixtures.board(named: "elsewhere") == nil)
            let desk = BridgeMoveDesk()
            let board = BridgeMoveFixtures.board(named: "offer")
            desk.stand(on: board ?? .empty)
            #expect(desk.board == board)
            #expect(desk.hasLooked)
            if let card = MachineNews.first(board: desk.board) { desk.primary(card) }
            #expect(desk.board == board)
        }

        @Test("A notice is said until it is acknowledged, across launches")
        func noticeAcknowledged() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            await world.engine().run()
            let relaunched = world.engine()
            #expect(await relaunched.board.notices.count == 1)
            await relaunched.acknowledge("bridge")
            #expect(await relaunched.board.notices.isEmpty)
            #expect(await world.engine().board.notices.isEmpty)
        }

        @Test("A change that cannot be saved leaves the entry, and what was kept under it, usable")
        func savingFails() async {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            ModelPreferenceStore.setGlobalModel(
                ModelSelection(providerID: "anthropic", modelID: "claude-sonnet-5"), forContextID: "oc")
            world.failSaving()
            await world.engine().run()
            #expect(world.profile("oc")?.backend == .openCode)
            #expect(
                ModelPreferenceStore.globalModel(forContextID: "oc")
                    == ModelSelection(providerID: "anthropic", modelID: "claude-sonnet-5"))
        }

        @Test("The demo's machines and a test seed's are never moved")
        func scriptedServers() async {
            let world = world()
            world.save("demo-claude", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("demo-opencode", .openCode, host: MoveWorld.studio, port: 4096)
            world.save("debug-oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            let move = world.engine()
            await move.run()
            #expect(world.profiles.count == 3)
            #expect(await move.board.isEmpty)
        }

        @Test("Run again after a move, nothing more happens")
        func settled() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            let move = world.engine()
            await move.run()
            await move.run()
            #expect(world.moves.count == 1)
            #expect(await move.board.notices.count == 1)
        }

        @Test("Every saved bridge is asked for its agents' chats whatever else is saved, and a former server is told nothing")
        func everyBridgeIsAsked() {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            AgentChatsGate.declare(for: world.profiles)
            #expect(asksForAgentChats(world.profile("bridge")))
            #expect(!asksForAgentChats(world.profile("oc")))
        }

        @Test("The line typed into the machine's terminal never spells its own answer")
        func commandDoesNotAnswerItself() {
            let typed = BridgeMoveCommands.installAndPair
            #expect(BridgeMoveCommands.ending(typed) == nil)
            #expect(!typed.contains("TAILSCODE-PAIR"))
            #expect(!typed.contains("TAILSCODE-FAILED"))
            #expect(BridgeMoveCommands.ending("TAILSCODE-FAILED") == .failed)
            #expect(BridgeMoveCommands.ending("TAILSCODE-PAIR nothing") == .failed)
            #expect(
                BridgeMoveCommands.ending("TAILSCODE-PAIR \(MoveWorld.link().url.absoluteString)")
                    == .link(MoveWorld.link()))
            #expect(BridgeMoveCommands.ending("Installed tailscode-server 1.48.0") == nil)
        }
    }
}
