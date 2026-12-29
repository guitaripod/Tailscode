import CodingAgentKit
import Foundation

/// What the card of the downloads says on the lock screen and in the Dynamic Island: one card for all
/// of them, the ones that matter first.
///
/// Between two updates it moves by itself, from how far a download had come at a moment and how fast
/// it was going, because the app that started it is asleep. The server that sends the file writes
/// ``Item/received``, ``Item/rate``, ``Item/phase`` and ``Item/at`` over it as they change (`POST
/// /files/downloads/card`), so those keys and the values of ``Phase`` are a contract with every
/// server in use: added to, never renamed.
public struct DownloadCard: Codable, Hashable, Sendable {
    public enum Phase: String, Codable, Sendable {
        case running, waiting, finishing, paused, done, failed

        public init(from decoder: any Decoder) throws {
            self = Phase(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .running
        }

        public var isActive: Bool { self == .running || self == .waiting || self == .finishing }
        public var isOver: Bool { self == .done || self == .failed }
    }

    public struct Item: Codable, Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var kind: String?
        public var landing: DownloadLanding
        public var received: Int
        public var total: Int?
        /// Bytes a second.
        public var rate: Double
        public var phase: Phase
        public var at: Date
        public var failure: DownloadFailure?

        public init(
            id: String, name: String, kind: MediaKind?, landing: DownloadLanding, received: Int, total: Int?,
            rate: Double, phase: Phase, at: Date, failure: DownloadFailure? = nil
        ) {
            self.id = id
            self.name = name
            self.kind = kind?.rawValue
            self.landing = landing
            self.received = received
            self.total = total
            self.rate = rate
            self.phase = phase
            self.at = at
            self.failure = failure
        }

        public init(_ reading: DownloadReading, at now: Date) {
            let record = reading.record
            self.init(
                id: record.id, name: DownloadCard.shortened(record.name), kind: record.kind, landing: record.landing,
                received: record.phase == .done ? record.total ?? reading.received : reading.received,
                total: record.total, rate: reading.rate ?? 0, phase: Self.phase(reading), at: now,
                failure: record.failure)
        }

        private static func phase(_ reading: DownloadReading) -> Phase {
            switch reading.record.phase {
            case .asking: return .waiting
            case .running: return reading.isQuiet ? .waiting : .running
            case .paused: return .paused
            case .finishing: return .finishing
            case .done: return .done
            case .failed: return .failed
            }
        }

        public var media: MediaKind? { kind.flatMap(MediaKind.init(rawValue:)) }

        /// How far it had come when this was written.
        public var fraction: Double {
            if phase == .done || phase == .finishing { return 1 }
            guard let total, total > 0 else { return 0 }
            return min(1, max(0, Double(received) / Double(total)))
        }

        /// The time from an empty bar to a full one at this speed, for a bar the system moves by
        /// itself; nil for one that stands still.
        public var span: ClosedRange<Date>? {
            guard phase == .running, let total, total > received, rate >= 1 else { return nil }
            return at.addingTimeInterval(-Double(received) / rate)...at.addingTimeInterval(Double(total - received) / rate)
        }
    }

    /// How many downloads the card names; the rest are a number.
    public static let shown = 3

    public var items: [Item]
    /// How many more are going on besides.
    public var more: Int

    public init(items: [Item], more: Int = 0) {
        self.items = items
        self.more = more
    }

    /// - Parameter readings: the downloads of this outing, in the order they were asked for.
    ///
    /// What runs comes first, the one that is over soonest at its head, then what stands still, then
    /// what is over.
    public init(_ readings: [DownloadReading], now: Date = Date()) {
        let ranked = readings.enumerated().sorted {
            let (a, b) = (Self.rank($0.element), Self.rank($1.element))
            if a != b { return a < b }
            let (x, y) = ($0.element.left ?? .infinity, $1.element.left ?? .infinity)
            return x == y ? $0.offset < $1.offset : x < y
        }.map(\.element)
        items = ranked.prefix(Self.shown).map { Item($0, at: now) }
        more = max(0, ranked.count - Self.shown)
    }

    private static func rank(_ reading: DownloadReading) -> Int {
        switch reading.record.phase {
        case .running, .finishing: return 0
        case .asking: return 1
        case .paused: return 2
        case .failed: return 3
        case .done: return 4
        }
    }

    public var lead: Item? { items.first }
    public var isOver: Bool { items.allSatisfy(\.phase.isOver) }
    public var isActive: Bool { items.contains { $0.phase.isActive } }

    /// A name that fits the card and what may be pushed to it, cut in the middle so its ending stays.
    static func shortened(_ name: String, to length: Int = 48) -> String {
        guard name.count > length else { return name }
        return name.prefix(length - 13) + "…" + name.suffix(12)
    }

    /// The line under a name on the card. A time that runs down is drawn by the card itself.
    public static func line(_ item: Item) -> String {
        switch item.phase {
        case .running:
            return DownloadWords.joined([
                item.total.map(DownloadWords.size), item.rate >= 1 ? DownloadWords.speed(item.rate) : nil,
            ])
        case .waiting:
            return DownloadWords.joined([
                Localized.text("Waiting for the network"),
                item.total.map { DownloadWords.amount(received: item.received, total: $0) },
            ])
        case .paused:
            return DownloadWords.joined([
                Localized.text("Paused"), DownloadWords.amount(received: item.received, total: item.total),
            ])
        case .finishing: return DownloadWords.finishing(item.landing)
        case .done: return DownloadWords.joined([DownloadWords.landed(item.landing), item.total.map(DownloadWords.size)])
        case .failed: return DownloadWords.failure(item.failure ?? .unreachable)
        }
    }

    /// `3 downloads`, over a card with more than one.
    public static func count(_ count: Int) -> String {
        count == 1 ? Localized.text("1 download") : Localized.text("%d downloads", count)
    }
}

extension DownloadCard {
    /// Whether this says nothing `other` does not, apart from how far things have come.
    public func isSameNews(as other: DownloadCard) -> Bool {
        more == other.more && items.map(\.id) == other.items.map(\.id)
            && zip(items, other.items).allSatisfy { $0.phase == $1.phase && $0.total == $1.total }
    }

    /// When the card should no longer be believed if nothing more is heard: some while after the last of
    /// what it reckons with should have been here.
    public func staleAt(from now: Date) -> Date? {
        guard isActive else { return nil }
        let end = items.compactMap { $0.span?.upperBound }.max() ?? now
        return max(now, end).addingTimeInterval(120)
    }

    /// What it says of itself in a log, with no names in it.
    public var gist: String {
        items.map { "\($0.id) \($0.phase.rawValue) \($0.received)/\($0.total ?? 0) at \(Int($0.rate))/s" }
            .joined(separator: ", ") + (more > 0 ? ", \(more) more" : "")
    }
}
