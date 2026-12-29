import Foundation

/// What somebody has in the cloud and what stands in their way, as the server last said it.
public struct CloudStanding: Sendable, Equatable, Codable {
    /// What a subscription brings each month.
    public struct Plan: Sendable, Equatable, Codable {
        public let left: Int
        /// The most that are kept.
        public let cap: Int
        public let monthly: Int
        public let nextAt: Date?

        public init(left: Int, cap: Int, monthly: Int, nextAt: Date? = nil) {
            self.left = left
            self.cap = cap
            self.monthly = monthly
            self.nextAt = nextAt
        }

        private enum CodingKeys: String, CodingKey {
            case left, cap, monthly
            case nextAt = "next_at"
        }
    }

    public struct Closing: Sendable, Equatable, Codable {
        public let reason: String
        /// Nil until it has been looked at.
        public let until: Date?

        public init(reason: String, until: Date?) {
            self.reason = reason
            self.until = until
        }

        public func isInForce(at now: Date = Date()) -> Bool { until.map { $0 > now } ?? true }
    }

    public let open: Bool
    /// The pictures that are nobody's plan: bought ones, the ones to start with, the ones a single payment brings.
    public internal(set) var balance: Int
    /// How many of those were bought in packs, which are spent last.
    public internal(set) var bought: Int
    public internal(set) var plan: Plan?
    /// How many ordinary pictures somebody new gets once, which is none since the free one is in Max (D94).
    public let free: Int
    /// What came of those: `given`, `none`, or `open` while Apple has not vouched for the device.
    public let welcome: String
    /// Whether the one free picture in Max is still to be had. It stands beside everything else and takes none of it.
    public internal(set) var maxFree: Bool
    public internal(set) var consent: Int
    public let consentAsked: Int
    public let closed: Closing?
    /// Until when the day's money is spent, for somebody who has what this person has.
    public let fullUntil: Date?
    /// Whether packs are still sold to this person.
    public let packs: Bool

    public init(
        open: Bool = true, balance: Int = 0, bought: Int = 0, plan: Plan? = nil, free: Int = 0,
        welcome: String = "given", maxFree: Bool = false, consent: Int = 0, consentAsked: Int = CloudConsent.version,
        closed: Closing? = nil, fullUntil: Date? = nil, packs: Bool = true
    ) {
        self.open = open
        self.balance = balance
        self.bought = bought
        self.plan = plan
        self.free = free
        self.welcome = welcome
        self.maxFree = maxFree
        self.consent = consent
        self.consentAsked = consentAsked
        self.closed = closed
        self.fullUntil = fullUntil
        self.packs = packs
    }

    private enum CodingKeys: String, CodingKey {
        case open, balance, bought, plan, free, welcome, consent, closed, packs
        case maxFree = "max_free"
        case consentAsked = "consent_asked"
        case fullUntil = "full_until"
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            open: try values.decode(Bool.self, forKey: .open),
            balance: try values.decode(Int.self, forKey: .balance),
            bought: try values.decodeIfPresent(Int.self, forKey: .bought) ?? 0,
            plan: try values.decodeIfPresent(Plan.self, forKey: .plan),
            free: try values.decodeIfPresent(Int.self, forKey: .free) ?? 0,
            welcome: try values.decodeIfPresent(String.self, forKey: .welcome) ?? "none",
            maxFree: try values.decodeIfPresent(Bool.self, forKey: .maxFree) ?? false,
            consent: try values.decodeIfPresent(Int.self, forKey: .consent) ?? 0,
            consentAsked: try values.decodeIfPresent(Int.self, forKey: .consentAsked) ?? 0,
            closed: try values.decodeIfPresent(Closing.self, forKey: .closed),
            fullUntil: try values.decodeIfPresent(Date.self, forKey: .fullUntil),
            packs: try values.decodeIfPresent(Bool.self, forKey: .packs) ?? true)
    }

    /// Reads the `pictures` of `GET /v1/credits/balance`. Nil where the server has none to tell of.
    static func read(_ data: Data) throws -> CloudStanding? {
        struct Balance: Decodable { let pictures: CloudStanding? }
        return try CloudWire.decoder.decode(Balance.self, from: data).pictures
    }

    /// Everything there is to paint with.
    public var left: Int { max(0, balance) + max(0, plan?.left ?? 0) }

    /// Those of the balance that were neither bought nor a plan's.
    public var given: Int { max(0, balance - bought) }

    /// How many of the ones to start with are left, for somebody who has only those. Nil for everybody else,
    /// and while it is not known whether there are any: a number of free pictures is never promised.
    public var freeLeft: Int? {
        guard welcome == "given", plan == nil, bought == 0, balance > 0, balance <= free else { return nil }
        return balance
    }

    /// Whether the free picture in Max is everything they have, as it is for somebody new.
    public var hasOnlyFreeMax: Bool { maxFree && left == 0 }

    public var hasAgreed: Bool { consent >= consentAsked }

    /// What a press takes of what is left. The first picture in Max takes nothing while the free one is to be had.
    ///
    /// - Parameter each: what one of this size counts as.
    public func takes(_ size: CloudSize, each: Int, count: Int = 1) -> Int {
        each * max(0, count - (size == .max && maxFree ? 1 : 0))
    }
}

/// What a person agrees to before the first picture leaves their network. The server keeps the answer with its
/// version, so it holds on every device of theirs and is asked again when one of the facts behind it changes.
public enum CloudConsent {
    /// The version whose words this app has (`CloudWords.Consent`).
    public static let version = 1

    /// Whether the server asks for a version this app has no words for.
    public static func isBeyond(_ standing: CloudStanding) -> Bool { standing.consentAsked > version }
}

/// Whether a picture may go to the cloud. It never asks whether somebody has Pro: what was bought or given is
/// used without it, and a cloud picture never starts or spends a day of the Pro week (D91).
public enum CloudGate {
    public enum Answer: Sendable, Equatable {
        case paint
        /// The words and pictures would leave the network for the first time.
        case ask
        /// Too few are left for what is asked.
        case short(needs: Int, left: Int)
        case refuse(CloudRefusal)
    }

    /// What leaves the network is asked last, so that saying yes to it always paints.
    ///
    /// - Parameter count: what the whole press counts as.
    public static func answer(for count: Int, standing: CloudStanding, now: Date = Date()) -> Answer {
        if !standing.open { return .refuse(CloudRefusal(.away)) }
        if let closed = standing.closed, closed.isInForce(at: now) {
            return .refuse(CloudRefusal(.closed, reason: closed.reason, until: closed.until))
        }
        if CloudConsent.isBeyond(standing) { return .refuse(CloudRefusal(.outdated)) }
        if standing.left < count { return .short(needs: count, left: standing.left) }
        if let until = standing.fullUntil, until > now { return .refuse(CloudRefusal(.full, until: until)) }
        return standing.hasAgreed ? .paint : .ask
    }
}
