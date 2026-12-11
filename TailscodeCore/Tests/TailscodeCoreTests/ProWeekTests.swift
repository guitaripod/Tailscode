import Foundation
import Testing

@testable import TailscodeCore

@Suite("Pro week")
struct ProWeekTests {
    private let zone = TimeZone(identifier: "Europe/Helsinki")!
    private let noon = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    private func spent(_ days: [Int], from record: ProWeek.Record = .init()) -> ProWeek.Record {
        days.reduce(record) { ProWeek.spending($0, now: noon.addingTimeInterval(Double($1) * day), timeZone: zone) }
    }

    private func phase(_ record: ProWeek.Record, day offset: Double) -> ProWeek.Phase {
        ProWeek.phase(record, now: noon.addingTimeInterval(offset * day), timeZone: zone)
    }

    @Test("Days are numbered where the person is, one more each midnight")
    func dayNumbers() {
        let today = ProWeek.day(of: noon, timeZone: zone)
        #expect(ProWeek.day(of: noon.addingTimeInterval(day), timeZone: zone) == today + 1)
        #expect(ProWeek.day(of: noon.addingTimeInterval(3_600), timeZone: zone) == today)
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        #expect(ProWeek.day(of: noon.addingTimeInterval(8 * 3_600), timeZone: tokyo) == today + 1)
    }

    @Test("Only days of use are spent, however far apart they fall")
    func onlyUseCounts() {
        #expect(phase(.init(), day: 0) == .notStarted)
        let first = spent([0])
        #expect(phase(first, day: 0) == .active(used: 1, endsAt: nil))
        #expect(phase(first, day: 40) == .active(used: 1, endsAt: nil))
        #expect(spent([0, 0, 0]) == first)
        let scattered = spent([0, 3, 9, 30, 31, 90])
        #expect(phase(scattered, day: 200) == .active(used: 6, endsAt: nil))
    }

    @Test("The seventh day runs to its midnight, and the week is over from the next")
    func lastDay() throws {
        let week = spent([0, 1, 2, 5, 6, 7, 20])
        guard case .active(let used, let endsAt) = phase(week, day: 20) else {
            Issue.record("the seventh day is still the week")
            return
        }
        #expect(used == 7)
        let end = try #require(endsAt)
        #expect(ProWeek.day(of: end, timeZone: zone) == ProWeek.day(of: noon.addingTimeInterval(20 * day), timeZone: zone) + 1)
        #expect(ProWeek.day(of: end.addingTimeInterval(-1), timeZone: zone) == ProWeek.day(of: noon.addingTimeInterval(20 * day), timeZone: zone))
        #expect(phase(week, day: 21) == .ended)
    }

    @Test("A week that ran out is closed for good, and nothing spends an eighth day")
    func closedForGood() {
        let week = spent([0, 1, 2, 3, 4, 5, 6])
        let later = ProWeek.spending(week, now: noon.addingTimeInterval(9 * day), timeZone: zone)
        #expect(later.isOver)
        #expect(later.spent.count == 7)
        #expect(phase(later, day: 6) == .ended)
        #expect(ProWeek.closing(week, now: noon.addingTimeInterval(6 * day), timeZone: zone) == week)
    }

    @Test("A clock wound back reads as the latest day spent, never as a new one")
    func woundBack() {
        let three = spent([10, 11, 12])
        #expect(ProWeek.spending(three, now: noon.addingTimeInterval(2 * day), timeZone: zone) == three)
        let week = spent([10, 11, 12, 13, 14, 15, 16])
        #expect(phase(week, day: 3).isActive)
    }

    @Test("The progress line counts days used and names the last day")
    func progress() {
        #expect(ProWeek.progressText(used: 1) == "Pro week · 1 of 7 days used")
        #expect(ProWeek.progressText(used: 6) == "Pro week · 6 of 7 days used")
        #expect(ProWeek.progressText(used: 7) == "Pro week · last day")
        #expect(ProWeek.runningLine(used: 3).contains("3 of the 7 days"))
        #expect(ProWeek.runningLine(used: 7).contains("last day"))
    }

    @Test("The note after the week says watching stays, and names what stays connected and what rests")
    func endNote() {
        #expect(ProWeek.endedBody(kept: ["mac"], resting: ["box"]).contains("mac"))
        #expect(ProWeek.endedBody(kept: ["mac"], resting: ["box"]).contains("box"))
        #expect(ProWeek.endedBody(kept: ["mac"], resting: []).contains("watching"))
        #expect(!ProWeek.endedBody(kept: ["mac"], resting: []).contains("Resting"))
    }
}

@Suite("Server allowance")
struct ServerAllowanceTests {
    private let ended = ProWeek.Phase.ended
    private let running = ProWeek.Phase.active(used: 2, endsAt: nil)

    @Test("Nothing rests while the week runs, for a buyer, or when no week lent anything")
    func nothingRests() {
        let saved = ["a", "b", "c"]
        #expect(ServerAllowance.resting(saved: saved, lent: ["b"], picks: [], keeps: 1, isPro: false, phase: running).isEmpty)
        #expect(ServerAllowance.resting(saved: saved, lent: [], picks: [], keeps: 1, isPro: false, phase: .notStarted).isEmpty)
        #expect(ServerAllowance.resting(saved: saved, lent: ["b"], picks: [], keeps: 1, isPro: true, phase: ended).isEmpty)
        #expect(ServerAllowance.resting(saved: saved, lent: [], picks: [], keeps: 1, isPro: false, phase: ended).isEmpty)
        #expect(ServerAllowance.resting(saved: saved, lent: ["gone"], picks: [], keeps: 1, isPro: false, phase: ended).isEmpty)
    }

    @Test("A server an earlier week lent rests until the week runs again")
    func earlierWeek() {
        #expect(ServerAllowance.resting(saved: ["a", "b"], lent: ["b"], picks: [], keeps: 1, isPro: false, phase: .notStarted) == ["b"])
    }

    @Test("After the week the servers that were there stay and the lent ones rest")
    func lentServersRest() {
        #expect(ServerAllowance.resting(saved: ["a", "b", "c"], lent: ["b", "c"], picks: [], keeps: 1, isPro: false, phase: ended) == ["b", "c"])
        #expect(ServerAllowance.resting(saved: ["a", "b", "c"], lent: ["c"], picks: [], keeps: 2, isPro: false, phase: ended) == ["c"])
    }

    @Test("Servers configured before the week never rest, even past the free limit")
    func neverTakesWhatWasThere() {
        #expect(ServerAllowance.resting(saved: ["a", "b", "c"], lent: ["c"], picks: [], keeps: 2, isPro: false, phase: ended) == ["c"])
    }

    @Test("A pick keeps a lent server connected in place of the one it replaces")
    func picks() {
        let connected = ["a"]
        let picks = ServerAllowance.keep("b", replacing: "a", connected: connected)
        #expect(picks == ["b"])
        #expect(ServerAllowance.resting(saved: ["a", "b"], lent: ["b"], picks: picks, keeps: 1, isPro: false, phase: ended) == ["a"])
    }

    @Test("With two kept, a pick sends exactly the replaced server to rest")
    func pickReplacesTheNamedOne() {
        let picks = ServerAllowance.keep("c", replacing: "a", connected: ["a", "b"])
        #expect(ServerAllowance.resting(saved: ["a", "b", "c"], lent: ["c"], picks: picks, keeps: 2, isPro: false, phase: ended) == ["a"])
    }

    @Test("Deleting the connected server wakes the next one")
    func deletionWakes() {
        #expect(ServerAllowance.resting(saved: ["b", "c"], lent: ["b", "c"], picks: ["a"], keeps: 1, isPro: false, phase: ended) == ["c"])
    }

    @Test("The free copy keeps at least one server")
    func keepsAtLeastOne() {
        #expect(ServerAllowance.resting(saved: ["b"], lent: ["b"], picks: [], keeps: 0, isPro: false, phase: ended).isEmpty)
    }
}

@Suite("Resting servers file")
struct RestingServersFileTests {
    @Test("The set round-trips and an empty set removes the file")
    func roundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(RestingServersFile.read(in: directory).isEmpty)
        RestingServersFile.write(["b", "a"], in: directory)
        #expect(RestingServersFile.read(in: directory) == ["a", "b"])
        RestingServersFile.write([], in: directory)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent(RestingServersFile.name).path))
    }
}
