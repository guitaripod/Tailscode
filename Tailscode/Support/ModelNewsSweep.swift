import CodingAgentKit
import TailscodeCore
import UIKit

/// The phone's half of catalog news: when the app comes forward, a server missing a model the
/// person holds is asked at once, and every server is asked again once six hours have passed.
/// Nothing is asked in the background, and nothing is raised as a notification. A relaunch is
/// not how a sign-in is seen.
@MainActor
enum ModelNewsSweep {
    static func cameForward() {
        let servers = ConnectionController.shared.profiles.compactMap { profile in
            MachineDesk.shared.backend(for: profile).map { (profileID: profile.id, backend: $0) }
        }
        guard !servers.isEmpty else { return }
        Task.detached(priority: .utility) {
            await ModelCatalogFollow.catchUp(servers)
            await ModelNewsWatch.sweepIfDue(servers)
        }
    }
}
