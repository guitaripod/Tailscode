import Foundation
import MidgarCommerce
import Testing
import TailscodeCore

@testable import Tailscode

/// What the Pro access model keeps that the purchase engine does not, and how a store failure reads.
@MainActor
struct ProAccessTests {
    private func freshDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "tailscode-tests-" + UUID().uuidString))
    }

    @Test func theStoreHandlesEveryPlanAndTheRetiredTipsAndOnlyThePlansGrantAnything() {
        let configuration = TailscodeMidgar.storeConfiguration()

        #expect(configuration.appID == "tailscode")
        #expect(
            configuration.productIDs == [
                "com.guitaripod.tailscode.pro.yearly",
                "com.guitaripod.tailscode.pro.monthly",
                "com.guitaripod.tailscode.pro.once",
                "com.guitaripod.tailscode.pro",
                "com.guitaripod.tailscode.pictures.10",
                "com.guitaripod.tailscode.pictures.40",
                "com.guitaripod.tailscode.pictures.120",
                "com.guitaripod.tailscode.tip.small",
                "com.guitaripod.tailscode.tip.medium",
                "com.guitaripod.tailscode.tip.large",
            ])
        #expect(
            configuration.entitlementsByProduct == [
                "com.guitaripod.tailscode.pro.yearly": "pro",
                "com.guitaripod.tailscode.pro.monthly": "pro",
                "com.guitaripod.tailscode.pro.once": "pro",
                "com.guitaripod.tailscode.pro": "pro",
            ])
        #expect(configuration.mode == .purchases)
        #expect(configuration.crossAppEntitlements.isEmpty)
    }

    @Test func aLaunchWithoutANetworkOpensAsProFromTheCachedFlag() throws {
        let defaults = try freshDefaults()
        defaults.set(true, forKey: "tailscode.isPro")

        #expect(ProAccess(store: nil, sellsPro: true, defaults: defaults).isPro)
        #expect(!ProAccess(store: nil, sellsPro: true, defaults: try freshDefaults()).isPro)
    }

    @Test func aCopyThatSellsNothingIsUnlocked() throws {
        let access = ProAccess(store: nil, sellsPro: false, defaults: try freshDefaults())

        #expect(access.isPro)
        #expect(!access.sellsPro)
    }

    @Test func aCopyFromBeforeTwoIsOfferedItsEarlyPriceForThirtyDaysFromItsFirstRun() throws {
        final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }
        let clock = Clock()
        let defaults = try freshDefaults()
        defaults.set("open", forKey: "tailscode.steering.gate")
        let access = ProAccess(store: nil, sellsPro: true, defaults: defaults, now: { clock.now })

        #expect(access.earlyOfferEnds == clock.now.addingTimeInterval(30 * 86_400))
        #expect(access.notice(turns: 9) == .earlyOffer(until: clock.now.addingTimeInterval(30 * 86_400)))
        #expect(access.notice(turns: 0) == nil)
        clock.now = clock.now.addingTimeInterval(31 * 86_400)
        #expect(access.earlyOfferEnds == nil)
        #expect(access.notice(turns: 9) == nil)

        let later = try freshDefaults()
        later.set("gated", forKey: "tailscode.steering.gate")
        #expect(ProAccess(store: nil, sellsPro: true, defaults: later).earlyOfferEnds == nil)
        #expect(ProAccess(store: nil, sellsPro: true, defaults: try freshDefaults()).earlyOfferEnds == nil)
    }

    @Test func everyCopyThatSellsProSteersOnlyWithProOrItsWeek() throws {
        let old = try freshDefaults()
        old.set("open", forKey: "tailscode.steering.gate")
        let access = ProAccess(store: nil, sellsPro: true, defaults: old)

        #expect(!access.canSteer)
        #expect(access.startProWeek(servers: 1))
        #expect(access.canSteer)
        #expect(ProAccess(store: nil, sellsPro: false, defaults: try freshDefaults()).canSteer)
    }

    @Test func aStoreFailureBecomesASentenceAndACancelIsNotOne() {
        #expect(PurchaseFailure(.storeKit("networkError(NSURLErrorDomain -1009)")) == .unreachable)
        #expect(PurchaseFailure(.storeKit("notAvailableInStorefront")) == .notAvailableInStorefront)
        #expect(PurchaseFailure(.unknownProduct(ProOffer.productID)) == .notAvailableInStorefront)
        #expect(PurchaseFailure(.unverifiedTransaction(productID: ProOffer.productID)) == .unverified)
        #expect(PurchaseFailure(.storeKit("systemError")) == .other)
        #expect(PurchaseFailure(.readOnly) == .other)
        #expect(PurchaseFailure.isCancellation(.storeKit("userCancelled")))
        #expect(!PurchaseFailure.isCancellation(.unverifiedTransaction(productID: ProOffer.productID)))
        #expect(
            [PurchaseFailure.unreachable, .notAvailableInStorefront, .unverified, .other].allSatisfy {
                !($0.errorDescription ?? "").isEmpty
            })
    }
}
