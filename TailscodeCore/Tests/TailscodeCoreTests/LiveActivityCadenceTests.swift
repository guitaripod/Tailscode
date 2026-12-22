import Foundation
import Testing

@testable import TailscodeCore

@Suite("A working Live Activity is written when it is news, its work moving on at most twice a minute")
struct LiveActivityCadenceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Work moving on waits out the gap since the last write, and is written at once after it")
    func progressWaits() {
        let recent = now.addingTimeInterval(-5)
        #expect(LiveActivityCadence.writeAt(urgent: false, lastWrite: recent, now: now) == recent.addingTimeInterval(30))
        let long = now.addingTimeInterval(-31)
        #expect(LiveActivityCadence.writeAt(urgent: false, lastWrite: long, now: now) == now)
        #expect(LiveActivityCadence.writeAt(urgent: false, lastWrite: .distantPast, now: now) == now)
    }

    @Test("A card coming to need the person, or no longer needing them, is written at once")
    func urgentGoesNow() {
        #expect(LiveActivityCadence.writeAt(urgent: true, lastWrite: now, now: now) == now)
        #expect(LiveActivityCadence.isUrgent(from: .tool, to: .question))
        #expect(LiveActivityCadence.isUrgent(from: .approval, to: .thinking))
        #expect(!LiveActivityCadence.isUrgent(from: .tool, to: .writing))
        #expect(!LiveActivityCadence.isUrgent(from: .question, to: .approval))
        #expect(!LiveActivityCadence.isUrgent(from: nil, to: .thinking))
    }

    @Test("Ten busy minutes are written at most once every gap, and a moving card never reads quiet between writes")
    func busyTurn() {
        var lastWrite = Date.distantPast
        var writes: [Date] = []
        var held: Date?
        for second in 0..<600 {
            let moment = now.addingTimeInterval(Double(second))
            if let due = held, due <= moment {
                writes.append(moment)
                lastWrite = moment
                held = nil
            }
            let at = LiveActivityCadence.writeAt(urgent: false, lastWrite: lastWrite, now: moment)
            if at <= moment {
                writes.append(moment)
                lastWrite = moment
            } else if held == nil {
                held = at
            }
        }
        #expect(writes.count == 600 / Int(LiveActivityCadence.progressGap))
        let gaps = zip(writes.dropFirst(), writes).map { $0.timeIntervalSince($1) }
        #expect(gaps.allSatisfy { $0 >= LiveActivityCadence.progressGap })
        #expect(gaps.allSatisfy { $0 < LiveActivityQuiet.after })
    }

    @Test("A card nobody can see waits far longer, and news that cannot wait still goes at once")
    func unseenWaits() {
        let recent = now.addingTimeInterval(-60)
        #expect(LiveActivityCadence.writeAt(urgent: false, lastWrite: recent, now: now) == now)
        #expect(
            LiveActivityCadence.writeAt(urgent: false, lastWrite: recent, now: now, unseen: true)
                == recent.addingTimeInterval(LiveActivityCadence.unseenGap))
        #expect(LiveActivityCadence.writeAt(urgent: true, lastWrite: recent, now: now, unseen: true) == now)
    }

    @Test("A card its server pushes is written here only when the push is overdue, before it reads quiet")
    func pushedFirst() {
        let gap = LiveActivityCadence.gap(unseen: false, serverPushes: true)
        #expect(gap > LiveActivityCadence.progressGap)
        #expect(gap < LiveActivityQuiet.after)
        #expect(
            LiveActivityCadence.writeAt(urgent: false, lastWrite: now, now: now, serverPushes: true)
                == now.addingTimeInterval(gap))
    }

    @Test("A board is dated by the next row to fall quiet, never by one that already has")
    func boardStale() {
        let ceiling: TimeInterval = 1800
        func stale(_ moved: [Double?], grace: TimeInterval = 0) -> TimeInterval? {
            LiveActivityQuiet.boardStaleDate(
                moved: moved.map { $0.map { now.addingTimeInterval(-$0) } }, now: now, ceiling: ceiling, grace: grace
            )?.timeIntervalSince(now)
        }
        let after = LiveActivityQuiet.after
        #expect(stale([]) == nil)
        #expect(stale([0, 10]) == after - 10)
        #expect(stale([600, 10]) == after - 10)
        #expect(stale([600]) == ceiling)
        #expect(stale([nil]) == ceiling)
        #expect(stale([10], grace: 270) == after - 10 + 270)
        #expect(stale([after - 0.2]) == 1)
    }
}
