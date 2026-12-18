import CodingAgentKit
import Foundation

/// One server's catalog as the `@` list reads it.
public struct PeerServerCatalog: Sendable, Hashable {
    /// The server, with no address when it is the lead's own.
    public var server: PeerServerRef
    public var models: [ModelInfo]
    /// The server answers `/status` with `peers`.
    public var takesCalls: Bool
    /// The server answered its last ask; an away server offers nothing new.
    public var reachable: Bool

    public init(server: PeerServerRef, models: [ModelInfo], takesCalls: Bool, reachable: Bool = true) {
        self.server = server
        self.models = models
        self.takesCalls = takesCalls
        self.reachable = reachable
    }
}

/// Every model the `@` list can offer, built once for every client from the party and the
/// catalogs of the servers this device holds (docs/model-swarm.md §3.1).
public enum PeerCandidates {
    /// The party's filled slots first, each on its home server, then every model of every server
    /// that answers, the lead's own server first.
    public static func list(party: [PartySlot?], servers: [PeerServerCatalog], lead: ModelSelection?) -> [PeerCandidate] {
        let ordered = servers.filter { $0.server.address == nil } + servers.filter { $0.server.address != nil }
        var found: [PeerCandidate] = []
        for (index, slot) in party.enumerated() {
            guard let slot, let catalog = home(of: slot, in: ordered) else { continue }
            let selection = slot.preset.selection
            var candidate = self.candidate(selection, on: catalog, lead: lead, level: slot.preset.asks(current: nil))
            if let name = slot.name, !name.isEmpty {
                candidate.title = name
                candidate.chip.name = name
            }
            candidate.slot = index + 1
            found.append(candidate)
        }
        for catalog in ordered where catalog.reachable {
            for model in catalog.models {
                found.append(candidate(model.selection, on: catalog, lead: lead, level: nil))
            }
        }
        return found
    }

    /// A model as the peer's bridge takes it: an agent's as `<agent id>/<model id>`, Claude's by
    /// its own id, the way a send names it.
    public static func wire(_ selection: ModelSelection, in models: [ModelInfo]) -> String {
        let row = models.first { $0.id == selection.modelID && $0.providerID == selection.providerID }
        return row?.isAgentModel == true ? selection.rawValue : selection.modelID
    }

    /// The server a slot runs on: its home when that server is here, else the first that lists the
    /// model, the lead's own before the others.
    private static func home(of slot: PartySlot, in catalogs: [PeerServerCatalog]) -> PeerServerCatalog? {
        if let home = slot.home, let catalog = catalogs.first(where: { $0.server.id == home }) { return catalog }
        let selection = slot.preset.selection
        return catalogs.first { catalog in
            catalog.models.contains { $0.id == selection.modelID && $0.providerID == selection.providerID }
        }
    }

    private static func candidate(
        _ selection: ModelSelection, on catalog: PeerServerCatalog, lead: ModelSelection?, level: String?
    ) -> PeerCandidate {
        let models = catalog.models
        let word = ModelBadge.word(for: selection, in: models)
        let full = ModelBadge.fullName(for: selection, in: models)
        let row = models.first { $0.id == selection.modelID && $0.providerID == selection.providerID }
        let door = row.map { ModelOffer(model: $0).doorName }
        let local = row.map { ModelOffer(model: $0).isLocal } ?? ModelBadge.runsLocally(selection.modelID, providerID: selection.providerID)
        let label = door.map { $0 == full ? full : Localized.text("%@ via %@", full, $0) } ?? full
        let detail = ([full, door, catalog.server.name].compactMap { $0 }).reduce(into: [String]()) { kept, piece in
            if !kept.contains(piece) { kept.append(piece) }
        }.joined(separator: " · ")
        let isLead = catalog.server.address == nil && lead == selection
        let chip = PeerChip(
            name: word, model: wire(selection, in: models), label: label, level: level, server: catalog.server,
            local: local, leadModel: isLead)
        return PeerCandidate(title: word, word: word, detail: detail, chip: chip, takesCalls: catalog.takesCalls)
    }
}
