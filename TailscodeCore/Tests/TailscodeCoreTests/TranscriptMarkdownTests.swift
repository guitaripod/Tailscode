import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Transcript markdown")
struct TranscriptMarkdownTests {
    @Test func oneTurnIsOneBlock() {
        var sheet = TranscriptMarkdown()
        sheet.add("Frame it", from: .user)
        sheet.add("_4 tools · 3 thoughts_", from: .assistant)
        sheet.add("Done — framed, audio kept.", from: .assistant)
        sheet.add("[file: /tmp/clip_framed.mp4]", from: .assistant)
        #expect(
            sheet.markdown() == """
                **You:** Frame it

                **Agent:** _4 tools · 3 thoughts_

                Done — framed, audio kept.

                [file: /tmp/clip_framed.mp4]
                """)
    }

    @Test func aFileTheTurnAlreadyNamesIsSaidOnce() {
        var sheet = TranscriptMarkdown()
        sheet.add("Done — /tmp/clip_framed.mp4 is 10.08 s, audio kept.", from: .assistant)
        #expect(sheet.names(FileReference(path: "/tmp/clip_framed.mp4", mime: "video/mp4")))
        #expect(!sheet.names(FileReference(path: "/tmp/clip_other.mp4", mime: "video/mp4")))
        #expect(
            TranscriptMarkdown.names(
                FileReference(filename: "clip_framed.mp4"), in: "Saved clip_framed.mp4 for you."))
    }

    @Test func aQuietLineStandsBetweenTurns() {
        var sheet = TranscriptMarkdown()
        sheet.add("Framed it.", from: .assistant)
        sheet.line("_Compacted the conversation_")
        sheet.add("Trimmed it.", from: .assistant)
        #expect(
            sheet.markdown() == """
                **Agent:** Framed it.

                _Compacted the conversation_

                **Agent:** Trimmed it.
                """)
    }

    @Test func aPromptSplitIntoRowsIsOneMessage() {
        var sheet = TranscriptMarkdown()
        sheet.add("Look at this:", from: .user)
        sheet.add("```swift\nlet x = 1\n```", from: .user)
        #expect(
            sheet.markdown() == """
                **You:** Look at this:

                ```swift
                let x = 1
                ```
                """)
    }

    @Test func emptyBodiesAreNotWritten() {
        var sheet = TranscriptMarkdown()
        sheet.add("", from: .assistant)
        sheet.line("")
        #expect(sheet.markdown().isEmpty)
    }
}
