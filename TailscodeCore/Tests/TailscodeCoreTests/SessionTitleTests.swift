import Foundation
import Testing

@testable import TailscodeCore

@Suite("A session title without the summoning word")
struct SessionTitleTests {
    @Test("the word the app sends in front of an ultracode prompt is taken off the name")
    func stripsTheWord() {
        #expect(SessionTitle.plain("ultracode: fix the login") == "Fix the login")
        #expect(SessionTitle.plain("Ultracode: what happened to the dragon ball") == "What happened to the dragon ball")
        #expect(SessionTitle.plain("ULTRACODE: say it in capitals") == "Say it in capitals")
    }

    @Test("the separator is optional, and an em dash separates the same way")
    func separators() {
        #expect(SessionTitle.plain("ultracode:fix the login") == "Fix the login")
        #expect(SessionTitle.plain("Ultracode — fix the login") == "Fix the login")
        #expect(SessionTitle.plain("ultracode – fix the login") == "Fix the login")
        #expect(SessionTitle.plain("ultracode  fix the login") == "Fix the login")
    }

    @Test("the word keeps its own name when it is the whole title")
    func onlyTheWord() {
        #expect(SessionTitle.plain("ultracode") == "ultracode")
        #expect(SessionTitle.plain("Ultracode:") == "Ultracode:")
    }

    @Test("a title the word does not lead is left as the server wrote it")
    func untouched() {
        #expect(SessionTitle.plain("Fix login") == "Fix login")
        #expect(SessionTitle.plain("A thread about ultracode: the idea") == "A thread about ultracode: the idea")
        #expect(SessionTitle.plain("ultracoded fix") == "ultracoded fix")
        #expect(SessionTitle.plain("/compact") == "/compact")
        #expect(SessionTitle.plain("New session - 2026-10-21") == "New session - 2026-10-21")
        #expect(SessionTitle.plain("") == "")
    }

    @Test("the first letter of what follows is raised, because the word carried the capital")
    func raisesTheFirstLetter() {
        #expect(SessionTitle.plain("ultracode: count the files") == "Count the files")
        #expect(SessionTitle.plain("ultracode: Count the files") == "Count the files")
    }

    @Test("a list of titles that do not open with the word costs next to nothing")
    func aTitleWithoutTheWordIsReadFromItsFirstBytes() {
        let titles = (0..<10_000).map { "Fix the login flow on screen \($0) before the ultracode review" }
        var kept = 0
        let elapsed = Bench.cheapest(of: 3) {
            kept = 0
            for title in titles where SessionTitle.plain(title) == title { kept += 1 }
        }
        print("SESSION_TITLE_10K \(elapsed)")
        #expect(kept == titles.count)
        #expect(elapsed < .milliseconds(20) * Bench.hostScale)
        #expect(SessionTitle.plain("  ULTRACODE — ship it") == "Ship it")
        #expect(SessionTitle.plain("ultracod") == "ultracod")
    }
}
