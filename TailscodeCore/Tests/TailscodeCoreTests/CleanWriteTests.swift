import Foundation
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

@Suite struct CleanHoldingTests {
    private func holding(words: Int, level: CleanLevel = .telegram, key: String = "k") -> CleanHolding {
        CleanHolding(
            key: key, phase: .arriving, name: level.title, level: level, words: words, writer: nil,
            since: Date(timeIntervalSince1970: 1000))
    }

    @Test func theGhostGrowsWithTheWordsAndStopsAtTheStopsCeiling() {
        #expect(holding(words: 5).lineWidths.count == 1)
        #expect(holding(words: 30).lineWidths.count == 3)
        #expect(holding(words: 400).lineWidths.count == 4)
        #expect(holding(words: 400, level: .grunt).lineWidths.count == 2)
        #expect(holding(words: 60, level: .edited).expectedWords == 48)
        #expect(holding(words: 400, level: .telegram).expectedWords == 50)
    }

    @Test func everyGhostLineSitsInsideTheColumnAndTheSameKeyDrawsTheSameGhost() {
        for words in [1, 7, 11, 12, 23, 44, 45, 400] {
            for width in holding(words: words, level: .briefing).lineWidths {
                #expect(width >= 0.22 && width <= 1)
            }
        }
        #expect(holding(words: 400, key: "a").lineWidths == holding(words: 400, key: "a").lineWidths)
        #expect(holding(words: 400, key: "a").lineWidths != holding(words: 400, key: "b").lineWidths)
    }

    @Test func itFadesInOnlyOnceTheHoldHasLasted() {
        let held = holding(words: 100)
        let start = held.since
        #expect(held.opacity(at: start) == 0)
        #expect(held.opacity(at: start.addingTimeInterval(CleanHolding.appearsAfter * 0.9)) == 0)
        let midway = held.opacity(at: start.addingTimeInterval(CleanHolding.appearsAfter + CleanHolding.fadeIn / 2))
        #expect(midway > 0 && midway < 1)
        #expect(held.opacity(at: start.addingTimeInterval(5)) == 1)
        #expect(held.delay(at: start) == CleanHolding.appearsAfter)
        #expect(held.delay(at: start.addingTimeInterval(3)) == 0)
    }

    @Test func theLightCrossesEachLineInTurnAndNeverStartsLit() {
        let held = holding(words: 100)
        let at = held.since.addingTimeInterval(0.5)
        let first = held.sweepPhase(line: 0, at: at)
        let second = held.sweepPhase(line: 1, at: at)
        #expect(abs((first - second) * CleanHolding.sweepPeriod - CleanHolding.lineLag) < 1e-9)
        #expect(CleanHolding.sweepCentre(0) + CleanHolding.sweepBand / 2 < 0)
        #expect(CleanHolding.sweepCentre(1) - CleanHolding.sweepBand / 2 > 1)
        for step in 0..<50 {
            let phase = held.sweepPhase(line: 2, at: held.since.addingTimeInterval(Double(step) * 0.37))
            #expect(phase >= 0 && phase < 1)
        }
    }
}
