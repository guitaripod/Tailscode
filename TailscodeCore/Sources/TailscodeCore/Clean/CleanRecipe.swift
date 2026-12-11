import CodingAgentKit
import Foundation

/// Everything a person decides about Clean, kept as one value: the stop, what is never cut, their
/// own rules in their own words, and the two switches behind Fine-tune.
public struct CleanRecipe: Sendable, Equatable, Codable {
    public var level: CleanLevel
    public var keeps: Set<CleanKeep>
    /// The person's rules, one line, read by the agent and by the model that tidies.
    public var rules: String
    /// A phone takes the stop one shorter.
    public var smallerScreensShorter: Bool
    /// The agent is asked to write at the stop as well, so the words are never written at all.
    public var tellsAgent: Bool
    /// A name the person gave a stop, by the stop's id.
    public var names: [String: String]
    /// A model tidies when one may: the person's own, or the device's. Off, the rules alone do,
    /// which costs nothing.
    public var modelTidies: Bool

    public static let ruleLimit = 240

    public static let standard = CleanRecipe(
        level: .edited, keeps: [.code, .errors], rules: "", smallerScreensShorter: true, tellsAgent: true,
        names: [:], modelTidies: true)

    public init(
        level: CleanLevel, keeps: Set<CleanKeep>, rules: String, smallerScreensShorter: Bool, tellsAgent: Bool,
        names: [String: String], modelTidies: Bool = true
    ) {
        self.level = level
        self.keeps = keeps
        self.rules = rules
        self.smallerScreensShorter = smallerScreensShorter
        self.tellsAgent = tellsAgent
        self.names = names
        self.modelTidies = modelTidies
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let standard = Self.standard
        level = (try? values.decodeIfPresent(CleanLevel.self, forKey: .level)) ?? standard.level
        keeps = (try? values.decodeIfPresent([String].self, forKey: .keeps))
            .map { Set($0.compactMap(CleanKeep.init(rawValue:))) } ?? standard.keeps
        rules = (try? values.decodeIfPresent(String.self, forKey: .rules)) ?? ""
        smallerScreensShorter = (try? values.decodeIfPresent(Bool.self, forKey: .smallerScreensShorter))
            ?? standard.smallerScreensShorter
        tellsAgent = (try? values.decodeIfPresent(Bool.self, forKey: .tellsAgent)) ?? standard.tellsAgent
        names = (try? values.decodeIfPresent([String: String].self, forKey: .names)) ?? [:]
        modelTidies = (try? values.decodeIfPresent(Bool.self, forKey: .modelTidies)) ?? standard.modelTidies
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(level, forKey: .level)
        try values.encode(keeps.map(\.rawValue).sorted(), forKey: .keeps)
        try values.encode(rules, forKey: .rules)
        try values.encode(smallerScreensShorter, forKey: .smallerScreensShorter)
        try values.encode(tellsAgent, forKey: .tellsAgent)
        try values.encode(names, forKey: .names)
        try values.encode(modelTidies, forKey: .modelTidies)
    }

    private enum CodingKeys: String, CodingKey {
        case level, keeps, rules, smallerScreensShorter, tellsAgent, names, modelTidies
    }

    /// The person's rules as the models read them: one line, trimmed, never longer than the limit.
    public var ruleLine: String {
        let flat = rules.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(flat.prefix(Self.ruleLimit))
    }

    /// The name a stop wears: the person's when they gave one.
    public func name(of level: CleanLevel) -> String {
        let given = names[level.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return given.isEmpty ? level.title : String(given.prefix(24))
    }

    /// What decides a tidied reply besides its stop, so a change to it tidies again.
    public var stamp: String {
        keeps.map(\.rawValue).sorted().joined(separator: ",") + "|" + ruleLine
    }

    /// The stop a reply is read at, on this surface, in a chat the person may have pinched.
    public func level(chat: CleanLevel?, surface: CleanSurface) -> CleanLevel {
        let base = chat ?? level
        guard surface == .small, smallerScreensShorter, base > .everyWord, chat == nil else { return base }
        return base.shorter()
    }
}

/// The person's recipe, device-local like everything else about how this app reads.
public enum CleanSetting {
    public static let key = "tailscode.clean.recipe"
    public static let didChange = Notification.Name("tailscode.clean.didChange")

    private static let lock = NSLock()
    nonisolated(unsafe) private static var memo: CleanRecipe?

    public static var current: CleanRecipe {
        if let held = lock.withLock({ memo }) { return held }
        let read = UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(CleanRecipe.self, from: $0) } ?? .standard
        lock.withLock { memo = read }
        return read
    }

    public static func set(_ recipe: CleanRecipe) {
        guard recipe != current else { return }
        if let data = try? JSONEncoder().encode(recipe) { UserDefaults.standard.set(data, forKey: key) }
        lock.withLock { memo = recipe }
        CleanState.bump()
    }

    public static func update(_ change: (inout CleanRecipe) -> Void) {
        var recipe = current
        change(&recipe)
        set(recipe)
    }

    /// Reads the stored recipe again: another window or a settings file changed it.
    public static func reload() {
        lock.withLock { memo = nil }
        CleanState.bump()
    }

    public static var title: String { Localized.text("Clean") }

    public static var explanation: String {
        Localized.text(
            "How much reading a reply asks of you. The agent is asked to write less, and a model you run tidies what it still writes. Pinch a reply to change it for one chat.")
    }
}

/// The stop a person pinched a chat to, which wins over the recipe's in that chat on every
/// surface. Kept for the chats last pinched.
public enum CleanChatLevels {
    public static let key = "tailscode.clean.chats"
    public static let held = 300

    private static let lock = NSLock()
    nonisolated(unsafe) private static var memo: [String: [Double]]?

    private static var all: [String: [Double]] {
        if let held = lock.withLock({ memo }) { return held }
        let read = UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:]
        lock.withLock { memo = read }
        return read
    }

    public static func level(for chat: String?) -> CleanLevel? {
        guard let chat, let entry = all[chat], let raw = entry.first else { return nil }
        return CleanLevel(rawValue: Int(raw))
    }

    public static func set(_ level: CleanLevel?, for chat: String, at date: Date = Date()) {
        var next = all
        if let level {
            next[chat] = [Double(level.rawValue), date.timeIntervalSince1970]
        } else {
            next[chat] = nil
        }
        if next.count > held {
            let oldest = next.sorted { ($0.value.last ?? 0) < ($1.value.last ?? 0) }.prefix(next.count - held)
            for (id, _) in oldest { next[id] = nil }
        }
        UserDefaults.standard.set(next, forKey: key)
        lock.withLock { memo = next }
        CleanState.bump()
    }

    /// One stop shorter (positive) or fuller (negative) for one chat, starting from the stop the
    /// chat is read at now. Gives back the stop it landed on, nil when it was already at the end.
    @discardableResult
    public static func nudge(_ chat: String, by steps: Int, surface: CleanSurface) -> CleanLevel? {
        let recipe = CleanSetting.current
        let now = recipe.level(chat: level(for: chat), surface: surface)
        let next = now.shorter(steps)
        guard next != now else { return nil }
        set(next == recipe.level ? nil : next, for: chat)
        return next
    }

    public static func reload() {
        lock.withLock { memo = nil }
    }
}

/// Which replies a person opened whole, in memory for this launch, and how often they did in each
/// chat: three opened at one stop and the chat offers the stop one fuller.
public enum CleanUnfold {
    public static let suggestAfter = 3

    private static let lock = NSLock()
    nonisolated(unsafe) private static var open: Set<String> = []
    nonisolated(unsafe) private static var counts: [String: (level: CleanLevel, count: Int)] = [:]
    nonisolated(unsafe) private static var declined: Set<String> = []

    public static func isOpen(_ key: String) -> Bool { lock.withLock { open.contains(key) } }

    public static func toggle(_ key: String, chat: String?, level: CleanLevel) {
        lock.withLock {
            if open.remove(key) == nil {
                open.insert(key)
                if let chat {
                    let held = counts[chat]
                    counts[chat] = (level, held.map { $0.level == level ? $0.count + 1 : 1 } ?? 1)
                }
            }
        }
        CleanState.bump(key)
    }

    /// The stop a chat could move to, when the person keeps opening replies there in full.
    public static func suggestion(for chat: String?, at level: CleanLevel) -> CleanLevel? {
        guard let chat, level > .everyWord else { return nil }
        return lock.withLock {
            guard !declined.contains(chat), let held = counts[chat], held.level == level,
                held.count >= suggestAfter
            else { return nil }
            return level.fuller()
        }
    }

    public static func decline(_ chat: String) {
        lock.withLock {
            declined.insert(chat)
            counts[chat] = nil
        }
        CleanState.bump()
    }

    public static func accept(_ chat: String, surface: CleanSurface) {
        lock.withLock { counts[chat] = nil }
        CleanChatLevels.nudge(chat, by: -1, surface: surface)
    }

    public static func reset() {
        lock.withLock {
            open.removeAll()
            counts.removeAll()
            declined.removeAll()
        }
    }
}

/// The numbers that change whenever anything a tidied reply depends on changed: one for every
/// reply (the recipe, a chat's stop, the person's model) and one per reply (a model's version
/// landing, the reply opened in full, an answer picked). A client keys what it caches for a settled
/// message on `generation(of:)`, so one landing rebuilds that message's rows and no other's.
public enum CleanState {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var value = 0
    nonisolated(unsafe) private static var replies: [String: Int] = [:]
    /// Past this many replies with a count of their own, the counts start over, and the shared
    /// number moves so nothing cached against a forgotten count is read again.
    static let heldReplies = 600

    public static var generation: Int { lock.withLock { value } }

    /// The number a message's rows depend on: the shared one and its answer's own.
    public static func generation(of message: ChatMessage) -> Int {
        let keys = CleanTranscript.answerKeys(of: message)
        return lock.withLock { keys.reduce(value) { $0 &* 31 &+ (replies[$1] ?? 0) } }
    }

    /// Moves the number for one reply (a row key, or a desk id that begins with one), or for every
    /// reply when there is no key.
    public static func bump(_ key: String? = nil) {
        lock.withLock {
            guard let key else {
                value &+= 1
                return
            }
            let reply = String(key.prefix { $0 != "|" })
            replies[reply, default: 0] &+= 1
            if replies.count > heldReplies {
                replies.removeAll()
                value &+= 1
            }
        }
        StoreNotice.post(CleanSetting.didChange, object: key.map { CleanChange(String($0.prefix { $0 != "|" })) })
    }
}

/// The reply a posted change is about; none means every reply.
public final class CleanChange: Sendable {
    public let key: String
    init(_ key: String) { self.key = key }

    public static func key(_ note: Notification) -> String? { (note.object as? CleanChange)?.key }
}
