import AgentTestSupport
import AppKit
import TailscodeCore

extension SelfTest {
    /// The lake never decides how wide its window is. The pill under the sun stands at a share of
    /// the window's width, so a place it insists on near the right edge pushes the window wider,
    /// which moves the place: a page of seven days opened four thousand points wide. A window that
    /// is on no screen does not grow by itself, so what is held here is the rule: whatever the
    /// stage only wishes for ranks below the size of the window.
    static func checkJournal() throws -> Int {
        var checks = 0
        for state in JournalDemo.State.allCases {
            let stage = JournalStageView()
            stage.show(JournalDemo.reading(state))
            let wishes = stage.constraints.filter { $0.priority < .required }
            guard !wishes.isEmpty else { throw SelfTestFailure("the \(state) page has no place for the pill") }
            for wish in wishes {
                guard wish.priority < .windowSizeStayPut else {
                    throw SelfTestFailure("the \(state) page can push its window wider: \(wish)")
                }
                checks += 1
            }
        }
        return checks
    }
}
