import Foundation

/// The card a desktop sidebar keeps for the phone app. It sells what only the phone can do, an
/// agent that finds its person away from the desk, as four screens in turn, each captioned with
/// what the person gets, and its one button turns the card round to the listing as a code the
/// phone's camera reads. It waits until the person has a machine of their own, since the phone
/// has nothing to reach before that, yields to any other card the footer is showing, waits for a
/// sidebar tall enough to keep the chat list in view, and stays gone once hidden. One key on
/// every desk.
public enum PhoneOffer {
    public static let listing = "https://apps.apple.com/app/id6791660932"
    public static let hiddenKey = "tailscode.phoneOffer.hidden"
    public static let didChange = Notification.Name("tailscode.phoneOffer.didChange")

    /// The shortest sidebar the card stands in: below it the card would take the chat list's room.
    public static let shortestSidebar: Double = 600

    public static var isHidden: Bool {
        UserDefaults.standard.bool(forKey: hiddenKey)
    }

    public static func hide() {
        UserDefaults.standard.set(true, forKey: hiddenKey)
        StoreNotice.post(didChange)
    }

    /// Brings a hidden card back, for a desk whose only door to the code is the card itself.
    public static func bringBack() {
        guard isHidden else { return }
        UserDefaults.standard.removeObject(forKey: hiddenKey)
        StoreNotice.post(didChange)
    }

    public static func isShown(
        hidden: Bool, ownsMachine: Bool, anotherCardShown: Bool, sidebarHeight: Double
    ) -> Bool {
        !hidden && ownsMachine && !anotherCardShown && sidebarHeight >= shortestSidebar
    }

    /// One screen the card shows, in the order it shows them.
    public enum Stop: String, CaseIterable, Sendable {
        case approve
        case live
        case reply
        case finished

        public var caption: String {
            switch self {
            case .approve: Localized.text("Approve a command from your Lock Screen")
            case .live: Localized.text("Every running turn, live on your Lock Screen")
            case .reply: Localized.text("Reply to an agent right from the notification")
            case .finished: Localized.text("Know the moment the work is done")
            }
        }

        public func next() -> Stop {
            let all = Self.allCases
            let index = all.firstIndex(of: self) ?? 0
            return all[(index + 1) % all.count]
        }
    }

    /// The caption that takes the most room, which the card measures its line by so it never
    /// changes height as the screens go round.
    public static var longestCaption: String {
        Stop.allCases.map(\.caption).max { $0.count < $1.count } ?? ""
    }

    public static var title: String { Localized.text("Tailscode on iPhone") }
    public static var action: String { Localized.text("Get the iPhone App") }
    public static var scan: String { Localized.text("Scan with your iPhone's camera") }
    public static var hideAction: String { Localized.text("Hide") }
    public static var codeLabel: String { Localized.text("Code for Tailscode on the App Store") }

    /// What the download costs this person: nothing, and a Pro bought on this desk's Apple ID
    /// comes along, since the phone and the Mac are one purchase.
    public static func price(ownsPro: Bool) -> String {
        ownsPro ? Localized.text("Free, with the Pro you own") : Localized.text("Free on the App Store")
    }

    /// The line under the caption: the app's name and its price, which a narrow card breaks
    /// between the two and never inside either.
    public static func byline(ownsPro: Bool) -> String {
        unbroken(title) + " · " + unbroken(price(ownsPro: ownsPro))
    }

    private static func unbroken(_ words: String) -> String {
        words.replacingOccurrences(of: " ", with: "\u{00A0}")
    }
}
