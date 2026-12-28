import Testing

@testable import TailscodeCore

@Suite struct CopiedWordsTests {
    @Test func wordsStayAsTheyWereSelected() {
        let words = "First **kept**\n\tsecond\u{00A0}line · 你好 👩‍👩‍👧"
        #expect(CopiedWords.plain(words) == words)
    }

    @Test func aPictureAmongTheWordsIsLeftOut() {
        #expect(CopiedWords.plain("The last word.\u{00A0}\u{FFFC}") == "The last word.")
        #expect(CopiedWords.plain("above\n\u{FFFC}\nbelow") == "above\n\nbelow")
        #expect(CopiedWords.plain("\u{FFFC}").isEmpty)
    }
}
