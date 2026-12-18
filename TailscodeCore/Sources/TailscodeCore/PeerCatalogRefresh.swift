import CodingAgentKit
import Foundation

/// Asks the other servers for their catalogs again when an `@` opens, so a model whose provider
/// refused it a minute ago is marked before it is picked, and one that answers again is unmarked.
/// A server asked within the last minute is not asked again, and every ask runs at once.
public actor PeerCatalogRefresh {
    public static let shared = PeerCatalogRefresh()
    public static let pause: TimeInterval = 60

    private var asked: [String: Date] = [:]

    /// Asks each server not asked lately; true when any catalog came back different from the one
    /// remembered, so the list should be built again.
    public func refresh(_ servers: [(profileID: String, backend: any CodingAgentBackend)], now: Date = Date()) async -> Bool {
        let due = servers.filter { server in
            guard let last = asked[server.profileID] else { return true }
            return now.timeIntervalSince(last) >= Self.pause
        }
        guard !due.isEmpty else { return false }
        for server in due { asked[server.profileID] = now }
        return await withTaskGroup(of: Bool.self) { group in
            for server in due {
                group.addTask {
                    let before = ModelCatalogStore.cached(server.profileID)
                    let reading = await ModelCatalogWatch.refreshOnce(profileID: server.profileID, backend: server.backend)
                    return reading.reachable == true && reading.models != before
                }
            }
            var changed = false
            for await one in group where one { changed = true }
            return changed
        }
    }

    /// Forgets when each server was asked, for a test.
    public func reset() { asked = [:] }
}
