import CodingAgentKit
import Foundation

/// Follows a server's own word that something about the machine changed, while a client is open: its
/// agents, so what it runs is asked again (`ModelCatalogFollow`), and the choices the person's devices
/// share, so an icon chosen on one is worn on all of them within a second or two (`MarkLookSync`).
/// A server first listened to, at a launch or when it was just added, is asked for those at once.
public enum MachineFollow {
    /// Nil when the server cannot push. The task lives until the caller cancels it.
    public static func listen(
        profileID: String, backend: any CodingAgentBackend
    ) -> Task<Void, Never>? {
        guard let streaming = backend as? MachineStreaming else { return nil }
        return Task {
            MarkLookSync.shared.schedule()
            guard let events = await streaming.machineEvents() else { return }
            for await topic in events {
                guard !Task.isCancelled else { continue }
                switch topic {
                case "agents": await ModelCatalogStore.refresh(profileID: profileID, backend: backend)
                case "choices": MarkLookSync.shared.schedule()
                default: continue
                }
            }
        }
    }
}
