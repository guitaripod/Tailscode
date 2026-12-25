import CodingAgentKit
import Foundation
import Synchronization

/// Everything a model list is made from, read at one moment: the catalogs, the model in hand, what
/// this person reaches for, the walls their accounts are up against, the news and the week.
///
/// Two equal asks make the same list, so a list made ahead of a press is handed out exactly when
/// it is still the one the press would have made, and made again when anything it says has moved.
public struct ModelChooserAsk: Sendable, Equatable {
    public let sources: [ModelSource]
    public let selected: ModelSelection?
    public let recents: [ModelSelection]
    public let favorites: [ModelSelection]
    /// The quotas with a window that is used up. The rest say nothing a list wears, and their
    /// gauges move every minute: carrying them would make a list out of date by the figure of a
    /// window nobody has reached the end of.
    public let walls: [UsageQuota]
    public let showsPairs: Bool
    public let pins: [ModelPreset]
    public let aim: ChooserAim?
    let news: [ModelNewsItem]
    let week: Date?
    let used: Set<String>
    /// What this person has run lately, whose providers the list keeps to; empty keeps to none.
    public let reached: Set<ModelSelection>
    let turnedDown: Set<String>
    let resting: Bool
    /// The icons chosen, which every row, heading and door wears: a list drawn in others is drawn again.
    let looks: MarkLooks

    /// Reads what the device keeps for itself (stars, pins, news, the week, the routes taken) as
    /// it stands now. Safe on any thread.
    public init(
        sources: [ModelSource], selected: ModelSelection?,
        recents: [ModelSelection] = RecentModelsStore.all(),
        favorites: [ModelSelection] = ModelFavoritesStore.all(), quotas: [UsageQuota] = [],
        showsPairs: Bool = false, pins: [ModelPreset] = ModelPresetStore.explicit(),
        aim: ChooserAim? = nil, looks: MarkLooks = .current,
        reached: Set<ModelSelection> = ModelReach.lately()
    ) {
        self.sources = sources
        self.selected = selected
        self.recents = recents
        self.favorites = favorites
        self.walls = QuotaSurface.standing(in: quotas)
        self.showsPairs = showsPairs
        self.pins = pins
        self.aim = aim
        news = ModelNews.items().filter { $0.kind == .arrived }
        week = ModelIntelDesk.shared.book()?.fetchedAt
        used = Set(ModelRouteLedger.all().keys)
        self.reached = reached
        turnedDown = ModelIntelDesk.shared.skipped()
        resting = ModelIntelDesk.shared.isResting()
        self.looks = looks
    }

    /// Whether the week's board says the same for both: the same models within reach, the same week
    /// and the same ones already used, in the same icons.
    public func readsTheWeek(as other: ModelChooserAsk) -> Bool {
        week == other.week && used == other.used && resting == other.resting
            && sources == other.sources && looks == other.looks
    }

    public func chooser() -> ModelChooser {
        ModelChooser(
            sources: sources, selected: selected, recents: recents, favorites: favorites,
            quotas: walls, showsPairs: showsPairs, pins: pins, aim: aim, reached: reached)
    }
}

/// The model lists made before anybody pressed for one.
///
/// A client asks for the list it would open now whenever something it is made from moves, off the
/// thread that draws; the press then takes it. What it takes is never out of date: a list is only
/// handed out for an ask equal to the one it was made for, and anything else is made on the spot.
public final class ModelChooserShelf: Sendable {
    public static let shared = ModelChooserShelf()

    /// The chat's own list and the one that fills a slot, on two chats.
    static let capacity = 4
    /// The ages in a list ("out 3 days ago") are read when it is made.
    public static let goodFor: TimeInterval = 3600

    private struct Made: Sendable {
        let ask: ModelChooserAsk
        let chooser: ModelChooser
        let at: Date
    }

    private let made = Mutex<[Made]>([])
    private let clock: @Sendable () -> Date

    init(clock: @escaping @Sendable () -> Date = { Date() }) {
        self.clock = clock
    }

    /// Makes the list for an ask unless it is already here. Runs where it is called: a client
    /// calls it from a background task.
    @discardableResult
    public func prepare(_ ask: ModelChooserAsk) -> ModelChooser {
        if let held = held(ask) { return held }
        let chooser = ask.chooser()
        let entry = Made(ask: ask, chooser: chooser, at: clock())
        made.withLock { made in
            made.removeAll { $0.ask == ask }
            made.insert(entry, at: 0)
            if made.count > Self.capacity { made.removeLast(made.count - Self.capacity) }
        }
        return chooser
    }

    /// The list for an ask: the one already made when there is one, made now otherwise.
    public func take(_ ask: ModelChooserAsk) -> ModelChooser {
        held(ask) ?? ask.chooser()
    }

    /// Whether a list for this ask is standing ready.
    public func isReady(_ ask: ModelChooserAsk) -> Bool { held(ask) != nil }

    var count: Int { made.withLock { $0.count } }

    /// Lets every list go, for a device that is short of memory.
    public func empty() {
        made.withLock { $0 = [] }
    }

    private func held(_ ask: ModelChooserAsk) -> ModelChooser? {
        let now = clock()
        return made.withLock { made in
            made.first { now.timeIntervalSince($0.at) < Self.goodFor && $0.ask == ask }?.chooser
        }
    }
}
