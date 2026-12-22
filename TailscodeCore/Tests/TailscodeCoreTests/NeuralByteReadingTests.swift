import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// A seeded source of random numbers, so a failing line can be asked again.
private struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func text(from pieces: [String], upTo count: Int) -> String {
        (0..<Int.random(in: 0...count, using: &self)).map { _ in pieces.randomElement(using: &self)! }.joined()
    }
}

/// The readings as they were written first, a grapheme at a time: slow, plain, and what the ones
/// that walk bytes are held to.
private enum Spelled {
    static func heads(of command: String) -> [[String]] {
        var out: [[String]] = []
        var words: [String] = []
        var word = ""
        var quote: Character?
        var piped = false
        var escaped = false
        var inWord = false
        var documents: [String] = []

        func endWord() {
            if inWord {
                if let end = documentEnd(after: words.last, word: word) { documents.append(end) }
                words.append(word)
            }
            word = ""
            inWord = false
        }
        func endCommand(thenPiped: Bool) {
            endWord()
            if !words.isEmpty, !piped { out.append(words) }
            words = []
            piped = thenPiped
        }
        let characters = Array(command)
        var index = 0
        while index < characters.count {
            let c = characters[index]
            if escaped {
                escaped = false
                if c.isNewline {
                    if quote == nil { endWord() }
                } else {
                    word.append(c)
                    inWord = true
                }
            } else if c == "$", quote != "'", index + 1 < characters.count, characters[index + 1] == "(" {
                let end = substitutionEnd(characters, from: index + 1)
                word.append(contentsOf: characters[index..<end])
                inWord = true
                index = end
                continue
            } else if let open = quote {
                if c == open {
                    quote = nil
                } else if c == "\\", open == "\"" {
                    escaped = true
                } else {
                    word.append(c)
                }
                inWord = true
            } else if c == "\\" {
                escaped = true
            } else if c == "\"" || c == "'" {
                quote = c
                inWord = true
            } else if c == "\n" {
                endCommand(thenPiped: false)
                if !documents.isEmpty {
                    index = pastDocuments(documents, in: characters, from: index + 1)
                    documents = []
                    continue
                }
            } else if c == ";" {
                endCommand(thenPiped: false)
            } else if c == "&" {
                if index + 1 < characters.count, characters[index + 1] == "&" {
                    index += 1
                    endCommand(thenPiped: false)
                } else if word.hasSuffix(">") || (index > 0 && characters[index - 1] == ">") {
                    word.append(c)
                    inWord = true
                } else {
                    endCommand(thenPiped: false)
                }
            } else if c == "|" {
                if index + 1 < characters.count, characters[index + 1] == "|" {
                    index += 1
                    endCommand(thenPiped: false)
                } else {
                    endCommand(thenPiped: true)
                }
            } else if c == " " || c == "\t" {
                endWord()
            } else if c == "#", !inWord {
                while index < characters.count, characters[index] != "\n" { index += 1 }
                continue
            } else {
                word.append(c)
                inWord = true
            }
            index += 1
        }
        endCommand(thenPiped: false)
        return out
    }

    /// The line that ends the here-document a word opens (`<<EOF`, `<<- EOF`), or nil. A `<<<`
    /// is a string and has no lines after it.
    static func documentEnd(after previous: String?, word: String) -> String? {
        func end(_ text: Substring) -> String? {
            let name = text.hasPrefix("-") ? text.dropFirst() : text
            return name.isEmpty || name.hasPrefix("<") ? nil : String(name)
        }
        if previous == "<<" || previous == "<<-" { return end(word[...]) }
        guard let at = word.range(of: "<<"), word[..<at.lowerBound].allSatisfy(\.isNumber) else { return nil }
        return end(word[at.upperBound...])
    }

    /// Where the commands go on after the here-documents that begin at `start`.
    static func pastDocuments(_ ends: [String], in characters: [Character], from start: Int) -> Int {
        var index = start
        for end in ends {
            while index < characters.count {
                let stop = characters[index...].firstIndex(of: "\n") ?? characters.count
                let line = String(characters[index..<stop]).trimmingCharacters(in: .whitespaces)
                index = min(stop + 1, characters.count)
                if line == end { break }
            }
        }
        return index
    }

    /// Past the parenthesis that closes the one at `open`, or the end of a line that never does.
    static func substitutionEnd(_ characters: [Character], from open: Int) -> Int {
        var depth = 0
        var quote: Character?
        var index = open
        while index < characters.count {
            let c = characters[index]
            if c == "\\", quote != "'" {
                index += 1
            } else if let held = quote {
                if c == held { quote = nil }
            } else if c == "'" || c == "\"" {
                quote = c
            } else if c == "(" {
                depth += 1
            } else if c == ")" {
                depth -= 1
                if depth == 0 { return index + 1 }
            }
            index += 1
        }
        return characters.count
    }

    static func oneLine(_ text: String, limit: Int) -> String {
        var out = ""
        var pendingSpace = false
        var count = 0
        for character in text {
            if character.isWhitespace {
                pendingSpace = !out.isEmpty
                continue
            }
            if pendingSpace {
                out.append(" ")
                count += 1
                pendingSpace = false
            }
            out.append(character)
            count += 1
            if count >= limit { break }
        }
        return out
    }

    static func says(_ sentence: String, argument: String) -> Bool {
        let wanted = oneLine(NeuralReadoutText.firstLine(argument), limit: 160).lowercased()
        guard wanted.count >= 2 else { return false }
        let said = sentence.lowercased()
        if wanted.count > 24 { return said.contains(wanted.prefix(24)) }
        var from = said.startIndex
        while let found = said.range(of: wanted, range: from..<said.endIndex) {
            let before = found.lowerBound == said.startIndex ? nil : said[said.index(before: found.lowerBound)]
            let after = found.upperBound == said.endIndex ? nil : said[found.upperBound]
            if !(before?.isLetter ?? false), !(before?.isNumber ?? false), !(after?.isLetter ?? false),
                !(after?.isNumber ?? false)
            {
                return true
            }
            from = said.index(after: found.lowerBound)
        }
        return false
    }

    static func outputLines(_ output: String, _ count: Int, limit: Int) -> [String] {
        output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.prefix(count).map { String($0.prefix(limit)) }
    }
}

@Suite("Neural reading by bytes")
struct NeuralByteReadingTests {
    private static let shell = [
        "swift test", "make", "cat a", "echo", " ", " ", " ", "\t", "\n", "\n", ";", "&", "&&", "|", "||", "'",
        "\"", "\\", "\\\n", "$", "$(", "(", ")", "#", ">", "2>&1", ">&2", "<<EOF", "<<'EOF'", "<<- E", "<<",
        "<<<", "\nEOF\n", "\n  E\n", "EOF", "caf\u{E9}", "\u{1F680}", "\u{2014}", "A=1", "ssh mac", "-c", "x",
    ]

    @Test("a command line has the heads a reader of whole characters finds, over 20,000 random lines")
    func heads() {
        var random = SplitMix(state: 41)
        for _ in 0..<20_000 {
            let line = random.text(from: Self.shell, upTo: 24)
            #expect(NeuralHuman.heads(of: line) == Spelled.heads(of: line), "\(line.debugDescription)")
        }
    }

    @Test("a script with carriage returns is read as its lines")
    func carriageReturns() {
        #expect(NeuralHuman.heads(of: "cd x\r\nswift test\r\n") == [["cd", "x"], ["swift", "test"]])
        #expect(NeuralHuman.heads(of: "cat <<EOF\r\nmake\r\nEOF\r\nls") == [["cat", "<<EOF"], ["ls"]])
        #expect(NeuralReadoutText.spokenLines("one\r\n\r\n two \r\n", 4, limit: 160) == ["one", "two"])
    }

    private static let words = [
        "a", "bc", "Sources/", "file.swift", "9", " ", "  ", "\t", "\n", "\r\n", "\u{E9}", "e\u{301}", "\u{301}",
        "\u{A0}", "\u{2003}", "\u{1F469}\u{200D}\u{1F4BB}", "-", ".", "\u{2026}",
    ]

    @Test("a text on one line is the one a reader of whole characters folds, at every limit")
    func oneLine() {
        var random = SplitMix(state: 42)
        for _ in 0..<20_000 {
            let text = random.text(from: Self.words, upTo: 16)
            let limit = Int.random(in: 1...20, using: &random)
            #expect(
                NeuralReadoutText.oneLine(text, limit: limit) == Spelled.oneLine(text, limit: limit),
                "\(text.debugDescription) at \(limit)")
        }
    }

    @Test("what a call printed keeps its first lines, trimmed and cut, whatever is around them")
    func outputLines() {
        var random = SplitMix(state: 43)
        let pieces = Self.words.filter { !["\r\n", "\u{A0}", "\u{2003}", "\u{301}"].contains($0) }
        for _ in 0..<10_000 {
            let text = random.text(from: pieces, upTo: 24)
            let limit = Int.random(in: 1...12, using: &random)
            #expect(
                NeuralReadoutText.spokenLines(text, 4, limit: limit) == Spelled.outputLines(text, 4, limit: limit),
                "\(text.debugDescription) at \(limit)")
        }
    }

    @Test("a sentence says an argument when a reader of whole characters finds it there as words")
    func says() {
        var random = SplitMix(state: 44)
        let pieces = ["read", "Read", "film", "film.sh", "sh", " ", " ", "-", "9", "\u{E4}", "\u{2026}", "the first tap lands"]
        for _ in 0..<20_000 {
            let sentence = random.text(from: pieces, upTo: 10)
            let argument = random.text(from: pieces, upTo: 4)
            #expect(
                NeuralHuman.says(sentence, argument: argument) == Spelled.says(sentence, argument: argument),
                "\(sentence.debugDescription) says \(argument.debugDescription)")
        }
    }
}

@Suite("Neural step list: words kept as a turn grows")
struct NeuralStepListKeptWordsTests {
    private static let commands = [
        "swift test", "swift build", "rg -n needle Sources", "cat a.txt", "python3 - <<'EOF'\nprint(1)\nEOF",
    ]

    private static func messages(_ statuses: [ToolStatus]) -> [ChatMessage] {
        [NeuralTurnFixtures.user(0)]
            + statuses.enumerated().map { index, status in
                NeuralTurnFixtures.message(
                    index + 1,
                    [
                        NeuralTurnFixtures.bash(
                            commands[index * 7 % commands.count],
                            out: status == .running ? [] : ["line \(index)"], status: status)
                    ])
            }
    }

    @Test("a list brought along step by step equals one read from scratch, through every change of status")
    func grows() {
        var random = SplitMix(state: 45)
        for _ in 0..<60 {
            var statuses: [ToolStatus] = []
            var list = NeuralStepList(live: true)
            for _ in 0..<24 {
                if let last = statuses.indices.last, statuses[last] == .running {
                    statuses[last] = Bool.random(using: &random) ? .completed : .error
                } else if !statuses.isEmpty, Int.random(in: 0..<6, using: &random) == 0 {
                    let index = Int.random(in: 0..<statuses.count, using: &random)
                    statuses[index] = statuses[index] == .error ? .completed : .error
                } else if statuses.count > 2, Int.random(in: 0..<12, using: &random) == 0 {
                    statuses.removeLast()
                } else {
                    statuses.append(.running)
                }
                let live = Int.random(in: 0..<8, using: &random) > 0
                let steps = NeuralTurns.partition(messages: Self.messages(statuses), running: live)[0].steps
                list.update(steps: steps, live: live)
                #expect(list.rows == NeuralStepList(steps: steps, live: live).rows)
            }
        }
    }
}
