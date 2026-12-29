import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let mega = 1 << 20

private func asked(_ landing: DownloadLanding = .files, form: DownloadForm = .original) -> DownloadRecord {
    DownloadRecord(
        id: "one", profileID: "arch", file: FileReference(path: "/r/film.mp4", url: "/files/raw?path=/r/film.mp4"),
        name: "film.mp4", landing: landing, form: form)
}

private func running(total: Int = 40 * mega, version: String? = "v1") -> DownloadRecord {
    var record = asked()
    _ = DownloadMachine.apply(.sized(total: total, version: version), to: &record)
    return record
}

@Suite("A download goes on from what it holds, whatever stopped it")
struct DownloadMachineTests {
    @Test("from the asking to the landing")
    func wholeWay() {
        var record = asked()
        #expect(DownloadMachine.apply(.sized(total: 10 * mega, version: "v1"), to: &record) == [.fetch([0, 1, 2], after: 0)])
        #expect(record.phase == .running)
        #expect(DownloadMachine.apply(.pieceWritten(2, cut: record.cut), to: &record) == [])
        #expect(DownloadMachine.apply(.pieceWritten(0, cut: record.cut), to: &record) == [])
        #expect(record.held == 6 * mega)
        #expect(DownloadMachine.apply(.pieceWritten(1, cut: record.cut), to: &record) == [.land])
        #expect(record.phase == .finishing)
        #expect(DownloadMachine.apply(.landed(as: "film 2.mp4"), to: &record) == [.discard])
        #expect(record.phase == .done)
        #expect(record.landedAs == "film 2.mp4")
        #expect(record.endedAt != nil)
    }

    @Test("a file of nothing has nothing to fetch")
    func empty() {
        var record = asked()
        #expect(DownloadMachine.apply(.sized(total: 0, version: nil), to: &record) == [.land])
    }

    @Test("a pause keeps the pieces, and going on fetches only the others")
    func pauseAndResume() {
        var record = running()
        for index in 0..<4 { _ = DownloadMachine.apply(.pieceWritten(index, cut: record.cut), to: &record) }
        #expect(DownloadMachine.apply(.pause, to: &record) == [.stop])
        #expect(DownloadMachine.apply(.pause, to: &record) == [])
        #expect(DownloadMachine.apply(.pieceWritten(4, cut: record.cut), to: &record) == [])
        #expect(DownloadMachine.apply(.resume, to: &record) == [.ask(after: 0)])
        #expect(
            DownloadMachine.apply(.sized(total: 40 * mega, version: "v1"), to: &record)
                == [.fetch([5, 6, 7, 8, 9], after: 0)])
    }

    @Test("the last piece landing on a paused download waits for the person")
    func lastPieceWhilePaused() {
        var record = running(total: 4 * mega)
        _ = DownloadMachine.apply(.pause, to: &record)
        #expect(DownloadMachine.apply(.pieceWritten(0, cut: record.cut), to: &record) == [])
        #expect(record.phase == .paused)
        #expect(DownloadMachine.apply(.resume, to: &record) == [.land])
    }

    @Test("a file that changed while it was paused starts over")
    func changedWhilePaused() {
        var record = running()
        _ = DownloadMachine.apply(.pieceWritten(0, cut: record.cut), to: &record)
        _ = DownloadMachine.apply(.pause, to: &record)
        _ = DownloadMachine.apply(.resume, to: &record)
        let old = record.cut
        let effects = DownloadMachine.apply(.sized(total: 40 * mega, version: "v2"), to: &record)
        #expect(effects.first == .discard)
        #expect(effects.last == .fetch(Array(0..<10), after: 0))
        #expect(DownloadMachine.apply(.pieceWritten(1, cut: old), to: &record) == [])
        #expect(record.pieces.isEmpty)
    }

    @Test("a server that gives no version is taken at its size")
    func noVersion() {
        var record = running(version: nil)
        _ = DownloadMachine.apply(.pieceWritten(0, cut: record.cut), to: &record)
        _ = DownloadMachine.apply(.pause, to: &record)
        _ = DownloadMachine.apply(.resume, to: &record)
        _ = DownloadMachine.apply(.sized(total: 40 * mega, version: nil), to: &record)
        #expect(record.pieces == [0])
    }

    @Test("a piece that fails is asked for again, later each time, and one that lands resets the count")
    func backsOff() {
        var record = running()
        #expect(DownloadMachine.apply(.pieceFailed(3, cut: record.cut, .passing), to: &record) == [.fetch([3], after: 2)])
        #expect(DownloadMachine.apply(.pieceFailed(3, cut: record.cut, .passing), to: &record) == [.fetch([3], after: 4)])
        _ = DownloadMachine.apply(.pieceWritten(0, cut: record.cut), to: &record)
        #expect(DownloadMachine.apply(.pieceFailed(3, cut: record.cut, .passing), to: &record) == [.fetch([3], after: 2)])
        #expect((1...9).map(DownloadMachine.wait(before:)).max() == 30)
    }

    @Test("a server that stays away stops it with its pieces kept, and its return sets it going")
    func unreachableHeals() {
        var record = running()
        _ = DownloadMachine.apply(.pieceWritten(0, cut: record.cut), to: &record)
        var last: [DownloadEffect] = []
        for _ in 0...DownloadMachine.patience {
            last = DownloadMachine.apply(.pieceFailed(1, cut: record.cut, .passing), to: &record)
        }
        #expect(last == [.stop])
        #expect(record.phase == .failed)
        #expect(record.failure == .unreachable)
        #expect(record.pieces == [0])
        #expect(DownloadMachine.apply(.networkReturned, to: &record) == [.ask(after: 0)])
        #expect(record.failure == nil)
        #expect(record.misses == 0)
    }

    @Test("what the network cannot mend waits for the person", arguments: [
        (DownloadTrouble.missing, DownloadFailure.missing), (.signedOut, .signedOut), (.noSpace, .noSpace),
        (.cannotConvert, .cannotConvert),
    ])
    func terminal(_ trouble: DownloadTrouble, _ failure: DownloadFailure) {
        var record = running()
        #expect(DownloadMachine.apply(.pieceFailed(1, cut: record.cut, trouble), to: &record) == [.stop])
        #expect(record.failure == failure)
        #expect(DownloadMachine.apply(.networkReturned, to: &record) == [])
        #expect(DownloadMachine.apply(.resume, to: &record) == [.ask(after: 0)])
        var unasked = asked()
        #expect(DownloadMachine.apply(.notSized(trouble), to: &unasked) == [.stop])
        #expect(unasked.failure == failure)
    }

    @Test("a file written to while it is fetched starts over, and not for ever")
    func keepsChanging() {
        var record = running()
        for _ in 0..<DownloadMachine.restartsAllowed {
            #expect(
                DownloadMachine.apply(.pieceFailed(0, cut: record.cut, .changed), to: &record)
                    == [.stop, .discard, .ask(after: 1)])
            _ = DownloadMachine.apply(.sized(total: 40 * mega, version: UUID().uuidString), to: &record)
        }
        #expect(DownloadMachine.apply(.pieceFailed(0, cut: record.cut, .changed), to: &record) == [.stop])
        #expect(record.failure == .keepsChanging)
    }

    @Test("every piece of one cut failing on a change starts it over once")
    func oneChangeOneRestart() {
        var record = running()
        let cut = record.cut
        for index in 0..<10 { _ = DownloadMachine.apply(.pieceFailed(index, cut: cut, .changed), to: &record) }
        #expect(record.restarts == 1)
        #expect(record.phase == .asking)
    }

    @Test("a ticket the server forgot is asked for again, with the pieces kept")
    func ticketGone() {
        var record = running()
        _ = DownloadMachine.apply(.pieceWritten(0, cut: record.cut), to: &record)
        #expect(DownloadMachine.apply(.pieceFailed(1, cut: record.cut, .ticketGone), to: &record) == [.stop, .ask(after: 0)])
        #expect(DownloadMachine.apply(.pieceFailed(2, cut: record.cut, .ticketGone), to: &record) == [])
        _ = DownloadMachine.apply(.sized(total: 40 * mega, version: "v1"), to: &record)
        #expect(record.pieces == [0])
    }

    @Test("after a relaunch only what is neither here nor under way is asked for")
    func relaunch() {
        var record = running()
        for index in [0, 1, 2] { _ = DownloadMachine.apply(.pieceWritten(index, cut: record.cut), to: &record) }
        #expect(DownloadMachine.apply(.cameBack(underWay: [3, 4, 5, 6]), to: &record) == [.fetch([7, 8, 9], after: 0)])
        #expect(DownloadMachine.apply(.cameBack(underWay: Set(3...9)), to: &record) == [])
        record.form = .playable
        #expect(DownloadMachine.apply(.cameBack(underWay: [3]), to: &record) == [.stop, .ask(after: 0)])
    }

    @Test("a relaunch between any two steps loses nothing")
    func relaunchElsewhere() {
        var record = asked()
        #expect(DownloadMachine.apply(.cameBack(underWay: []), to: &record) == [.stop, .ask(after: 0)])
        record.phase = .finishing
        #expect(DownloadMachine.apply(.cameBack(underWay: []), to: &record) == [.land])
        record.phase = .paused
        #expect(DownloadMachine.apply(.cameBack(underWay: []), to: &record) == [])
        #expect(DownloadMachine.apply(.cameBack(underWay: [1]), to: &record) == [.stop])
    }

    @Test("pieces that were let go of are fetched again")
    func piecesLost() {
        var record = running()
        _ = DownloadMachine.apply(.pieceWritten(0, cut: record.cut), to: &record)
        #expect(DownloadMachine.apply(.piecesLost, to: &record) == [.stop, .ask(after: 0)])
        record.phase = .paused
        record.pieces = [1]
        #expect(DownloadMachine.apply(.piecesLost, to: &record) == [])
        #expect(record.pieces.isEmpty)
        #expect(record.phase == .paused)
    }

    @Test("a landing that failed is tried again without fetching anything")
    func landingAgain() {
        var record = running(total: 4 * mega)
        _ = DownloadMachine.apply(.pieceWritten(0, cut: record.cut), to: &record)
        #expect(DownloadMachine.apply(.landingFailed(.photosRefused), to: &record) == [])
        #expect(record.failure == .photosRefused)
        #expect(DownloadMachine.apply(.resume, to: &record) == [.land])
    }

    /// Random walks over everything that can happen, seeded, with the client played by the rules: a
    /// download never claims bytes it was not given, never sits active with nothing owed, and ends. What
    /// it held is given back once the file has landed, so the first of these holds until then.
    @Test("no order of events strands a download", arguments: 0..<400)
    func walks(seed: Int) {
        var dice = SplitMix(seed: UInt64(seed))
        var record = asked()
        var underWay: Set<Int> = []
        var written: Set<Int> = []
        var asking = true
        var landing = false
        var version = 0
        func run(_ effects: [DownloadEffect]) {
            for effect in effects {
                switch effect {
                case .ask: asking = true
                case .fetch(let pieces, _): underWay.formUnion(pieces)
                case .stop:
                    underWay = []
                    asking = false
                case .discard: written = []
                case .land: landing = true
                }
            }
        }
        func settle(_ event: DownloadEvent) { run(DownloadMachine.apply(event, to: &record)) }
        for step in 0..<3_000 where record.phase != .done {
            let calm = step > 300
            switch calm ? 9 : dice.next(12) {
            case 0: settle(.pause)
            case 1, 2: settle(.resume)
            case 3: settle(.networkReturned)
            case 4:
                asking = false
                settle(.cameBack(underWay: underWay))
            case 5:
                if let piece = underWay.randomElement(using: &dice) {
                    underWay.remove(piece)
                    settle(.pieceFailed(piece, cut: record.cut, [.passing, .ticketGone, .changed, .missing][dice.next(4)]))
                }
            case 6: version += 1
            default:
                if record.phase == .paused || record.phase == .failed { settle(.resume) }
                if asking {
                    asking = false
                    settle(.sized(total: 21 * mega, version: "v\(version)"))
                } else if landing {
                    landing = false
                    #expect(written.count == record.plan?.count)
                    settle(.landed(as: "film.mp4"))
                } else if let piece = underWay.min() {
                    underWay.remove(piece)
                    if record.version == "v\(version)" {
                        written.insert(piece)
                        settle(.pieceWritten(piece, cut: record.cut))
                    } else {
                        settle(.pieceFailed(piece, cut: record.cut, .changed))
                    }
                }
            }
            if record.phase != .done { #expect(Set(record.pieces).isSubset(of: written)) }
            if record.phase.isActive { #expect(asking || landing || !underWay.isEmpty, "\(record.phase) with nothing owed") }
        }
        #expect(record.phase == .done)
    }
}

private struct SplitMix: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func next(_ bound: Int) -> Int { Int(next() % UInt64(bound)) }
}

@Suite("Whether an answer is the piece that was asked for")
struct DownloadAnswerTests {
    private func answer(_ status: Int, _ range: String? = nil, length: Int? = nil, version: String? = nil) -> DownloadAnswer {
        DownloadAnswer(status: status, contentRange: range, contentLength: length, version: version)
    }

    @Test("the header is read, and nothing else is taken for it")
    func header() {
        #expect(answer(206, "bytes 0-0/1700000000").total == 1_700_000_000)
        #expect(answer(206, "bytes 100-199/1000").lower == 100)
        for odd in ["bytes */1000", "bytes 0-9/*", "items 0-9/10", "bytes", ""] { #expect(answer(206, odd).total == nil) }
        #expect(answer(200, length: 12).total == 12)
    }

    @Test("a piece is the right bytes of the right file, or it is not kept")
    func pieces() {
        let piece = 100...199
        func trouble(_ answer: DownloadAnswer, length: Int = 100) -> DownloadTrouble? {
            answer.trouble(piece: piece, length: length, total: 1_000, version: "v1", ticketed: false)
        }
        #expect(trouble(answer(206, "bytes 100-199/1000", version: "v1")) == nil)
        #expect(trouble(answer(206, "bytes 100-199/1000")) == nil)
        #expect(trouble(answer(206, "bytes 100-199/1000", version: "v2")) == .changed)
        #expect(trouble(answer(206, "bytes 100-199/2000")) == .changed)
        #expect(trouble(answer(206, "bytes 0-99/1000")) == .passing)
        #expect(trouble(answer(206, "bytes 100-199/1000"), length: 60) == .passing)
        #expect(trouble(answer(200, length: 1_000), length: 1_000) == .passing)
        #expect(trouble(answer(502)) == .passing)
        #expect(trouble(answer(401)) == .signedOut)
        #expect(trouble(answer(404)) == .missing)
        #expect(trouble(answer(416)) == .changed)
    }

    @Test("a whole file answers for a piece only when the piece is the whole file")
    func whole() {
        #expect(answer(200, length: 50).trouble(piece: 0...49, length: 50, total: 50, version: nil, ticketed: false) == nil)
    }

    @Test("a 404 for a ticket may only be a server that restarted")
    func tickets() { #expect(answer(404).refusal(ticketed: true) == .ticketGone) }
}

@Suite("How a file is cut, measured and made room for")
struct DownloadPiecesTests {
    @Test("the pieces cover a file exactly once", arguments: [1, 4 * mega, 4 * mega + 1, 1_700_000_000, 40_000_000_000])
    func cover(total: Int) {
        let plan = DownloadPieces(total: total, size: DownloadPieces.size(for: total))
        var next = 0
        for index in 0..<plan.count {
            #expect(plan.range(of: index).lowerBound == next)
            next = plan.range(of: index).upperBound + 1
        }
        #expect(next == total)
        #expect(plan.count <= 160)
    }

    @Test("speed is what came lately, and nothing is said of one that stands still")
    func meter() {
        let start = Date(timeIntervalSince1970: 0)
        var meter = DownloadMeter(now: start)
        for second in 0...20 { meter.note(second * 10 * mega, now: start.addingTimeInterval(Double(second))) }
        let end = start.addingTimeInterval(20)
        #expect(abs((meter.rate(now: end) ?? 0) - Double(10 * mega)) < 1)
        #expect(abs((meter.left(of: 400 * mega, now: end) ?? 0) - 20) < 0.01)
        for second in 1...9 { meter.note(200 * mega, now: end.addingTimeInterval(Double(second))) }
        #expect(meter.rate(now: end.addingTimeInterval(9)) == nil)
        #expect(meter.isQuiet(now: end.addingTimeInterval(9)))
        meter.note(100 * mega, now: end.addingTimeInterval(10))
        #expect(meter.rate(now: end.addingTimeInterval(10)) == nil)
    }

    @Test("an app that slept does not take its own sleep for a network that went quiet")
    func sleepIsNoSilence() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var meter = DownloadMeter(now: start)
        for second in 0...5 { meter.note(second * 10 * mega, now: start.addingTimeInterval(Double(second))) }
        let woken = start.addingTimeInterval(105)
        #expect(!meter.isQuiet(now: woken))
        #expect(!meter.hasStood(for: 20, now: woken))
        meter.note(50 * mega, now: woken)
        #expect(!meter.isQuiet(now: woken.addingTimeInterval(1)))
        meter.note(1_050 * mega, now: woken.addingTimeInterval(1))
        #expect(abs((meter.rate(now: woken.addingTimeInterval(1)) ?? 0) / Double(mega) - 9.9) < 0.2)
        for second in 2...22 { meter.note(1_050 * mega, now: woken.addingTimeInterval(Double(second))) }
        #expect(meter.hasStood(for: 20, now: woken.addingTimeInterval(22)))
    }

    @Test("there has to be room for the rest of it, one piece twice, and the device itself")
    func room() {
        let total = 1_700_000_000
        #expect(DownloadRoom.verdict(total: total, held: 0, free: 3_000_000_000) == .fits)
        #expect(DownloadRoom.verdict(total: total, held: 1_600_000_000, free: 500_000_000) == .fits)
        guard case .short(let missing) = DownloadRoom.verdict(total: total, held: 0, free: 1_700_000_000) else {
            Issue.record("fits")
            return
        }
        #expect(DownloadRoom.verdict(total: total, held: 0, free: 1_700_000_000 + missing) == .fits)
    }
}
