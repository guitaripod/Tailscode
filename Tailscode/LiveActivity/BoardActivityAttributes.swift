import ActivityKit
import Foundation
#if !CORE_BY_PATH
    import TailscodeCore
#endif

/// The board: one Live Activity for every chat of a server, its rows each chat's own card state
/// (`LiveActivityBoard`). The app writes it while it runs and tailscode-server pushes it while the
/// phone sleeps, both in the board's order, so the widget draws the rows as they come.
struct BoardActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var rows: [Row]
        /// The rows the board holds that it has no room to draw: not gone, only not drawn.
        var hidden: [String]?
        /// The row the last alert was about, which the expanded island leads with.
        var news: String?

        struct Row: Codable, Hashable, Sendable {
            var id: String
            var card: ChatActivityAttributes.ContentState
        }

        init(rows: [Row], hidden: [String]? = nil, news: String? = nil) {
            self.rows = rows
            self.hidden = hidden
            self.news = news
        }

        func card(_ id: String) -> ChatActivityAttributes.ContentState? {
            rows.first { $0.id == id }?.card
        }

        /// The rows in the board's order, cut to what it carries.
        static func fitted(_ rows: [Row], news: String?) -> ContentState {
            let ranked = LiveActivityBoard.ranked(rows) { row in
                LiveActivityBoard.Standing(
                    id: row.id, detail: row.card.detail.flatMap(LiveActivityDetail.init(rawValue:)),
                    settled: row.card.isSettled, startedAt: row.card.startedAt)
            }
            let alone = ranked.count == 1
            let trimmed = ranked.map { row in
                var row = row
                row.card.brief = LiveActivityBoard.rowBrief(row.card.brief, alone: alone)
                return row
            }
            let encoder = JSONEncoder()
            let fit = LiveActivityBoard.fitted(trimmed) { shown in
                let left = trimmed.dropFirst(shown.count).map(\.id)
                return (try? encoder.encode(ContentState(rows: shown, hidden: left, news: news)).count) ?? 0
            }
            let left = trimmed.dropFirst(fit.shown.count).map(\.id)
            let kept = news.flatMap { id in fit.shown.contains { $0.id == id } ? id : nil }
            return ContentState(rows: fit.shown, hidden: left.isEmpty ? nil : left, news: kept)
        }
    }

    /// The profile the board's server is, so a board a server started while the app slept hands
    /// its rows' token back to that server.
    let profileID: String
    let serverName: String
}
