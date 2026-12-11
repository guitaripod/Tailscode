import Foundation
import Testing
import TailscodeCore

@testable import Tailscode

/// The Pro week as the gates read it: what it opens, who may start it, which days it spends, what it lends and what
/// rests after it.
@MainActor
struct ProWeekAccessTests {
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private let day: TimeInterval = 86_400

    private func access(clock: Clock, sellsPro: Bool = true, cachedPro: Bool = false) throws -> ProAccess {
        let defaults = try #require(UserDefaults(suiteName: "tailscode-week-tests-" + UUID().uuidString))
        defaults.set(cachedPro, forKey: "tailscode.isPro")
        return ProAccess(store: nil, sellsPro: sellsPro, defaults: defaults, now: { clock.now })
    }

    /// Uses the copy on each of the next `days` days, so that many more days of the week are spent.
    private func use(_ access: ProAccess, clock: Clock, days: Int) {
        for _ in 0..<days {
            clock.now = clock.now.addingTimeInterval(day)
            access.noteProWeekUse()
        }
    }

    @Test func theWeekOpensEveryGateWithoutMakingTheCopyABuyer() throws {
        let clock = Clock()
        let access = try access(clock: clock)
        #expect(access.canStartProWeek)
        #expect(!access.hasProAccess)
        #expect(access.startProWeek(servers: 1))
        #expect(access.hasProAccess)
        #expect(!access.isPro)
        #expect(access.proWeekDaysUsed == 1)
        #expect(!access.canStartProWeek)
        #expect(!access.startProWeek(servers: 1))
    }

    @Test func aBuyerAndACopyThatSellsNothingAreNeverOfferedAWeek() throws {
        let clock = Clock()
        #expect(!(try access(clock: clock, cachedPro: true)).canStartProWeek)
        #expect(!(try access(clock: clock, sellsPro: false)).canStartProWeek)
    }

    @Test func onlyDaysOfUseAreSpent() throws {
        let clock = Clock()
        let access = try access(clock: clock)
        access.startProWeek(servers: 1)
        access.noteProWeekUse()
        #expect(access.proWeekDaysUsed == 1)

        clock.now = clock.now.addingTimeInterval(40 * day)
        access.refreshProWeek()
        #expect(access.proWeekDaysUsed == 1)
        #expect(access.hasProAccess)

        use(access, clock: clock, days: 5)
        #expect(access.proWeekDaysUsed == 6)
        use(access, clock: clock, days: 1)
        #expect(access.proWeekDaysUsed == 7)
        #expect(access.hasProAccess)

        clock.now = clock.now.addingTimeInterval(day)
        access.refreshProWeek()
        #expect(!access.hasProAccess)
        #expect(access.proWeekDaysUsed == nil)
        access.noteProWeekUse()
        #expect(!access.hasProAccess)
    }

    @Test func theWeekIsRememberedAcrossALaunch() throws {
        let clock = Clock()
        let defaults = try #require(UserDefaults(suiteName: "tailscode-week-tests-" + UUID().uuidString))
        let first = ProAccess(store: nil, sellsPro: true, defaults: defaults, now: { clock.now })
        first.startProWeek(servers: 1)
        use(first, clock: clock, days: 2)

        let second = ProAccess(store: nil, sellsPro: true, defaults: defaults, now: { clock.now })
        #expect(second.proWeekDaysUsed == 3)
        #expect(!second.canStartProWeek)
    }

    @Test func aServerAddedDuringTheWeekRestsAfterItAndTheOnesBeforeItStay() throws {
        let clock = Clock()
        let access = try access(clock: clock)
        access.startProWeek(servers: 1)
        access.noteServerAdded("laptop")
        #expect(access.restingServerIDs(saved: ["desktop", "laptop"]).isEmpty)

        use(access, clock: clock, days: 6)
        clock.now = clock.now.addingTimeInterval(day)
        access.refreshProWeek()
        #expect(!access.hasProAccess)
        #expect(access.isProWeekEndNoticeDue)
        #expect(access.restingServerIDs(saved: ["desktop", "laptop"]) == ["laptop"])

        access.keepServer("laptop", replacing: "desktop", connected: ["desktop"])
        #expect(access.restingServerIDs(saved: ["desktop", "laptop"]) == ["desktop"])

        access.forgetServer("laptop")
        #expect(access.restingServerIDs(saved: ["desktop"]).isEmpty)
    }

    @Test func openingTheAppWithALentServerSpendsTheDayAndWithoutOneDoesNot() throws {
        let clock = Clock()
        let access = try access(clock: clock)
        access.startProWeek(servers: 1)
        clock.now = clock.now.addingTimeInterval(day)
        access.appBecameActive(savedServers: ["desktop"])
        #expect(access.proWeekDaysUsed == 1)

        access.noteServerAdded("laptop")
        access.appBecameActive(savedServers: ["desktop", "laptop"])
        #expect(access.proWeekDaysUsed == 2)
    }

    @Test func aServerAddedOutsideTheWeekIsNeverLent() throws {
        let clock = Clock()
        let access = try access(clock: clock)
        access.noteServerAdded("desktop")
        access.startProWeek(servers: 1)
        use(access, clock: clock, days: 6)
        clock.now = clock.now.addingTimeInterval(day)
        access.refreshProWeek()
        access.noteServerAdded("late")
        #expect(access.restingServerIDs(saved: ["desktop", "late"]).isEmpty)
    }

    @Test func theEndNoteIsShownOnce() throws {
        let clock = Clock()
        let access = try access(clock: clock)
        access.startProWeek(servers: 1)
        use(access, clock: clock, days: 6)
        clock.now = clock.now.addingTimeInterval(day)
        access.refreshProWeek()
        #expect(access.isProWeekEndNoticeDue)
        access.markProWeekEndNoticeShown()
        #expect(!access.isProWeekEndNoticeDue)
    }
}
