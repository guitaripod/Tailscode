import CodingAgentKit
import Foundation

/// The header the bridge writes over a peer's first message: who asked, from which chat and
/// machine, in which role, for which run.
public struct PeerTaskHeader: Sendable, Hashable {
    public var lead: String
    public var chat: String
    public var machine: String
    public var role: PeerRole?
    public var run: String
    /// The conversation that asks, when the message is a question from one of the person's own
    /// chats to another (docs/chat-links.md): what the line over it opens. Nil over a peer's task.
    public var session: String?

    /// The asking model as a person calls it: a server writes its id.
    public var leadName: String { ModelBadge.shortName(lead, catalogName: nil) }

    public init(
        lead: String, chat: String, machine: String, role: PeerRole?, run: String, session: String? = nil
    ) {
        self.lead = lead
        self.chat = chat
        self.machine = machine
        self.role = role
        self.run = run
        self.session = session
    }

    /// Whether another of the person's chats asks this one, rather than a lead briefing its peer.
    public var isAsk: Bool { session != nil }
}

/// One line of a roster block: the handles it names and what it says of them.
public struct PeerRosterLine: Sendable, Hashable {
    public var handles: [String]
    public var facts: String
    /// The chat the line names, nil for a model's.
    public var chat: PeerChatRef?

    public init(handles: [String], facts: String, chat: PeerChatRef? = nil) {
        self.handles = handles
        self.facts = facts
        self.chat = chat
    }

    /// The chip a chat's line stood for, for a client that draws one in the sent words: the title and
    /// the model the line names. Nil for a model's.
    public var chatChip: PeerChip? {
        guard let chat else { return nil }
        let model = facts.range(of: ", run by ", options: .backwards).flatMap { run in
            facts.range(of: ", session ", options: .backwards, range: run.upperBound..<facts.endIndex)
                .map { String(facts[run.upperBound..<$0.lowerBound]) }
        } ?? ""
        return PeerChip(
            name: chat.title, model: model, label: model, role: .ask, server: PeerServerRef(id: "", name: ""), chat: chat)
    }
}

/// A place in the person's words where a chip stood: `@astra` as it was sent.
public struct PeerSpan: Sendable, Hashable {
    /// Character offsets into ``PeerSplit/words``.
    public var start: Int
    public var length: Int
    public var handle: String
    /// The chat the chip stood for, which its place in the words opens; nil for a model.
    public var chat: PeerChatRef?

    public init(start: Int, length: Int, handle: String, chat: PeerChatRef? = nil) {
        self.start = start
        self.length = length
        self.handle = handle
        self.chat = chat
    }

    /// What stands in the words: a chat's title as its chip showed it, a model's `@handle`.
    public var shown: String { chat.map { PeerChip.cut($0.title) } ?? "@" + handle }
}

/// A message read apart: the person's words, the roster the bridge wrote after them, the header
/// over a peer's task, and where each chip stood.
public struct PeerSplit: Sendable, Hashable {
    public var words: String
    public var lead: String?
    public var machine: String?
    public var roster: [PeerRosterLine]
    public var task: PeerTaskHeader?
    /// The message also carried results handed back by peers, folded away.
    public var carriedResults: Bool
    public var spans: [PeerSpan]

    /// Every handle the roster names.
    public var handles: [String] { roster.flatMap(\.handles) }
}

/// A chip back in a box: what it is and where its `@handle` stood in the words, nil when the words
/// no longer hold it and it belongs at the end.
public struct PlacedChip: Sendable, Hashable {
    public var chip: PeerChip
    public var start: Int?
    public var length: Int
}

/// The tags peers put into messages, and the reading every client folds them by. The bridge
/// writes `<peers …>` after the person's words, `<peer-task …>` over a peer's first message and
/// `<peer-results>` into the lead's prompt; a draft keeps its chips in a `<peers draft="1">` block
/// of its own. The tags are added to, never renamed.
public enum PeerMark {
    static let rosterTag = "peers"
    static let taskTag = "peer-task"
    static let resultsTag = "peer-results"

    /// Whether a text may hold any of the tags, cheap enough to ask of every message.
    public static func mayHold(_ text: String) -> Bool {
        text.contains("<peer")
    }

    /// The message with its tags taken off and read.
    public static func split(_ text: String) -> PeerSplit {
        var reading = PeerSplit(
            words: text, lead: nil, machine: nil, roster: [], task: nil, carriedResults: false, spans: [])
        guard mayHold(text) else { return reading }
        var rest = text
        if let block = lastBlock(rosterTag, in: rest) {
            let attributes = block.attributes
            if attributes["draft"] == nil {
                reading.lead = attributes["lead"]
                reading.machine = attributes["machine"]
                reading.roster = rosterLines(block.body)
            }
            rest.removeSubrange(block.range)
        }
        if let block = firstBlock(taskTag, in: rest), rest[..<block.range.lowerBound].allSatisfy(\.isWhitespace) {
            let attributes = block.attributes
            reading.task = PeerTaskHeader(
                lead: attributes["lead"] ?? "", chat: attributes["chat"] ?? "", machine: attributes["machine"] ?? "",
                role: attributes["role"].flatMap(PeerRole.init(rawValue:)), run: attributes["run"] ?? "",
                session: attributes["kind"] == "chat" ? attributes["session"] ?? "" : nil)
            rest.removeSubrange(block.range)
        }
        while let block = firstBlock(resultsTag, in: rest) {
            reading.carriedResults = true
            rest.removeSubrange(block.range)
        }
        reading.words = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        reading.spans = spans(of: reading.handles, in: reading.words)
        let chats = reading.roster.reduce(into: [String: PeerChatRef]()) { found, line in
            for handle in line.handles { found[handle] = line.chat }
        }
        if !chats.isEmpty {
            for index in reading.spans.indices { reading.spans[index].chat = chats[reading.spans[index].handle] }
        }
        return reading
    }

    /// The person's words with every tag taken off, for a surface that shows only words.
    public static func words(_ text: String) -> String {
        mayHold(text) ? split(text).words : text
    }

    /// What a box is kept as between visits: the words exactly as typed, each chip standing in
    /// them as its `@handle`, then the chips themselves.
    public static func draft(_ words: String, chips: [PeerChip]) -> String {
        guard !chips.isEmpty, let data = try? JSONEncoder.peerDraft.encode(chips),
            let json = String(data: data, encoding: .utf8)
        else { return words }
        let block = "<\(rosterTag) draft=\"1\">\n" + json + "\n</\(rosterTag)>"
        return words.isEmpty ? block : words + "\n\n" + block
    }

    /// A kept box taken apart: the words go back as they were, and each chip with the place its
    /// `@handle` holds in them, found in order.
    public static func undraft(_ text: String) -> (words: String, chips: [PlacedChip]) {
        guard mayHold(text), let block = lastBlock(rosterTag, in: text), block.attributes["draft"] == "1",
            let chips = try? JSONDecoder().decode([PeerChip].self, from: Data(block.body.utf8))
        else { return (text, []) }
        var words = String(text[..<block.range.lowerBound])
        if words.hasSuffix("\n\n") { words.removeLast(2) }
        let handles = PeerChip.handles(chips)
        var placed: [PlacedChip] = []
        var from = 0
        let characters = Array(words)
        for (chip, handle) in zip(chips, handles) {
            let token = Array("@" + handle)
            let start = find(token, in: characters, from: from)
            placed.append(PlacedChip(chip: chip, start: start, length: token.count))
            if let start { from = start + token.count }
        }
        return (words, placed)
    }

    /// A whole prompt box as it is kept: the keystrokes with their chips, then the folded pastes,
    /// so the chips' places stay offsets into the keystrokes alone.
    public static func keep(_ raw: String, pastes: [FoldedPaste], chips: [PeerChip]) -> String {
        PasteFold.draft(draft(raw, chips: chips), pastes: pastes)
    }

    /// A message that did not go, as the box takes it back: its words with the chips it was sent with,
    /// so it goes again to whoever it was for. A brief it carried stays behind the words.
    public static func handedBack(_ text: String, peers: [PeerRosterEntry]?) -> String {
        guard let peers, !peers.isEmpty else { return text }
        let words = CarryMark.split(text)?.rest ?? text
        let carried = text.hasPrefix(words) ? String(text.dropFirst(words.count)) : ""
        let opened = PasteFold.undraft(words)
        return keep(opened.words, pastes: opened.pastes, chips: peers.map { PeerChip($0) }) + carried
    }

    /// A kept box opened again: the keystrokes, the pastes beside them and each chip in its place.
    public static func open(_ text: String) -> (words: String, pastes: [FoldedPaste], chips: [PlacedChip]) {
        let kept = PasteFold.undraft(text)
        let peers = undraft(kept.words)
        return (peers.words, kept.pastes, peers.chips)
    }

    private struct Block {
        var range: Range<String.Index>
        var attributes: [String: String]
        var body: String
    }

    private static func firstBlock(_ tag: String, in text: String) -> Block? {
        var cursor = text.startIndex
        while let open = text.range(of: "<" + tag, range: cursor..<text.endIndex) {
            if let block = block(tag, at: open, in: text) { return block }
            cursor = open.upperBound
        }
        return nil
    }

    private static func lastBlock(_ tag: String, in text: String) -> Block? {
        var cursor = text.endIndex
        while let open = text.range(of: "<" + tag, options: .backwards, range: text.startIndex..<cursor) {
            if let block = block(tag, at: open, in: text) { return block }
            cursor = open.lowerBound
        }
        return nil
    }

    /// A block that opens at `open`: its tag name ends there, its opening tag closes, and its
    /// closing tag follows. Anything else is words that happen to hold the letters.
    private static func block(_ tag: String, at open: Range<String.Index>, in text: String) -> Block? {
        guard open.upperBound < text.endIndex else { return nil }
        let next = text[open.upperBound]
        guard next == ">" || next == " " else { return nil }
        guard let headEnd = text.range(of: ">", range: open.upperBound..<text.endIndex) else { return nil }
        let head = String(text[open.upperBound..<headEnd.lowerBound])
        guard !head.contains("\n") else { return nil }
        let closing = "</" + tag + ">"
        guard let close = text.range(of: closing, range: headEnd.upperBound..<text.endIndex) else { return nil }
        var body = String(text[headEnd.upperBound..<close.lowerBound])
        if body.hasPrefix("\n") { body.removeFirst() }
        if body.hasSuffix("\n") { body.removeLast() }
        return Block(range: open.lowerBound..<close.upperBound, attributes: attributes(head), body: body)
    }

    private static func attributes(_ head: String) -> [String: String] {
        var found: [String: String] = [:]
        var rest = Substring(head)
        while let equals = rest.firstIndex(of: "=") {
            let name = rest[..<equals].trimmingCharacters(in: .whitespaces)
            let afterEquals = rest[rest.index(after: equals)...]
            guard let quote = afterEquals.first, quote == "\"" || quote == "'" else { break }
            let valueStart = afterEquals.index(after: afterEquals.startIndex)
            guard let valueEnd = afterEquals[valueStart...].firstIndex(of: quote) else { break }
            found[name] = String(afterEquals[valueStart..<valueEnd])
            rest = afterEquals[afterEquals.index(after: valueEnd)...]
        }
        return found
    }

    /// The roster's lines that name handles: `@astra: …` and `@qwen-1, @qwen-2: …`. The closing
    /// instruction to the lead names none and is left out.
    private static func rosterLines(_ body: String) -> [PeerRosterLine] {
        body.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("@"), let colon = line.range(of: ": ") else { return nil }
            let handles = line[..<colon.lowerBound].split(separator: ",").compactMap { piece -> String? in
                let trimmed = piece.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("@"), trimmed.count > 1 else { return nil }
                return String(trimmed.dropFirst())
            }
            guard !handles.isEmpty else { return nil }
            let facts = String(line[colon.upperBound...])
            return PeerRosterLine(handles: handles, facts: facts, chat: chat(in: facts))
        }
    }

    /// The chat a roster line names: `the chat "Pixie film" on arch, run by Opus, session 2F3B…`.
    private static func chat(in facts: String) -> PeerChatRef? {
        let opening = "the chat \""
        let naming = ", session "
        guard facts.hasPrefix(opening), let id = facts.range(of: naming, options: .backwards),
            let close = facts.range(of: "\" on ", range: facts.startIndex..<id.lowerBound)
        else { return nil }
        let title = facts[facts.index(facts.startIndex, offsetBy: opening.count)..<close.lowerBound]
        return PeerChatRef(sessionID: String(facts[id.upperBound...]), title: String(title))
    }

    /// Words with every place a chat's chip stood written as that chat's title, for a client that
    /// draws the words itself: what they read, and where in them each title now is. A model's
    /// `@handle` stays as it was sent.
    public static func linked(_ words: String, roster: [PeerRosterLine]) -> (words: String, chats: [PeerSpan]) {
        var chats: [String: PeerChatRef] = [:]
        for line in roster { for handle in line.handles { chats[handle] = line.chat } }
        guard !chats.isEmpty else { return (words, []) }
        let letters = Array(words)
        var out = ""
        var count = 0
        var cursor = 0
        var placed: [PeerSpan] = []
        for span in spans(of: Array(chats.keys), in: words).sorted(by: { $0.start < $1.start })
        where span.start >= cursor {
            guard let chat = chats[span.handle] else { continue }
            let before = letters[cursor..<span.start]
            let title = PeerSpan(start: 0, length: 0, handle: span.handle, chat: chat).shown
            out += String(before) + title
            placed.append(
                PeerSpan(start: count + before.count, length: title.count, handle: span.handle, chat: chat))
            count += before.count + title.count
            cursor = span.start + span.length
        }
        return (out + String(letters[cursor...]), placed)
    }

    /// A message on one line for a surface that has no room for its parts, each paste by its label:
    /// the words alone with each chat by its title, and a question from another chat under who asks it.
    public static func glance(_ text: String) -> String {
        guard mayHold(text) else { return PasteFold.glance(text) }
        let reading = split(text)
        let words = PasteFold.glance(linked(reading.words, roster: reading.roster).words)
        guard let task = reading.task, task.isAsk else { return words }
        return PeerReading.asks(task) + ": " + words
    }

    /// Whether another of the person's chats wrote this message, which is then theirs to take out of
    /// a queue and never to rewrite.
    public static func isAsk(_ text: String) -> Bool {
        mayHold(text) && split(text).task?.isAsk == true
    }

    /// Where each handle the roster names stands in the words as `@handle`, a copy's handle
    /// (`qwen-1`) found by its chip's (`@qwen`) too. A handle only counts as a whole word.
    private static func spans(of handles: [String], in words: String) -> [PeerSpan] {
        guard !handles.isEmpty, words.contains("@") else { return [] }
        var names = Set(handles)
        for handle in handles {
            if let dash = handle.lastIndex(of: "-"), Int(handle[handle.index(after: dash)...]) != nil {
                names.insert(String(handle[..<dash]))
            }
        }
        let characters = Array(words)
        var found: [PeerSpan] = []
        var index = 0
        while index < characters.count {
            guard characters[index] == "@", index == 0 || !isHandleCharacter(characters[index - 1]) else {
                index += 1
                continue
            }
            var end = index + 1
            while end < characters.count, isHandleCharacter(characters[end]) { end += 1 }
            while end > index + 1, characters[end - 1] == "." { end -= 1 }
            let handle = String(characters[(index + 1)..<end])
            if names.contains(handle) {
                found.append(PeerSpan(start: index, length: end - index, handle: handle))
            }
            index = max(end, index + 1)
        }
        return found
    }

    private static func isHandleCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "-" || character == "."
    }

    /// The handles a message opens with, in order: "@opus", "@opus and @qwen", "Hey @opus". Anything
    /// else before a handle makes it somebody the message speaks of.
    static func opening(_ words: String, handles: [String]) -> [String] {
        let names = Set(handles)
        guard !names.isEmpty, words.contains("@") else { return [] }
        var found: [String] = []
        let pieces = words.split(whereSeparator: { $0.isWhitespace || $0 == "," }).lazy.map(String.init)
        for (index, piece) in pieces.enumerated() {
            if piece.first == "@" {
                let handle = String(piece.dropFirst().prefix(while: isHandleCharacter))
                let bare = handle.hasSuffix(".") ? String(handle.dropLast()) : handle
                guard names.contains(bare) else { break }
                if !found.contains(bare) { found.append(bare) }
                continue
            }
            let word = piece.lowercased()
            guard found.isEmpty ? index == 0 && greetings.contains(word) : joiners.contains(word) else { break }
        }
        return found
    }

    private static let greetings: Set<String> = ["hey", "hi", "hello", "ok", "okay", "so", "hei", "moi", "hej", "hallo", "hola", "ciao", "oi", "salut"]
    private static let joiners: Set<String> = [
        "&", "+", "and", "und", "y", "e", "et", "i", "och", "og", "ja", "と", "和", "、", "그리고",
    ]

    /// Whether a handle may end at `index`: the words end there, or go on with something that is
    /// not part of a handle, after any full stops that close a sentence.
    private static func endsWord(_ characters: [Character], at index: Int) -> Bool {
        var after = index
        while after < characters.count, characters[after] == "." { after += 1 }
        return after == characters.count || !isHandleCharacter(characters[after])
    }

    private static func find(_ token: [Character], in characters: [Character], from: Int) -> Int? {
        guard token.count <= characters.count else { return nil }
        var index = from
        while index + token.count <= characters.count {
            if Array(characters[index..<(index + token.count)]) == token {
                if endsWord(characters, at: index + token.count) { return index }
            }
            index += 1
        }
        return nil
    }
}

extension JSONEncoder {
    /// Chips in a draft, in one stable form so a draft that did not change reads as unchanged.
    static var peerDraft: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}
