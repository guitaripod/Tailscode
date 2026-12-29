import Foundation

/// Which box a bar of pills stands over: a chat's, or the one on Home that starts them.
public enum BarSurface: String, CaseIterable, Sendable {
    case chat
    case home

    /// What the bar holds before anybody changed it: everything a chat has to say, and nothing on Home but
    /// the pills a message cannot do without.
    public var standard: [BarButton] {
        self == .chat ? BarButton.allCases.filter { $0.group == .readings } : []
    }

    public var title: String { self == .chat ? Localized.text("Chat") : Localized.text("Home") }
}

/// Everything a bar over a message box can hold besides the person's own words. The raw values are stored
/// and read by every later version: added to, never renamed.
public enum BarButton: String, CaseIterable, Sendable {
    case preview, agents, background, goal, context, wall, cache, spend, git, chapters
    case status, resume, again
    case photos, camera, file, paste, commands
    case copyAnswer, find, share, files, terminal, compact, setGoal, call, keep, archive, fork, newChat, handOff, askLater
    case pullRequest
    case newest, top, lastPrompt
    case actions, studio, schedules, usage, colosseum

    /// What a button is for, which is how the ones to choose from are laid out.
    public enum Group: CaseIterable, Sendable {
        case readings, replies, message, actions, places

        public var title: String {
            switch self {
            case .readings: return Localized.text("Shown when there is something to say")
            case .replies: return Localized.text("Replies")
            case .message: return Localized.text("Into the message")
            case .actions: return Localized.text("Actions")
            case .places: return Localized.text("Go to")
            }
        }
    }

    public var group: Group {
        switch self {
        case .preview, .agents, .background, .goal, .context, .wall, .cache, .spend, .git, .chapters: return .readings
        case .status, .resume, .again: return .replies
        case .photos, .camera, .file, .paste, .commands: return .message
        case .copyAnswer, .find, .share, .files, .terminal, .compact, .setGoal, .call, .keep, .archive, .fork, .newChat,
            .handOff, .askLater, .actions:
            return .actions
        case .newest, .top, .lastPrompt, .pullRequest, .studio, .schedules, .usage, .colosseum: return .places
        }
    }

    public var surfaces: Set<BarSurface> {
        switch self {
        case .photos, .camera, .file, .paste, .askLater, .colosseum: return [.chat, .home]
        case .actions, .studio, .schedules, .usage: return [.home]
        default: return [.chat]
        }
    }

    public static func offered(on surface: BarSurface, in group: Group) -> [BarButton] {
        allCases.filter { $0.group == group && $0.surfaces.contains(surface) }
    }

    /// The name on the pill, and in the list of what a bar can hold.
    public var title: String {
        switch self {
        case .preview: return Localized.text("Preview")
        case .agents: return Localized.text("Agents")
        case .background: return Localized.text("Background")
        case .goal: return Localized.text("Goal")
        case .context: return Localized.text("Context")
        case .wall: return Localized.text("Limit runs out")
        case .cache: return Localized.text("Cache")
        case .spend: return Localized.text("What it cost")
        case .git: return Localized.text("Repository")
        case .chapters: return Localized.text("Chapters")
        case .status: return ChatNudge.status.title
        case .resume: return ChatNudge.resume.title
        case .again: return Localized.text("Try again")
        case .photos: return Localized.text("Photo Library")
        case .camera: return Localized.text("Camera")
        case .file: return Localized.text("File")
        case .paste: return Localized.text("Paste")
        case .commands: return Localized.text("Commands")
        case .copyAnswer: return Localized.text("Copy answer")
        case .find: return Localized.text("Find")
        case .share: return Localized.text("Share")
        case .files: return Localized.text("Files")
        case .terminal: return Localized.text("Terminal")
        case .compact: return Localized.text("Compact")
        case .setGoal: return Localized.text("Set a goal")
        case .call: return Localized.text("Call")
        case .keep: return Localized.text("Save")
        case .archive: return Localized.text("Archive")
        case .fork: return Localized.text("Fork")
        case .newChat: return Localized.text("New chat")
        case .handOff: return DelegateHandoff.menuTitle
        case .askLater: return ScheduleWords.askLaterMenu
        case .pullRequest: return Localized.text("Pull request")
        case .newest: return Localized.text("Newest")
        case .top: return Localized.text("Top")
        case .lastPrompt: return Localized.text("Previous Prompt")
        case .actions: return Localized.text("Actions")
        case .studio: return Localized.text("Studio")
        case .schedules: return Localized.text("Scheduled")
        case .usage: return Localized.text("Usage")
        case .colosseum: return Localized.text("Colosseum")
        }
    }

    public var symbol: String {
        switch self {
        case .preview: return "iphone"
        case .agents: return "person.2"
        case .background: return "hourglass"
        case .goal, .setGoal: return "target"
        case .context: return "gauge.with.dots.needle.50percent"
        case .wall: return "clock.badge.exclamationmark"
        case .cache: return "snowflake"
        case .spend: return "creditcard"
        case .git: return "arrow.trianglehead.branch"
        case .chapters: return "book.pages"
        case .status: return ChatNudge.status.symbol
        case .resume: return ChatNudge.resume.symbol
        case .again: return "arrow.clockwise"
        case .photos: return "photo.on.rectangle"
        case .camera: return "camera"
        case .file: return "paperclip"
        case .paste: return "doc.on.clipboard"
        case .commands: return "command"
        case .copyAnswer: return "doc.on.doc"
        case .find: return "magnifyingglass"
        case .share: return "square.and.arrow.up"
        case .files: return "folder"
        case .terminal: return "terminal"
        case .compact: return "arrow.down.right.and.arrow.up.left"
        case .call: return VoiceCallEntryPoint.symbol
        case .keep: return "bookmark"
        case .archive: return "archivebox"
        case .fork: return "arrow.triangle.branch"
        case .newChat: return "square.and.pencil"
        case .handOff: return DelegateEntryPoint.symbol
        case .askLater, .schedules: return "clock"
        case .pullRequest: return "arrow.triangle.pull"
        case .newest: return "arrow.down.to.line"
        case .top: return "arrow.up.to.line"
        case .lastPrompt: return "chevron.up"
        case .actions: return "bolt.fill"
        case .studio: return StudioEntryPoint.symbol
        case .usage: return "chart.bar"
        case .colosseum: return "building.columns"
        }
    }
}

/// One pill on a bar: a button by its name, or words of the person's own.
public struct BarItem: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    /// The person's own words, on a pill that says them.
    public var words: String?
    /// Whether the words leave at the press or are put in the box to be read first.
    public var sends: Bool
    /// Whether the pill is its icon alone.
    public var isIcon: Bool

    public init(_ button: BarButton) {
        self.init(id: button.rawValue, words: nil, sends: false)
    }

    public init(words: String, sends: Bool) {
        self.init(id: "words:" + UUID().uuidString, words: words, sends: sends)
    }

    private init(id: String, words: String?, sends: Bool) {
        self.id = id
        self.words = words
        self.sends = sends
        isIcon = false
    }

    private enum CodingKeys: String, CodingKey {
        case id, words, sends, isIcon
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        words = try container.decodeIfPresent(String.self, forKey: .words)
        sends = try container.decodeIfPresent(Bool.self, forKey: .sends) ?? false
        isIcon = try container.decodeIfPresent(Bool.self, forKey: .isIcon) ?? false
    }

    public var button: BarButton? { words == nil ? BarButton(rawValue: id) : nil }
    /// Whether the pill only says something, when there is something to say. One this version does not know counts as one.
    var isReading: Bool { words == nil && button.map { $0.group == .readings } ?? true }
    public var title: String { words ?? button?.title ?? id }
    public var symbol: String { button?.symbol ?? (sends ? "paperplane" : "text.cursor") }
}

/// The pills over one box, in the person's order.
///
/// What this version does not know, a button of a later one, is kept in its place and not shown. A reading
/// that a later version adds comes to the bar by itself, and one the person took off stays off.
public struct ComposerBar: Codable, Equatable, Sendable {
    public private(set) var items: [BarItem]
    private var removed: Set<String>

    /// The most pills a bar holds, past which it is a list to search and no longer a bar.
    public static let limit = 24
    /// The most characters a pill's words may be.
    public static let longestWords = 400

    public init(on surface: BarSurface) {
        items = surface.standard.map { BarItem($0) }
        removed = []
    }

    /// The bar as `surface` can show it.
    public func shown(on surface: BarSurface) -> [BarItem] {
        items.filter { $0.words != nil || $0.button?.surfaces.contains(surface) == true }
    }

    public func holds(_ button: BarButton) -> Bool { items.contains { $0.id == button.rawValue } }

    public var isFull: Bool { items.count >= Self.limit }

    /// Puts `item` on the bar, or nowhere when it is there already or the bar is full. What a person presses goes
    /// after the last pill they press and so before the readings that trail it, which come and go and would move it
    /// under the finger; a reading goes to the end.
    @discardableResult
    public mutating func add(_ item: BarItem) -> Bool {
        guard !isFull, !items.contains(where: { $0.id == item.id }) else { return false }
        removed.remove(item.id)
        let place = item.isReading ? items.endIndex : items.lastIndex { !$0.isReading }.map { $0 + 1 } ?? 0
        items.insert(item, at: place)
        return true
    }

    public mutating func remove(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if items[index].words == nil { removed.insert(id) }
        items.remove(at: index)
    }

    /// Puts the pills in the order of `ids`. One that is not named keeps its place behind the one it followed.
    public mutating func order(_ ids: [String]) {
        let named = Set(ids)
        var slots = items.filter { named.contains($0.id) }
        slots.sort { (ids.firstIndex(of: $0.id) ?? 0) < (ids.firstIndex(of: $1.id) ?? 0) }
        var next = slots.makeIterator()
        items = items.map { named.contains($0.id) ? next.next() ?? $0 : $0 }
    }

    public mutating func change(_ id: String, _ change: (inout BarItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    /// The stored bar with what `surface` has gained since, and nothing in it twice.
    func settled(on surface: BarSurface) -> ComposerBar {
        var bar = self
        var seen: Set<String> = []
        bar.items = bar.items.filter { seen.insert($0.id).inserted }
        for button in surface.standard where !seen.contains(button.rawValue) && !removed.contains(button.rawValue) {
            bar.items.append(BarItem(button))
        }
        return bar
    }
}

/// Where the bars are kept: a key to a box, on this device.
public enum ComposerBarStore {
    public static let didChange = Notification.Name("tailscode.composerBar.didChange")

    public static func key(_ surface: BarSurface) -> String { "tailscode.composerBar." + surface.rawValue }

    public static func bar(on surface: BarSurface, in defaults: UserDefaults = .standard) -> ComposerBar {
        defaults.data(forKey: key(surface))
            .flatMap { try? JSONDecoder().decode(ComposerBar.self, from: $0) }?
            .settled(on: surface) ?? ComposerBar(on: surface)
    }

    public static func update(
        _ surface: BarSurface, in defaults: UserDefaults = .standard, _ change: (inout ComposerBar) -> Void
    ) {
        let before = bar(on: surface, in: defaults)
        var bar = before
        change(&bar)
        guard bar != before, let data = try? JSONEncoder().encode(bar) else { return }
        defaults.set(data, forKey: key(surface))
        StoreNotice.post(didChange)
    }

    public static func reset(_ surface: BarSurface, in defaults: UserDefaults = .standard) {
        guard defaults.data(forKey: key(surface)) != nil else { return }
        defaults.removeObject(forKey: key(surface))
        StoreNotice.post(didChange)
    }
}

/// The short messages a person keeps typing, counted on this device alone, so a bar can offer to say them.
///
/// Only a whole message of a few words is counted, never a command and never a line of a longer one, and a
/// message nobody has sent for two months is forgotten.
public enum OftenSaid {
    struct Entry: Codable, Equatable {
        var words: String
        var count: Int
        var last: Date
    }

    static let key = "tailscode.oftenSaid"
    static let longest = 24
    static let limit = 40
    static let lifetime: TimeInterval = 60 * 86_400
    /// How many times makes a habit.
    static let habit = 3

    public static func note(_ message: String, at now: Date = Date(), in defaults: UserDefaults = .standard) {
        let words = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...longest).contains(words.count), !words.contains("\n"), words.first != "/", words.first != "@" else { return }
        var entries = read(defaults).filter { now.timeIntervalSince($0.last) < lifetime }
        if let index = entries.firstIndex(where: { same($0.words, words) }) {
            entries[index].count += 1
            entries[index].last = now
        } else {
            entries.append(Entry(words: words, count: 1, last: now))
        }
        entries = Array(entries.sorted { $0.last > $1.last }.prefix(limit))
        defaults.set(try? JSONEncoder().encode(entries), forKey: key)
    }

    /// What is said most, without what `bar` says already.
    public static func offers(
        beside bar: ComposerBar, most: Int = 4, at now: Date = Date(), in defaults: UserDefaults = .standard
    ) -> [String] {
        let said = bar.items.compactMap(\.words) + ChatNudge.all.map(\.prompt)
        return read(defaults)
            .filter { entry in
                entry.count >= habit && now.timeIntervalSince(entry.last) < lifetime && !said.contains { same($0, entry.words) }
            }
            .sorted { ($0.count, $0.last) > ($1.count, $1.last) }
            .prefix(most).map(\.words)
    }

    private static func same(_ one: String, _ other: String) -> Bool {
        func bare(_ words: String) -> String { words.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) }
        return bare(one) == bare(other)
    }

    private static func read(_ defaults: UserDefaults) -> [Entry] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }
}
