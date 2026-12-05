import Foundation

/// The turn a card follows, told in short by the person's own model, as the large card says it:
/// what the turn is for and what it is doing or came to.
///
/// It never rides in the card's state. tailscode-server writes that state over while the phone sleeps
/// and cannot know a telling, which is the phone's alone, so a telling in the state would come and
/// go with every push. The app keeps it in the shared container by conversation instead, and the
/// widget reads it as it draws, as it reads the card's size. Only a model's telling is kept, never
/// an outline, and nothing in it is counted: it is the model's two strings.
public struct LiveActivityTelling: Codable, Sendable, Hashable {
    public var title: String
    public var sentence: String
    /// When this device kept it, by its own clock.
    public var keptAt: Date

    public init(title: String, sentence: String, keptAt: Date) {
        self.title = LiveActivityBrief.cut(title, to: Self.titleLimit)
        self.sentence = LiveActivityBrief.cut(sentence, to: Self.sentenceLimit)
        self.keptAt = keptAt
    }

    /// A closed card's line as a card keeps it: nil for an outline, which no model wrote.
    public init?(_ line: NeuralGistLine?, keptAt: Date) {
        guard let line, line.isModelWritten else { return nil }
        let sentence = line.sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty else { return nil }
        self.init(title: line.title, sentence: sentence, keptAt: keptAt)
    }

    public static let titleLimit = 90
    public static let sentenceLimit = 240

    /// The model's mark and its title, or "In short" under the mark when it gave none.
    public var heading: String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(NeuralGistWords.mark) \(title.isEmpty ? NeuralGistWords.title : title)"
    }

    /// Whether this telling is of the turn a card shows. A telling is kept while its turn runs or
    /// after it ended, so it always comes after the turn began; the next turn, sent here or pushed
    /// by a server while the phone slept, begins after it was kept and drops it without anybody
    /// clearing it.
    public func belongs(toTurnStartedAt startedAt: Date) -> Bool {
        keptAt >= startedAt
    }

    public func says(_ other: LiveActivityTelling?) -> Bool {
        other?.title == title && other?.sentence == sentence
    }
}

/// Where the tellings of the standing cards are kept, by conversation, in the container the widget
/// shares. At most `held`, newest kept: the platform lets an app stand five cards.
public enum LiveActivityTellings {
    public static let key = "tailscode.liveActivity.tellings"
    public static let held = 8

    public static func telling(for sessionID: String) -> LiveActivityTelling? {
        all()[sessionID]
    }

    public static var sessionIDs: Set<String> { Set(all().keys) }

    /// Keeps a card's telling, or takes it away when there is none.
    public static func keep(_ telling: LiveActivityTelling?, for sessionID: String) {
        var kept = all()
        guard kept[sessionID] != telling else { return }
        kept[sessionID] = telling
        if kept.count > held {
            let newest = kept.sorted { $0.value.keptAt > $1.value.keptAt }.prefix(held)
            kept = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
        save(kept)
    }

    /// Drops the tellings of every card that no longer stands.
    public static func keepOnly(_ sessionIDs: Set<String>) {
        let kept = all()
        let left = kept.filter { sessionIDs.contains($0.key) }
        guard left.count != kept.count else { return }
        save(left)
    }

    private static func all() -> [String: LiveActivityTelling] {
        guard let data = LiveActivitySettings.defaults.data(forKey: key),
            let kept = try? JSONDecoder().decode([String: LiveActivityTelling].self, from: data)
        else { return [:] }
        return kept
    }

    private static func save(_ kept: [String: LiveActivityTelling]) {
        let defaults = LiveActivitySettings.defaults
        guard !kept.isEmpty, let data = try? JSONEncoder().encode(kept) else {
            defaults.removeObject(forKey: key)
            return
        }
        defaults.set(data, forKey: key)
    }
}
