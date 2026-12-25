import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// Every server's catalog, kept where all three clients read it from. A catalog is expensive to ask
/// for and cheap to remember, and the model list has to be able to name a machine you are not
/// currently talking to — so what each server last reported is stored under its own profile and
/// survives the app.
public enum ModelCatalogStore {
    static let prefix = "tailscode.modelCatalog."
    private static let decoded = DecodedCache<[ModelInfo]>()

    /// What a server last reported. A catalog is read for every line, pill and chooser that names a
    /// model, so it is read from the defaults once and kept in memory, which every write here
    /// keeps current: a catalog of 450 models read for each of the quick ask's redraws cost it a
    /// frame every time.
    ///
    /// The model inside this device is asked and never remembered: whether it can answer changes
    /// with a switch in the system's settings, and a list must not offer one that is gone.
    public static func cached(_ profileID: String) -> [ModelInfo] {
        guard profileID != DeviceChat.profileID else { return DeviceChatDesk.shared.catalog }
        if let models = decoded.value(for: profileID) { return models }
        guard let data = UserDefaults.standard.data(forKey: prefix + profileID),
            let models = try? JSONDecoder().decode([ModelInfo].self, from: data)
        else { return [] }
        return decoded.adopt(models, for: profileID)
    }

    /// Posted when a server's remembered catalog changes, so a list that wore a model's id because
    /// the catalog had not arrived can wear its codename the moment it has. A write that changes
    /// nothing posts nothing.
    public static let didChange = Notification.Name("tailscode.modelCatalog.didChange")

    public static func store(_ models: [ModelInfo], for profileID: String) {
        guard !models.isEmpty, cached(profileID) != models else { return }
        record(models, for: profileID)
        StoreNotice.post(didChange)
    }

    /// Writes a catalog without announcing it, for a client that announces catalogs its own way.
    public static func record(_ models: [ModelInfo], for profileID: String) {
        guard profileID != DeviceChat.profileID, !models.isEmpty, let data = try? JSONEncoder().encode(models)
        else { return }
        ModelNews.absorb(old: cached(profileID), new: models, profileID: profileID)
        ModelFamilies.note(models)
        UserDefaults.standard.set(data, forKey: prefix + profileID)
        decoded.keep(models, for: profileID)
    }

    /// Forgets one server's catalog — what a removed profile leaves behind, and what a test that
    /// asserts on the first reading has to do before it asks, since the remembered list outlives
    /// the process that wrote it.
    public static func forget(_ profileID: String) {
        UserDefaults.standard.removeObject(forKey: prefix + profileID)
        decoded.drop(profileID)
    }

    /// Asks a server what it runs and remembers the answer. Failure is silent on purpose: a server
    /// that cannot be reached keeps the catalog it last gave, which is what lets the chooser still
    /// name its models.
    @discardableResult
    public static func refresh(
        profileID: String, backend: any CodingAgentBackend
    ) async -> [ModelInfo] {
        guard let models = try? await backend.availableModels(), !models.isEmpty else {
            return cached(profileID)
        }
        store(models, for: profileID)
        return models
    }
}

/// The whole fleet as one model list. Which machine runs a model is part of the answer, so the
/// chooser is built from every server that has ever told us what it runs, with the one you are
/// working on marked as the one a pick applies to directly.
public enum ModelFleet {
    public static func sources(
        profiles: [ConnectionProfile], current: String?, currentModels: [ModelInfo] = [],
        allowsServerDefault: Bool = true, reachability: [String: Bool] = [:],
        engine: ChatEngine = .open
    ) -> [ModelSource] {
        let ordered = profiles.sorted { lhs, _ in lhs.id == current }
        return ordered.compactMap { profile in
            let isCurrent = profile.id == current
            let models =
                isCurrent && !currentModels.isEmpty
                ? currentModels : ModelCatalogStore.cached(profile.id)
            guard !models.isEmpty else { return nil }
            return ModelSource(
                profileID: profile.id, name: profile.name, backend: profile.backend,
                models: models, isCurrent: isCurrent,
                allowsServerDefault: !profile.isDeviceChat && (isCurrent ? allowsServerDefault : true),
                acceptsAnyModelID: !profile.isDeviceChat && acceptsAnyModelID(profile.backend),
                isReachable: reachability[profile.id], engine: isCurrent ? engine : .open)
        }
    }

    /// Whether a server of this kind runs a model id it never listed. One answer for every surface
    /// that asks — the menu, the swipe, the chord, on every client — so a pin cannot be offered by
    /// one and refused by the next. Only the Claude CLI does: it resolves its own aliases without
    /// a catalog, and taking any id still means any id *of its own house*, which pins that admits
    /// is `ModelPresetCycle.resolve`'s decision. Every other server runs what its catalog lists.
    public static func acceptsAnyModelID(_ backend: AgentType) -> Bool {
        backend == .claudeCode
    }

    /// What a client has to do when a pick lands on another machine. The chat you are in cannot
    /// change machines — it is a process on one of them — so the model is remembered as that
    /// server's own choice and the client starts a chat there, which then opens on it.
    public static func adopt(_ pick: ModelPick) {
        ModelPreferenceStore.recordPick(pick.selection, sessionKey: nil, contextID: pick.profileID)
    }

    /// The sentence a client puts in front of someone before moving their work, so the move is
    /// never a surprise and never silent.
    public static func moveTitle(_ pick: ModelPick) -> String {
        Localized.text("Start a new chat on %@?", pick.serverName)
    }

    public static func moveBody(_ pick: ModelPick) -> String {
        Localized.text(
            "%@ runs on %@, and a conversation lives on the machine that answers it. This chat stays where it is.",
            pick.modelName, pick.serverName)
    }

    public static var moveAction: String { Localized.text("New chat there") }

    /// The same sentence for a conversation that comes along: the work is carried to the machine
    /// that answers, as a brief, and the chat it left stays where it is.
    public static func carryTitle(_ pick: ModelPick) -> String {
        Localized.text("Continue on %@?", pick.serverName)
    }

    public static func carryBody(_ pick: ModelPick) -> String {
        Localized.text(
            "%@ runs on %@. Your conversation comes with you as a short brief; this chat stays where it is.",
            pick.modelName, pick.serverName)
    }

    public static var carryAction: String { Localized.text("Continue there") }
}
