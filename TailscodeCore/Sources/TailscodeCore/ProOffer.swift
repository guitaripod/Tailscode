import Foundation

/// What Pro is, in one place, so the phone and the Mac sell the same thing.
///
/// Tailscode is GPL-3.0 and every screen is in the free app, so the free copy is a live mirror: it watches every
/// session, and what Pro adds is acting on them. Pro is steering (`ProSteering`, D48, D58), every machine on the tailnet
/// in one session list, a Live Activity for every running session and Delegate, on iPhone and Mac. How it is paid for is
/// `ProPlans`. That decides the shape of it: honest gates that name what they hold, every word about what the buyer gets
/// and none about what the app needs, and no countdown and no screen that nags on launch.
///
/// The store record is shared with iOS, so the product identifiers are the same on both and one
/// purchase covers both. That is worth saying out loud rather than leaving somebody to discover it.
public enum ProOffer: Sendable {
    /// The one-time unlock sold before 2.0. Whoever bought it owns Pro for good, and a copy from before 2.0 is still
    /// offered it for a while (`ProPlans.earlyOfferEnds`).
    public static let productID = "com.guitaripod.tailscode.pro"

    /// The tips an earlier version sold. Nothing offers them any more, because a tip gave the buyer nothing; the
    /// store still knows the products so a purchase made in that version, or approved after an update, is finished
    /// and reported instead of left hanging.
    public static let retiredTipIDs = [
        "com.guitaripod.tailscode.tip.small",
        "com.guitaripod.tailscode.tip.medium",
        "com.guitaripod.tailscode.tip.large",
    ]

    /// How many servers the free app connects. The second machine is the moment the app stops
    /// being a client and starts being the thing that holds a tailnet's worth of work together,
    /// which is the honest place to ask for money.
    public static let freeServerLimit = 1

    public static var title: String { Localized.text("Tailscode Pro") }

    /// What the sheet leads with when this copy knows nothing about the person yet.
    public static var headline: String {
        Localized.text("Every machine on your tailnet, in one session list")
    }

    /// What the buyer gets and keeps, said under the headline.
    public static var pitch: String {
        Localized.text(
            "Pay by the month, by the year or once. After the third yearly payment Pro is yours for good. No ads, no tracking, and no server between you and your agents.")
    }

    public struct Perk: Sendable, Equatable {
        public let symbol: String
        public let text: String
        public init(symbol: String, text: String) {
            self.symbol = symbol
            self.text = text
        }
    }

    /// The mark the Live Activity perk wears, shared by the list, the sheet's hero and the one
    /// reorder that moves it, so finding the perk by its mark never depends on a copy of it.
    public static let activitySymbol = "bolt.badge.clock"

    /// What Pro gives, in the order the sheet lists it: steering first, Delegate last.
    /// - Parameters:
    ///   - liveActivities: whether this client has Live Activities to offer, which only the phone does.
    ///   - cloudPictures: whether the cloud paints for this copy, without which nothing is promised of it.
    public static func perks(
        liveActivities: Bool = false, cloudPictures: Bool = CloudWords.isOffered
    ) -> [Perk] {
        let servers = Perk(
            symbol: "server.rack",
            text: Localized.text(
                "Connect unlimited servers — one unified session list across every machine on your tailnet"))
        let activities = Perk(
            symbol: activitySymbol,
            text: Localized.text("Concurrent Live Activities for every running session, not just one"))
        let devices = Perk(
            symbol: "macbook.and.iphone",
            text: Localized.text("One purchase covers iPhone and Mac, on the same Apple Account"))
        return [ProSteering.perk, servers] + (liveActivities ? [activities] : []) 
            + (cloudPictures ? [CloudPlans.perk] : []) + [AvatarGate.perk, devices, DelegateProGate.perk]
    }

    /// What Pro is in a few words, under its name on a settings row.
    public static var summary: String { Localized.text("Send, approve and answer, unlimited servers, Delegate") }

    /// What the app says at the gate. It names the limit and what lifting it costs, and it never
    /// pretends the refusal came from anywhere but a price.
    public static var requirement: String {
        Localized.text("Connecting more than one server requires Tailscode Pro.")
    }

    public static var restoreTitle: String { Localized.text("Restore purchases") }

    /// What a copy that holds Pro says where the purchase would be: what the person has.
    public static var owned: String { Localized.text("Tailscode Pro is yours on iPhone and Mac") }

    /// The same, where the line stands under the name of the unlock.
    public static var ownedDetail: String { Localized.text("Yours on iPhone and Mac") }

    /// Whether adding one more server is something this copy of the app will do.
    /// - Parameters:
    ///   - existing: how many servers are already configured.
    ///   - isPro: whether the unlock is held.
    public static func allowsAnotherServer(existing: Int, isPro: Bool) -> Bool {
        isPro || existing < freeServerLimit
    }
}
