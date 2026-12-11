import Testing

@testable import TailscodeCore

@Suite struct MarkdownBreaksTests {
    @Test func trailingBreakLineBecomesBlank() {
        #expect(MarkdownBreaks.resolve("Upload is next.\n\n<br>") == "Upload is next.\n\n")
    }

    @Test func inlineBreakEndsTheLine() {
        #expect(MarkdownBreaks.resolve("one<br>two<BR/>three<br />four") == "one\ntwo\nthree\nfour")
    }

    @Test func breakBetweenParagraphs() {
        #expect(MarkdownBreaks.resolve("a\n  <br>  \nb") == "a\n\nb")
    }

    @Test func codeSpanKeepsTheTag() {
        #expect(MarkdownBreaks.resolve("use `<br>` here") == "use `<br>` here")
    }

    @Test func fencedCodeKeepsTheTag() {
        let text = "```html\n<p>a<br>b</p>\n```\nafter<br>"
        #expect(MarkdownBreaks.resolve(text) == "```html\n<p>a<br>b</p>\n```\nafter\n")
    }

    @Test func otherTagsUntouched() {
        #expect(MarkdownBreaks.resolve("<bro> and <b>bold</b>") == "<bro> and <b>bold</b>")
        #expect(MarkdownBreaks.resolve("plain") == "plain")
    }
}
