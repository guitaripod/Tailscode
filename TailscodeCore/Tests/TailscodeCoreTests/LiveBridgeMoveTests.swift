import AgentTestSupport
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Testing

@testable import TailscodeCore

/// The move to one server run against real servers, one road for each run:
///
///     TAILSCODE_LIVE_MOVE=fold|install|link TAILSCODE_LIVE_AGENT=opencode|omp \
///     TAILSCODE_LIVE_AGENT_URL=http://127.0.0.1:14096 TAILSCODE_LIVE_AGENT_PASSWORD=… \
///     TAILSCODE_LIVE_BRIDGE=http://127.0.0.1:14277 TAILSCODE_LIVE_PASSWORD=… \
///     swift test --filter LiveBridgeMoveTests
///
/// The saved servers are this test's own list and what a device keeps is this process's, so
/// nothing a person saved is touched. The servers are read, the agent is added to the bridge,
/// and on the `install` road one line is typed into the terminal the agent's own server lends:
/// run that road against a server whose home holds a scratch bridge, because the line pairs
/// with whatever bridge it finds there.
extension DeviceStores {
    @Suite("The move to one server, live", .enabled(if: LiveMove.road != nil))
    struct LiveBridgeMoveTests {
        @Test("A bridge and an agent's own server saved for one machine are folded into the bridge")
        func folds() async throws {
            guard LiveMove.road == "fold" else { return }
            let world = try #require(LiveMove())
            world.save(world.bridge, password: world.bridgePassword)
            world.save(world.own, password: world.ownPassword)
            let chats = try await world.seed()

            let move = world.engine()
            await move.run()

            #expect(world.profiles.map(\.id) == ["bridge"])
            try await world.expectMoved(chats, onto: "bridge")
            #expect(await move.board.notices.map(\.id) == ["bridge"])
        }

        @Test("A machine with no saved bridge is offered the move, and one press installs through the terminal")
        func installs() async throws {
            guard LiveMove.road == "install" else { return }
            let world = try #require(LiveMove())
            world.save(world.own, password: world.ownPassword)
            let chats = try await world.seed()

            let move = world.engine()
            await move.run()
            let offer = try #require(await move.board.offers.first)
            #expect(offer.way == .terminal)
            await move.take(offer.id)

            let board = await move.board
            #expect(board.offers.isEmpty, "\(board.offers.map(\.phase))")
            let now = try #require(world.profile("own"))
            #expect(now.backend == .claudeCode)
            #expect(now.baseURL.port == world.bridge.baseURL.port)
            try await world.expectMoved(chats, onto: "own")
        }

        @Test("A pairing link for the bridge of a machine reached through an agent's own server moves that entry")
        func takesTheLink() async throws {
            guard LiveMove.road == "link" else { return }
            let world = try #require(LiveMove())
            world.save(world.own, password: world.ownPassword)
            let chats = try await world.seed()
            let link = try #require(
                PairingLink(
                    host: world.own.baseURL.host ?? "", port: world.bridge.baseURL.port ?? 0, agent: .claude,
                    name: "Scratch", key: world.bridgePassword))

            let moved = await world.engine().accept(link)

            #expect(moved == "own")
            #expect(world.profile("own")?.backend == .claudeCode)
            try await world.expectMoved(chats, onto: "own")
        }
    }
}

/// One device's saved servers over real machines: an agent's own server and the bridge beside
/// it, named by the environment.
final class LiveMove: @unchecked Sendable {
    static var road: String? { ProcessInfo.processInfo.environment["TAILSCODE_LIVE_MOVE"] }

    let own: ConnectionProfile
    let ownPassword: String?
    let bridge: ConnectionProfile
    let bridgePassword: String?

    private let lock = NSLock()
    private var saved: [BridgeMoveEnvironment.Server] = []
    private var passwords: [String: String] = [:]
    private var memory = BridgeMoveMemory()
    private var movesMade: [ChatRehoming] = []
    private var lines: [String] = []

    init?() {
        let env = ProcessInfo.processInfo.environment
        guard let agent = env["TAILSCODE_LIVE_AGENT"].flatMap({ name in
            AgentType.allCases.first { $0.hostedID == name }
        }),
            let ownURL = env["TAILSCODE_LIVE_AGENT_URL"].flatMap(URL.init(string:)),
            let bridgeURL = env["TAILSCODE_LIVE_BRIDGE"].flatMap(URL.init(string:))
        else { return nil }
        own = ConnectionProfile(
            id: "own", name: "Scratch", backend: agent, baseURL: ownURL, username: "opencode")
        ownPassword = env["TAILSCODE_LIVE_AGENT_PASSWORD"]
        bridge = ConnectionProfile(
            id: "bridge", name: "Scratch bridge", backend: .claudeCode, baseURL: bridgeURL, username: "claude")
        bridgePassword = env["TAILSCODE_LIVE_PASSWORD"]
        DeviceStores.ChatRehomingTests.fresh()
        ClientFeatures.declare([], to: [])
    }

    var profiles: [ConnectionProfile] { lock.withLock { saved.map(\.profile) } }
    var moves: [ChatRehoming] { lock.withLock { movesMade } }

    func profile(_ id: String) -> ConnectionProfile? { profiles.first { $0.id == id } }

    func save(_ profile: ConnectionProfile, password: String?) {
        lock.withLock {
            saved.append(BridgeMoveEnvironment.Server(profile: profile))
            passwords[profile.id] = password
        }
    }

    func engine() -> BridgeMove {
        let store = BridgeMoveMemoryStore(
            load: { [self] in lock.withLock { memory } },
            save: { [self] next in lock.withLock { memory = next } })
        return BridgeMove(environment: environment(), memory: store)
    }

    private func environment() -> BridgeMoveEnvironment {
        BridgeMoveEnvironment(
            servers: { [self] in lock.withLock { saved } },
            password: { [self] id in lock.withLock { passwords[id] } },
            replace: { [self] profile, password in
                lock.withLock {
                    passwords[profile.id] = password
                    if let index = saved.firstIndex(where: { $0.profile.id == profile.id }) {
                        saved[index].profile = profile
                    } else {
                        saved.append(BridgeMoveEnvironment.Server(profile: profile))
                    }
                }
            },
            remove: { [self] id, _ in
                lock.withLock {
                    saved.removeAll { $0.profile.id == id }
                    passwords[id] = nil
                }
            },
            moved: { [self] move in lock.withLock { movesMade.append(move) } },
            log: { [self] line in
                print("live move: \(line)")
                lock.withLock { lines.append(line) }
            })
    }

    /// Pins the agent's newest chat and leaves a draft in the one after it, both filed under
    /// the agent's own server the way a device that talked to it directly filed them. Only chats
    /// the bridge shows are taken: an agent's own server also lists the ones the bridge's
    /// readiness check made and the ones a subagent ran in, which nobody pins.
    func seed() async throws -> [String] {
        let direct = try #require(own.formerServer(password: ownPassword))
        let hosted = try #require(
            bridge.makeBackend(password: bridgePassword, features: [ClientFeatures.agentSessions]))
        let agentID = own.backend.hostedID ?? ""
        let former = (try? await (hosted as? any MachineAgentHosting)?.formerIDs(of: agentID)) ?? [:]
        let shown = Set(try await hosted.listSessions().filter { $0.agentID == agentID }.map(\.id))
        let listed = try await direct.newestChats(BridgeMove.sample)
        let chats = listed.filter { shown.contains(former[$0] ?? $0) }.prefix(2)
        print("live move: \(listed.count) chats on the agent's own server, \(shown.count) of the agent's on the bridge")
        try #require(chats.count == 2, "the bridge shows fewer than two of the agent's chats")
        SessionPinStore.adopt(order: ["own/\(chats[0])"], stamps: ["own/\(chats[0])": 10])
        DraftStore.record("half a thought", for: .chat(profileID: "own", sessionID: chats[1]))
        return Array(chats)
    }

    /// The pin and the draft are filed under the server the chats are on now and the ids the
    /// bridge gives them, and the bridge lists both chats as the agent's.
    func expectMoved(_ chats: [String], onto profileID: String) async throws {
        let move = try #require(moves.first)
        #expect(move.to == profileID)
        let pinned = move.session(chats[0])
        let drafted = move.session(chats[1])
        #expect(SessionPinStore.all() == ["\(profileID)/\(pinned)"])
        #expect(DraftStore.text(for: .chat(profileID: profileID, sessionID: drafted)) == "half a thought")
        let now = try #require(profile(profileID))
        let password = lock.withLock { passwords[profileID] }
        let backend = try #require(now.makeBackend(password: password, features: [ClientFeatures.agentSessions]))
        let listed = try await backend.listSessions()
        for id in [pinned, drafted] {
            let chat = try #require(listed.first { $0.id == id }, "the bridge does not list \(id)")
            #expect(chat.agentID == own.backend.hostedID)
        }
    }
}
