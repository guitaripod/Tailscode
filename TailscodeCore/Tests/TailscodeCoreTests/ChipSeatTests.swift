import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// A chip is a character and an attribute, and every way a box is written again has to bring both.
@Suite("Chips keep their seats")
struct ChipSeatTests {
    @Test("words that leave hold no character of a chip that is gone")
    func bare() {
        #expect(ChipSeats.bare("\u{FFFC} do this") == " do this")
        #expect(ChipSeats.bare("do this") == "do this")
    }

    @Test("a draft written anew is still for whom it was for")
    func keeping() {
        #expect(ChipSeats.keeping("Review the parser.", from: "\u{FFFC} review") == "\u{FFFC} Review the parser.")
        #expect(ChipSeats.keeping("Build it.", from: "build, \u{FFFC} checks") == "Build it. \u{FFFC}")
        #expect(ChipSeats.keeping("\u{FFFC} Review.", from: "\u{FFFC} review") == "\u{FFFC} Review.")
        #expect(ChipSeats.keeping("Review.", from: "review") == "Review.")
    }

    #if canImport(Darwin)
        private static let key = NSAttributedString.Key("NSAttachment")
        private static let ink = NSAttributedString.Key("ink")

        private func box(_ words: String, _ chips: [String]) -> NSMutableAttributedString {
            let text = NSMutableAttributedString(string: words)
            var left = chips[...]
            for (index, unit) in words.utf16.enumerated() where unit == 0xFFFC {
                text.addAttribute(Self.key, value: left.removeFirst(), range: NSRange(location: index, length: 1))
            }
            return text
        }

        private func chips(_ text: NSAttributedString) -> [String] {
            (0..<text.length).compactMap { text.attribute(Self.key, at: $0, effectiveRange: nil) as? String }
        }

        private func seated(_ words: String, from sources: NSAttributedString...) -> [String] {
            let text = NSMutableAttributedString(string: words)
            ChipSeats.seat(text, from: sources)
            return chips(text)
        }

        @Test("ink leaves the chips it paints over")
        func inking() {
            let text = box("\u{FFFC} run `ls` with \u{FFFC}", ["opus", "qwen"])
            ChipSeats.ink(text, [Self.ink: "base"], in: NSRange(location: 0, length: text.length))
            #expect(chips(text) == ["opus", "qwen"])
            #expect(text.attribute(Self.ink, at: 0, effectiveRange: nil) as? String == "base")
        }

        @Test("a take spoken beside, between or over the chips gives each its own seat")
        func takes() {
            let before = box("\u{FFFC} 👩‍💻 and \u{FFFC} go", ["opus", "qwen"])
            #expect(seated("\u{FFFC} 👩‍💻 and \u{FFFC} go do this", from: before) == ["opus", "qwen"])
            #expect(seated("well \u{FFFC} 👩‍💻 and \u{FFFC} go", from: before) == ["opus", "qwen"])
            #expect(seated("you 👩‍💻 and \u{FFFC} go", from: before) == ["qwen"])
            #expect(seated("\u{FFFC} 👩‍💻 and you", from: before) == ["opus"])
            let spokenOver = box("you 👩‍💻 and \u{FFFC} go", ["qwen"])
            #expect(seated("\u{FFFC} 👩‍💻 and \u{FFFC} go", from: spokenOver, before) == ["opus", "qwen"])
            #expect(seated("no chips", from: before).isEmpty)
            #expect(seated("\u{FFFC} alone", from: NSAttributedString(string: "")).isEmpty)
        }
    #endif

    @Test("a message that did not go comes back to the box with its chips")
    func handedBack() {
        let server = PeerServerRef(id: "mac", name: "mac")
        var opus = PeerChip(name: "Opus", model: "opus", label: "Opus 5.6", level: "high", server: server, leadModel: true)
        opus.role = .ask
        let roster = PeerChip.roster([opus], speaking: [0])
        #expect(roster[0].name == "another Opus")
        let box = PeerMark.open(PeerMark.handedBack("@opus review", peers: roster))
        #expect(box.words == "@opus review")
        #expect(box.chips.map(\.chip) == [opus])
        #expect(box.chips.first?.start == 0)
        #expect(PeerMark.handedBack("review", peers: nil) == "review")
    }

    @Test("answering a guest of the chat's own model goes to that guest, not to a new one")
    func anotherOfTheSame() {
        let guest = ChatSpeaker(handle: "opus", name: "another Opus", model: "opus", machine: "mac", server: "mac")
        let chip = PeerChip(guest: guest, servers: [])
        #expect(PeerChip.handles([chip]) == ["opus"])
        #expect(chip.shownName == "another Opus")
        #expect(PeerChip.roster([chip]).first?.name == guest.name)
    }
}
