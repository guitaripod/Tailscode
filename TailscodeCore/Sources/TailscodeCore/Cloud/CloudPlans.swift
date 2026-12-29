import Foundation

/// What is sold and given of cloud pictures (D91). The numbers are promises printed beside a price, so they stand
/// here and in `store/products.json`, and what a person really has is always the server's to say
/// (``CloudStanding``).
public enum CloudPlans {
    /// What a subscription brings each month, and the most of them that are kept.
    public static let monthly = 20
    public static let cap = 60
    /// What one payment for Pro brings, once.
    public static let once = 50

    /// The packs, smallest first. They are used up, never expire and are spent after everything else.
    public enum Pack: String, CaseIterable, Sendable {
        case ten = "com.guitaripod.tailscode.pictures.10"
        case forty = "com.guitaripod.tailscode.pictures.40"
        case hundredTwenty = "com.guitaripod.tailscode.pictures.120"

        public var pictures: Int {
            switch self {
            case .ten: return 10
            case .forty: return 40
            case .hundredTwenty: return 120
            }
        }
    }

    public static let packIDs = Pack.allCases.map(\.rawValue)

    /// What may not be made, in full, and what happens to whoever keeps asking for it.
    public static let rulesURL = URL(string: "https://midgarcorp.cc/tailscode/cloud")!

    /// What Pro says of them on its own sheet.
    public static var perk: ProOffer.Perk {
        ProOffer.Perk(
            symbol: CloudWords.symbol,
            text: Localized.text(
                "%1$@ cloud pictures a month. What you don't use is kept, up to %2$@", "\(monthly)", "\(cap)"))
    }
}

/// The page that says what is left and sells more.
extension CloudWords {
    public static var balanceTitle: String { Localized.text("Cloud pictures") }

    /// What there is, with the number in it that the page writes large.
    public static func balance(_ standing: CloudStanding) -> (words: String, number: String) {
        if standing.hasOnlyFreeMax { return (Localized.text("1 free picture"), "1") }
        let count = standing.left
        let words = count == 1 ? Localized.text("1 cloud picture left") : Localized.text("%@ cloud pictures left", "\(count)")
        return (words, "\(count)")
    }

    public struct Row: Sendable, Equatable {
        public enum Source: Sendable, Equatable { case plan, bought, given }

        public let source: Source
        public let title: String
        public let detail: String
    }

    /// Where the pictures came from, in the order they are spent. A source with nothing in it is left out,
    /// except a plan's, which says when it is filled again.
    public static func rows(_ standing: CloudStanding) -> [Row] {
        var rows: [Row] = []
        if let plan = standing.plan {
            rows.append(
                Row(
                    source: .plan, title: Localized.text("%1$@ from Pro, of up to %2$@", "\(plan.left)", "\(plan.cap)"),
                    detail: next(plan)))
        }
        if standing.given > 0 {
            rows.append(
                Row(source: .given, title: Localized.text("%@ free to start with", "\(standing.given)"), detail: neverExpire))
        }
        if standing.maxFree {
            let title = standing.hasOnlyFreeMax ? Localized.text("Painted in Max") : Localized.text("1 in Max, free")
            rows.append(Row(source: .given, title: title, detail: Localized.text("best quality")))
        }
        if standing.bought > 0 {
            rows.append(
                Row(source: .bought, title: Localized.text("%@ bought", "\(standing.bought)"), detail: neverExpire))
        }
        return rows
    }

    /// When the plan brings more: nothing where it is full, because what comes then is not kept.
    private static func next(_ plan: CloudStanding.Plan) -> String {
        guard plan.left < plan.cap else { return Localized.text("full") }
        guard let day = plan.nextAt else { return Localized.text("%@ a month", "\(plan.monthly)") }
        let more = min(plan.monthly, plan.cap - plan.left)
        return Localized.text(
            "%1$@ more on %2$@", "\(more)", day.formatted(.dateTime.month(.abbreviated).day()))
    }

    static var neverExpire: String { Localized.text("never expire") }

    public static var needMore: String { Localized.text("Need more?") }

    public static func pack(_ pictures: Int) -> String { Localized.text("%@ pictures", "\(pictures)") }

    /// What one of a pack comes to, in the price's own currency, and how many the pack is where every one is in Max.
    public static func each(_ price: String, of pack: CloudPlans.Pack) -> String {
        Localized.text("%1$@ each, or %2$@ in Max", price, "\(pack.pictures / CloudSize.max.standardCount)")
    }

    public static var proIncludes: String {
        Localized.text("Pro includes %@ a month", "\(CloudPlans.monthly)")
    }

    public static var balanceFoot: String {
        Localized.text(
            "A 2K picture counts as 2, a 4K one as 4 and one in Max as 5. One that fails is given back. Your own computer's pictures are never counted.")
    }

    public static func buy(_ price: String) -> String { Localized.text("Buy for %@", price) }

    public static func added(_ count: Int) -> String { Localized.text("%@ pictures added", "\(count)") }

    public static func coming(_ count: Int) -> String {
        Localized.text("Your %@ pictures are paid for and arrive in a moment. You do not need to buy again.", "\(count)")
    }

    public static var awaitingApproval: String {
        Localized.text("Waiting for approval. Your pictures arrive as soon as it is given.")
    }

    public static var purchaseRejected: String {
        Localized.text("The App Store took the payment, but it could not be checked. Write to me with Report a Bug and I sort it out.")
    }

    /// What a pack answers in the demo world.
    public static var demoSellsNothing: String {
        Localized.text("The demo sells nothing. These pictures cost nothing and are drawn on this device.")
    }

    /// Where packs are not sold to somebody any more, in the place of them.
    public static var noPacks: String { Localized.text("More cannot be bought here right now.") }
}
