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
