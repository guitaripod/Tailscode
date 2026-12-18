import Testing

@testable import TailscodeCore

@Suite struct CleanWriteTests {
    @Test func aTidiedReplyIsWrittenARowAtATime() {
        let writes = [false, true, true, false]
        #expect(CleanWrite.window(writes) { _ in false } == CleanWrite.Window(live: 1, end: 2))
        #expect(CleanWrite.window(writes) { $0 == 1 } == CleanWrite.Window(live: 2, end: 3))
        #expect(CleanWrite.window(writes) { writes[$0] } == nil)
        #expect(CleanWrite.window([false, false]) { _ in false } == nil)
    }

    @Test func aScreenOpenedOntoATidiedReplyNeverWritesItAgain() {
        var watched = CleanWriteLedger()
        let asked = watched.window(ids: ["q"], writes: [false])
        let landed = watched.window(ids: ["q", "a0", "a1"], writes: [false, true, true])
        let first = watched.insert("a0")
        let again = watched.insert("a0")
        let next = watched.window(ids: ["q", "a0", "a1"], writes: [false, true, true])
        #expect(asked == nil)
        #expect(landed == CleanWrite.Window(live: 1, end: 2))
        #expect(first && !again)
        #expect(next == CleanWrite.Window(live: 2, end: 3))

        var entered = CleanWriteLedger()
        let empty = entered.window(ids: [], writes: [])
        let history = entered.window(ids: ["q", "a0", "a1", "q2"], writes: [false, true, true, false])
        let arrived = entered.window(
            ids: ["q", "a0", "a1", "q2", "b0"], writes: [false, true, true, false, true])
        #expect(empty == nil)
        #expect(history == nil)
        #expect(arrived == CleanWrite.Window(live: 4, end: 5))

        entered.reopen()
        let otherChat = entered.window(ids: ["x", "c0"], writes: [false, true])
        #expect(otherChat == nil)
        #expect(entered.contains("c0"))
    }
}
