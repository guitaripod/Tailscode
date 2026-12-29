import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A chat that waits for memory")
struct PendingChatTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func entry(
        _ id: String, waited: TimeInterval? = nil, picksUp: Bool = true, bytes: Int64? = 14_200_000_000,
        active: Bool = false
    ) -> SessionEntry {
        SessionEntry(
            profileID: "one", profileName: "one", host: "one", backendType: .claudeCode,
            session: AgentSession(
                id: id, agentType: .claudeCode, title: "chat \(id)", directory: "/tmp/\(id)",
                createdAt: now.addingTimeInterval(-7200), updatedAt: now.addingTimeInterval(-600), isActive: active,
                pending: waited.map { PendingWork(since: now.addingTimeInterval(-$0), bytes: bytes, picksUp: picksUp) }))
    }

    private func row(
        _ entry: SessionEntry, presence: SessionPresence = .unobserved, pinned: Bool = false, unreachable: Bool = false
    ) -> SessionRowModel {
        SessionRowModel(
            entry: entry, unreachable: unreachable, unread: false, saved: false, pinned: pinned, presence: presence,
            observedAt: now, now: now)
    }

    @Test("It stands under Pending, between what works and what is pinned, the longest wait first")
    func section() {
        let grouped = groupIntoSections([
            row(entry("old")), row(entry("short", waited: 60)), row(entry("pinned"), pinned: true),
            row(entry("long", waited: 900), pinned: true), row(entry("busy", active: true)),
        ])
        #expect(grouped.map(\.0) == [.working, .pending, .pinned, .recent])
        #expect(grouped[1].1.map(\.entry.session.id) == ["long", "short"])
        #expect(grouped[2].1.map(\.entry.session.id) == ["pinned"])
    }

    @Test("One the server has given up on needs the person, and its sand stands still")
    func givenUp() {
        let row = row(entry("a", waited: 60, picksUp: false), pinned: true)
        #expect(row.state == .pending(picksUp: false))
        #expect(row.state.needsYou && !row.state.isPending)
        #expect(groupIntoSections([row]).map(\.0) == [.needsYou])
        #expect(row.state.activity?.icon.motion == .still)
        #expect(FaceBadge.read(row.state.activity?.icon, unread: false) == .hourglass(runs: false))
        #expect(PendingReading.line(row.entry.session.pending) == "Stopped to free memory, waits for you")
    }

    @Test("It is not at work, and still not something the archive may swallow")
    func atRest() {
        let row = row(entry("a", waited: 60))
        #expect(!row.state.isInFlight && !row.state.needsYou)
        #expect(!row.mayBeFiledAway)
        #expect(ChatStateBucket.of(row.state) == nil)
        #expect(self.row(entry("b", waited: 60, active: true)).state.isInFlight)
        #expect(!self.row(entry("c", waited: 60), unreachable: true).state.isPending)
    }

    @Test("Its row says how much was freed, and its heading how many wait")
    func words() {
        let row = row(entry("a", waited: 60))
        #expect(PendingReading.line(row.entry.session.pending) == "Paused to free 14.2 GB, goes on by itself")
        #expect(
            PendingReading.line(PendingWork(since: now)) == "Paused to free memory, goes on by itself")
        let heading = SectionHeading(section: .pending, rows: 2, fresh: 1)
        #expect(heading.total == 2 && heading.fresh == 0)
        #expect(heading.icon?.symbol == Hourglass.symbol && heading.icon?.motion == .waiting)
        #expect(SectionHeading(section: .working, rows: 2, fresh: 0).icon == nil)
    }

    @Test("A face in it dozes with the running hourglass where the unread dot would be")
    func face() {
        let icon = ActivityKind.pending(picksUp: true).icon
        #expect(FacePose.read(icon, settled: false) == .asleep)
        #expect(FaceBadge.read(icon, unread: true) == .hourglass(runs: true))
        #expect(FaceBadge.read(nil, unread: true) == .unread)
        #expect(FaceBadge.read(ActivityKind.working.icon, unread: false) == FaceBadge.none)
        for side in [24.0, 26, 30, 44, 96] {
            let (mark, disc) = FaceBadge.hourglass(runs: true).measure(side: side)
            #expect(mark >= 12 && disc > mark && disc < side * 0.6)
        }
    }
}

@Suite("The hourglass")
struct HourglassTests {
    private func area(_ points: [Hourglass.Point]) -> Double {
        let next = points.dropFirst() + points.prefix(1)
        return abs(zip(points, next).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
    }

    @Test("A round ends on the picture it began with, turned over")
    func seamless() {
        #expect(Hourglass.pose(phase: 0) == Hourglass.Pose(above: 1, rotation: 0))
        let end = Hourglass.pose(phase: 0.9999)
        #expect(end.above == 0 && abs(end.rotation - .pi) < 0.001)
        let turned = Hourglass.sandBelow(0).map { Hourglass.Point(1 - $0.x, 1 - $0.y) }
        let full = Hourglass.sandAbove(1)
        for corner in full {
            #expect(turned.contains { abs($0.x - corner.x) < 1e-9 && abs($0.y - corner.y) < 1e-9 })
        }
        #expect(abs(area(turned) - area(full)) < 1e-9)
    }

    @Test("No sand is lost on the way, and it sinks and rises steadily")
    func sandIsKept() {
        let whole = area(Hourglass.sandAbove(1))
        for step in 0...50 {
            let above = Double(step) / 50
            #expect(abs(area(Hourglass.sandAbove(above)) - whole * above) < 1e-6)
            #expect(abs(area(Hourglass.sandAbove(above)) + area(Hourglass.sandBelow(above)) - whole) < 1e-6)
        }
    }

    @Test("Every part keeps its number of points and stays inside the square, so a path can be animated")
    func partsKeepTheirShape() {
        for step in 0...50 {
            let above = Double(step) / 50
            let parts = [Hourglass.sandAbove(above), Hourglass.sandBelow(above)]
            #expect(parts.map(\.count) == [5, 6])
            #expect(parts.joined().allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
            let thread = Hourglass.falling(above)
            #expect(thread.1.y >= thread.0.y - 1e-9)
        }
        #expect(Hourglass.falling(1).0 == Hourglass.falling(1).1)
        #expect(abs(Hourglass.falling(0).1.y - 0.5) < 1e-9)
    }

    @Test("It is drawn at the tempo of everything that moves while it turns, and less often while sand runs")
    func tempo() {
        #expect(Hourglass.frameRate(at: Hourglass.period * 0.4) < ActivityTuning.frameRate)
        #expect(Hourglass.frameRate(at: Hourglass.period * 0.9) == ActivityTuning.frameRate)
        #expect(ActivityMotion.waiting.honoring(reduceMotion: true) == .still)
    }
}
