import CodingAgentKit
import Foundation

/// What a desktop launcher shows for the words typed into it (KRunner on Plasma): the commits
/// whose words they are, each opening the chat that made it. Answered from what the app already
/// holds, because a launcher asks again at every keystroke and a network round trip per letter
/// would be felt in the launcher, not in the app.
public enum ShippedRunner {
    public static let mostMatches = 8
    /// The fewest letters worth answering: below this, every commit says them.
    public static let fewestLetters = 3
    /// How often a launcher's questions may ask the servers for a fresher reading.
    public static let refreshEvery: TimeInterval = 60

    public struct Match: Sendable, Equatable {
        /// The chat's own link (`ShippedSpotlight.link`), handed back when the match is run.
        public let identifier: String
        public let text: String
        public let subtext: String
        /// From 1 down: the order Shipped ranked them in.
        public let relevance: Double
        /// A hash that names this commit.
        public let exact: Bool
    }

    public static func matches(
        _ query: String, in index: ShippedSearch.Index?, now: Date = Date()
    ) -> [Match] {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.count >= fewestLetters, let index, index.answers else { return [] }
        let found = ShippedSearch.match(words, in: index, limit: mostMatches)
        guard !found.closest else { return [] }
        let namesServer = Set(index.entries.map(\.profileID)).count > 1
        let hash = ShippedSearch.isHash(words.lowercased()) ? words.lowercased() : nil
        return found.rows.enumerated().compactMap { offset, row in
            guard
                let link = ShippedSpotlight.link(
                    sessionID: row.sessionID, profileID: row.profileID, hash: row.commit.hash)
            else { return nil }
            let reach = ShippedReach(row.commit).words
            return Match(
                identifier: link, text: ShippedWords.label(row.commit.subject),
                subtext: reach + " · " + ShippedWords.detail(row, namesServer: namesServer, now: now),
                relevance: max(0.3, 1 - Double(offset) * 0.08),
                exact: hash.map { row.commit.hash.hasPrefix($0) } ?? false)
        }
    }
}
