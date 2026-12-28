import CodingAgentKit
import Foundation

/// How a desktop's chat list takes in what its machines say: each is asked at once, its chats are
/// taken the moment they come, and one that is asleep or restarting holds back nobody's but its own.
public enum FleetListing {
    /// What a machine said when it was asked for its chats.
    public enum Answer: Sendable, Equatable {
        case chats([AgentSession])
        /// It is there and did not list in time: busy, and no reason to call it unreachable.
        case busy
        case silent
    }

    /// How long a machine has to list before it is asked only whether it is there.
    public static let patience: Duration = .seconds(8)
    /// How long it then has to say that it is.
    public static let healthPatience: Duration = .seconds(4)

    public static func ask(
        _ backend: any CodingAgentBackend, knownDirectories: [String] = [],
        patience: Duration = patience, healthPatience: Duration = healthPatience
    ) async -> Answer {
        await answer(
            patience: patience, healthPatience: healthPatience,
            listing: { try await backend.listAllSessions(knownDirectories: knownDirectories) },
            isThere: { try await backend.health().healthy })
    }

    static func answer(
        patience: Duration, healthPatience: Duration,
        listing: @escaping @Sendable () async throws -> [AgentSession],
        isThere: @escaping @Sendable () async throws -> Bool
    ) async -> Answer {
        switch await within(patience, listing) {
        case .said(let sessions): return .chats(sessions)
        case .refused: return .silent
        case .late:
            if case .said(true) = await within(healthPatience, isThere) { return .busy }
            return .silent
        }
    }

    /// The list with one machine's chats replaced by what it just said, newest first, and every
    /// other machine's left as they stood.
    ///
    /// - Parameter fresh: a chat made here a moment ago, which its own machine's listing may still
    ///   be too old to carry and which must not blink away under the person typing in it.
    public static func folding(
        _ heard: [SessionEntry], from profileID: String, into shown: [SessionEntry],
        keeping fresh: SessionEntry? = nil
    ) -> [SessionEntry] {
        var next = shown.filter { $0.profileID != profileID } + heard
        next.sort { $0.session.updatedAt > $1.session.updatedAt }
        if let fresh, fresh.profileID == profileID, !carries(heard, fresh) { next.insert(fresh, at: 0) }
        return next
    }

    /// Whether a listing holds this chat of this machine.
    public static func carries(_ entries: [SessionEntry], _ entry: SessionEntry) -> Bool {
        entries.contains { $0.profileID == entry.profileID && $0.session.id == entry.session.id }
    }

    private enum Outcome<Value: Sendable>: Sendable {
        case said(Value)
        case refused
        case late
    }

    private static func within<Value: Sendable>(
        _ patience: Duration, _ work: @escaping @Sendable () async throws -> Value
    ) async -> Outcome<Value> {
        await withTaskGroup(of: Outcome<Value>.self) { group in
            group.addTask {
                do { return .said(try await work()) } catch { return .refused }
            }
            group.addTask {
                try? await Task.sleep(for: patience)
                return .late
            }
            defer { group.cancelAll() }
            return await group.next() ?? .late
        }
    }
}

/// Which answers still count when one pass over the machines begins before another has ended: a
/// machine put away while it was being asked has nothing to list, and what an older pass was told
/// never replaces what a newer one already heard.
public struct FleetPasses: Sendable {
    private var begun = 0
    private var newest: [String: Int] = [:]

    public init() {}

    public mutating func begin() -> Int {
        begun += 1
        return begun
    }

    /// Whether an answer that just landed is news, which it then is for every later one to beat.
    public mutating func takes(_ profileID: String, from pass: Int, listed: some Sequence<String>) -> Bool {
        guard listed.contains(profileID) else {
            newest[profileID] = nil
            return false
        }
        guard pass >= newest[profileID] ?? 0 else { return false }
        newest[profileID] = pass
        return true
    }
}

extension AgentSession {
    /// The conversation with everything that was only true while its server was saying it taken off:
    /// the open turn and its clock, the agents out, the work carried between turns and the question
    /// it stood at. What a list kept on disk may say of a chat until its server has spoken again.
    public var remembered: AgentSession {
        var session = self
        session.isActive = nil
        session.turnOpen = nil
        session.turnStartedAt = nil
        session.activeAgents = nil
        session.agentTask = nil
        session.backgroundWork = nil
        session.asks = nil
        return session
    }
}
