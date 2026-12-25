import CodingAgentKit
import Foundation

/// Every model this person has reached for lately, on any server: what their chats run, what they
/// picked, starred, paired and put in the party. A provider none of it goes through is one the
/// chooser puts away.
public enum ModelReach {
    /// How long a chat or a pick keeps its provider in the list.
    public static let window: TimeInterval = 30 * 86_400

    public static func lately(
        chats: [AgentSession] = SessionListCache.sessions(), now: Date = Date()
    ) -> Set<ModelSelection> {
        let since = now.addingTimeInterval(-window)
        let ran = chats.filter { $0.updatedAt >= since }.compactMap { chat -> ModelSelection? in
            guard let model = chat.model else { return nil }
            guard let provider = chat.modelProviderID else { return ModelSelection(string: model) }
            return ModelSelection(providerID: provider, modelID: model)
        }
        let picked = ModelRouteLedger.all()
            .filter { $0.value.values.contains { $0.last >= since.timeIntervalSince1970 } }
            .keys.compactMap(ModelSelection.init(string:))
        let kept = RecentModelsStore.all() + ModelFavoritesStore.all()
            + ModelPresetStore.explicit().map(\.selection)
            + ModelParty.slots().compactMap { $0?.preset.selection }
        return Set(ran + picked + kept)
    }

    /// The provider a selection goes through, as one word to match on: the one behind a hosted
    /// agent, else its own.
    static func service(of selection: ModelSelection) -> String {
        let served = ModelGate.behind(selection)
        guard served != selection else {
            return ProviderIdentity.displayName(selection.providerID).lowercased()
        }
        return ModelGate(id: served.providerID).title.lowercased()
    }

    /// The same word for a catalog's offer.
    static func service(of offer: ModelOffer) -> String {
        serviceTitle(of: offer).lowercased()
    }

    static func serviceTitle(of offer: ModelOffer) -> String {
        offer.gate?.title ?? ProviderIdentity.displayName(offer.providerID)
    }
}

/// Which ways into a catalog this person uses.
///
/// Only a server where at least one provider is in use has anything to put away: one nobody has
/// reached into is listed whole, as is everything before there is any use to read. The single
/// provider a server runs models of its own through is never put away, since it is the server.
struct ModelReachReading: Sendable, Equatable {
    static let everything = ModelReachReading(services: [], narrowed: [], own: [:])

    private let services: Set<String>
    private let narrowed: Set<String>
    private let own: [String: String]

    private init(services: Set<String>, narrowed: Set<String>, own: [String: String]) {
        self.services = services
        self.narrowed = narrowed
        self.own = own
    }

    init(candidates: [ModelCandidate], reached: Set<ModelSelection>) {
        let services = Set(reached.map(ModelReach.service(of:)))
        var native: [String: Set<String>] = [:]
        for candidate in candidates {
            for offer in candidate.offers where offer.model.agentName == nil {
                native[candidate.profileID, default: []].insert(offer.providerID)
            }
        }
        let own = native.compactMapValues { $0.count == 1 ? $0.first : nil }
        var narrowed: Set<String> = []
        for candidate in candidates {
            for offer in candidate.offers
            where !(offer.model.agentName == nil && own[candidate.profileID] == offer.providerID) {
                if services.contains(ModelReach.service(of: offer)) {
                    narrowed.insert(candidate.profileID)
                }
            }
        }
        self.init(services: services, narrowed: narrowed, own: own)
    }

    func reaches(_ offer: ModelOffer, on profileID: String) -> Bool {
        guard narrowed.contains(profileID) else { return true }
        if offer.model.agentName == nil, own[profileID] == offer.providerID { return true }
        return services.contains(ModelReach.service(of: offer))
    }

    func reaches(_ candidate: ModelCandidate) -> Bool {
        candidate.offers.contains { reaches($0, on: candidate.profileID) }
    }

    /// The models a list offers on arrival, each with only the ways in this person uses. A model
    /// whose used ways are all at a wall keeps every one, since the others are the way round it.
    func offered(
        _ candidates: [ModelCandidate], walls: [String: QuotaExhaustion]
    ) -> [ModelCandidate] {
        candidates.compactMap { candidate in
            let used = candidate.offers.filter { reaches($0, on: candidate.profileID) }
            guard !used.isEmpty else { return nil }
            guard used.count < candidate.offers.count,
                !used.allSatisfy({ walls[$0.selection.rawValue] != nil })
            else { return candidate }
            return candidate.offering(used)
        }
    }
}
