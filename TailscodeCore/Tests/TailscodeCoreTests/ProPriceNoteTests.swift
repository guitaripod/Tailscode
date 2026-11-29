import Foundation
import Testing

@testable import TailscodeCore

extension DeviceStores {
    @Suite("Pro price note", .serialized)
    struct ProPriceNoteTests {
        private func withCleanStore(_ body: () -> Void) {
            let defaults = UserDefaults.standard
            let previous = defaults.object(forKey: ProPriceNote.dismissedKey)
            defaults.removeObject(forKey: ProPriceNote.dismissedKey)
            body()
            if let previous {
                defaults.set(previous, forKey: ProPriceNote.dismissedKey)
            } else {
                defaults.removeObject(forKey: ProPriceNote.dismissedKey)
            }
        }

        private let before = Date(timeIntervalSince1970: 1_797_321_599)
        private let after = Date(timeIntervalSince1970: 1_797_321_600)

        @Test("The change is midnight in Los Angeles on 15 December 2026")
        func changeInstant() {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: ProPriceNote.changeDate)
            #expect(parts.year == 2026 && parts.month == 12 && parts.day == 15 && parts.hour == 0 && parts.minute == 0)
            #expect(ProPriceNote.changeDay(locale: Locale(identifier: "en_US")) == "December 15")
        }

        @Test("True until the change and never after it")
        func untilTheChange() {
            #expect(ProPriceNote.appliesToPurchase(isPro: false, sellsPro: true, now: before))
            #expect(!ProPriceNote.appliesToPurchase(isPro: false, sellsPro: true, now: after))
        }

        @Test("Never for an owner or a copy that does not sell Pro")
        func onlyWherePriceMatters() {
            #expect(!ProPriceNote.appliesToPurchase(isPro: true, sellsPro: true, now: before))
            #expect(!ProPriceNote.appliesToPurchase(isPro: false, sellsPro: false, now: before))
        }

        @Test("Home's card waits for use and leaves for good after Not now")
        func homeCard() {
            withCleanStore {
                #expect(!ProPriceNote.isDue(isPro: false, sellsPro: true, turns: ProPriceNote.minimumTurns - 1, now: before))
                #expect(ProPriceNote.isDue(isPro: false, sellsPro: true, turns: ProPriceNote.minimumTurns, now: before))
                ProPriceNote.dismiss()
                #expect(!ProPriceNote.isDue(isPro: false, sellsPro: true, turns: 100, now: before))
            }
        }
    }
}
