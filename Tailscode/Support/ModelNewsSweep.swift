import CodingAgentKit
import TailscodeCore
import UIKit

/// The phone's half of catalog news: when the app comes forward and six hours have passed since
/// the servers were last asked what they run, they are asked again, so a model published while
/// the phone was in a pocket is in the party's strip the next time it opens. Nothing is asked in
/// the background, and nothing is raised as a notification.
@MainActor
enum ModelNewsSweep {
    static func cameForward() {
        guard ModelNewsWatch.due() == 0 else { return }
        let servers = ConnectionController.shared.profiles.compactMap { profile in
            MachineDesk.shared.backend(for: profile).map { (profileID: profile.id, backend: $0) }
        }
        guard !servers.isEmpty else { return }
        Task.detached(priority: .utility) { await ModelNewsWatch.sweepIfDue(servers) }
    }
}
