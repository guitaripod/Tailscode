import Foundation
import Testing

@testable import TailscodeCore

@Suite("A Live Activity lights the phone only when the work is over or the agent asks")
struct LiveActivityNewsTests {
    private func heard(_ news: LiveActivityNews, _ rules: NoticeRules) -> Bool {
        news.isHeard(by: rules, sessionID: "s")
    }

    @Test("Finished work is heard when it settles, or at each turn for who chose that, never both")
    func endings() {
        let closed = LiveActivityNews.turnClosed(failed: false, length: 60)
        let over = LiveActivityNews.workSettled(failed: false, length: 60)
        #expect(!heard(closed, .standard))
        #expect(heard(over, .standard))
        #expect(heard(closed, NoticeRules(finish: .everyTurn)))
        #expect(!heard(over, NoticeRules(finish: .everyTurn)))
        for quiet in [
            NoticeRules(finish: .never), NoticeRules(finish: .failures),
            NoticeRules(minimumWork: 600), NoticeRules(muted: ["s"]),
        ] {
            #expect(!heard(closed, quiet))
            #expect(!heard(over, quiet))
        }
        #expect(heard(.workSettled(failed: true, length: 1), NoticeRules(finish: .failures, minimumWork: 600)))
        #expect(!heard(.turnClosed(failed: true, length: 1), .standard), "a failure is over when the work is")
    }

    @Test("An ask is heard whatever finished work is, unless asks are off or the chat is muted")
    func asks() {
        #expect(heard(.asks, .standard))
        #expect(heard(.asks, NoticeRules(finish: .never)))
        #expect(!heard(.asks, NoticeRules(needsYou: false)))
        #expect(!heard(.asks, NoticeRules(muted: ["s"])))
    }
}
