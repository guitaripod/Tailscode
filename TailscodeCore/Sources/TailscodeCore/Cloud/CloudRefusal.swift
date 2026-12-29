import Foundation

/// Why a cloud picture was not made, or cannot be asked for: what the server answered, or what this device
/// could tell before asking. Nothing is ever counted for one, which every sentence about it says where a
/// person could wonder.
public struct CloudRefusal: Error, Sendable, Equatable, Codable {
    public enum Kind: String, Sendable, Codable, CaseIterable {
        /// The words, a picture they came with, or the finished picture is against the rules.
        case words
        /// The model answered and gave no picture, which it does with harmless ones too.
        case unclear
        /// Closed for this person, for a while or until it has been looked at.
        case closed
        /// What everybody together may cost in a day is used up.
        case full
        /// As many as one person makes in an hour or a day.
        case limit
        /// Too few pictures left for this one.
        case short
        /// Nobody has agreed yet to words and pictures leaving the network.
        case consent
        /// Apple could not say that this is a real device.
        case device
        /// The Midgar ID was not accepted.
        case account
        /// The check before painting cannot be reached, and nothing is painted without it.
        case check
        /// Neither of the models answers.
        case down
        /// More words, or more pictures to start from, than it reads.
        case tooMuch
        /// The server could make nothing of the request.
        case wrong
        /// A picture it was to start from is no longer on this device.
        case source
        /// There is no room on this device for the finished one, which is kept on the server for a day.
        case room
        /// The server asks for something this version has no words for.
        case outdated
        /// Not offered here, or not now.
        case away
        /// No answer at all.
        case silent
        /// It was made and nobody came for it in a day.
        case gone
        case other

        public init(from decoder: Decoder) throws {
            self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }
    }

    public let kind: Kind
    /// The server's word for what it was against, or for why it is closed.
    public let reason: String?
    /// When it can be asked for again, where that is known.
    public let until: Date?
    /// How many pictures are left, where it was too few.
    public let left: Int?
    /// What the server said in its own words, for the log and never for the screen.
    public let detail: String?

    public init(
        _ kind: Kind, reason: String? = nil, until: Date? = nil, left: Int? = nil, detail: String? = nil
    ) {
        self.kind = kind
        self.reason = reason
        self.until = until
        self.left = left
        self.detail = detail
    }

    /// Whether the same picture could be made if it were asked for again as it is.
    public var isPassing: Bool {
        switch kind {
        case .check, .down, .silent, .device, .account, .room, .unclear, .gone, .other: return true
        case .full, .limit, .closed: return until != nil
        case .words, .short, .consent, .tooMuch, .wrong, .source, .outdated, .away: return false
        }
    }
}

/// What can be pressed about a picture the cloud did not make, or about one a computer did not.
public enum CloudAct: Sendable, Equatable {
    case changeWords
    /// Say that this was no reason to refuse it.
    case mistake
    case tryAgain
    case onMachine
    case whenOpens
    /// Ask for a closing to be looked at.
    case look
    case more
    case agree
}

extension CloudRefusal {
    /// What stands under the sentence, the one that helps most first.
    ///
    /// - Parameter hasMachine: whether a computer of the person's own could have it instead.
    public func acts(hasMachine: Bool, now: Date = Date()) -> [CloudAct] {
        let instead: [CloudAct] = hasMachine ? [.onMachine] : []
        switch kind {
        case .words: return [.changeWords, .mistake]
        case .unclear: return [.changeWords, .tryAgain]
        case .closed: return instead + [.look]
        case .full, .limit: return (until.map { $0 > now } == true ? [.whenOpens] : [.tryAgain]) + instead
        case .short: return [.more] + instead
        case .consent: return [.agree] + instead
        case .tooMuch, .wrong, .source: return [.changeWords] + instead
        case .outdated, .away: return instead
        case .device, .account, .check, .down, .silent, .room, .gone, .other: return [.tryAgain] + instead
        }
    }
}
