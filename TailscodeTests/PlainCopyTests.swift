import Testing
import UIKit

@testable import Tailscode

@MainActor
@Suite(.serialized)
struct PlainCopyTests {
    @Test func selectedWordsAreCopiedAsPlainText() throws {
        let cell = TextBubbleCell(frame: CGRect(x: 0, y: 0, width: 320, height: 200))
        cell.configure(text: "A **bold** word and [a link](https://example.com).", role: .assistant, reasoning: false)
        let words = try #require(cell.textView.text)
        cell.textView.selectedRange = (words as NSString).range(of: "bold word and a link")
        cell.textView.copy(nil)
        #expect(UIPasteboard.general.string == "bold word and a link")
        #expect(UIPasteboard.general.types == ["public.utf8-plain-text"])
    }

    @Test func theGlyphATidiedReplyEndsOnIsNotCopied() throws {
        let view = MeasuredTextView()
        let words = NSMutableAttributedString(string: "The last word.\u{00A0}")
        words.append(NSAttributedString(attachment: NSTextAttachment(image: try #require(UIImage(systemName: "star")))))
        view.attributedText = words
        view.selectedRange = NSRange(location: 0, length: words.length)
        view.copy(nil)
        #expect(UIPasteboard.general.string == "The last word.")
    }
}
