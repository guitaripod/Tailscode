import CodingAgentKit
import Foundation

/// Keeps the chosen icons the same on every device that uses the same servers.
///
/// Each server keeps a copy of the choices and so does each device, and one request folds the two
/// together: it carries what this device holds and is answered with what the server holds then. The
/// later choice stands for each thing on its own (`SharedChoice`), so it never matters who was away,
/// who comes first or how often anybody asks. A device with two servers carries the news of one to the
/// other. Each server is seen by itself, so one that is asleep holds nobody up.
///
/// It asks when a client starts, comes forward or changes an icon, and when a server says that another
/// device did (`MachineFollow`). A server that could not be reached is asked again.
public final class MarkLookSync: @unchecked Sendable {
    public static let shared = MarkLookSync()

    /// One server that may keep them, by the id of its profile.
    public struct Server: Sendable {
        public let id: String
        let merge: @Sendable ([String: SharedChoice]) async throws -> [String: SharedChoice]?

        init(id: String, merge: @escaping @Sendable ([String: SharedChoice]) async throws -> [String: SharedChoice]?) {
            self.id = id
            self.merge = merge
        }

        /// Nil for a backend that is no server of the person's: a demo world, a folder of chats.
        public init?(id: String, backend: any CodingAgentBackend) {
            guard let keeper = backend as? any SharedChoiceKeeping else { return nil }
            self.init(id: id) { try await keeper.mergeChoices($0, into: MarkLookLedger.shelf) }
        }
    }

    /// What this device holds, and how it takes in what it is told.
    struct Desk: Sendable {
        var choices: @Sendable () -> [String: SharedChoice] = { MarkLookStore.choices }
        var merge: @Sendable ([String: SharedChoice]) -> Bool = { MarkLookStore.merge($0) }
    }

    public typealias Servers = @Sendable () async -> [Server]

    private let desk: Desk
    private let pause: Duration
    private let lock = NSLock()
    private var servers: Servers?
    private var scheduled: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    /// Servers being asked now, and whether something came up meanwhile.
    private var visiting: [String: Bool] = [:]
    /// What each server last answered: whether it keeps icons at all.
    private var keeps: [String: Bool] = [:]

    init(desk: Desk = Desk(), pause: Duration = .milliseconds(1200)) {
        self.desk = desk
        self.pause = pause
    }

    /// Says which servers the person has. Until a client does, nothing is asked: a check, a bench and a
    /// drawing tool never reach a real server.
    public func configure(servers: @escaping Servers) {
        lock.withLock { self.servers = servers }
        schedule()
    }

    /// Asks every server soon. What comes up before then rides along, so trying ten icons in a row is a
    /// few requests.
    public func schedule() {
        lock.withLock {
            guard servers != nil, scheduled == nil else { return }
            scheduled = Task(priority: .utility) { [weak self, pause] in
                try? await Task.sleep(for: pause)
                await self?.round()
            }
        }
    }

    /// Whether every server that answered is too old to keep icons.
    public var needsNewerServer: Bool { lock.withLock { !keeps.isEmpty && !keeps.values.contains(true) } }

    private func round() async {
        let ask = lock.withLock { () -> Servers? in
            scheduled = nil
            return servers
        }
        guard let ask else { return }
        let found = await ask()
        lock.withLock { keeps = keeps.filter { id, _ in found.contains { $0.id == id } } }
        for server in found { Task(priority: .utility) { await visit(server) } }
    }

    /// Folds this device and a server together until both hold the same. A server already being asked
    /// is asked once more afterwards instead of twice at once.
    private func visit(_ server: Server) async {
        let isFree = lock.withLock {
            defer { visiting[server.id] = visiting[server.id] == nil ? false : true }
            return visiting[server.id] == nil
        }
        guard isFree else { return }
        repeat { await settle(server) } while again(server.id)
    }

    /// Whether something came up while the server was asked; it is let go of where nothing did.
    private func again(_ id: String) -> Bool {
        lock.withLock {
            let owed = visiting[id] == true
            visiting[id] = owed ? false : nil
            return owed
        }
    }

    /// A few turns at the most: a server that leaves something out for good is not asked for ever.
    private func settle(_ server: Server) async {
        for _ in 0..<3 {
            do {
                let answer = try await server.merge(desk.choices())
                lock.withLock { keeps[server.id] = answer != nil }
                guard let answer else { return }
                if desk.merge(answer) { schedule() }
                if desk.choices() == answer { return }
            } catch {
                return askAgainLater()
            }
        }
    }

    private func askAgainLater() {
        lock.withLock {
            guard retry == nil else { return }
            retry = Task(priority: .utility) { [weak self] in
                try? await Task.sleep(for: .seconds(300))
                self?.retryNow()
            }
        }
    }

    private func retryNow() {
        lock.withLock { retry = nil }
        schedule()
    }
}
