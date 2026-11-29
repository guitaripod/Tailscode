import Foundation

/// Pro's price goes up on 15 December 2026, and the people already using the app hear it first, once and calmly.
///
/// The App Store switches the price at midnight in California, so the note is true until that instant and never
/// after it. It is for a copy that sells Pro and does not own it, and only once the app has been put to use, so a
/// first launch is not greeted with a price. On Home it is one card that "Not now" puts away for good; the Pro sheet
/// and the Mac's Pro window say it beside the price for as long as it is true. The new price itself is never named:
/// StoreKit only knows today's, in the person's own currency, and today's is the one worth knowing.
public enum ProPriceNote: Sendable {
    nonisolated(unsafe) private static let defaults = UserDefaults.standard

    public static let dismissedKey = "tailscode.priceNote.dismissed"

    /// 2026-12-15 00:00 in Los Angeles: when App Store Connect moves Pro from $14.99 to $29.99.
    public static let changeDate = Date(timeIntervalSince1970: 1_797_321_600)

    /// Enough finished turns to know the app is in use.
    public static let minimumTurns = 3

    public static let didChange = Notification.Name("tailscode.priceNote.didChange")

    /// Whether the price has not gone up yet.
    public static func isBeforeChange(now: Date = Date()) -> Bool {
        now < changeDate
    }

    /// Whether the Pro sheet and the Mac's Pro window should say it beside the price.
    public static func appliesToPurchase(isPro: Bool, sellsPro: Bool, now: Date = Date()) -> Bool {
        sellsPro && !isPro && isBeforeChange(now: now)
    }

    /// Whether Home should show its card.
    public static func isDue(isPro: Bool, sellsPro: Bool, turns: Int, now: Date = Date()) -> Bool {
        appliesToPurchase(isPro: isPro, sellsPro: sellsPro, now: now) && turns >= minimumTurns && !isDismissed
    }

    public static var isDismissed: Bool {
        defaults.bool(forKey: dismissedKey)
    }

    /// "Not now", or the Pro sheet opened from the card: either way the card has said what it had to.
    public static func dismiss() {
        guard !isDismissed else { return }
        defaults.set(true, forKey: dismissedKey)
        StoreNotice.post(didChange)
    }

    /// Home's card title.
    public static var title: String {
        Localized.text("Pro's price goes up on %1$@", changeDay())
    }

    /// Home's card body, with today's price as the store gives it.
    public static func body(price: String) -> String {
        Localized.text("Until then Pro is %1$@, one purchase that stays yours on iPhone and Mac.", price)
    }

    /// The line beside the price on the Pro sheet and the Mac's Pro window.
    public static func purchaseLine(price: String) -> String {
        Localized.text("Pro's price goes up on %1$@. Until then it is %2$@.", changeDay(), price)
    }

    /// The day the price changes, as the App Store has it, in the person's language.
    public static func changeDay(locale: Locale = .current) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .omitted).day().month(.wide)
        style.locale = locale
        style.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .current
        return changeDate.formatted(style)
    }
}
