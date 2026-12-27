import Foundation

/// The one card Home shows about money, and it only ever says something the person would want to know before the store
/// acts: that the price they were promised is still theirs, that a yearly payment is a week away, or that Pro is theirs
/// for good and renewal can go. Each is set aside by "Not now" and does not return, except that a charge that is coming is said
/// again a week before it. Only the *when* and the words live here; each client draws the card its own way.
public enum ProNotice: Hashable, Sendable {
    /// A copy from before 2.0 that holds no Pro: the one-time unlock at its own price, until `until`.
    case earlyOffer(until: Date)
    /// A yearly payment is due on `on`, the `payment`th of the three.
    case renewal(on: Date, payment: Int)
    /// Pro is owned for good, by three payments or by one purchase, and the store will still charge on `nextCharge`.
    case owned(nextCharge: Date)

    nonisolated(unsafe) private static let defaults = UserDefaults.standard

    public static let dismissedKey = "tailscode.proNotice.dismissed"

    public static let didChange = Notification.Name("tailscode.proNotice.didChange")

    /// How long before a charge it is said.
    public static let lead: TimeInterval = 7 * 86_400

    /// Enough finished turns to know the app is in use, so a first launch is not greeted with a price.
    public static let minimumTurns = 3

    /// What there is to say now, whether or not it was set aside.
    public static func current(
        standing: ProPlans.Standing, sellsPro: Bool, earlyOfferEnds: Date?, turns: Int, now: Date = Date()
    ) -> ProNotice? {
        guard sellsPro else { return nil }
        if let charge = standing.nextCharge, charge > now, let notice = ofNextCharge(standing) {
            if standing.ownsForGood || charge.timeIntervalSince(now) <= lead { return notice }
        }
        guard !standing.ownsForGood, standing.periodEnds == nil, turns >= minimumTurns, let earlyOfferEnds else { return nil }
        return .earlyOffer(until: earlyOfferEnds)
    }

    /// What is worth saying about the next charge: one for a Pro already owned, or one more yearly payment. A month's own
    /// charge is not announced, here or as a notification: it comes too often to be news, and the Pro sheet names its day.
    public static func ofNextCharge(_ standing: ProPlans.Standing) -> ProNotice? {
        guard let charge = standing.nextCharge else { return nil }
        if standing.ownsForGood { return .owned(nextCharge: charge) }
        return standing.renewsBy == .month ? nil : .renewal(on: charge, payment: standing.paymentInForce + 1)
    }

    /// What Home shows: `current`, unless the person set it aside.
    public static func due(
        standing: ProPlans.Standing, sellsPro: Bool, earlyOfferEnds: Date?, turns: Int, now: Date = Date()
    ) -> ProNotice? {
        guard let notice = current(
            standing: standing, sellsPro: sellsPro, earlyOfferEnds: earlyOfferEnds, turns: turns, now: now)
        else { return nil }
        return isDismissed(notice, now: now) ? nil : notice
    }

    public static func isDismissed(_ notice: ProNotice, now: Date = Date()) -> Bool {
        (defaults.stringArray(forKey: dismissedKey) ?? []).contains(notice.key(now: now))
    }

    /// "Not now", or the card's own button pressed: either way the card has said what it had to.
    public static func dismiss(_ notice: ProNotice, now: Date = Date()) {
        guard !isDismissed(notice, now: now) else { return }
        let kept = (defaults.stringArray(forKey: dismissedKey) ?? []).suffix(11)
        defaults.set(Array(kept) + [notice.key(now: now)], forKey: dismissedKey)
        StoreNotice.post(didChange)
    }

    /// What a dismissal is remembered under. A charge has its own entry per date, and the card of a copy that owns Pro
    /// comes back once inside the week before each one.
    func key(now: Date) -> String {
        switch self {
        case .earlyOffer:
            return "early"
        case .renewal(let on, _):
            return "renewal.\(Int(on.timeIntervalSince1970))"
        case .owned(let nextCharge):
            return nextCharge.timeIntervalSince(now) <= Self.lead ? "owned.\(Int(nextCharge.timeIntervalSince1970))" : "owned"
        }
    }

    public var title: String {
        switch self {
        case .earlyOffer:
            return Localized.text("Your early price for Pro")
        case .renewal(let on, _):
            return Localized.text("Pro renews on %@", ProPlans.dayText(on))
        case .owned:
            return Localized.text("Pro is yours for good")
        }
    }

    /// The card's body. `price` is the plan's price as the store gives it, once it has answered.
    public func body(price: String?) -> String {
        switch self {
        case .earlyOffer(let until):
            guard let price else {
                return Localized.text(
                    "You were here before 2.0, so until %@ Pro is still one purchase, yours for good on iPhone and Mac.",
                    ProPlans.dayText(until))
            }
            return Localized.text(
                "You were here before 2.0, so until %1$@ Pro is still %2$@ once, yours for good on iPhone and Mac.",
                ProPlans.dayText(until), price)
        case .renewal(_, let payment):
            let line =
                payment >= ProPlans.paymentsToOwn
                ? Localized.text("That is your last payment: with it Pro is yours for good.")
                : Localized.text(
                    "That is payment %1$lld of %2$lld. After the third, Pro is yours for good.", payment,
                    ProPlans.paymentsToOwn)
            return price.map { Localized.text("The App Store will charge %@.", $0) + " " + line } ?? line
        case .owned(let nextCharge):
            return Localized.text(
                "Nothing more is owed for it. Turn renewal off so you are not charged again on %@. Pro stays.",
                ProPlans.dayText(nextCharge))
        }
    }

    /// The card's button: the way to Pro for the offer, and to the store's own subscription page for a charge.
    public var primaryAction: String {
        switch self {
        case .earlyOffer: return ProOffer.title
        case .renewal, .owned: return ProPlans.manageTitle
        }
    }

    public var secondaryAction: String {
        switch self {
        case .earlyOffer, .owned: return ProInvitation.secondaryAction
        case .renewal: return Localized.text("OK")
        }
    }

    /// Which plan's price the body names.
    public var pricedProductID: String {
        switch self {
        case .earlyOffer: return ProOffer.productID
        case .renewal, .owned: return ProPlans.yearlyID
        }
    }
}
