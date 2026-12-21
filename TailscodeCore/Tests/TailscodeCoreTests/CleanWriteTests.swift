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

@Suite(.serialized) struct CleanHoldingTests {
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

    @Test func aLineOnlyEverLengthensAndLinesAreOnlyAdded() {
        for level in [CleanLevel.edited, .briefing, .telegram, .grunt] {
            var was: [Double] = []
            for words in 1...600 {
                let widths = holding(words: words, level: level, key: "grow").lineWidths
                #expect(widths.count >= was.count)
                for (line, share) in was.enumerated() { #expect(widths[line] >= share) }
                was = widths
            }
        }
    }

    @Test(arguments: (0..<16).map { "reply-\($0)" })
    func nothingEverJumpsFromTheFirstWordThroughTheTidying(key: String) {
        let since = Date(timeIntervalSince1970: 5000)
        var previous: [CleanMote] = []
        var worst = 0.0
        for frame in 0..<(60 * 50) {
            let t = Double(frame) / 60
            let words = min(220, 1 + Int(t * 5))
            let phase: CleanHolding.Phase = t > 46 ? .tidying : .arriving
            let holding = CleanHolding(
                key: key, phase: phase, name: "Telegram", level: .telegram, words: words, writer: nil, since: since)
            let motes = CleanMotes.frame(
                holding, width: 320, step: 22, at: since.addingTimeInterval(t), still: false)
            for (index, mote) in zip(previous.indices, previous) where mote.alpha > 0.01 && motes[index].alpha > 0.01 {
                worst = max(worst, hypot(motes[index].x - mote.x, motes[index].y - mote.y))
            }
            previous = motes
        }
        #expect(worst < 1.5, "\(key) moved a mote \(worst) pt in one frame")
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

    private func motes(
        _ holding: CleanHolding, at seconds: Double, still: Bool = false, width: Double = 320
    ) -> [CleanMote] {
        CleanMotes.frame(holding, width: width, step: 22, at: holding.since.addingTimeInterval(seconds), still: still)
    }

    private func held(_ words: Int, _ phase: CleanHolding.Phase = .arriving, key: String = UUID().uuidString)
        -> CleanHolding
    {
        CleanHolding(
            key: key, phase: phase, name: "Telegram", level: .telegram, words: words, writer: nil,
            since: Date(timeIntervalSince1970: 5000))
    }

    @Test func aReplyStillDrawnKeepsItsTidyingClockHoweverManyOthersAreDrawnBetween() {
        let key = UUID().uuidString
        _ = motes(held(60, key: key), at: 1)
        _ = motes(held(60, .tidying, key: key), at: 2)
        let before = motes(held(60, .tidying, key: key), at: 2.4)
        for round in 0..<12 {
            for _ in 0..<7 { _ = motes(held(20), at: 1) }
            _ = motes(held(60, .tidying, key: key), at: 2.4 + Double(round + 1) / 1000)
        }
        let after = motes(held(60, .tidying, key: key), at: 2.4)
        #expect(zip(before, after).allSatisfy { abs($0.x - $1.x) < 0.001 && abs($0.y - $1.y) < 0.001 })
    }

    @Test func aMoteForEachWordUpToTheMostAndEveryOneInsideItsLines() {
        let key = UUID().uuidString
        #expect(motes(held(0, key: key), at: 1).isEmpty)
        #expect(motes(held(37, key: key), at: 1).count == 37)
        let many = held(900)
        let frame = motes(many, at: 3)
        #expect(frame.count == CleanMotes.most)
        let height = 22.0 * Double(many.lineWidths.count)
        for mote in frame {
            #expect(mote.x > -2 && mote.x < 322)
            #expect(mote.y > -2 && mote.y < height + 2)
            #expect(mote.alpha >= 0 && mote.alpha <= 1)
        }
    }

    @Test func aWordThatArrivesFliesInLitAndSettlesWhileTheOnesBeforeItStand() {
        let key = UUID().uuidString
        let before = motes(held(20, key: key), at: 2)
        let arriving = motes(held(21, key: key), at: 2.002)
        #expect(arriving[20].glow > 0.5)
        #expect(abs(arriving[0].x - before[0].x) < 0.05 && abs(arriving[0].y - before[0].y) < 0.05)
        let landed = motes(held(21, key: key), at: 3)
        #expect(arriving[20].alpha < landed[20].alpha)
        #expect(arriving[20].glow - landed[20].glow > 0.35)
    }

    @Test func tidyingLightsTheShareItKeepsAndDimsTheRest() {
        let key = UUID().uuidString
        _ = motes(held(400, key: key), at: 1)
        _ = motes(held(400, .tidying, key: key), at: 2)
        let settled = motes(held(400, .tidying, key: key), at: 4)
        let kept = settled.filter { $0.tint > 0.99 }
        #expect(abs(kept.count - 15) <= 1)
        let dropped = settled.filter { $0.tint == 0 }
        #expect(dropped.count == CleanMotes.most - kept.count)
        #expect(dropped.allSatisfy { $0.alpha < 0.2 })
    }

    @Test func stillMotesHoldStillAndWearTheirFinalInkAtOnce() {
        let key = UUID().uuidString
        let one = motes(held(400, .tidying, key: key), at: 3, still: true)
        let two = motes(held(400, .tidying, key: key), at: 7.3, still: true)
        #expect(one == two)
        #expect(abs(one.filter { $0.tint == 1 }.count - 15) <= 1)
        #expect(one.allSatisfy { $0.glow <= 0.35 })
    }

    @Test func nothingShowsBeforeTheHoldHasLasted() {
        #expect(motes(held(50), at: 0.1).allSatisfy { $0.alpha == 0 })
    }

    @Test func aFrameOfTheMostMotesCostsUnderATwentiethOfAMillisecond() {
        let key = UUID().uuidString
        _ = motes(held(900, key: key), at: 1)
        _ = motes(held(900, .tidying, key: key), at: 1.5)
        var samples: [Duration] = []
        for round in 0..<200 {
            samples.append(Bench.cheapest(of: 2) { _ = motes(held(900, .tidying, key: key), at: 2 + Double(round) / 24) })
        }
        let median = samples.sorted()[samples.count / 2].components.attoseconds / 1_000_000_000
        print("CLEAN_MOTES_FRAME_NS median=\(median)")
        #expect(median < 50_000 * Int64(Bench.hostScale))
    }
}
