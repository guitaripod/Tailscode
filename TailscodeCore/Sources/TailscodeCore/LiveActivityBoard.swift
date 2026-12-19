import Foundation

/// The board: one Live Activity that follows every chat of a server as rows, for the person who
/// chose it over a card per chat (`LiveActivitySize.board`). iOS stands only five Live Activities
/// at once across every app and starts no more past that, so a card per chat crowds out every
/// other app's and then its own; the board takes one place for each server, whatever is running.
///
/// A row is the chat's own card state, so a board of one draws the large card, and the app and
/// tailscode-server write the same rows in the same order: what waits on the person, then what
/// is moving, then what went wrong, then what finished, and within each the turn that began first
/// first, so news never moves a row out of its slot. Its rows travel as `rows` of `id` and
/// `card`, with `hidden` for the ids of rows it has no room to draw, which are not gone, and
/// `news` for the row an alert is about: wire keys, added and never renamed.
public enum LiveActivityBoard {
    /// As many rows as the board draws: the Agents wall's own cap.
    public static let rowLimit = 6
    /// The most the board's state may weigh: ActivityKit takes 4 KB for a whole update, and a push
    /// spends some of that on its own keys.
    public static let byteLimit = 3_600

    /// What one row is ranked by.
    public struct Standing: Sendable, Equatable {
        public let id: String
        public let detail: LiveActivityDetail?
        public let settled: Bool
        public let startedAt: Date

        public init(id: String, detail: LiveActivityDetail?, settled: Bool, startedAt: Date) {
            self.id = id
            self.detail = detail
            self.settled = settled
            self.startedAt = startedAt
        }

        /// The detail's own weight, or a live card's or a settled one's when it names none.
        var relevance: Double { detail?.relevance ?? (settled ? 10 : 50) }
    }

    /// The rows in the board's order.
    public static func ranked<Row>(_ rows: [Row], by standing: (Row) -> Standing) -> [Row] {
        rows.map { ($0, standing($0)) }
            .sorted { a, b in
                if a.1.relevance != b.1.relevance { return a.1.relevance > b.1.relevance }
                if a.1.startedAt != b.1.startedAt { return a.1.startedAt < b.1.startedAt }
                return a.1.id < b.1.id
            }
            .map(\.0)
    }

    /// The ranked rows the board can carry: at most `rowLimit`, and fewer while `weigh` says they
    /// are heavier than `byteLimit`, never fewer than one; with how many were left off.
    public static func fitted<Row>(
        _ ranked: [Row], weigh: ([Row]) -> Int
    ) -> (shown: [Row], hidden: Int) {
        var shown = Array(ranked.prefix(rowLimit))
        while shown.count > 1, weigh(shown) > byteLimit { shown.removeLast() }
        return (shown, ranked.count - shown.count)
    }

    /// What a row keeps of its brief beside other rows: the pulse, the moment it last moved, the
    /// rainbow and how full its context is. A board of one keeps the whole brief.
    public static func rowBrief(_ brief: LiveActivityBrief?, alone: Bool) -> LiveActivityBrief? {
        guard let brief, !alone else { return brief }
        let kept = LiveActivityBrief(beat: brief.beat, moved: brief.moved, ultra: brief.ultra, fill: brief.fill)
        return kept.isEmpty ? nil : kept
    }
}

extension LiveActivityBoard {
    /// Which of the board's bands a row stands in, in the order the bands lead.
    public enum Band: Int, Sendable, CaseIterable, Comparable {
        case needsYou, working, failed, done

        public static func < (lhs: Band, rhs: Band) -> Bool { lhs.rawValue < rhs.rawValue }

        public init(detail: LiveActivityDetail?, settled: Bool) {
            switch Standing(id: "", detail: detail, settled: settled, startedAt: .distantPast).relevance {
            case 100...: self = .needsYou
            case 50..<100: self = .working
            case 20..<50: self = .failed
            default: self = .done
            }
        }

        /// The band's count as the Agents board says it.
        public func words(_ count: Int) -> String {
            switch self {
            case .needsYou: return Localized.text("%d needs you", count)
            case .working: return Localized.text("%d working", count)
            case .failed: return Localized.text("%lld failed", count)
            case .done: return Localized.text("%lld done", count)
            }
        }
    }

    /// How many rows stand in each band, leading band first, empty bands left out.
    public static func counts(_ bands: [Band]) -> [(band: Band, count: Int)] {
        Band.allCases.compactMap { band in
            let count = bands.count { $0 == band }
            return count > 0 ? (band, count) : nil
        }
    }
}
