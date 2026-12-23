import CodingAgentKit
import Foundation
import Synchronization

/// One thing a server's catalog said that the person would want to hear: a newer model on a line
/// they use, or a model they use that the server no longer offers.
public struct ModelNewsItem: Sendable, Hashable, Codable, Identifiable {
    public enum Kind: String, Sendable, Codable {
        case arrived
        case gone
    }

    public let kind: Kind
    public let profileID: String
    public let selection: ModelSelection
    /// The catalog's own name for the model, as it was when the news was found.
    public let name: String
    /// For an arrival, the model on the same line the person used, which this one is newer than.
    public let after: ModelSelection?
    public let afterName: String?
    /// For an arrival, whether the model it is newer than left the same catalog in the same
    /// reading: a replacement rather than an addition.
    public let replaces: Bool
    public let at: Double
    /// Whether a surface has shown it. The pill's dot is for news nobody has looked at yet.
    public var seen: Bool
    /// Whether the desk has raised it as a notification already.
    public var announced: Bool

    public var id: String { kind.rawValue + "·" + profileID + "·" + selection.rawValue }

    public init(
        kind: Kind, profileID: String, selection: ModelSelection, name: String,
        after: ModelSelection? = nil, afterName: String? = nil, replaces: Bool = false,
        at: Double, seen: Bool = false, announced: Bool = false
    ) {
        self.kind = kind
        self.profileID = profileID
        self.selection = selection
        self.name = name
        self.after = after
        self.afterName = afterName
        self.replaces = replaces
        self.at = at
        self.seen = seen
        self.announced = announced
    }
}

/// What the person has reached for, as the news reads it: every model they use anywhere (whose
/// lines a newer model is measured against) and, per server, the ones whose leaving would stop
/// them (a slot, a star, a pin, a chat in the last ninety days).
public struct ModelNewsUse: Sendable, Equatable {
    public var everywhere: [ModelSelection]
    public var held: [String: Set<String>]
    public var anywhere: Set<String>

    public init(everywhere: [ModelSelection], held: [String: Set<String>], anywhere: Set<String> = []) {
        self.everywhere = everywhere
        self.held = held
        self.anywhere = anywhere
    }

    public func holds(_ selection: ModelSelection, on profileID: String) -> Bool {
        anywhere.contains(selection.rawValue) || held[profileID]?.contains(selection.rawValue) == true
    }

    static let heldFor: TimeInterval = 90 * 86_400

    /// Read from the stores this device keeps.
    public static func current(now: Date = Date()) -> ModelNewsUse {
        var everywhere: [ModelSelection] = []
        var held: [String: Set<String>] = [:]
        var anywhere: Set<String> = []
        let recentSince = now.timeIntervalSince1970 - heldFor
        for (raw, servers) in ModelRouteLedger.all() {
            guard let selection = ModelSelection(string: raw) else { continue }
            everywhere.append(selection)
            for (profileID, use) in servers where use.last >= recentSince || use.chats >= 3 {
                held[profileID, default: []].insert(raw)
            }
        }
        for slot in ModelParty.slots().compactMap({ $0 }) {
            everywhere.append(slot.preset.selection)
            if let home = slot.home {
                held[home, default: []].insert(slot.preset.selection.rawValue)
            } else {
                anywhere.insert(slot.preset.selection.rawValue)
            }
        }
        for selection in ModelFavoritesStore.all() + ModelPresetStore.explicit().map(\.selection) {
            everywhere.append(selection)
            anywhere.insert(selection.rawValue)
        }
        everywhere += RecentModelsStore.all()
        return ModelNewsUse(everywhere: everywhere, held: held, anywhere: anywhere)
    }
}

/// What changed in the catalogs, kept until it is dealt with.
///
/// Every catalog a server hands back is compared with the one it handed back before
/// (`ModelCatalogStore.record`), so nothing polls for this: whatever already asks a server what it
/// runs finds the news. Two things are news and nothing else is, because a catalog behind
/// OpenRouter gains models every day and a list of them is noise:
///
/// - **A newer model on a line the person uses** (`ModelLineage`): GLM 5.4 where they run GLM 5.3,
///   on any server. One per line per server, the newest, and never one they have been told about.
/// - **A model they hold leaving a server**: a slot filed there, a star, a pin, or a model they ran
///   there lately. It comes back off the list by itself if the model comes back.
///
/// The first catalog a server ever gives is the baseline, never news. An arrival lasts a week or
/// until the model is used; a departure a month or until it returns; either until it is dismissed.
public enum ModelNews {
    static let storageKey = "tailscode.modelNews"
    static let toldKey = "tailscode.modelNews.told"
    static let arrivalLasts: TimeInterval = 7 * 86_400
    static let departureLasts: TimeInterval = 30 * 86_400
    static let toldLimit = 400

    public static let didChange = Notification.Name("tailscode.modelNews.didChange")

    /// A check or a bench is running: catalogs it plants are not news about anybody's servers.
    nonisolated(unsafe) public static var isMuted = false

    private static let book = Mutex<[ModelNewsItem]?>(nil)
    private static let baselines = Mutex<Set<String>>([])

    /// Another program answers for this machine from now on, its server in place of its folder of
    /// chats (`LocalAnswer`): what that lists first is a baseline, as any new server's is.
    public static func expectFirstCatalog(of profileID: String) {
        _ = baselines.withLock { $0.insert(profileID) }
    }

    /// Everything still worth saying, newest first.
    public static func items(now: Date = Date()) -> [ModelNewsItem] {
        live(loaded(), now: now)
    }

    /// What one server has to say, newest first.
    public static func items(on profileID: String, now: Date = Date()) -> [ModelNewsItem] {
        items(now: now).filter { $0.profileID == profileID }
    }

    /// Whether anything is waiting that no surface has shown yet: the pill's dot.
    public static func hasUnseen(now: Date = Date()) -> Bool {
        items(now: now).contains { !$0.seen }
    }

    /// The arrivals on one server, for the chooser's New section and the badge on a row.
    public static func arrivals(on profileID: String, now: Date = Date()) -> [ModelNewsItem] {
        items(on: profileID, now: now).filter { $0.kind == .arrived }
    }

    /// A surface showed the news: the dot goes, the news stays until it is dealt with.
    public static func markSeen(now: Date = Date()) {
        change { all in
            guard all.contains(where: { !$0.seen }) else { return false }
            for index in all.indices { all[index].seen = true }
            return true
        }
    }

    /// The news no notification has carried yet, marked as carried. A desk raises what this
    /// returns; anything found while the app is in front is still marked, so it never arrives as
    /// a banner later, after the person already saw it in the window.
    public static func takeUnannounced(now: Date = Date()) -> [ModelNewsItem] {
        var taken: [ModelNewsItem] = []
        change { all in
            let showing = Set(live(all, now: now).map(\.id))
            for index in all.indices where !all[index].announced && showing.contains(all[index].id) {
                all[index].announced = true
                taken.append(all[index])
            }
            return !taken.isEmpty
        }
        return taken
    }

    public static func dismiss(_ id: String) {
        change { all in
            guard let index = all.firstIndex(where: { $0.id == id }) else { return false }
            tell(all[index].id)
            all.remove(at: index)
            return true
        }
    }

    public static func dismissAll() {
        change { all in
            guard !all.isEmpty else { return false }
            for item in all { tell(item.id) }
            all.removeAll()
            return true
        }
    }

    /// Compares a server's new catalog with the one it gave before and keeps what is news.
    /// Called by `ModelCatalogStore.record` before it writes, so `old` is what was remembered.
    /// This computer's folder of chats runs no model, so what it names is this app's own list.
    static func absorb(old: [ModelInfo], new: [ModelInfo], profileID: String, now: Date = Date()) {
        guard !isMuted, !profileID.isEmpty, !old.isEmpty, !new.isEmpty, old != new,
            profileID != LocalChatsStore.current?.id,
            baselines.withLock({ $0.remove(profileID) }) == nil
        else { return }
        let found = read(
            old: old, new: new, profileID: profileID, use: .current(now: now), told: told(), now: now)
        let present = Set(new.map(\.selection.rawValue))
        change { all in
            let before = all
            all.removeAll { item in
                guard item.profileID == profileID else { return false }
                switch item.kind {
                case .arrived: return !present.contains(item.selection.rawValue)
                case .gone: return present.contains(item.selection.rawValue)
                }
            }
            for item in found where !all.contains(where: { $0.id == item.id }) {
                all.removeAll {
                    $0.kind == .arrived && item.kind == .arrived && $0.profileID == profileID
                        && ModelLineage.of($0.selection.modelID)?.family
                            == ModelLineage.of(item.selection.modelID)?.family
                }
                all.append(item)
            }
            return all != before
        }
    }

    /// The pure comparison: what in `new` is news against `old`, given what the person uses and
    /// what they have already been told.
    public static func read(
        old: [ModelInfo], new: [ModelInfo], profileID: String, use: ModelNewsUse,
        told: Set<String> = [], now: Date = Date()
    ) -> [ModelNewsItem] {
        let oldKeys = Set(old.map(\.selection.rawValue))
        let newKeys = Set(new.map(\.selection.rawValue))
        let moment = now.timeIntervalSince1970
        var newestUsed: [String: (ModelSelection, ModelLineage)] = [:]
        for selection in use.everywhere {
            guard let lineage = ModelLineage.of(selection.modelID) else { continue }
            if let held = newestUsed[lineage.family], !lineage.isNewer(than: held.1) { continue }
            newestUsed[lineage.family] = (selection, lineage)
        }
        let gone = old.filter {
            !newKeys.contains($0.selection.rawValue) && use.holds($0.selection, on: profileID)
        }
        var newestArrived: [String: (ModelInfo, ModelLineage)] = [:]
        for model in new where !oldKeys.contains(model.selection.rawValue) && !model.isAgentModel {
            guard let lineage = ModelLineage.of(model.id),
                let used = newestUsed[lineage.family], lineage.isNewer(than: used.1)
            else { continue }
            if let held = newestArrived[lineage.family], !lineage.isNewer(than: held.1) { continue }
            newestArrived[lineage.family] = (model, lineage)
        }
        var items: [ModelNewsItem] = []
        var succeeded: Set<String> = []
        for family in newestArrived.keys.sorted() {
            guard let (model, _) = newestArrived[family], let (usedSelection, _) = newestUsed[family]
            else { continue }
            let replaced = gone.first { ModelLineage.of($0.id)?.family == family }
            if let replaced { succeeded.insert(replaced.selection.rawValue) }
            let afterName = (old + new).first { $0.id == usedSelection.modelID }?.name
                ?? ModelBadge.shortName(usedSelection.modelID)
            items.append(
                ModelNewsItem(
                    kind: .arrived, profileID: profileID, selection: model.selection,
                    name: model.name, after: replaced?.selection ?? usedSelection,
                    afterName: replaced?.name ?? afterName, replaces: replaced != nil, at: moment))
        }
        for model in gone where !succeeded.contains(model.selection.rawValue) {
            items.append(
                ModelNewsItem(
                    kind: .gone, profileID: profileID, selection: model.selection, name: model.name,
                    at: moment))
        }
        return items.filter { !told.contains($0.id) }
    }

    /// Drops what is remembered, for a test that asserts on a first reading.
    static func forget() {
        UserDefaults.standard.removeObject(forKey: storageKey)
        UserDefaults.standard.removeObject(forKey: toldKey)
        book.withLock { $0 = nil }
    }

    /// Puts these lines in place of whatever is kept, for the demo world (`ModelNewsDemo`).
    static func replaceAll(_ items: [ModelNewsItem]) {
        change { all in
            all = items
            return true
        }
    }

    private static func live(_ all: [ModelNewsItem], now: Date) -> [ModelNewsItem] {
        let moment = now.timeIntervalSince1970
        return all.filter { item in
            switch item.kind {
            case .arrived:
                guard moment - item.at < arrivalLasts else { return false }
                let used = ModelRouteLedger.uses(of: item.selection).values.contains { $0.last > item.at }
                return !used
            case .gone:
                return moment - item.at < departureLasts
            }
        }.sorted { $0.at > $1.at }
    }

    private static func told() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: toldKey) ?? [])
    }

    private static func tell(_ id: String) {
        var list = UserDefaults.standard.stringArray(forKey: toldKey) ?? []
        guard !list.contains(id) else { return }
        list.append(id)
        UserDefaults.standard.set(Array(list.suffix(toldLimit)), forKey: toldKey)
    }

    private static func change(_ body: (inout [ModelNewsItem]) -> Bool) {
        var all = loaded()
        guard body(&all) else { return }
        book.withLock { $0 = all }
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
        StoreNotice.post(didChange)
    }

    private static func loaded() -> [ModelNewsItem] {
        if let held = book.withLock({ $0 }) { return held }
        let all =
            UserDefaults.standard.data(forKey: storageKey)
            .flatMap { try? JSONDecoder().decode([ModelNewsItem].self, from: $0) } ?? []
        book.withLock { $0 = all }
        return all
    }
}
