import CodingAgentKit
import Foundation

/// Whose model each codename is, as the servers that run them said, kept between launches.
///
/// A local model is often known by a name its owner gave it (Optimus Crime, Bolt) that names no
/// maker, while the server running it knows the model it is (`Qwen4-35B-A3B-Optimus-Crime`). A
/// chat row is drawn from the conversation's model id alone, before or without any catalog, so
/// every catalog that arrives is noted here (``ModelCatalogStore/record(_:for:)``) and a face asks
/// by id.
public enum ModelFamilies {
    static let storageKey = "tailscode.modelFamilies"

    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: String]?

    /// The family a server gave the model, by its id as a conversation names it: the catalog's
    /// own id, the door and id together (`llama-swap/optimus-crime`), or the id after its last
    /// `/`.
    public static func family(of modelID: String, providerID: String? = nil) -> String? {
        let keys = lookupKeys(modelID, providerID: providerID)
        guard !keys.isEmpty else { return nil }
        return lock.withLock {
            let table = loaded()
            return keys.lazy.compactMap { table[$0] }.first
        }
    }

    static func note(_ models: [ModelInfo]) {
        var learned: [String: String] = [:]
        for model in models {
            guard let family = model.family?.trimmingCharacters(in: .whitespacesAndNewlines), !family.isEmpty
            else { continue }
            learned[model.id.lowercased()] = family
            learned[bare(model.id)] = family
        }
        guard !learned.isEmpty else { return }
        lock.withLock {
            let before = loaded()
            let now = before.merging(learned) { _, new in new }
            guard now != before else { return }
            known = now
            UserDefaults.standard.set(now, forKey: storageKey)
        }
    }

    /// The ids a conversation's model may be filed under, most exact first.
    private static func lookupKeys(_ modelID: String, providerID: String?) -> [String] {
        let id = modelID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !id.isEmpty else { return [] }
        var keys = [id]
        if let providerID, !providerID.isEmpty { keys.append(providerID.lowercased() + "/" + id) }
        keys.append(bare(id))
        return keys
    }

    /// An id without its doors or opencode's `custom:`: `llama-swap/optimus-crime` is
    /// `optimus-crime`.
    private static func bare(_ id: String) -> String {
        let lowered = id.lowercased()
        let unprefixed = lowered.hasPrefix("custom:") ? String(lowered.dropFirst("custom:".count)) : lowered
        return unprefixed.split(separator: "/").last.map(String.init) ?? unprefixed
    }

    private static func loaded() -> [String: String] {
        if let known { return known }
        let read = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: String] ?? [:]
        known = read
        return read
    }

    static func forgetAllForTesting() {
        lock.withLock {
            known = nil
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
    }
}
