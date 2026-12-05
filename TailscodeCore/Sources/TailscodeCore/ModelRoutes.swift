import CodingAgentKit
import Foundation
import Synchronization

/// How much a person has used one model on one server: the chats they ran it in, and when they
/// last reached for it there.
public struct ModelRouteUse: Sendable, Hashable, Codable {
    public var chats: Int
    public var last: Double

    public init(chats: Int = 0, last: Double = 0) {
        self.chats = chats
        self.last = last
    }

    /// Whether this is more use than `other`: more chats, and between equals the later reach.
    public func outranks(_ other: ModelRouteUse) -> Bool {
        chats == other.chats ? last > other.last : chats > other.chats
    }
}

/// Where each model has actually been used, on this device.
///
/// The same model through the same door is often offered by several servers: OpenCode Go's
/// DeepSeek is in opencode's catalog and in Oh My Pi's, on one machine and on the next. Which of
/// them a person means is not in the model's name and not in the order the servers were added;
/// it is in what they did, so this keeps the count. A slot, a recent and a search row with no
/// server of their own read their server from here, and a list of routes says how much each one
/// has been used.
///
/// It is seeded once from the picks every chat already records (`tailscode.selectedModel.*`), so
/// a device that has been in use for a year knows its routes on the first read.
public enum ModelRouteLedger {
    static let storageKey = "tailscode.modelRoutes"
    static let seededKey = "tailscode.modelRoutes.seeded"
    static let pickPrefix = "tailscode.selectedModel."

    private static let book = Mutex<[String: [String: ModelRouteUse]]?>(nil)

    /// How much one model has been used on each server, by profile id.
    public static func uses(of selection: ModelSelection) -> [String: ModelRouteUse] {
        loaded()[selection.rawValue] ?? [:]
    }

    public static func use(of selection: ModelSelection, on profileID: String) -> ModelRouteUse? {
        uses(of: selection)[profileID]
    }

    /// Everything the ledger holds, as one value a surface can read many models from.
    public static func all() -> [String: [String: ModelRouteUse]] { loaded() }

    /// Every chat a model was run in on this device, on any server.
    public static func chats(of selection: ModelSelection) -> Int {
        uses(of: selection).values.reduce(0) { $0 + $1.chats }
    }

    /// Notes a pick. `countsChat` is false for a pick that only repeats what the chat already ran,
    /// so reopening a conversation is never counted as another one.
    public static func record(
        _ selection: ModelSelection, on profileID: String, countsChat: Bool,
        at moment: Date = Date()
    ) {
        guard !profileID.isEmpty else { return }
        var all = loaded()
        var use = all[selection.rawValue]?[profileID] ?? ModelRouteUse()
        if countsChat { use.chats += 1 }
        use.last = moment.timeIntervalSince1970
        all[selection.rawValue, default: [:]][profileID] = use
        keep(all)
    }

    /// Drops what is remembered, for a test that asserts on a first reading.
    static func forget() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        UserDefaults.standard.removeObject(forKey: seededKey)
        book.withLock { $0 = nil }
    }

    private static func loaded() -> [String: [String: ModelRouteUse]] {
        if let held = book.withLock({ $0 }) { return held }
        var all: [String: [String: ModelRouteUse]] = [:]
        if let data = UserDefaults.standard.data(forKey: storageKey),
            let decoded = try? JSONDecoder().decode([String: [String: ModelRouteUse]].self, from: data)
        {
            all = decoded
        }
        if !UserDefaults.standard.bool(forKey: seededKey) {
            all = seeded(onto: all)
            UserDefaults.standard.set(true, forKey: seededKey)
            write(all)
        }
        book.withLock { $0 = all }
        return all
    }

    /// Counts the picks the chats on this device already hold. A key is `<server>/<chat>` for a
    /// chat's own pick and `<server>` alone for the server's last one, which is no chat.
    private static func seeded(
        onto held: [String: [String: ModelRouteUse]]
    ) -> [String: [String: ModelRouteUse]] {
        var all = held
        for (key, value) in UserDefaults.standard.dictionaryRepresentation()
        where key.hasPrefix(pickPrefix) {
            guard let raw = value as? String, ModelSelection(string: raw) != nil else { continue }
            let rest = key.dropFirst(pickPrefix.count)
            guard let slash = rest.firstIndex(of: "/") else { continue }
            let profileID = String(rest[..<slash])
            guard !profileID.isEmpty else { continue }
            all[raw, default: [:]][profileID, default: ModelRouteUse()].chats += 1
        }
        return all
    }

    private static func keep(_ all: [String: [String: ModelRouteUse]]) {
        book.withLock { $0 = all }
        write(all)
    }

    private static func write(_ all: [String: [String: ModelRouteUse]]) {
        guard let data = try? JSONEncoder().encode(all) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

/// One way a model can be run: a server, and the door on it.
public struct ModelRoute: Sendable, Hashable, Identifiable {
    public let profileID: String
    /// The server, as it is named everywhere: the machine and its agent.
    public let server: String
    public let selection: ModelSelection
    /// The door the request goes through, named only on a server that has more than one.
    public let door: String?
    /// The provider inside an agent the request goes through, where the door is an agent with
    /// more than one: what tells this route from the same model through the same agent's plan.
    public var gate: String? = nil
    public let kind: ModelDoorKind
    public let use: ModelRouteUse
    /// The server the surface was opened from.
    public let isCurrent: Bool
    /// Whether a take changes the chat in hand in place: its own server, and the agent the chat
    /// is with. A model another agent on the same machine runs is a new chat with that agent.
    public let keepsChat: Bool
    public let answers: Bool?

    public var id: String { profileID + "·" + selection.rawValue }

    /// The server, then the door when there is one to say: "arch · opencode · OpenCode Go".
    public var place: String { ModelRoute.place(server: server, door: door) }

    /// What the route is and how much it has been used, for the line under its name in a list.
    public var detail: String {
        var parts = [door, gate, kind.title].compactMap { $0 }
        parts.append(ModelRoute.usage(use.chats))
        return parts.joined(separator: " · ")
    }

    public static func usage(_ chats: Int) -> String {
        switch chats {
        case 0: return Localized.text("never used here")
        case 1: return Localized.text("1 of your chats")
        default: return Localized.text("%d of your chats", chats)
        }
    }

    /// A place on one line that may wrap between its parts and never inside one: "Oh My Pi" and
    /// "OpenCode Go" stay whole, and a line breaks after a dot, never before it.
    public static func place(server: String, door: String?) -> String {
        let parts = server.components(separatedBy: " · ") + [door].compactMap { $0 }
        return parts.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }
            .joined(separator: "\u{00A0}· ")
    }
}

public enum ModelRoutes {
    /// Every server that runs a pinned pair through the door it names, in the order given, each
    /// with how much the person has used it. A server that offers the same id once through
    /// another door is listed only when no server has the named door at all.
    public static func of(
        _ preset: ModelPreset, among sources: [ModelSource],
        uses: [String: ModelRouteUse]? = nil
    ) -> [ModelRoute] {
        let uses = uses ?? ModelRouteLedger.uses(of: preset.selection)
        let named = sources.filter { ModelPresetCycle.holdsDoor(preset, on: $0) }
        let pool: [(ModelSource, ModelPreset)] =
            named.isEmpty
            ? sources.compactMap { source in
                ModelPresetCycle.resolve(preset, on: source).map { (source, $0) }
            }
            : named.map { ($0, preset) }
        return pool.map { source, resolved in
            route(resolved.selection, on: source, use: uses[source.profileID] ?? ModelRouteUse())
        }
    }

    static func route(
        _ selection: ModelSelection, on source: ModelSource, use: ModelRouteUse
    ) -> ModelRoute {
        let local = ProviderIdentity.isLocal(selection.providerID)
        return ModelRoute(
            profileID: source.profileID, server: source.title, selection: selection,
            door: ModelDoor.name(
                providerID: selection.providerID, modelID: selection.modelID, in: source.models),
            gate: source.models.first { $0.selection == selection }.flatMap(ModelGate.of)?.title,
            kind: local ? .local : ModelDoorKind.of(selection, in: source.models), use: use,
            isCurrent: source.isCurrent,
            keepsChat: source.isCurrent && source.engine.admits(selection, in: source.models),
            answers: source.isReachable)
    }

    /// The route a pair takes.
    ///
    /// Its home is the server the person filed it on, and where they filed it on none, the one
    /// they have used it on most. A take stays in the chat in hand only when that chat's server
    /// has the same door and the chat is with the agent behind it: Opus filed on one machine
    /// switches a Claude Code chat on another in place, while a model opencode runs is never
    /// handed to a chat with Claude Code or Oh My Pi because that chat happens to be on a machine
    /// that has opencode too.
    public static func choose(_ routes: [ModelRoute], home: String?) -> ModelRoute? {
        guard let anchor = self.home(of: routes, filed: home) else { return nil }
        return routes.first(where: \.keepsChat) ?? anchor
    }

    /// The server a pair belongs to: the one it was filed on while that server still runs it,
    /// else the most used, else the one in hand, else the first.
    public static func home(of routes: [ModelRoute], filed: String?) -> ModelRoute? {
        if let filed, let kept = routes.first(where: { $0.profileID == filed }) { return kept }
        let used = routes.filter { $0.use.chats > 0 || $0.use.last > 0 }
        if let most = used.max(by: { $1.use.outranks($0.use) }) { return most }
        return routes.first(where: \.isCurrent) ?? routes.first
    }
}
