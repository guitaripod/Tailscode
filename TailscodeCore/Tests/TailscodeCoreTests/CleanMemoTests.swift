import Foundation
import Testing

@testable import TailscodeCore

@Suite("What Clean remembers of a growing reply")
struct CleanMemoTests {
    private static let pieces = [
        "The build passed in 14.2 s on `macbook`.", "Two tests failed: `NeuralTurnCacheTests` and one more.",
        "See https://example.com/a?b=1 for the log.", "It reads as broken, but nothing crashed!",
        "Should the iPad follow, or wait?", "Änderungen an TailscodeCore/Sources/Core.swift sind drin.",
        "日本語の文章です。", "- first item\n- second item, 3 of 4\n", "\n\n", "```\nlet x = 1\n```\n", "e.g. this one", "\u{00A0}wide\u{2003}spaces\u{0085}here",
    ]

    /// Words as the character sets alone would count them.
    private func slowly(_ text: String) -> Int {
        text.unicodeScalars.split { CharacterSet.whitespacesAndNewlines.contains($0) }
            .count { $0.contains { CharacterSet.alphanumerics.contains($0) } }
    }

    @Test("a word is counted as the character sets count it, and a limit is told where it is passed")
    func counting() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<400 {
            let text = (0..<Int.random(in: 0...7, using: &generator)).map { _ in Self.pieces.randomElement()! }
                .joined(separator: Bool.random() ? " " : "")
            let count = slowly(text)
            #expect(CleanText.words(text) == count)
            #expect(CleanText.hasMore(than: count, text) == false)
            if count > 0 { #expect(CleanText.hasMore(than: count - 1, text)) }
        }
        for scalar in (0..<128).compactMap(Unicode.Scalar.init) {
            #expect(CleanText.words("a\(scalar)b") == slowly("a\(scalar)b"))
        }
    }

    /// Texts of a few pieces each, those of `more` among them, put together at random.
    private func texts(_ more: [String]) -> [String] {
        var generator = SystemRandomNumberGenerator()
        return (0..<600).map { _ in
            (0..<Int.random(in: 0...9, using: &generator))
                .map { _ in (Self.pieces + more + more).randomElement(using: &generator)! }.joined()
        }
    }

    @Test("a reply is parted into lines by its bytes where its letters part it")
    func lines() {
        for text in texts(["\n", "\r\n", "\r", "\n\u{0301}", "\u{2028}", "\n\n\n", "\u{1F469}\u{200D}\u{1F4BB}"]) + [""] {
            #expect(CleanText.lines(of: text) == text.split(separator: "\n", omittingEmptySubsequences: false))
        }
    }

    @Test("a text loses its emphasis and nothing else")
    func plain() {
        for text in texts(["**", "__", "*", "_", "***", "**bold**", "__init__", "a*b*c", "\u{0301}", "*\u{200D}*", "_\u{FE0F}_"]) {
            let searched = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
            #expect(CleanText.plain(text) == searched)
        }
    }

    @Test("a sentence is judged by how it is read now, whatever it was read as before")
    func judged() {
        func edit(_ sentence: String, isNarration: Bool = false, isLast: Bool = false, of count: Int = 1) -> String? {
            CleanRules.edit(sentence, isNarration: isNarration, isLast: isLast, sentenceCount: count)
        }
        for _ in 0..<3 {
            #expect(edit("Let me check the log.", isNarration: true) == nil)
            #expect(edit("Let me check the log.") == "Let me check the log.")
            #expect(edit("Overall, it holds.", isLast: true, of: 7) == nil)
            #expect(edit("Overall, it holds.", isLast: true, of: 6) == "Overall, it holds.")
            #expect(edit("Overall, it holds.", of: 7) == "Overall, it holds.")
            #expect(edit("Sure! it holds.") == "It holds.")
            #expect(edit("Greatly improved.") == "Greatly improved.")
            #expect(edit("Sure!") == nil)
        }
    }

    @Test("a reply read as it grows is the reply read whole, at the stop and by the recipe of now")
    func growing() {
        let words = CleanFixtures.reply.split(separator: " ", omittingEmptySubsequences: false)
        var keeping = CleanRecipe.standard
        keeping.keeps = Set(CleanKeep.allCases)
        for length in stride(from: 1, through: words.count, by: 5) + [words.count] {
            let text = words[..<length].joined(separator: " ")
            for level in CleanLevel.allCases {
                for recipe in [CleanRecipe.standard, keeping] {
                    let grown = CleanStreamMemo.rules(key: "growing", text: text, level: level, recipe: recipe)
                    #expect(grown == CleanDesk.rules(text, level: level, recipe: recipe))
                }
            }
        }
    }

    @Test("each piece is read once while it is asked for, and what nobody asks for is let go")
    func bounded() {
        let memo = CleanMemo<Int>(capacity: 8)
        var reads = 0
        func ask(_ text: String) -> Int {
            memo.value(of: text) {
                reads += 1
                return $0.count
            }
        }
        for round in 0..<200 {
            #expect(ask("kept") == 4)
            #expect(ask("tail \(round)") == "tail \(round)".count)
            #expect(memo.count <= 16)
        }
        #expect(reads == 201)
        let long = String(repeating: "x", count: CleanMemo<Int>.longest + 1)
        _ = ask(long)
        _ = ask(long)
        #expect(reads == 203)
    }
}
