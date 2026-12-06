import CodingAgentKit
import Foundation

/// Where one server's conversations are now: under another saved server, under other ids, or
/// both.
///
/// A machine that ran one server per agent runs one bridge for all of them, so the chats a device
/// reached through `opencode serve` or omp-bridge are reached through the bridge instead. They are
/// the same chats: opencode's keep the ids opencode gave them, and Oh My Pi's go by Oh My Pi's own
/// id where omp-bridge had listed them under one of its own. Everything this device kept about
/// them (a pin, a draft, a message still waiting to go) was filed under the old server and the
/// old id, and this says where each of those is filed now.
public struct ChatRehoming: Sendable, Equatable {
    /// The saved server the conversations were reached through.
    public var from: String
    /// The saved server they are reached through now. The same one when a server was changed in
    /// place rather than folded into another.
    public var to: String
    /// The id each conversation goes by now, by the id it had, for those whose id changed.
    public var sessions: [String: String]
    /// What the server they are on now is called and which kind it is: a saved chat draws both
    /// while its server is away.
    public var name: String
    public var backend: AgentType
    /// The id the new server hosts the agent under, which is the provider of every model it
    /// offers there.
    public var agentID: String
    /// What the new server offers, so a model picked on the old one can be found on it.
    public var models: [ModelInfo]

    public init(
        from: String, to: String, sessions: [String: String] = [:], name: String,
        backend: AgentType = .claudeCode, agentID: String, models: [ModelInfo] = []
    ) {
        self.from = from
        self.to = to
        self.sessions = sessions
        self.name = name
        self.backend = backend
        self.agentID = agentID
        self.models = models
    }

    public func session(_ id: String) -> String { sessions[id] ?? id }

    /// A key spelled server, separator, conversation as it reads now, or nil for a key of
    /// another server's and for one that reads the same as before.
    func key(_ key: String, separator: String = "/") -> String? {
        guard key.hasPrefix(from + separator) else { return nil }
        let moved = to + separator + session(String(key.dropFirst(from.count + separator.count)))
        return moved == key ? nil : moved
    }

    /// A key that names the server alone, or the server and something that is not a
    /// conversation (a folder, a question), with the server replaced.
    func serverKey(_ key: String, prefix: String) -> String? {
        guard from != to, key.hasPrefix(prefix + from) else { return nil }
        let rest = key.dropFirst(prefix.count + from.count)
        guard rest.isEmpty || rest.hasPrefix("#") else { return nil }
        return prefix + to + rest
    }

    /// The model on the new server that a pick on the old one meant. The bridge lists a hosted
    /// agent's models under the agent, spelled the way the agent spells them: opencode's
    /// `anthropic/claude-sonnet-5` is model `anthropic/claude-sonnet-5` of provider `opencode`.
    /// Nil when the new server offers nothing that matches, which leaves the choice to it.
    public func model(_ selection: ModelSelection) -> ModelSelection? {
        if models.contains(where: {
            $0.providerID == selection.providerID && $0.id == selection.modelID
        }) {
            return selection
        }
        let hosted = models.filter { $0.providerID == agentID }
        let spellings = ["\(selection.providerID)/\(selection.modelID)", selection.modelID]
        for spelling in spellings {
            if let match = hosted.first(where: { $0.id.caseInsensitiveCompare(spelling) == .orderedSame }) {
                return ModelSelection(providerID: agentID, modelID: match.id)
            }
        }
        return nil
    }
}

/// Everything this device keeps about a server's conversations, moved to where those
/// conversations now are.
///
/// One call per move, made after the new server is known to hold the chats and before the old
/// one stops being listed. What a person made goes with the chats (pins, the archive, saved
/// chats, read marks, drafts, messages waiting to be sent, favourite folders, the model each chat
/// and each new chat runs on); what the old server merely answered (its model list, its commands)
/// is forgotten, because under a server changed in place it would be read as the new one's.
public enum DeviceShelves {
    public static func rehome(_ move: ChatRehoming) {
        SessionPinStore.rehome(move)
        ArchivedChatStore.rehome(move)
        SavedChatStore.rehome(move)
        SessionSeenStore.rename(move.sessions)
        MarkIntentStore.rehome(move)
        SessionOwners.rehome(move)
        DraftStore.rekey(move.draftKey)
        SendQueueStore.rehome(move)
        HeldSendStore.rehome(move)
        FolderShelf.rehome(move)
        ModelShelf.rehome(move)
        forgetAnswers(of: move.from)
        if move.from != move.to {
            forgetAnswers(of: move.to)
            ActivityInbox.forget(profileID: move.from)
        }
        if !move.models.isEmpty { ModelCatalogStore.record(move.models, for: move.to) }
    }

    /// Drops what a server answered and this device kept to draw sooner. The next read asks
    /// again.
    static func forgetAnswers(of profileID: String) {
        ModelCatalogStore.forget(profileID)
        CommandCatalogStore.forget(profileID)
    }
}

extension ChatRehoming {
    /// The key a draft is filed under now, nil for one that stays where it is.
    func draftKey(_ key: String) -> String? {
        for box in ["chat:", "compact:", "goal:"] where key.hasPrefix(box) {
            return self.key(String(key.dropFirst(box.count))).map { box + $0 }
        }
        if key.hasPrefix("answer:") {
            let rest = key.dropFirst("answer:".count)
            guard let hash = rest.lastIndex(of: "#") else { return nil }
            return self.key(String(rest[..<hash])).map { "answer:" + $0 + rest[hash...] }
        }
        return serverKey(key, prefix: "home:") ?? serverKey(key, prefix: "ask:")
    }
}

extension SessionPinStore {
    /// Keeps each pin's place in the order. A chat pinned under both servers is pinned once,
    /// from when it was first pinned.
    static func rehome(_ move: ChatRehoming) {
        var stamps = stamps()
        var order: [String] = []
        var changed = false
        for key in all() {
            let now = move.key(key) ?? key
            if now != key {
                changed = true
                let first = [stamps[key], stamps[now]].compactMap { $0 }.min()
                stamps[key] = nil
                stamps[now] = first
            }
            if !order.contains(now) { order.append(now) }
        }
        if changed { adopt(order: order, stamps: stamps) }
    }
}

extension ArchivedChatStore {
    static func rehome(_ move: ChatRehoming) {
        let moved = all().compactMap { key in move.key(key).map { (from: key, to: $0) } }
        guard !moved.isEmpty else { return }
        adopt(add: Set(moved.map(\.to)), remove: Set(moved.map(\.from)))
    }
}

extension SessionOwners {
    /// A press made between the move and the next listing still goes to the server the chat is on.
    static func rehome(_ move: ChatRehoming) {
        reassign { session, profile in
            guard profile == move.from else { return nil }
            return (move.session(session), move.to)
        }
    }
}

/// The folders a person starred and last opened on a server. Both servers are one machine, so a
/// path on one is the same path on the other.
enum FolderShelf {
    static func rehome(_ move: ChatRehoming) {
        guard move.from != move.to else { return }
        for path in FileBrowserFavorites.all(for: move.from).reversed()
        where !FileBrowserFavorites.isFavorite(path, for: move.to) {
            FileBrowserFavorites.add(path, for: move.to)
        }
        let known = Set(FileBrowserRecents.all(for: move.to))
        for path in FileBrowserRecents.all(for: move.from).reversed() where !known.contains(path) {
            FileBrowserRecents.record(path, for: move.to)
        }
        FileBrowserFavorites.forget(move.from)
        FileBrowserRecents.forget(move.from)
    }
}

/// The model and level each chat and each new chat was set to run on, which a device keeps by
/// server and by conversation and spells the way the old server spelled its models.
enum ModelShelf {
    nonisolated(unsafe) private static let defaults = UserDefaults.standard

    static func rehome(_ move: ChatRehoming) {
        defer { ChatPicks.forget() }
        rehomeModels(move)
        rehomeLevels(move)
        rehomeQuickAsk(move)
        rehomeStars(move)
    }

    /// A pick the new server has no match for is dropped, so the chat runs on what the server
    /// says it runs on instead of on a model the server was never asked for by that name.
    private static func rehomeModels(_ move: ChatRehoming) {
        let prefix = ModelPreferenceStore.storagePrefix
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(prefix) {
            let context = String(key.dropFirst(prefix.count))
            guard owns(context, move), let raw = value as? String else { continue }
            let model = ModelSelection(string: raw).flatMap(move.model)
            defaults.removeObject(forKey: key)
            if let model { defaults.set(model.rawValue, forKey: prefix + renamed(context, move)) }
        }
    }

    private static func rehomeLevels(_ move: ChatRehoming) {
        let prefix = EffortPreferenceStore.storagePrefix
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(prefix) {
            let context = String(key.dropFirst(prefix.count))
            let now = renamed(context, move)
            guard owns(context, move), now != context, let level = value as? String else { continue }
            defaults.removeObject(forKey: key)
            defaults.set(level, forKey: prefix + now)
        }
    }

    private static func rehomeQuickAsk(_ move: ChatRehoming) {
        guard move.from != move.to else { return }
        QuickAskDefaults.rehome(from: move.from, to: move.to)
    }

    /// A starred model and a pinned pair are kept by the model's name alone, so one the old
    /// server offered is starred under the name the new server gives it. The old star stays when
    /// another server still offers the model under it.
    private static func rehomeStars(_ move: ChatRehoming) {
        let offered = ModelCatalogStore.cached(move.from)
        func moved(_ selection: ModelSelection) -> ModelSelection? {
            guard offered.contains(where: { $0.providerID == selection.providerID && $0.id == selection.modelID })
            else { return nil }
            guard let now = move.model(selection), now != selection else { return nil }
            return now
        }
        let favorites = ModelFavoritesStore.all()
        let stars = favorites.map { moved($0) ?? $0 }
        if stars != favorites { ModelFavoritesStore.replace(unique(stars)) }
        ModelPresetStore.rename { moved($0) }
    }

    private static func unique(_ selections: [ModelSelection]) -> [ModelSelection] {
        var seen = Set<ModelSelection>()
        return selections.filter { seen.insert($0).inserted }
    }

    /// Whether a model or a level filed under this context belongs to the server that moved:
    /// its own default, a quick ask's own aim there, or one of its conversations.
    private static func owns(_ context: String, _ move: ChatRehoming) -> Bool {
        context == move.from || context == QuickAskDefaults.contextID(forProfileID: move.from)
            || context.hasPrefix(move.from + "/")
    }

    private static func renamed(_ context: String, _ move: ChatRehoming) -> String {
        if context == move.from { return move.to }
        if context == QuickAskDefaults.contextID(forProfileID: move.from) {
            return QuickAskDefaults.contextID(forProfileID: move.to)
        }
        return move.key(context) ?? context
    }
}
