import CodingAgentKit
import Foundation

/// Which house a model's next send is paid to.
extension QuotaBinding {
    /// Whether the provider this quota belongs to actually bills `candidate`, so an account-wide
    /// wall is only worn by the models that spend against it. A wall belongs to the provider that
    /// meters it: Claude's weekly holds only Claude models, Grok's holds Grok's, and a prepaid
    /// DeepSeek balance holds DeepSeek's — a DeepSeek row under a Claude wall is the one notice
    /// nobody can act on, because no amount of waiting or model-switching on Claude's clock opens
    /// a model billed somewhere else. The exception is the reseller whose caps are account-wide
    /// dollars across every provider it fronts: opencode go bills deepseek, kimi and the rest of
    /// its catalog out of one balance, so its wall holds every hosted model it offers — but only
    /// those, never a model another house's door actually runs, and never a local one.
    ///
    /// A folded candidate can list several doors (xAI OAuth and OpenCode Go both offering the same
    /// Grok). The wall on the row is the wall of the door a pick would take — the primary — never
    /// "any door that could bill this name". Wearing Go's spent window on a row that would send
    /// through xAI is exactly the lie that sends someone waiting on a plan they are not using.
    /// Nested alternates bill their own door. A quota from a provider nobody recognises keeps the
    /// old behaviour and governs everything, which is the safe reading of a wall whose house we
    /// cannot place.
    public static func bills(_ quota: UsageQuota, candidate: ModelCandidate) -> Bool {
        bills(
            quota, selection: candidate.selection, model: candidate.primary.model.id,
            named: candidate.name)
    }

    /// Whether this offer's own door spends against the quota — what a nested alternate wears.
    public static func bills(_ quota: UsageQuota, offer: ModelOffer, named name: String? = nil)
        -> Bool
    {
        bills(quota, selection: offer.selection, model: offer.model.id, named: name)
    }

    /// The same rule for a chat's own model, where the door it runs through is known: the
    /// selection's provider id settles who bills it, and the family is the fallback when the
    /// door is a key nobody recognises. A model nobody can name still hears every account-wide
    /// wall — that chat may be on anything.
    ///
    /// A door somebody named that has no house of its own (`llama-swap`, a provider the person
    /// configured) is never OpenCode Go, which is always named by its own key. Only a chat with no
    /// door at all (`server`) is still assumed to be Go's, and not for Claude, Grok or DeepSeek,
    /// which bill at their own house unless the door is explicitly the reseller's: guessing Go is
    /// how a Grok OAuth chat ends up wearing Go's "Used up" after the plan runs out. A hosted
    /// agent's selection is read by the provider behind it (``ModelGate/behind(_:)``).
    public static func bills(
        _ quota: UsageQuota, selection: ModelSelection?, model: String? = nil, named name: String? = nil
    ) -> Bool {
        guard let slug = ProviderBrand.slug(quota.providerName) else { return true }
        return bills(house: slug, selection: selection, model: model, named: name)
    }

    /// The same rule with the house already named — what a failure that names its provider asks,
    /// where there is no gauge to hand. `house` is a `ProviderBrand` slug.
    public static func bills(
        house slug: String, selection: ModelSelection?, model: String? = nil,
        named name: String? = nil
    ) -> Bool {
        let probeID = model ?? selection?.modelID ?? name ?? ""
        let probeName = name ?? model ?? selection?.modelID ?? ""
        if slug == "opencode",
            probeID.lowercased().contains("-free") || probeName.lowercased().contains("-free")
        {
            return false
        }
        if slug == "openrouter",
            probeID.lowercased().contains(":free") || probeName.lowercased().contains(":free")
        {
            return false
        }
        guard let selection else {
            guard model != nil || name != nil else { return true }
            return house(slug, matchesFamilyOf: name ?? "", id: model ?? "")
        }
        let served = ModelGate.behind(selection)
        if let door = ProviderIdentity.slug(served.providerID) {
            return door == slug
        }
        if ProviderIdentity.isUnmetered(served.providerID) { return false }
        if slug == "opencode", served.providerID != ActiveModel.unknownDoor { return false }
        return house(slug, matchesFamilyOf: name ?? served.modelID, id: served.modelID)
    }

    /// Family-only billing when no door has a house of its own. OpenCode Go is inferred only where
    /// no door is known at all, and never for a family that has its own house.
    private static func house(_ slug: String, matchesFamilyOf name: String, id: String) -> Bool {
        let lowerID = id.lowercased()
        let lowerName = name.lowercased()
        if lowerID.contains("-free") || lowerName.contains("-free") { return false }
        let family = ModelFamily.of(name: name, id: id)
        switch slug {
        case "opencode":
            switch family.key {
            case "claude", "grok", "deepseek": return false
            default: return true
            }
        case "claude": return family.key == "claude"
        case "grok": return family.key == "grok"
        case "deepseek": return family.key == "deepseek"
        case "openrouter":
            switch family.key {
            case "claude", "grok", "deepseek": return false
            default: return true
            }
        case "ollama-cloud": return lowerID.contains("ollama-cloud") || lowerName.contains("ollama-cloud")
        default: return true
        }
    }
}
