import CodingAgentKit
import Foundation
import Synchronization

/// How a catalog stays current without a relaunch.
///
/// A sign-in or a key lands on the server while the app is already open. The server says its
/// agents changed, and this asks what it runs then. A line already saying a model left is asked
/// again when the app comes forward or the party opens, so the same sign-in is seen even if the
/// word was missed. A server with nothing gone is not asked on those looks.
public enum ModelCatalogFollow {
    private static let flying = Mutex<Set<String>>([])

    /// Servers whose last catalog is missing a model the person holds.
    public static func owed(now: Date = Date()) -> Set<String> {
        Set(ModelNews.items(now: now).filter { $0.kind == .gone }.map(\.profileID))
    }

    /// Asks the servers in `owed` what they run. A server already being asked is left to that ask.
    public static func catchUp(
        _ servers: [(profileID: String, backend: any CodingAgentBackend)]
    ) async {
        guard !ModelNews.isMuted else { return }
        let missing = owed()
        guard !missing.isEmpty else { return }
        for server in servers where missing.contains(server.profileID) {
            let start = flying.withLock { flying -> Bool in
                flying.insert(server.profileID).inserted
            }
            guard start else { continue }
            await ModelCatalogStore.refresh(profileID: server.profileID, backend: server.backend)
            flying.withLock { $0.remove(server.profileID) }
        }
    }

    /// Follows a server's own word that its agents changed, and asks what it runs then. Nil when
    /// the server cannot push. The task lives until the caller cancels it.
    public static func listen(
        profileID: String, backend: any CodingAgentBackend
    ) -> Task<Void, Never>? {
        guard let streaming = backend as? MachineStreaming else { return nil }
        return Task {
            guard let events = await streaming.machineEvents() else { return }
            for await topic in events {
                guard !Task.isCancelled, topic == "agents" else { continue }
                await ModelCatalogStore.refresh(profileID: profileID, backend: backend)
            }
        }
    }
}
