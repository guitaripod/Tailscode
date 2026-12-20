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
}
