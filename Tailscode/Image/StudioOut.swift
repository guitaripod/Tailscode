import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

/// What the Studio has out, by the machine that makes it, and which of this person's servers runs on that
/// same machine.
@MainActor
enum StudioOut {
    /// The names the machine itself has for them. One it has not taken yet is in no line there, and one the cloud
    /// paints is on no machine of theirs.
    static func jobs() -> [ForgeEndpoint: [String]] {
        var jobs: [ForgeEndpoint: [String]] = [:]
        for job in ImageGenQueue.shared.out where job.confirmed && !job.endpoint.isCloud {
            jobs[job.endpoint.forgeEndpoint, default: []].append(job.remoteID)
        }
        if !ForgeRunner.shared.isStaged, let clip = ForgeStore.pending(), clip.confirmed {
            jobs[clip.endpoint, default: []].append(clip.promptID)
        }
        return jobs
    }

    static func server(of machine: ForgeEndpoint) -> ConnectionProfile? {
        let servers = ConnectionController.shared.profiles.filter(\.isOwnServer)
        return servers.first { $0.baseURL.host?.lowercased() == machine.host.lowercased() }
            ?? servers.first { ForgeStore.endpoint(forProfile: $0.id) == machine }
    }
}
