import CodingAgentKit
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// A model named with `@` stays a model through everything that writes the box again. A chip that lost
/// its seat left as a stray character, and the message went to the chat's own model.
@MainActor
@Suite(.serialized)
struct ComposerChipTests {
    private static let opus = PeerChip(
        name: "Opus", model: "opus", label: "Opus", server: PeerServerRef(id: "mac", name: "mac"))

    private func box(saying words: String) -> ComposerView {
        let box = ComposerView(frame: CGRect(x: 0, y: 0, width: 390, height: 200))
        box.placeChip(Self.opus, replacing: NSRange(location: 0, length: 0))
        box.insertText(words)
        return box
    }

    @Test(arguments: ["run `swift test` now", "go ultracode on it", "read @Sources/App.swift"])
    func inkLeavesTheChip(words: String) {
        let box = box(saying: words)
        #expect(box.chips == [Self.opus])
        #expect(box.chipWords == "@opus " + words)
        box.paintInk(force: true)
        #expect(box.chipWords == "@opus " + words)
    }

    @Test func aTakeLeavesTheChip() {
        let box = box(saying: "")
        box.dictation.write("\u{FFFC} do this properly", selection: NSRange(location: 18, length: 0))
        #expect(box.chips == [Self.opus])
        #expect(box.chipWords == "@opus do this properly")
        #expect(PeerChip.speaking(box.chips, in: box.chipWords) == [0])
    }

    @Test func wordsAddedFromTheTranscriptLeaveTheChip() {
        let box = box(saying: "look")
        box.insertQuote("a line")
        box.appendPath("/tmp/a.png")
        #expect(box.chips == [Self.opus])
        box.setDraft(box.currentText + "\n\nmore", focus: false)
        #expect(box.chips == [Self.opus])
        #expect(box.chipWords.hasPrefix("@opus look"))
    }

    @Test func aSentChipIsGoneFromTheNextMessage() {
        let box = box(saying: "review")
        box.clear()
        box.insertText("now make it blue")
        #expect(box.chips.isEmpty && !box.holdsChips)
        #expect(box.rawText == "now make it blue")
    }
}
