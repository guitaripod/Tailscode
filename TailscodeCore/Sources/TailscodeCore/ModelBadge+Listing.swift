import CodingAgentKit
import Foundation

/// The model a listed conversation wears, read from what this device picked for it.
extension ModelBadge {
    /// Whether the model runs on the server's own machine rather than through a hosted door, read
    /// from the door when the caller has it and from the id's own `provider/` prefix when it does
    /// not. `ollama/qwen3:14b` is free and local; `ollama-cloud/qwen3:14b` is the same model
    /// metered, and the two must not read alike.
    public static func runsLocally(_ id: String, providerID: String?) -> Bool {
        let door = providerID.flatMap { $0.isEmpty ? nil : $0 } ?? ProviderIdentity.provider(ofModel: id)
        return door.map(ProviderIdentity.isLocal) ?? false
    }

    /// The one-word mark a view adds beside a model that runs locally, or nil for a hosted one.
    public static func localMark(_ id: String, providerID: String?) -> String? {
        runsLocally(id, providerID: providerID) ? Localized.text("local") : nil
    }

    /// The chip for a listed conversation, read in the order the composer's own pill reads: the
    /// pick this device recorded for the chat wins over the server's session record, because the
    /// record lags a pick until the next turn lands — and a row must never name a different model
    /// than the composer open above it. Each fact falls back independently, so an effort picked
    /// without a model still colours the record's own model name. This is also the only reader
    /// that can say ultracode: the server maps the tier to xhigh in its store, so the word
    /// survives only in the device's own pick.
    public static func chip(for entry: SessionEntry) -> ModelChip? {
        let key = "\(entry.profileID)/\(entry.session.id)"
        let pick = pick(for: entry)
        return chip(
            model: pick.model,
            effort: EffortPreferenceStore.effort(forKey: key) ?? entry.session.reasoningEffort,
            providerID: pick.providerID, catalog: ModelCatalogStore.cached(entry.profileID),
            agent: pick.providerID == entry.session.modelProviderID ? hostName(of: entry.session) : nil)
    }

    /// The model a listed conversation runs and the door it comes through, the pick this device
    /// recorded winning over the server's record, each fact on its own.
    static func pick(for entry: SessionEntry) -> (model: String?, providerID: String?) {
        let pick = ModelPreferenceStore.model(forKey: "\(entry.profileID)/\(entry.session.id)")
        return (pick?.modelID ?? entry.session.model, pick?.providerID ?? entry.session.modelProviderID)
    }
}
