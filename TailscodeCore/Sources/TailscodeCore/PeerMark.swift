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
}

/// One line of a roster block: the handles it names and what it says of them.
public struct PeerRosterLine: Sendable, Hashable {
    public var handles: [String]
    public var facts: String
}

/// A place in the person's words where a chip stood: `@astra` as it was sent.
public struct PeerSpan: Sendable, Hashable {
    /// Character offsets into ``PeerSplit/words``.
    public var start: Int
    public var length: Int
    public var handle: String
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
                role: attributes["role"].flatMap(PeerRole.init(rawValue:)), run: attributes["run"] ?? "")
            rest.removeSubrange(block.range)
        }
        while let block = firstBlock(resultsTag, in: rest) {
            reading.carriedResults = true
            rest.removeSubrange(block.range)
        }
        reading.words = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        reading.spans = spans(of: reading.handles, in: reading.words)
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
            return PeerRosterLine(handles: handles, facts: String(line[colon.upperBound...]))
        }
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
