import CodingAgentKit
import Foundation

/// Which hosted agents this device has seen chats of, kept between launches.
///
/// A surface that only matters beside one agent (a key for a provider opencode fronts) asks here:
/// a machine's own list of agents is a request away, and such a surface draws before any answer.
/// Every listing is noted (``SessionMarks/reconcile(with:)``), so the answer is as old as the
/// last one.
public enum HostedAgentSightings {
    static let storageKey = "tailscode.hostedAgents.seen"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: Set<String>?

    /// Whether a chat this agent runs has ever been listed. The agent a server runs itself is
    /// always there.
    public static func has(_ agent: AgentType) -> Bool {
        guard let id = agent.hostedID else { return true }
        return lock.withLock { loaded().contains(id) }
    }

    static func note(_ entries: [SessionEntry]) {
        let listed = Set(entries.compactMap(\.session.agentID))
        guard !listed.isEmpty else { return }
        lock.withLock {
            let before = loaded()
            let now = before.union(listed)
            guard now != before else { return }
            known = now
            UserDefaults.standard.set(now.sorted(), forKey: storageKey)
        }
    }

    private static func loaded() -> Set<String> {
        if let known { return known }
        let read = Set(UserDefaults.standard.stringArray(forKey: storageKey) ?? [])
        known = read
        return read
    }

    static func forgetAllForTesting() {
        lock.withLock {
            known = nil
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
    }
}
