import CodingAgentKit
import Foundation

/// Everything that decides which chats a list shows: where it is and what narrows it. Every
/// client holds one lens per list and changes it only through these values, so a view, a facet, a
/// place and a clear all mean the same thing on every screen.
public struct ChatListLens: Hashable, Sendable {
    public var scope: ChatListScope
    public var filter: ChatListFilter

    public static let everything = ChatListLens()

    public init(scope: ChatListScope = .all, filter: ChatListFilter = .none) {
        self.scope = scope
        self.filter = filter
    }

    /// Whether the list shows less than every chat.
    public var narrows: Bool { scope != .all || filter.isActive }

    /// Whether two lenses show the same chats the way a person reads them: the same place, the
    /// same facets, and the same words once case, accents and spacing are set aside.
    public func reads(like other: ChatListLens) -> Bool {
        scope == other.scope && filter.states == other.filter.states
            && filter.unreadOnly == other.filter.unreadOnly && filter.models == other.filter.models
            && filter.efforts == other.filter.efforts
            && ChatListMatcher(filter.text).terms == ChatListMatcher(other.filter.text).terms
    }

    /// The lens with one facet turned on or off.
    public func toggling(_ bucket: ChatStateBucket) -> ChatListLens {
        var next = self
        next.filter.toggle(bucket)
        return next
    }

    public func toggling(model: String) -> ChatListLens {
        var next = self
        next.filter.toggle(model: model)
        return next
    }

    public func toggling(effort: String) -> ChatListLens {
        var next = self
        next.filter.toggle(effort: effort)
        return next
    }

    public func togglingUnread() -> ChatListLens {
        var next = self
        next.filter.unreadOnly.toggle()
        return next
    }

    /// The lens held to another place, the facets and words kept.
    public func placed(_ scope: ChatListScope) -> ChatListLens {
        var next = self
        next.scope = scope
        return next
    }

    /// Facets and words off, the place kept: what a clear does, since the place has its own way
    /// out beside it.
    public var cleared: ChatListLens { ChatListLens(scope: scope) }

    /// The facets, the words and the place in a few words, the way a new view is offered a name:
    /// "crucible", "Needs you · arch", "Unread · Tailscode".
    public func suggestedName(serverName: (String) -> String?) -> String {
        var parts: [String] = []
        let typed = filter.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { parts.append(typed) }
        if let facets = filter.facetTitle { parts.append(facets) }
        switch scope {
        case .all: break
        case .machine: parts.append(scope.title(serverName: serverName))
        case .project(let project): parts.append(project.name)
        }
        return parts.joined(separator: " · ")
    }

    /// What a view, or a list about to be kept as one, narrows by: "Needs you · “crucible” · arch".
    public func summary(serverName: (String) -> String?, scopeTitle: String? = nil) -> String? {
        var parts: [String] = []
        if let facets = filter.facetTitle { parts.append(facets) }
        let typed = filter.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { parts.append(Localized.text("“%@”", typed)) }
        if scope != .all {
            let named = scope.title(serverName: serverName)
            parts.append(serverName(scope.profileID ?? "") == nil ? (scopeTitle ?? named) : named)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// The saved views read against the list: which one is showing, and what pressing one does.
public enum ChatListViews {
    /// The one view the list is showing now, nil when it shows none. Two views never both read as
    /// on, because saving never keeps two views of one list.
    public static func active(_ views: [SavedChatView], lens: ChatListLens) -> SavedChatView? {
        views.first { $0.lens.reads(like: lens) }
    }

    /// Where a press on a view takes the list: into the view, or, when the list is showing it
    /// already, back to every chat, so the same press is the way in and the way out.
    public static func pressing(_ view: SavedChatView, from lens: ChatListLens) -> ChatListLens {
        view.lens.reads(like: lens) ? .everything : view.lens
    }

    /// What the filter control is called: the view showing, else the facets on, else Filter.
    public static func controlTitle(_ views: [SavedChatView], lens: ChatListLens) -> String {
        if let view = active(views, lens: lens) { return view.name }
        return lens.filter.facetTitle ?? Localized.text("Filter")
    }

    /// The line under a view's name in a menu: why it cannot be applied, or what it narrows by.
    public static func detail(
        _ view: SavedChatView, profiles: Set<String>, projects: Set<ProjectScope>,
        serverName: (String) -> String?
    ) -> String? {
        view.unavailable(profiles: profiles, projects: projects)
            ?? view.lens.summary(serverName: serverName, scopeTitle: view.scopeTitle)
    }
}

/// How many chats in the place each facet would show, counted with the words typed: what the
/// filter control writes beside Needs you, Working and Unread so a facet is never pressed blind.
public struct ChatListFacetCounts: Equatable, Sendable {
    public var needsYou = 0
    public var working = 0
    public var unread = 0
    /// How many chats run on each model family, and at each effort.
    public var models: [String: Int] = [:]
    public var efforts: [String: Int] = [:]

    public init(
        needsYou: Int = 0, working: Int = 0, unread: Int = 0, models: [String: Int] = [:],
        efforts: [String: Int] = [:]
    ) {
        self.needsYou = needsYou
        self.working = working
        self.unread = unread
        self.models = models
        self.efforts = efforts
    }

    /// The models a control offers, the busiest first, at most `limit`, with every one kept by
    /// `filter` among them even when nothing in the place runs on it now.
    public func modelChoices(keeping filter: ChatListFilter, limit: Int = 8) -> [String] {
        let busiest = models.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit).map(\.key)
        return busiest + ChatModelFacet.ordered(models: filter.models.subtracting(busiest))
    }

    /// The efforts a control offers, lowest first, with every one kept by `filter` among them.
    public func effortChoices(keeping filter: ChatListFilter) -> [String] {
        let offered = efforts.filter { ChatModelFacet.offers(effort: $0.key, count: $0.value) }.keys
        return ChatModelFacet.ordered(efforts: Set(offered).union(filter.efforts))
    }

    public func count(_ bucket: ChatStateBucket) -> Int {
        switch bucket {
        case .needsYou: return needsYou
        case .working: return working
        }
    }
}

/// The places a list can be held to, each with the chats the filter would keep there: every chat,
/// each machine, and the projects of the machine the list is on, the most recently busy first.
public struct ChatListPlaces: Equatable, Sendable {
    public struct Project: Equatable, Sendable {
        public let scope: ProjectScope
        public let count: Int
        public let latest: Date
    }

    public let all: Int
    public let machines: [String: Int]
    public let projects: [Project]

    /// - Parameter rows: the listed rows, before any scope or filter.
    /// - Parameter limit: how many projects are offered; the one the list is on is always among
    ///   them.
    public static func reading(_ rows: [SessionRowModel], lens: ChatListLens, limit: Int = 6) -> ChatListPlaces {
        let matcher = ChatListMatcher(lens.filter.text)
        let machine = lens.scope.profileID
        var all = 0
        var machines: [String: Int] = [:]
        var projects: [ProjectScope: (count: Int, latest: Date)] = [:]
        for row in rows {
            let kept = lens.filter.admitsFacets(row) && (matcher.isEmpty || matcher.matches(row))
            let profileID = row.entry.profileID
            if kept {
                all += 1
                machines[profileID, default: 0] += 1
            }
            guard machine == nil || machine == profileID else { continue }
            let project = ProjectScope(of: row.entry)
            let updated = row.entry.session.updatedAt
            let held = projects[project] ?? (0, .distantPast)
            projects[project] = (held.count + (kept ? 1 : 0), max(held.latest, updated))
        }
        var ranked = projects.filter { $0.key.directory?.isEmpty == false }
            .map { Project(scope: $0.key, count: $0.value.count, latest: $0.value.latest) }
            .sorted { $0.latest != $1.latest ? $0.latest > $1.latest : $0.scope.name < $1.scope.name }
        if ranked.count > limit {
            let current = lens.scope.project
            let pinned = ranked.first { $0.scope == current }
            ranked = Array(ranked.prefix(limit))
            if let pinned, !ranked.contains(pinned) { ranked[limit - 1] = pinned }
        }
        return ChatListPlaces(all: all, machines: machines, projects: ranked)
    }
}
