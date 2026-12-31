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
    /// The server lets one of its chats be read and asked by another (`AgentCapabilities.supportsChatLinks`).
    public var takesChats: Bool

    public init(
        server: PeerServerRef, models: [ModelInfo], takesCalls: Bool, reachable: Bool = true, takesChats: Bool = false
    ) {
        self.takesChats = takesChats
        self.server = server
        self.models = models
        self.takesCalls = takesCalls
        self.reachable = reachable
    }

    /// The catalog row a chip's model names here.
    public func row(for chip: PeerChip) -> ModelInfo? {
        models.first { PeerCandidates.wire($0, in: models) == chip.model }
    }
}

/// Every model the `@` list can offer, built once for every client from the party and the
/// catalogs of the servers this device holds (docs/model-swarm.md §3.1).
public enum PeerCandidates {
    /// The party's filled slots first, each on its home server, then every model of every server
    /// that answers, the lead's own server first. Each carries the refusal its row still stands
    /// under, its place among the models picked lately, and whether it runs through the door the
    /// lead chat runs.
    public static func list(
        party: [PartySlot?], servers: [PeerServerCatalog], lead: ModelSelection?,
        recents: [String: Int] = PeerRecents.ranks(), now: Date = Date()
    ) -> [PeerCandidate] {
        let ordered = servers.filter { $0.server.address == nil } + servers.filter { $0.server.address != nil }
        var found: [PeerCandidate] = []
        found.reserveCapacity(ordered.reduce(0) { $0 + $1.models.count } + party.count)
        for (index, slot) in party.enumerated() {
            guard let slot, let catalog = home(of: slot, in: ordered) else { continue }
            let selection = slot.preset.selection
            let row = catalog.models.first { $0.id == selection.modelID && $0.providerID == selection.providerID }
            var candidate = self.candidate(
                selection, row: row, on: catalog, lead: lead, level: slot.preset.asks(current: nil), now: now)
            if let name = slot.name, !name.isEmpty {
                candidate.title = name
                candidate.chip.name = name
            }
            candidate.slot = index + 1
            candidate.recent = recents[PeerRecents.key(candidate.chip)]
            found.append(candidate)
        }
        for catalog in ordered where catalog.reachable {
            for model in catalog.models {
                var candidate = candidate(model.selection, row: model, on: catalog, lead: lead, level: nil, now: now)
                candidate.recent = recents[PeerRecents.key(candidate.chip)]
                found.append(candidate)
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

    /// The same for a row already in hand.
    public static func wire(_ row: ModelInfo, in models: [ModelInfo] = []) -> String {
        row.isAgentModel ? row.selection.rawValue : row.id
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

    /// One candidate, read from its row alone when the row is known, so a catalog of hundreds is
    /// read once rather than once per model.
    private static func candidate(
        _ selection: ModelSelection, row: ModelInfo?, on catalog: PeerServerCatalog, lead: ModelSelection?,
        level: String?, now: Date
    ) -> PeerCandidate {
        let models = row.map { [$0] } ?? catalog.models
        let word = ModelBadge.word(for: selection, in: models)
        let full = ModelBadge.fullName(for: selection, in: models)
        let offer = row.map { ModelOffer(model: $0) }
        let door = offer?.doorName
        let local = offer?.isLocal ?? ModelBadge.runsLocally(selection.modelID, providerID: selection.providerID)
        let label = door.map { $0 == full ? full : Localized.text("%@ via %@", full, $0) } ?? full
        var pieces: [String] = []
        let named = row?.agentName == nil ? full : nil
        for piece in [named, door, row?.agentName, catalog.server.name, local ? Localized.text("local") : nil] {
            guard let piece, !piece.isEmpty, piece != word,
                !pieces.contains(where: { $0.caseInsensitiveCompare(piece) == .orderedSame })
            else { continue }
            pieces.append(piece)
        }
        let isLead = catalog.server.address == nil && lead == selection
        let onLeadDoor =
            lead.map { ModelGate.behind($0).providerID == ModelGate.behind(selection).providerID } ?? false
        let chip = PeerChip(
            name: word, model: row.map { wire($0) } ?? wire(selection, in: catalog.models), label: label,
            level: level, server: catalog.server, local: local, leadModel: isLead)
        let refusal = row?.refusal.flatMap { $0.stands(at: now) ? $0 : nil }
        return PeerCandidate(
            title: word, word: word, detail: pieces.joined(separator: " · "), chip: chip,
            takesCalls: catalog.takesCalls, refusal: refusal, leadDoor: onLeadDoor)
    }
}

/// The models a person mentioned lately, newest first, on this device: what `@` alone offers
/// when the party is empty, and what wins a tie in the list.
public enum PeerRecents {
    static let storageKey = "tailscode.peerRecents"
    public static let limit = 12

    /// A chip's place in the list: its model on its server.
    public static func key(_ chip: PeerChip) -> String { chip.server.id + "\u{1F}" + chip.model }

    /// The models lately sent, by key, newest at 0.
    public static func ranks(_ defaults: UserDefaults = .standard) -> [String: Int] {
        var ranks: [String: Int] = [:]
        for (index, key) in keys(defaults).enumerated() where ranks[key] == nil { ranks[key] = index }
        return ranks
    }

    /// Remembers the chips a message went out with, newest first.
    public static func record(_ chips: [PeerChip], _ defaults: UserDefaults = .standard) {
        guard !chips.isEmpty else { return }
        let sent = chips.map(key)
        var kept = sent
        for key in keys(defaults) where !kept.contains(key) { kept.append(key) }
        defaults.set(Array(kept.prefix(limit)), forKey: storageKey)
    }

    private static func keys(_ defaults: UserDefaults) -> [String] {
        defaults.stringArray(forKey: storageKey) ?? []
    }
}
