import Foundation

/// How Pro is paid for (D58), the same on iPhone and Mac.
///
/// One plan is by the year, and it ends: after the third yearly payment Pro belongs to the buyer for good, whether or
/// not the subscription goes on. The App Store does not stop charging by itself, so the app says when the third payment
/// is made and how to turn renewal off (`ProNotice`). The other plan is one payment. A copy first downloaded before 2.0
/// is also offered the one-time unlock it was promised, at its own price, for thirty days from the day it first runs
/// 2.0. Every plan opens the same Pro.
public enum ProPlans: Sendable {
    public static let yearlyID = "com.guitaripod.tailscode.pro.yearly"
    public static let onceID = "com.guitaripod.tailscode.pro.once"

    /// Every product that opens Pro, the unlock sold before 2.0 included.
    public static let productIDs = [yearlyID, onceID, ProOffer.productID]

    /// Yearly payments after which Pro is owned.
    public static let paymentsToOwn = 3

    public static let earlyOfferLength: TimeInterval = 30 * 86_400

    /// What a copy holds, as the store's own records tell it.
    public struct Standing: Equatable, Sendable, Codable {
        /// A one-time purchase stands: the unlock sold before 2.0 or the one sold since.
        public var ownsOutright: Bool
        /// Yearly payments that stand, a refunded one left out.
        public var payments: Int
        /// When the yearly period in force ends, while one is in force.
        public var periodEnds: Date?
        /// Whether the store will charge again when that period ends.
        public var willRenew: Bool

        public init(ownsOutright: Bool = false, payments: Int = 0, periodEnds: Date? = nil, willRenew: Bool = false) {
            self.ownsOutright = ownsOutright
            self.payments = payments
            self.periodEnds = periodEnds
            self.willRenew = willRenew
        }

        public var isPaidUp: Bool { payments >= ProPlans.paymentsToOwn }

        /// Pro is the person's for good: bought once, or paid for by the year three times.
        public var ownsForGood: Bool { ownsOutright || isPaidUp }

        /// The next charge, while one is coming.
        public var nextCharge: Date? { willRenew ? periodEnds : nil }

        /// Which payment the one in force is, counting a period the store has not listed yet as the first.
        public var paymentInForce: Int { max(1, payments) }
    }

    /// Until when a copy is offered the unlock it was promised, or nil when it is not: a copy from before 2.0, for thirty
    /// days from `firstRan`, the day it first ran 2.0.
    public static func earlyOfferEnds(startedBeforeGate: Bool?, firstRan: Date?, now: Date) -> Date? {
        guard startedBeforeGate == true, let firstRan else { return nil }
        let end = firstRan.addingTimeInterval(earlyOfferLength)
        return now < end ? end : nil
    }

    /// "Saturday, November 9" in the person's language and calendar.
    public static func dayText(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    /// The yearly plan's button: its price for a year.
    public static func yearlyTitle(price: String) -> String { Localized.text("%@ a year", price) }

    /// What the yearly plan comes to, said under its button.
    public static var yearlyCaption: String {
        Localized.text(
            "Renews every year until you cancel. After your third payment Pro is yours for good, and Tailscode tells you when to turn renewal off."
        )
    }

    public static func onceTitle(price: String) -> String { Localized.text("Pay once · %@", price) }

    public static func earlyTitle(price: String) -> String { Localized.text("Early price · %@ once", price) }

    /// Why this copy sees the early price, and until when.
    public static func earlyCaption(until end: Date) -> String {
        Localized.text("You were here before 2.0, so this price is yours until %@.", dayText(end))
    }

    /// What a copy that pays by the year reads where the plans would be: which payment is made and what happens next,
    /// or, once Pro is owned, that renewal can go. Nil for a copy that owns Pro and has no charge coming, which reads
    /// `ProOffer.owned` alone.
    public static func statusLine(_ standing: Standing) -> String? {
        guard let end = standing.periodEnds else { return nil }
        if standing.ownsForGood {
            guard standing.willRenew else { return nil }
            return Localized.text(
                "Pro is yours for good and nothing more is owed. Turn renewal off so you are not charged again on %@.",
                dayText(end))
        }
        return standing.willRenew
            ? Localized.text(
                "Payment %1$lld of %2$lld is made. Pro renews on %3$@.", standing.paymentInForce, paymentsToOwn, dayText(end))
            : Localized.text(
                "Payment %1$lld of %2$lld is made. Renewal is off, so Pro runs until %3$@.",
                standing.paymentInForce, paymentsToOwn, dayText(end))
    }

    /// The same in a few words, for a settings row; nil for a copy that owns Pro or pays nothing by the year.
    public static func rowDetail(_ standing: Standing) -> String? {
        guard !standing.ownsForGood, standing.periodEnds != nil else { return nil }
        return Localized.text("Payment %1$lld of %2$lld made", standing.paymentInForce, paymentsToOwn)
    }

    public static var manageTitle: String { Localized.text("Manage Subscription") }

    public static var termsTitle: String { Localized.text("Terms of Use") }

    public static var privacyTitle: String { Localized.text("Privacy Policy") }

    /// Apple's standard licence, which is the one this app is sold under.
    public static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    public static let privacyURL = URL(string: "https://midgarcorp.cc/tailscode/privacy")!

    /// The store's own page for a person's subscriptions, for a client the system offers no sheet.
    public static let manageURL = URL(string: "https://apps.apple.com/account/subscriptions")!

    /// What the plans say when the store did not answer.
    public static var unavailableTitle: String { Localized.text("Store unavailable — tap to retry") }
}
