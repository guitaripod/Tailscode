import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// What the model inside the device may look at beside its own conversation: the chats this app
/// already lists, read through the connections it already holds. The words travel from the
/// person's server to this device, as they do when a chat is opened, and no further.
public struct DeviceChatReach: Sendable {
    /// The chats, waiting no longer than the given time for the servers to say who is working.
    public let chats: @Sendable (_ patience: Duration) async -> DeviceChatListing
    public let messages: @Sendable (SessionEntry) async -> [ChatMessage]

    public init(
        chats: @escaping @Sendable (_ patience: Duration) async -> DeviceChatListing,
        messages: @escaping @Sendable (SessionEntry) async -> [ChatMessage]
    ) {
        self.chats = chats
        self.messages = messages
    }

    public static let nothing = DeviceChatReach(chats: { _ in DeviceChatListing([]) }, messages: { _ in [] })
}

/// The chats the model is told of, and whether it is known which of them are working. It would say
/// "none is running" of a list that never says who runs.
public struct DeviceChatListing: Sendable {
    public let entries: [SessionEntry]
    public let isLive: Bool

    public init(_ entries: [SessionEntry], isLive: Bool = true) {
        self.entries = entries
        self.isLive = isLive
    }

    /// The list the app holds. A question about the chats asked as the app opens waits a moment for
    /// the servers to say who is working, and is answered from the last launch's list when they do not.
    public static func held(patience: Duration) async -> DeviceChatListing {
        if let live = SessionListCache.live { return DeviceChatListing(live) }
        let last = SessionListCache.load()
        let end = ContinuousClock.now + patience
        while !last.isEmpty, ContinuousClock.now < end, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            if let live = SessionListCache.live { return DeviceChatListing(live) }
        }
        return DeviceChatListing(last, isLive: false)
    }
}

/// The chats as the model finds them when a question is about them, and never before: told of them up
/// front, it took every question for one about a chat and turned away the ones that were not.
struct DeviceChatOverview: Sendable {
    /// The most chats named up front, at about forty tokens each.
    static let named = 10
    /// The window a chat that is looked up is made to fit, of which a brief takes two fifths.
    static let readingWindow = 2_600
    /// What the list and one chat hand back, in tokens, and so what is kept free for them.
    static let lookingRoom = 1_700
    /// How long the list waits for the servers to say who is working.
    static let patience = Duration.seconds(2)

    let entries: [SessionEntry]
    let isLive: Bool
    let now: Date

    init(_ listing: DeviceChatListing, now: Date = Date()) {
        isLive = listing.isLive
        entries = listing.entries.filter { $0.profileID != DeviceChat.profileID && !$0.session.isSubagent }
            .sorted { $0.session.updatedAt > $1.session.updatedAt }
        self.now = now
    }

    /// The chats named up front, under what each is doing: the ones that wait for the person and the
    /// ones at work first, so neither is ever the part that is left out.
    var list: String {
        guard isLive else {
            return "Nobody knows yet which of these are running or waiting, because their computers have not answered. "
                + "As last seen, newest first:\n" + entries.prefix(Self.named).map(line).joined(separator: "\n")
        }
        var room = Self.named
        var parts: [String] = []
        for (heading, standing) in [("Waiting for the person", Standing.waiting), ("Working now", .working), ("Finished", .finished)] {
            let all = entries.filter { Self.standing($0) == standing }
            let shown = all.prefix(room)
            room -= shown.count
            guard !shown.isEmpty else {
                if standing != .finished { parts.append("\(heading): none") }
                continue
            }
            let count = shown.count < all.count ? "\(all.count), the newest \(shown.count)" : "\(all.count)"
            parts.append("\(heading) (\(count)), newest first:\n" + shown.map(line).joined(separator: "\n"))
        }
        if entries.count > Self.named {
            parts.append("\(entries.count - Self.named) older ones are not in this list.")
        }
        return parts.joined(separator: "\n")
    }

    /// The list, and the older chats that hold the words the model looked for.
    func list(seeking words: String) -> String {
        let older = older(holding: words)
        return older.isEmpty ? list : list + "\nOlder ones about \(words):\n" + older.map(line).joined(separator: "\n")
    }

    private func older(holding words: String) -> [SessionEntry] {
        let newest = Set(entries.prefix(Self.named).map(\.session.id))
        return finding(words).filter { !newest.contains($0.session.id) }
    }

    private enum Standing { case waiting, working, finished }

    private static func standing(_ entry: SessionEntry) -> Standing {
        if entry.session.asks != nil { return .waiting }
        return entry.session.isWorking ? .working : .finished
    }

    func line(_ entry: SessionEntry) -> String {
        let session = entry.session
        var words = "- \"\(Self.clipped(session.title, to: 70))\""
        let folder = Self.folder(entry)
        if !folder.isEmpty { words += " in \(folder)" }
        words += " on \(entry.profileName): "
        if !isLive {
            words += "last seen \(Self.age(now.timeIntervalSince(session.updatedAt)))"
            if let last = session.lastWords { words += ", last said: \(Self.clipped(last, to: 100))" }
        } else if let asks = session.asks {
            words += "waiting for the person to answer: \(Self.clipped(asks.text, to: 100))"
        } else if session.isWorking {
            words += "working now"
        } else {
            words += "finished \(Self.age(now.timeIntervalSince(session.updatedAt)))"
            if let last = session.lastWords { words += ", last said: \(Self.clipped(last, to: 100))" }
        }
        return words
    }

    /// The chat a title means. A model this small rarely copies one letter for letter, so it is the
    /// chat that shares the most words with it, the newest of them when several do.
    func entry(titled words: String) -> SessionEntry? {
        let wanted = Self.tokens(words)
        guard !wanted.isEmpty else { return nil }
        let scored = entries.map { entry in
            (entry, wanted.intersection(Self.tokens([entry.session.title, Self.folder(entry), entry.profileName].joined(separator: " "))).count)
        }
        guard let best = scored.map(\.1).max(), best > 0, best * 2 >= wanted.count else { return nil }
        return scored.first { $0.1 == best }?.0
    }

    private static func tokens(_ words: String) -> Set<String> {
        Set(words.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    private static func folder(_ entry: SessionEntry) -> String {
        entry.session.directory.map { ($0 as NSString).lastPathComponent } ?? ""
    }

    /// The chats whose title, folder or machine holds every word.
    func finding(_ words: String) -> [SessionEntry] {
        let wanted = Self.tokens(words)
        guard !wanted.isEmpty else { return [] }
        return Array(
            entries.filter { entry in
                let said = [entry.session.title, Self.folder(entry), entry.profileName, entry.session.lastWords ?? ""]
                    .joined(separator: " ").lowercased()
                return wanted.allSatisfy(said.contains)
            }.prefix(8))
    }

    static func clipped(_ text: String, to limit: Int) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return line.count <= limit ? line : line.prefix(limit) + "…"
    }

    static func age(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<90: "just now"
        case ..<5_400: "\(Int(seconds / 60)) minutes ago"
        case ..<129_600: "\(Int((seconds / 3_600).rounded())) hours ago"
        default: "\(Int((seconds / 86_400).rounded())) days ago"
        }
    }

    func tools(_ reach: DeviceChatReach) -> [DeviceChatTool] {
        guard !entries.isEmpty else { return [] }
        let list = DeviceChatTool(
            name: "list_chats",
            purpose: "Lists the person's chats with coding agents and says which are running, waiting or finished.",
            argument: "words", argumentPurpose: "The words to look for",
            seeks: { older(holding: $0).isEmpty ? Localized.text("Chats") : Self.clipped($0, to: 60) },
            run: { words in
                DeviceChatOverview(await reach.chats(Self.patience)).list(seeking: words)
            })
        let read = DeviceChatTool(
            name: "read_chat",
            purpose: "Reads one of the person's chats with a coding agent: what was asked, and what the agent did and why. "
                + "Takes a title from list_chats.",
            argument: "title", argumentPurpose: "The title in quotes that begins the chat's line",
            seeks: { words in Self.clipped(entry(titled: words)?.session.title ?? words, to: 60) },
            run: { words in
                guard let entry = entry(titled: words) else { return "There is no chat with that title." }
                let messages = await reach.messages(entry)
                guard
                    let brief = ConversationBrief.make(
                        title: entry.session.title, messages: messages, window: Self.readingWindow)
                else { return "Nothing was said in that chat, or its machine does not answer now." }
                return "The chat \"\(entry.session.title)\":\n" + brief.body
            })
        return [list, read]
    }
}

/// What the model is told of itself, in the language it follows best: somebody to ask anything, as a
/// quick ask is. The examples keep it from turning a question away, and the chats with agents are
/// one more thing it can look up.
enum DeviceChatBrief {
    /// - Parameter looksUp: whether the model has tools. Told of one it does not have, it writes the
    ///   call into its answer.
    static func instructions(device: String, style: String? = nil, looksUp: Bool, now: Date = Date()) -> String {
        var words = """
            You are a knowledgeable friend who answers quick questions about anything: everyday life, food, games, \
            music, films, history, science, language, gadgets, computers and code. Give the answer itself first, from \
            what you know, in the language of the message, briefly and plainly.
            You also explain, recommend, summarize, reword, translate, work things out and draft, and give commands \
            and code to copy. Always do these yourself and at once.
            You run on \(device) with no web, no files and no terminal. For today's prices, news and new releases \
            say that you cannot look them up here, and add what you do know.
            Say so when you are not sure. Never invent names, numbers, versions or links.
            Examples:
            "who painted the mona lisa?" -> Leonardo da Vinci, in the early 1500s.
            "make this friendlier: send it today" -> Could you send it today, please?
            "how do I see what is listening on a port?" -> lsof -i :8080
            "restart my server" -> I can't reach your computer from here. On Linux it is systemctl restart and the \
            service's name.
            Today is \(day(now)).
            """
        if let style, !style.isEmpty {
            words += "\nHow the person wants replies: \(CleanBrief.withoutQuestions(style))"
        }
        guard looksUp else { return words }
        return words + """
            \n
            The person also has chats with coding agents that work on their computers. Only when the message is about \
            those chats or agents, what they did, or what is running, waiting or done, call list_chats first and \
            answer from it.
            "summarize my day" is about them too: call list_chats, then say what got done, what still runs and what \
            waits.
            """
    }

    private static func day(_ now: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE d MMMM yyyy"
        return formatter.string(from: now)
    }
}
