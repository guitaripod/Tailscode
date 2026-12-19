import CodingAgentKit
import Foundation
import Synchronization

/// The card a desktop sidebar keeps for the phone app. It sells what only the phone can do, an
/// agent that finds its person away from the desk, as four screens in turn, each captioned with
/// what the person gets, and its one button turns the card round to the listing as a code the
/// phone's camera reads.
///
/// It waits until the person has a machine of their own, since the phone has nothing to reach
/// before that, and stays away for good from anyone whose machines have heard from a phone or an
/// iPad running the app (`ServerHealth.phones`), asked before it first stands so it never shows
/// to them even once. It yields to any other card the footer is showing and waits for a sidebar
/// tall enough to keep the chat list in view. Hidden, it rests (`Rest`) and comes back with an
/// update, never sooner than weeks later, and the third hide is for good. One set of keys on
/// every desk.
public enum PhoneOffer {
    public static let listing = "https://apps.apple.com/app/id6791660932"
    public static let didChange = Notification.Name("tailscode.phoneOffer.didChange")
    public static let hidesKey = "tailscode.phoneOffer.hides"
    public static let hiddenReleaseKey = "tailscode.phoneOffer.hiddenRelease"
    public static let hiddenAtKey = "tailscode.phoneOffer.hiddenAt"
    public static let phoneSeenKey = "tailscode.phoneOffer.phoneSeenAt"

    /// The shortest sidebar the card stands in: below it the card would take the chat list's room.
    public static let shortestSidebar: Double = 600

    /// How long a phone the machines heard from keeps the card away after they last said so,
    /// longer than a bridge keeps a phone that stopped registering, so a phone left in a drawer
    /// for a while does not bring the card back.
    public static let phoneMemory: TimeInterval = 45 * 86400

    /// How long apart two looks for phones are, besides the ones a change of machines asks for.
    public static let lookGap: TimeInterval = 3600

    /// Whether the card stands: never before the machines were asked for phones, so it never
    /// shows to someone who has the app even once.
    public static func isShown(
        resting: Bool, carriesPhone: Bool, looked: Bool, ownsMachine: Bool, anotherCardShown: Bool,
        sidebarHeight: Double
    ) -> Bool {
        !resting && !carriesPhone && looked && ownsMachine && !anotherCardShown
            && sidebarHeight >= shortestSidebar
    }

    /// A hidden card's rest: how many times it was hidden, and the release and moment of the last.
    /// It comes back with the first update at least `wait` after the last hide (three weeks after
    /// the first, nine after the second), so it is never back the day after and never the same
    /// release it was hidden in, and the third hide is for good.
    public struct Rest: Equatable, Sendable {
        public var hides: Int
        public var release: String?
        public var at: Date?

        public static let forGood = 3

        public init(hides: Int = 0, release: String? = nil, at: Date? = nil) {
            self.hides = hides
            self.release = release
            self.at = at
        }

        /// How long the card rests at the least after this many hides; nil once it is for good.
        public static func wait(after hides: Int) -> TimeInterval? {
            switch hides {
            case ..<1: 0
            case 1: 21 * 86400
            case 2: 63 * 86400
            default: nil
            }
        }

        public func holds(release current: String, now: Date) -> Bool {
            guard hides > 0 else { return false }
            guard let wait = Self.wait(after: hides) else { return true }
            guard let release, let at else { return false }
            return current == release || now.timeIntervalSince(at) < wait
        }

        public func hidden(release current: String, now: Date) -> Rest {
            Rest(hides: hides + 1, release: current, at: now)
        }
    }

    public static func rest(defaults: UserDefaults = .standard) -> Rest {
        let at = defaults.double(forKey: hiddenAtKey)
        return Rest(
            hides: defaults.integer(forKey: hidesKey), release: defaults.string(forKey: hiddenReleaseKey),
            at: at > 0 ? Date(timeIntervalSince1970: at) : nil)
    }

    public static func isResting(release: String, now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        rest(defaults: defaults).holds(release: release, now: now)
    }

    /// Hides the card until it has rested, from its close button or its menu.
    public static func hide(release: String, now: Date = Date(), defaults: UserDefaults = .standard) {
        let next = rest(defaults: defaults).hidden(release: release, now: now)
        defaults.set(next.hides, forKey: hidesKey)
        defaults.set(release, forKey: hiddenReleaseKey)
        defaults.set(now.timeIntervalSince1970, forKey: hiddenAtKey)
        StoreNotice.post(didChange)
    }

    /// Whether the person's machines heard from a phone or an iPad running the app lately.
    public static func carriesPhone(now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        let seen = defaults.double(forKey: phoneSeenKey)
        return seen > 0 && now.timeIntervalSince1970 - seen < phoneMemory
    }

    /// Takes what the machines said about phones: any one that heard from a phone keeps the card
    /// away, and a machine that does not say counts as one that heard from none.
    public static func note(phones counts: [Int?], now: Date = Date(), defaults: UserDefaults = .standard) {
        guard counts.contains(where: { ($0 ?? 0) > 0 }) else { return }
        let was = carriesPhone(now: now, defaults: defaults)
        defaults.set(now.timeIntervalSince1970, forKey: phoneSeenKey)
        if !was { StoreNotice.post(didChange) }
    }

    /// Whether this process has asked the machines for phones yet.
    public static var hasLooked: Bool { looking.withLock { $0.lookedAt != nil } }

    /// Asks every machine, keyed by its profile's id, how many phones it heard from, each for at
    /// most five seconds and all at once: whenever the machines are not the ones asked last, and
    /// otherwise at most once an hour. Marks this process as having looked whatever they answer.
    public static func lookForPhones(
        on machines: [(id: String, backend: any CodingAgentBackend)], now: Date = Date(),
        defaults: UserDefaults = .standard
    ) async {
        let ids = Set(machines.map(\.id))
        let due = looking.withLock { state -> Bool in
            guard !state.inFlight else { return false }
            if ids == state.machines, let last = state.lookedAt, now.timeIntervalSince(last) < lookGap {
                return false
            }
            state.inFlight = true
            return true
        }
        guard due else { return }
        let counts = await withTaskGroup(of: Int?.self) { group in
            for machine in machines {
                let backend = machine.backend
                group.addTask { await phones(of: backend) }
            }
            var counts: [Int?] = []
            for await count in group { counts.append(count) }
            return counts
        }
        note(phones: counts, now: now, defaults: defaults)
        let first = looking.withLock { state -> Bool in
            let first = state.lookedAt == nil
            state.lookedAt = now
            state.machines = ids
            state.inFlight = false
            return first
        }
        if first { StoreNotice.post(didChange) }
    }

    private static func phones(of backend: any CodingAgentBackend) async -> Int? {
        await withTaskGroup(of: Int??.self) { group in
            group.addTask { .some((try? await backend.health())?.phones) }
            group.addTask {
                try? await Task.sleep(for: .seconds(5))
                return .none
            }
            let first = await group.next() ?? .none
            group.cancelAll()
            return first ?? nil
        }
    }

    private struct Looking {
        var lookedAt: Date?
        var machines: Set<String> = []
        var inFlight = false
    }

    private static let looking = Mutex(Looking())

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
