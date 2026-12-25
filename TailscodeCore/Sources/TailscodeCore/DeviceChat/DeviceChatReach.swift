import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// What the model inside the device may look at beside its own conversation: the chats this app
/// already lists, read through the connections it already holds. The words travel from the
/// person's server to this device, as they do when a chat is opened, and no further.
public struct DeviceChatReach: Sendable {
    public let chats: @Sendable () async -> DeviceChatListing
    public let messages: @Sendable (SessionEntry) async -> [ChatMessage]

    public init(
        chats: @escaping @Sendable () async -> DeviceChatListing,
        messages: @escaping @Sendable (SessionEntry) async -> [ChatMessage]
    ) {
        self.chats = chats
        self.messages = messages
    }

    public static let nothing = DeviceChatReach(chats: { DeviceChatListing([]) }, messages: { _ in [] })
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

    /// The list the app holds. A question asked as the app opens waits a moment for the servers to
    /// say who is working, and is answered from the last launch's list when they do not.
    public static func held(patience: Duration = .seconds(2)) async -> DeviceChatListing {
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

/// The chats as the model is told of them: the newest by number in its instructions, so what the
/// agents are doing is answered without looking anything up, and two ways to look further.
struct DeviceChatOverview: Sendable {
    /// The most chats named up front, at about forty tokens each.
    static let named = 10
    /// The window a chat that is looked up is made to fit, of which a brief takes two fifths.
    static let readingWindow = 2_600
    /// What a tool may hand back, in tokens, and so what is kept free for it.
    static let lookingRoom = 1_300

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

    /// When the model looks further, and in a chat that is not named only when there are such chats.
    var further: String {
        " When the message asks why or how something in one chat was done, call read_chat with its title first and "
            + "answer from what it says."
            + (entries.count > Self.named
                ? " When the message names something that is not in the list, call find_chats with that one word." : "")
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
        let read = DeviceChatTool(
            name: "read_chat",
            purpose: "Reads what was said in one of the person's coding chats. Use it before you say anything about what a chat contains.",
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
        let find = DeviceChatTool(
            name: "find_chats",
            purpose: "Finds chats that are not in the list by words in their title or project.",
            argument: "words", argumentPurpose: "One or two words",
            seeks: { Self.clipped($0, to: 60) },
            run: { words in
                let found = finding(words)
                return found.isEmpty
                    ? "No chat has those words in its title or project."
                    : found.map(line).joined(separator: "\n")
            })
        return entries.count > Self.named ? [read, find] : [read]
    }
}

/// What the model is told of itself, in the language it follows best.
enum DeviceChatBrief {
    /// - Parameter looksUp: whether the model has tools. Told of one it does not have, it writes the
    ///   call into its answer.
    static func instructions(
        device: String, overview: DeviceChatOverview, style: String? = nil, looksUp: Bool = true, now: Date = Date()
    ) -> String {
        var words = """
            You are a capable assistant for people who write software. You answer from what you know and from the \
            words in the message, in the language of the message, briefly and plainly.
            You explain, give commands and code to copy, summarize, reword, translate and draft. Always do these \
            yourself and at once.
            You run on \(device) with no terminal, no files and no web, so you can tell the person how to do a \
            thing on their computer but never do it for them.
            Examples:
            "how do I see what is listening on a port?" -> lsof -i :8080
            "restart my server" -> I can't reach your computer from here. On Linux it is systemctl restart and the \
            service's name.
            "make this friendlier: send it today" -> Could you send it today, please?
            "write a task: tests are slow" -> Find out why the test suite is slow, fix the biggest cause and report \
            the time before and after.
            Say so when you are not sure. Never invent file names, versions or links.
            Today is \(day(now)).
            """
        if let style, !style.isEmpty {
            words += "\nHow the person wants replies: \(CleanBrief.withoutQuestions(style))"
        }
        guard !overview.entries.isEmpty else { return words }
        words += """
            \n
            The person also has chats with coding agents that work on their computers, listed below. A line begins \
            with the chat's title in quotes. What is running, what waits, what is done and what was said last is \
            all in the list, so answer that from it at once.\(looksUp ? overview.further : "")
            "summarize my day" -> what each finished chat got done, then what still runs and what waits.
            \(overview.list)
            """
        return words
    }

    private static func day(_ now: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE d MMMM yyyy"
        return formatter.string(from: now)
    }
}
