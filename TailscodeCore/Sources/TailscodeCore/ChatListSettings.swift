import CodingAgentKit
import Foundation

/// A list a person named and kept: the states, whether only unread, the words and where. A view
/// is a menu entry applied on purpose, never a place in the sidebar, so a relaunch never opens on
/// a narrowed list that reads as lost chats.
public struct SavedChatView: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var states: Set<ChatStateBucket>
    public var unreadOnly: Bool
    public var models: Set<String>
    public var efforts: Set<String>
    /// The words the view narrows by, as they were typed. Empty for a view of facets alone.
    public var text: String
    public var scope: ChatListScope?
    /// What the scope was called when the view was saved, so a view whose machine went can still
    /// say which machine it was.
    public var scopeTitle: String?

    public init(
        id: String = UUID().uuidString, name: String, states: Set<ChatStateBucket>, unreadOnly: Bool,
        models: Set<String> = [], efforts: Set<String> = [], text: String = "", scope: ChatListScope?,
        scopeTitle: String?
    ) {
        self.id = id
        self.name = name
        self.states = states
        self.unreadOnly = unreadOnly
        self.models = models
        self.efforts = efforts
        self.text = text
        self.scope = scope
        self.scopeTitle = scopeTitle
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, states, unreadOnly, models, efforts, text, scope, scopeTitle
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        states = try container.decode(Set<ChatStateBucket>.self, forKey: .states)
        unreadOnly = try container.decode(Bool.self, forKey: .unreadOnly)
        models = (try? container.decodeIfPresent(Set<String>.self, forKey: .models)) ?? []
        efforts = (try? container.decodeIfPresent(Set<String>.self, forKey: .efforts)) ?? []
        text = (try? container.decodeIfPresent(String.self, forKey: .text)) ?? ""
        scope = try container.decodeIfPresent(ChatListScope.self, forKey: .scope)
        scopeTitle = try container.decodeIfPresent(String.self, forKey: .scopeTitle)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(states, forKey: .states)
        try container.encode(unreadOnly, forKey: .unreadOnly)
        if !models.isEmpty { try container.encode(models.sorted(), forKey: .models) }
        if !efforts.isEmpty { try container.encode(efforts.sorted(), forKey: .efforts) }
        if !text.isEmpty { try container.encode(text, forKey: .text) }
        try container.encodeIfPresent(scope, forKey: .scope)
        try container.encodeIfPresent(scopeTitle, forKey: .scopeTitle)
    }

    /// The facets and the words the view narrows by.
    public var filter: ChatListFilter {
        ChatListFilter(states: states, unreadOnly: unreadOnly, models: models, efforts: efforts, text: text)
    }

    /// Everything the view decides: where and what.
    public var lens: ChatListLens { ChatListLens(scope: scope ?? .all, filter: filter) }

    /// Why the view cannot be applied now, nil when it can: its machine is no longer set up, or
    /// nothing on that machine is in its project any more.
    ///
    /// - Parameter profiles: the machines set up on this device.
    /// - Parameter projects: every project the listing holds a chat in.
    public func unavailable(profiles: Set<String>, projects: Set<ProjectScope>) -> String? {
        switch scope {
        case nil, .all?:
            return nil
        case .machine(let profileID)?:
            guard !profiles.contains(profileID) else { return nil }
            return Localized.text("%@ is no longer set up", scopeTitle ?? Localized.text("Its machine"))
        case .project(let project)?:
            guard profiles.contains(project.profileID) else {
                return Localized.text("%@ is no longer set up", scopeTitle ?? Localized.text("Its machine"))
            }
            guard projects.contains(project) else {
                return Localized.text("No chats are left in %@", project.name)
            }
            return nil
        }
    }
}

/// How the chat list looks and behaves, one value for the whole device and every list on it.
///
/// Nothing here syncs: how much a row says describes an eye and a screen, and a saved view names
/// this device's own machines and folders. Decoded field by field, so a value written by a newer
/// build that knows a field this one does not, or by an older one that lacks a field, still reads.
public struct ChatListSettings: Codable, Equatable, Sendable {
    public var preset: ChatRowPreset
    public var recentOrder: ChatRecentOrder
    /// Whether RECENT is filed under Today, Yesterday and the rest, or listed under one heading.
    public var landmarks: Bool
    /// Whether a filter stays on while a chat it found is read. Off, opening a chat clears it.
    public var keepFilterWhileReading: Bool
    /// Whether a row the pointer rests on offers its verbs in place of its age (desktops).
    public var hoverActions: Bool
    public var views: [SavedChatView]

    public static let standard = ChatListSettings()

    /// The most views a person keeps: a menu of six is read at a glance; a seventh is a list to
    /// scroll inside a menu.
    public static let mostViews = 6

    public init(
        preset: ChatRowPreset = .standard, recentOrder: ChatRecentOrder = .newestFirst,
        landmarks: Bool = true, keepFilterWhileReading: Bool = true, hoverActions: Bool = true,
        views: [SavedChatView] = []
    ) {
        self.preset = preset
        self.recentOrder = recentOrder
        self.landmarks = landmarks
        self.keepFilterWhileReading = keepFilterWhileReading
        self.hoverActions = hoverActions
        self.views = views
    }

    private enum CodingKeys: String, CodingKey {
        case preset, recentOrder, landmarks, keepFilterWhileReading, hoverActions, views
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let standard = ChatListSettings()
        preset = (try? container.decodeIfPresent(ChatRowPreset.self, forKey: .preset)) ?? standard.preset
        recentOrder =
            (try? container.decodeIfPresent(ChatRecentOrder.self, forKey: .recentOrder)) ?? standard.recentOrder
        landmarks = (try? container.decodeIfPresent(Bool.self, forKey: .landmarks)) ?? standard.landmarks
        keepFilterWhileReading =
            (try? container.decodeIfPresent(Bool.self, forKey: .keepFilterWhileReading))
            ?? standard.keepFilterWhileReading
        hoverActions = (try? container.decodeIfPresent(Bool.self, forKey: .hoverActions)) ?? standard.hoverActions
        views = Self.readableViews(container)
    }

    /// The views that decode, each on its own, so one written by a newer build does not take the
    /// others with it.
    private static func readableViews(_ container: KeyedDecodingContainer<CodingKeys>) -> [SavedChatView] {
        guard var list = try? container.nestedUnkeyedContainer(forKey: .views) else { return [] }
        var views: [SavedChatView] = []
        while !list.isAtEnd {
            if let view = try? list.decode(SavedChatView.self) {
                views.append(view)
            } else if (try? list.decode(Skipped.self)) == nil {
                break
            }
        }
        return Array(views.prefix(mostViews))
    }

    private struct Skipped: Decodable {}

    public var grouping: ChatListGrouping {
        ChatListGrouping(recentOrder: recentOrder, landmarks: landmarks)
    }

    /// The views in the order a menu lists them: by name, the way the person's language sorts.
    public var sortedViews: [SavedChatView] {
        views.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Where ``ChatListSettings`` is kept: one key, one notification, read once and held until it is
/// written, because every draw of every list asks for it.
public enum ChatListSettingsStore {
    public static let key = "tailscode.chatList"
    public static let didChange = Notification.Name("tailscode.chatList.didChange")

    private static let lock = NSLock()
    nonisolated(unsafe) private static var held: ChatListSettings?

    public static var current: ChatListSettings {
        lock.lock()
        defer { lock.unlock() }
        if let held { return held }
        let read =
            UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(ChatListSettings.self, from: $0) } ?? .standard
        held = read
        return read
    }

    /// Changes the settings and tells every list, when the change changed anything.
    public static func update(_ change: (inout ChatListSettings) -> Void) {
        var settings = current
        let before = settings
        change(&settings)
        guard settings != before else { return }
        write(settings)
    }

    /// Back to how the list was first drawn. The saved views are kept: they are the person's own
    /// work, not a look, and the manager is where they are deleted.
    public static func reset() {
        update { settings in settings = ChatListSettings(views: settings.views) }
    }

    /// Forgets the held value, for a store whose backing defaults were replaced underneath it (a
    /// Linux settings file read back, a test).
    public static func reload() {
        lock.lock()
        held = nil
        lock.unlock()
    }

    private static func write(_ settings: ChatListSettings) {
        lock.lock()
        held = settings
        lock.unlock()
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: key)
        }
        StoreNotice.post(didChange)
    }

    /// Keeps what the list shows under a name, one view to a list: saving a list another view
    /// already shows renames that view, and saving under a kept name replaces what it shows.
    ///
    /// - Parameter scopeTitle: what the lens's place is called now, kept so a view whose machine
    ///   goes can still name it.
    @discardableResult
    public static func saveView(name: String, lens: ChatListLens, scopeTitle: String?) -> ChatViewSaving {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .unnamed }
        guard lens.narrows else { return .nothingNarrows }
        let kept: ChatListScope? = lens.scope == .all ? nil : lens.scope
        let place = kept == nil ? nil : scopeTitle
        let text = lens.filter.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var outcome = ChatViewSaving.full
        update { settings in
            let named = settings.views.firstIndex { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
            let showing = settings.views.firstIndex { $0.lens.reads(like: lens) }
            if let index = named ?? showing {
                var view = settings.views[index]
                view.name = trimmed
                view.states = lens.filter.states
                view.unreadOnly = lens.filter.unreadOnly
                view.models = lens.filter.models
                view.efforts = lens.filter.efforts
                view.text = text
                view.scope = kept
                view.scopeTitle = place
                settings.views[index] = view
                if let showing, let named, showing != named { settings.views.remove(at: showing) }
                outcome = .kept(view)
            } else if settings.views.count < ChatListSettings.mostViews {
                let view = SavedChatView(
                    name: trimmed, states: lens.filter.states, unreadOnly: lens.filter.unreadOnly,
                    models: lens.filter.models, efforts: lens.filter.efforts, text: text,
                    scope: kept, scopeTitle: place)
                settings.views.append(view)
                outcome = .kept(view)
            }
        }
        return outcome
    }

    /// Whether a view by this name can keep this lens: it narrows the list, and there is room or
    /// it takes the place of a view already kept.
    public static func canSave(name: String, lens: ChatListLens) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, lens.narrows else { return false }
        let views = current.views
        return views.count < ChatListSettings.mostViews
            || views.contains { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame || $0.lens.reads(like: lens) }
    }

    public static func renameView(id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        update { settings in
            guard let index = settings.views.firstIndex(where: { $0.id == id }) else { return }
            settings.views[index].name = trimmed
        }
    }

    public static func deleteView(id: String) {
        update { settings in settings.views.removeAll { $0.id == id } }
    }

    /// What the menu says when six are kept and the person asks to save a seventh.
    public static var fullLine: String {
        Localized.text("Six views are kept at most. Delete one in Manage Views to save another.")
    }
}

/// What saving a view came to.
public enum ChatViewSaving: Equatable, Sendable {
    /// Kept, as a new view or in place of the one with that name or that list.
    case kept(SavedChatView)
    /// Six are kept and the name and the list are both new.
    case full
    /// The list shows every chat, which needs no view.
    case nothingNarrows
    case unnamed

    public var view: SavedChatView? {
        if case .kept(let view) = self { return view }
        return nil
    }
}

/// The words of the Chat list group on Appearance, said once for every client.
public enum ChatListSettingsWords {
    public static var groupTitle: String { Localized.text("Chat list") }
    public static var rowsTitle: String { Localized.text("Chat list rows") }
    public static var previewTitle: String { Localized.text("Preview") }
    /// How many chats a look shows at once where the person is choosing.
    public static func fits(_ count: Int) -> String { Localized.text("%@ at a time", String(count)) }
    public static var offerTitle: String { Localized.text("How should the chat list look?") }
    public static var offerDetail: String {
        Localized.text("The same chats in four looks. You can change it later in Settings, under Appearance.")
    }
    public static var offerConfirm: String { Localized.text("Continue") }
    /// What no preset can hide, said under the presets.
    public static var rowsFooter: String {
        Localized.text(
            "A waiting turn, a failure and a stuck job always say so, whatever I choose. Pinned, saved and scheduled marks always show.")
    }
    public static var recentTitle: String { Localized.text("Recent") }
    public static var recentExplanation: String {
        Localized.text("Which end of Recent the list starts at. Waiting, working, pinned and saved chats stay above it.")
    }
    public static var landmarksTitle: String { Localized.text("Time landmarks") }
    public static var landmarksExplanation: String {
        Localized.text("Files Recent under Today, Yesterday, This week and the months before. Off, Recent is one list.")
    }
    public static var viewsTitle: String { Localized.text("Views") }
    public static var advancedTitle: String { Localized.text("Advanced") }
    public static var keepFilterTitle: String { Localized.text("Keep the filter while I read") }
    public static var keepFilterExplanation: String {
        Localized.text("On, a chat opened from a filtered list stays in it while I read. Off, opening a chat clears the filter.")
    }
    public static var hoverTitle: String { Localized.text("Row actions on hover") }
    public static var hoverExplanation: String {
        Localized.text("A row under the pointer offers Pin, Save, Archive and More where its age was.")
    }
    public static var resetTitle: String { Localized.text("Reset Chat List Settings") }
    public static var resetMessage: String {
        Localized.text("Rows, Recent and the filter go back to how they first were. Saved views are kept.")
    }
    public static var resetConfirm: String { Localized.text("Reset") }

    /// How many views are kept, for the row that opens them.
    public static func viewsCount(_ count: Int) -> String {
        count == 0 ? Localized.text("None") : ChatListStatus.count(count)
    }
}
