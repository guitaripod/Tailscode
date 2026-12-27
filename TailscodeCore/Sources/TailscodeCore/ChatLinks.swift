import CodingAgentKit
import Foundation

/// The person's other chats as the `@` list and a paste offer them (docs/chat-links.md §3), built
/// once for every client from the lists it already holds.
extension PeerCandidates {
    /// Every chat another may be linked to: the ones on the servers in `servers`, which are the
    /// person's own, so a chat that promises to stay on this device is never among them. The chat
    /// being written in is left out, and a subagent is no chat.
    ///
    /// - Parameter asking: the conversation whose box this is.
    public static func chats(
        _ entries: [SessionEntry], servers: [PeerServerCatalog], asking: String?
    ) -> [PeerCandidate] {
        let catalogs = Dictionary(servers.map { ($0.server.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen: Set<String> = []
        return entries.compactMap { entry in
            let session = entry.session
            guard session.id != asking, !session.isSubagent, !DeviceChat.staysHere(profileID: entry.profileID),
                let catalog = catalogs[entry.profileID], seen.insert(entry.profileID + "\u{1F}" + session.id).inserted
            else { return nil }
            return chat(entry, on: catalog)
        }
    }

    /// The chats at work now, by session id: where a question waits its turn.
    public static func working(_ entries: [SessionEntry]) -> Set<String> {
        Set(entries.filter(\.session.isWorking).map(\.session.id))
    }

    private static func chat(_ entry: SessionEntry, on catalog: PeerServerCatalog) -> PeerCandidate {
        let session = entry.session
        let untitled = session.hasPlaceholderTitle
        let title = untitled ? Localized.text("New conversation") : session.title
        let word = session.model.map {
            ModelBadge.word(
                for: ModelSelection(providerID: session.modelProviderID ?? "", modelID: $0), in: catalog.models,
                namingAgent: false)
        }
        let agent = session.agentName ?? entry.backendType.displayName
        var pieces: [String] = []
        for piece in [word, session.agentName, catalog.server.name] {
            guard let piece, !piece.isEmpty,
                !pieces.contains(where: { $0.caseInsensitiveCompare(piece) == .orderedSame })
            else { continue }
            pieces.append(piece)
        }
        let chip = PeerChip(
            name: title, model: session.model ?? agent, label: word ?? agent, role: .ask, server: catalog.server,
            chat: PeerChatRef(sessionID: session.id, title: title))
        let reach: PeerChatStanding.Reach =
            untitled || session.askedBy != nil ? .byID : session.archived == true ? .byName : .always
        return PeerCandidate(
            title: title, word: title, detail: pieces.joined(separator: " · "), chip: chip,
            takesCalls: catalog.takesChats,
            standing: PeerChatStanding(working: session.isWorking, movedAt: session.updatedAt, reach: reach))
    }
}

/// A session ID in what was just pasted, turned into the chat it names (docs/chat-links.md §3).
/// Copying a chat's ID and pasting it as words is what a person did before there was `@`, so it
/// goes on working and now means something.
public enum ChatLinkPaste {
    /// A piece of a paste: words, or a chat an ID in it named.
    public enum Piece: Sendable, Hashable {
        case words(String)
        case chat(PeerCandidate)
    }

    /// The longest paste that is read for IDs. A longer one is a document or a log, where an ID is
    /// part of what is being shown.
    public static let longest = 400
    /// The shortest thing taken for an ID, so a word is never one.
    static let shortest = 8
    static let link = "tailscode://session/"

    /// Whether a paste may name one of these chats, asked before the servers were asked what they
    /// can do: a paste that names none never waits for them.
    public static func mayName(_ text: String, among entries: @autoclosure () -> [SessionEntry]) -> Bool {
        let ids = ids(in: text)
        return !ids.isEmpty && entries().contains { ids.contains($0.session.id.lowercased()) }
    }

    /// Everything in a short paste of one line that has the shape of an ID.
    private static func ids(in text: String) -> Set<String> {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isShort(body) else { return [] }
        return Set(runs(of: body).compactMap { word($0)?.id.lowercased() })
    }

    private static func isShort(_ body: String) -> Bool {
        body.count >= shortest && body.count <= longest && !body.contains(where: \.isNewline)
    }

    /// The paste taken apart, nil when it names no chat here and goes in as it is.
    ///
    /// An ID counts as a word of its own in a paste of one line: bare, in quotes or brackets, or as
    /// a `tailscode://session/…` link. One inside a path, an address or a longer word stays words,
    /// and so does one no server here lists, or whose server cannot link chats.
    public static func read(_ text: String, chats: [PeerCandidate]) -> [Piece]? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isShort(body) else { return nil }
        let known = Dictionary(
            chats.filter(\.pickable).compactMap { chat in
                chat.chip.chat.map { ($0.sessionID.lowercased(), chat) }
            }, uniquingKeysWith: { first, _ in first })
        guard !known.isEmpty else { return nil }
        var pieces: [Piece] = []
        var words = ""
        var found = false
        for run in runs(of: body) {
            guard let word = word(run), let chat = known[word.id.lowercased()] else {
                words += run
                continue
            }
            found = true
            words += word.before
            if !words.isEmpty { pieces.append(.words(words)) }
            pieces.append(.chat(chat))
            words = word.after
        }
        guard found else { return nil }
        if !words.isEmpty { pieces.append(.words(words)) }
        return pieces
    }

    /// The text cut into words and the gaps between them, in order and complete.
    private static func runs(of text: String) -> [Substring] {
        var runs: [Substring] = []
        var start = text.startIndex
        while start < text.endIndex {
            let gap = text[start].isWhitespace
            let end = text[start...].firstIndex { $0.isWhitespace != gap } ?? text.endIndex
            runs.append(text[start..<end])
            start = end
        }
        return runs
    }

    /// A word read for the ID in it: what the sentence keeps before it, the ID, and what it keeps
    /// after it. The quotes, brackets and address round an ID go, since a chip has edges of its own;
    /// a bracket that opens or shuts more than the ID, and the sentence's own marks, stay.
    private struct Word {
        var before: String
        var id: Substring
        var after: String
    }

    private static let quotes: Set<Character> = ["\"", "'", "`", "“", "”", "‘", "’", "<", ">", "[", "]"]
    private static let openers: Set<Character> = ["("]
    private static let closers: Set<Character> = [")", ",", ".", ";", ":", "!", "?"]

    private static func word(_ run: Substring) -> Word? {
        var id = run
        var before = ""
        var after = ""
        while let first = id.first, quotes.contains(first) || openers.contains(first) {
            if openers.contains(first) { before.append(first) }
            id = id.dropFirst()
        }
        while let last = id.last, quotes.contains(last) || closers.contains(last) {
            if closers.contains(last) { after.insert(last, at: after.startIndex) }
            id = id.dropLast()
        }
        if id.lowercased().hasPrefix(link) {
            id = id.dropFirst(link.count)
            if let query = id.firstIndex(of: "?") { id = id[..<query] }
        }
        guard id.count >= shortest, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
            return nil
        }
        return Word(before: before, id: id, after: after)
    }
}

extension PeerChatRef {
    /// The chat's own address, which opens it in every client.
    public var link: String { ChatLinkPaste.link + sessionID }

    /// The chat an address opens, nil for any other address.
    public static func sessionID(in address: URL) -> String? {
        guard address.scheme == "tailscode", address.host == "session" else { return nil }
        let id = address.lastPathComponent
        return id.isEmpty || id == "/" ? nil : id
    }
}

extension PeerRun {
    /// The name a card's face is picked by: a chat's is its model's, never one read out of its title.
    public var faceName: String { chat == nil ? name : model }
}
