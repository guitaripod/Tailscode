import CodingAgentKit
import TailscodeCore

/// Every server this phone knows, asked through the one desk that holds what shipped.
@MainActor
enum GitPanelSources {
    static func sources() -> [ShippedSearch.Source] {
        ConnectionController.shared.profiles.compactMap { profile in
            ConnectionController.shared.makeBackend(for: profile).map {
                ShippedSearch.Source(
                    profileID: profile.id,
                    name: ServerLabel.display(name: profile.name, backend: profile.backend),
                    backend: $0)
            }
        }
    }

    /// Who made each commit, from every server's ledger: held for half a minute by the desk, so
    /// opening the panel again asks nobody.
    nonisolated static func makers() async -> [String: GitStrata.Maker] {
        let sources = await MainActor.run { sources() }
        return GitStrata.makers(in: await ShippedDesk.shared.index(sources: sources))
    }
}
