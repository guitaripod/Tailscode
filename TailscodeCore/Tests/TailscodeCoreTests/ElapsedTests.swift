import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("How a length of time is written")
struct ElapsedTests {
    @Test("Altogether: seconds, minutes, then hours and minutes")
    func brief() {
        #expect([0, 42.9, 60, 754, 3_600, 3_900, 86_400, 359_999, 360_000, 460_860].map(Elapsed.brief)
            == ["0s", "42s", "1m", "12m", "1h", "1h 05m", "24h", "99h 59m", "100h", "128h"])
    }

    @Test("While it runs: to the second under an hour, two digits for the smaller unit")
    func running() {
        #expect([9, 60, 245, 600, 3_599.9, 3_600, 7_392].map(Elapsed.running)
            == ["9s", "1m 00s", "4m 05s", "10m 00s", "59m 59s", "1h 00m", "2h 03m"])
    }

    @Test("Standing still: a whole minute without its zero seconds")
    func still() {
        #expect([8, 60, 95, 120, 3_600].map(Elapsed.still) == ["8s", "1m", "1m 35s", "2m", "1h"])
    }

    @Test("Against another figure: a tenth under ten seconds")
    func precise() {
        #expect([0.31, 6.42, 9.96, 11.4, 162].map { Elapsed.precise($0) } == ["0.3s", "6.4s", "9s", "11s", "2m 42s"])
    }

    @Test("A stopwatch's face")
    func stopwatch() {
        #expect([0, 6, 754.9, 3_599, 3_725, 36_000].map(Elapsed.stopwatch)
            == ["0:00", "0:06", "12:34", "59:59", "1:02:05", "10:00:00"])
    }

    @Test("How long ago, and how long until")
    func ages() {
        #expect([9, 600, 7_200, 172_800].map { Elapsed.age($0) } == ["9s", "10m", "2h", "2d"])
        #expect([20, 720, 7_500, 7_200, 273_600].map(Elapsed.left) == ["0m", "12m", "2h 05m", "2h", "3d 4h"])
    }

    @Test("In words")
    func spoken() {
        #expect(Elapsed.spoken(3_725) == "1 hour 2 minutes 5 seconds")
        #expect(Elapsed.spoken(0) == "0 seconds")
    }

    @Test("Time no clock could have measured is none")
    func nonsense() {
        for wrong in [-5, -.infinity, .infinity, .nan] as [TimeInterval] {
            #expect(Elapsed.running(wrong) == "0s" && Elapsed.stopwatch(wrong) == "0:00" && Elapsed.precise(wrong) == "0.0s")
        }
    }
}

@Suite("The time a chat's row says")
struct SessionRowTimeTests {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func row(
        worked: TimeInterval?, since: TimeInterval? = nil, moved: TimeInterval = 7_200, unreachable: Bool = false,
        observed: Date? = nil, at now: Date? = nil
    ) -> SessionRowModel {
        let session = AgentSession(
            id: "s", agentType: .claudeCode, title: "chat", directory: "/dev/pulse", createdAt: self.now,
            updatedAt: self.now.addingTimeInterval(-moved), isActive: since != nil, turnOpen: since != nil,
            workedSeconds: worked, turnStartedAt: since.map { self.now.addingTimeInterval(-$0) })
        return SessionRowModel(
            entry: SessionEntry(
                profileID: "one", profileName: "arch", host: "arch", backendType: .claudeCode, session: session),
            unreachable: unreachable, unread: false, saved: false, observedAt: observed, now: now ?? self.now)
    }

    @Test("At rest the column is the whole time worked, and when it last moved is said beside it")
    func atRest() {
        let row = row(worked: 3_900)
        #expect(row.figure == "1h 05m")
        #expect(row.moved == "2h ago")
        #expect(row.time.spoken == "worked 1 hour 5 minutes")
        #expect(row.facets().lead.hasSuffix("2h ago"))
    }

    @Test("At work the turn counts on top, and nothing says when it last moved")
    func atWork() {
        #expect(row(worked: 3_600, since: 240).figure == "1h 04m")
        #expect(row(worked: 3_600, since: 240, at: now.addingTimeInterval(60)).figure == "1h 05m")
        #expect(row(worked: 0, since: 12).figure == "12s")
        #expect(row(worked: 3_600, since: 240).moved == nil)
    }

    @Test("Where nobody counts, the column says when it moved, and says it as an age")
    func uncounted() {
        #expect(row(worked: nil).figure == "2h ago")
        #expect(row(worked: nil).moved == nil)
        #expect(row(worked: 0).figure == "2h ago", "a chat nothing was asked in yet")
        #expect(row(worked: nil).time.spoken == nil)
    }

    @Test("A machine that stopped answering stops the clock at what was last known")
    func frozen() {
        let heard = now.addingTimeInterval(30)
        let first = row(worked: 60, since: 60, unreachable: true, observed: heard, at: now.addingTimeInterval(600))
        let later = row(worked: 60, since: 60, unreachable: true, observed: heard, at: now.addingTimeInterval(9_000))
        #expect(first.figure == "2m" && later.figure == "2m")
    }

    @Test("A narrow row gives up when it moved before the model, and never the time worked")
    func ladder() {
        let plan = SessionRowPlan.eligible(
            row(worked: 3_900), preset: .standard, vocabulary: .full, section: nil, news: nil,
            chip: ModelChip(name: "Opus 5", family: nil, effort: "high"))
        #expect(plan.figure == "1h 05m")
        #expect(plan.metaLadder.map { $0.moved != nil } == [true, false, false, false, false, false])
        #expect(plan.metaLadder[1].saysEffort && !plan.metaLadder[2].saysEffort)
    }
}
