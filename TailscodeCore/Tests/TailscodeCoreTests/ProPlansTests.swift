import Foundation
import Testing

@testable import TailscodeCore

@Suite("Pro plans")
struct ProPlansTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    @Test("Three yearly payments own Pro, and so does one purchase")
    func ownership() {
        #expect(!ProPlans.Standing().ownsForGood)
        #expect(!ProPlans.Standing(payments: 2).ownsForGood)
        #expect(ProPlans.Standing(payments: 3).ownsForGood)
        #expect(ProPlans.Standing(payments: 5).isPaidUp)
        #expect(ProPlans.Standing(ownsOutright: true).ownsForGood)
        #expect(!ProPlans.Standing(ownsOutright: true).isPaidUp)
    }

    @Test("Every plan's product is known to the store, the unlock sold before 2.0 among them")
    func products() {
        #expect(Set(ProPlans.productIDs).count == 4)
        #expect(ProPlans.productIDs.contains(ProPlans.monthlyID))
        #expect(ProPlans.productIDs.contains(ProOffer.productID))
        #expect(ProPlans.productIDs.first == ProPlans.yearlyID)
    }

    @Test("The early price is for a copy from before 2.0, for thirty days from its first run of 2.0")
    func earlyOffer() {
        let end = now.addingTimeInterval(30 * day)
        #expect(ProPlans.earlyOfferEnds(startedBeforeGate: true, firstRan: now, now: now) == end)
        #expect(ProPlans.earlyOfferEnds(startedBeforeGate: true, firstRan: now, now: end.addingTimeInterval(-1)) == end)
        #expect(ProPlans.earlyOfferEnds(startedBeforeGate: true, firstRan: now, now: end) == nil)
        #expect(ProPlans.earlyOfferEnds(startedBeforeGate: false, firstRan: now, now: now) == nil)
        #expect(ProPlans.earlyOfferEnds(startedBeforeGate: nil, firstRan: now, now: now) == nil)
        #expect(ProPlans.earlyOfferEnds(startedBeforeGate: true, firstRan: nil, now: now) == nil)
    }

    @Test("A yearly copy reads which payment is made and what happens next")
    func status() throws {
        let end = now.addingTimeInterval(200 * day)
        #expect(ProPlans.statusLine(.init()) == nil)
        let both = try #require(ProPlans.statusLine(.init(ownsOutright: true, payments: 1, periodEnds: end, willRenew: true)))
        #expect(both.contains("Turn renewal off"))
        #expect(ProPlans.statusLine(.init(ownsOutright: true)) == nil)
        #expect(ProPlans.rowDetail(.init(payments: 2, periodEnds: end, willRenew: true)) == "Payment 2 of 3 made")
        #expect(ProPlans.rowDetail(.init(payments: 3, periodEnds: end, willRenew: true)) == nil)
        #expect(ProPlans.rowDetail(.init()) == nil)
        let first = try #require(ProPlans.statusLine(.init(payments: 1, periodEnds: end, willRenew: true)))
        #expect(first.hasPrefix("Payment 1 of 3 is made. Pro renews on"))
        let unlisted = try #require(ProPlans.statusLine(.init(payments: 0, periodEnds: end, willRenew: true)))
        #expect(unlisted.hasPrefix("Payment 1 of 3"))
        let off = try #require(ProPlans.statusLine(.init(payments: 2, periodEnds: end, willRenew: false)))
        #expect(off.hasPrefix("Payment 2 of 3 is made. Renewal is off"))
        let paid = try #require(ProPlans.statusLine(.init(payments: 3, periodEnds: end, willRenew: true)))
        #expect(paid.contains("Turn renewal off"))
        #expect(ProPlans.statusLine(.init(payments: 3, periodEnds: end, willRenew: false)) == nil)
    }

    @Test("A copy that pays by the month reads when it renews or ends, never a count toward owning Pro")
    func monthlyStatus() throws {
        let end = now.addingTimeInterval(20 * day)
        let month = ProPlans.Standing(periodEnds: end, willRenew: true, cycle: .month, renewsBy: .month)
        #expect(month.paysByMonth)
        #expect(!month.ownsForGood)
        #expect(try #require(ProPlans.statusLine(month)).hasPrefix("Pro is paid by the month and renews on"))
        #expect(ProPlans.rowDetail(month) == "Paid by the month")
        let off = ProPlans.Standing(periodEnds: end, cycle: .month)
        #expect(try #require(ProPlans.statusLine(off)).contains("Renewal is off"))

        let bought = ProPlans.Standing(ownsOutright: true, periodEnds: end, willRenew: true, cycle: .month, renewsBy: .month)
        #expect(!bought.paysByMonth)
        #expect(try #require(ProPlans.statusLine(bought)).contains("Turn renewal off"))
        #expect(ProPlans.rowDetail(bought) == nil)
        #expect(!ProPlans.Standing(cycle: .month).paysByMonth)
    }

    @Test("A standing kept before there was a monthly plan still reads as the yearly one it was")
    func standingFromBeforeTheMonth() throws {
        let kept = Data(#"{"ownsOutright":false,"payments":2,"periodEnds":700000000,"willRenew":true}"#.utf8)
        let standing = try JSONDecoder().decode(ProPlans.Standing.self, from: kept)
        #expect(standing.payments == 2)
        #expect(!standing.paysByMonth)
        #expect(ProPlans.rowDetail(standing) == "Payment 2 of 3 made")
        #expect(ProNotice.ofNextCharge(standing) == .renewal(on: Date(timeIntervalSinceReferenceDate: 700_000_000), payment: 3))
    }

    @Test("Each plan's button carries the store's price")
    func titles() {
        #expect(ProPlans.monthlyTitle(price: "$7.99") == "$7.99 a month")
        #expect(ProPlans.yearlyTitle(price: "$39.99") == "$39.99 a year")
        #expect(ProPlans.onceTitle(price: "$79.99") == "Pay once · $79.99")
        #expect(ProPlans.earlyTitle(price: "$29.99") == "Early price · $29.99 once")
    }
}

extension DeviceStores {
    @Suite("Pro notice", .serialized)
    struct ProNoticeTests {
        private let now = Date(timeIntervalSince1970: 1_800_000_000)
        private let day: TimeInterval = 86_400

        private func withCleanStore(_ body: () -> Void) {
            let defaults = UserDefaults.standard
            let previous = defaults.object(forKey: ProNotice.dismissedKey)
            defaults.removeObject(forKey: ProNotice.dismissedKey)
            body()
            if let previous {
                defaults.set(previous, forKey: ProNotice.dismissedKey)
            } else {
                defaults.removeObject(forKey: ProNotice.dismissedKey)
            }
        }

        private func current(_ standing: ProPlans.Standing, early: Date? = nil, turns: Int = 9, sells: Bool = true) -> ProNotice? {
            ProNotice.current(standing: standing, sellsPro: sells, earlyOfferEnds: early, turns: turns, now: now)
        }

        @Test("A yearly payment is said a week ahead and not before, with its place among the three")
        func renewal() {
            let soon = now.addingTimeInterval(6 * day)
            let far = now.addingTimeInterval(8 * day)
            #expect(current(.init(payments: 1, periodEnds: soon, willRenew: true)) == .renewal(on: soon, payment: 2))
            #expect(current(.init(payments: 2, periodEnds: soon, willRenew: true)) == .renewal(on: soon, payment: 3))
            #expect(current(.init(payments: 1, periodEnds: far, willRenew: true)) == nil)
            #expect(current(.init(payments: 1, periodEnds: soon, willRenew: false)) == nil)
            #expect(current(.init(payments: 1, periodEnds: soon, willRenew: true), sells: false) == nil)
        }

        @Test("Once Pro is owned a charge still coming is said at once, however far off")
        func owned() {
            let far = now.addingTimeInterval(300 * day)
            #expect(current(.init(payments: 3, periodEnds: far, willRenew: true)) == .owned(nextCharge: far))
            #expect(current(.init(payments: 3, periodEnds: far, willRenew: false)) == nil)
            #expect(current(.init(ownsOutright: true, payments: 1, periodEnds: far, willRenew: true)) == .owned(nextCharge: far))
            #expect(current(.init(ownsOutright: true)) == nil)
        }

        @Test("A month's charge is never announced, unless Pro is already owned")
        func monthlyCharge() {
            let soon = now.addingTimeInterval(3 * day)
            #expect(current(.init(periodEnds: soon, willRenew: true, cycle: .month, renewsBy: .month)) == nil)
            #expect(current(.init(payments: 1, periodEnds: soon, willRenew: true, cycle: .year, renewsBy: .month)) == nil)
            #expect(
                current(.init(ownsOutright: true, periodEnds: soon, willRenew: true, cycle: .month, renewsBy: .month))
                    == .owned(nextCharge: soon))
        }

        @Test("The early price is said to a copy in use that holds no Pro, and to nobody else")
        func early() {
            let end = now.addingTimeInterval(20 * day)
            #expect(current(.init(), early: end) == .earlyOffer(until: end))
            #expect(current(.init(), early: end, turns: 2) == nil)
            #expect(current(.init(), early: nil) == nil)
            #expect(current(.init(ownsOutright: true), early: end) == nil)
            #expect(current(.init(payments: 1, periodEnds: now.addingTimeInterval(100 * day), willRenew: true), early: end) == nil)
        }

        @Test("Set aside it stays away, except that a charge is said again inside its last week")
        func dismissal() {
            withCleanStore {
                let end = now.addingTimeInterval(20 * day)
                let early = ProNotice.earlyOffer(until: end)
                #expect(ProNotice.due(standing: .init(), sellsPro: true, earlyOfferEnds: end, turns: 9, now: now) == early)
                ProNotice.dismiss(early, now: now)
                #expect(ProNotice.due(standing: .init(), sellsPro: true, earlyOfferEnds: end, turns: 9, now: now) == nil)

                let charge = now.addingTimeInterval(300 * day)
                let standing = ProPlans.Standing(payments: 3, periodEnds: charge, willRenew: true)
                ProNotice.dismiss(.owned(nextCharge: charge), now: now)
                #expect(ProNotice.due(standing: standing, sellsPro: true, earlyOfferEnds: nil, turns: 9, now: now) == nil)
                let lastWeek = charge.addingTimeInterval(-3 * day)
                #expect(
                    ProNotice.due(standing: standing, sellsPro: true, earlyOfferEnds: nil, turns: 9, now: lastWeek)
                        == .owned(nextCharge: charge))
            }
        }

        @Test("A charge names the price when the store gave one, and the last payment says Pro is then owned")
        func words() {
            let on = now.addingTimeInterval(5 * day)
            #expect(ProNotice.renewal(on: on, payment: 2).body(price: "$39.99").contains("$39.99"))
            #expect(ProNotice.renewal(on: on, payment: 2).body(price: nil).contains("payment 2 of 3"))
            #expect(ProNotice.renewal(on: on, payment: 3).body(price: nil).contains("last payment"))
            #expect(ProNotice.owned(nextCharge: on).body(price: nil).contains("Turn renewal off"))
            #expect(ProNotice.earlyOffer(until: on).body(price: "$29.99").contains("$29.99"))
            #expect(ProNotice.earlyOffer(until: on).pricedProductID == ProOffer.productID)
            #expect(ProNotice.renewal(on: on, payment: 2).pricedProductID == ProPlans.yearlyID)
        }
    }

    @Suite("Pro ledger", .serialized)
    struct ProLedgerTests {
        private func withCleanStore(_ body: () -> Void) {
            let defaults = UserDefaults.standard
            let keys = [ProLedger.workKey, ProLedger.decisionsKey]
            let previous = keys.map { defaults.object(forKey: $0) }
            keys.forEach(defaults.removeObject(forKey:))
            body()
            for (key, value) in zip(keys, previous) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }

        @Test("Work adds up, a turn left open is capped, and decisions are counted")
        func counts() {
            withCleanStore {
                ProLedger.recordTurn(seconds: 90)
                ProLedger.recordTurn(seconds: 0)
                ProLedger.recordTurn(seconds: -4)
                #expect(ProLedger.agentSeconds == 90)
                ProLedger.recordTurn(seconds: 100 * 3_600)
                #expect(ProLedger.agentSeconds == 90 + ProLedger.longestTurn)
                ProLedger.recordDecision()
                ProLedger.recordDecision()
                #expect(ProLedger.decisions == 2)
            }
        }

        @Test("A turn is timed from the first running state to the first that is not")
        func turnClock() {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            var clock = TurnClock()
            #expect(clock.note(running: false, now: start) == nil)
            #expect(clock.note(running: true, now: start) == nil)
            #expect(clock.note(running: true, now: start.addingTimeInterval(30)) == nil)
            #expect(clock.note(running: false, now: start.addingTimeInterval(45)) == 45)
            #expect(clock.note(running: false, now: start.addingTimeInterval(50)) == nil)
        }
    }
}
