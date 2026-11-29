import CodingAgentKit
import Foundation

/// What the system's own search is told about the commits the fleet's chats made, so a person can
/// find the chat behind a change from wherever they are: Spotlight on an iPhone, an iPad or a
/// Mac, KRunner on a Plasma desk. The words are the commit's (its subject first, then the chat,
/// the project and when), a hash and the file names are keywords, and the item's identifier is the
/// chat's own `tailscode://session/<id>` link, so opening a result is opening that link.
///
/// Everything here stays on the device that asked: nothing is sent anywhere by being indexed.
public enum ShippedSpotlight {
    public static let domain = "com.guitaripod.tailscode.commits"
    /// The most commits one device indexes, newest first.
    public static let mostItems = 1500
    /// How often a device asks every server for its ledger on its own, when nobody searched.
    public static let refreshEvery: TimeInterval = 30 * 60

    public struct Item: Sendable, Equatable {
        /// The chat's link with the commit after it, unique per commit.
        public let identifier: String
        public let title: String
        public let detail: String
        public let keywords: [String]
        public let date: Date
        public let sessionID: String
        public let profileID: String
    }

    /// The items for what the fleet shipped, newest first. A commit's day is written as a date,
    /// never as an age: an index keeps the words it was told for days, and "10m ago" in it would be
    /// wrong by the next hour (and would change what is told every time it is asked).
    public static func items(
        _ index: ShippedSearch.Index, now: Date = Date(), clock: RangeClock = .current
    ) -> [Item] {
        let namesServer = Set(index.entries.map(\.profileID)).count > 1
        return index.entries.prefix(mostItems).compactMap { entry in
            let commit = entry.commit
            guard let link = link(sessionID: commit.sessionID, profileID: entry.profileID, hash: commit.hash)
            else { return nil }
            var detail = [commit.title, commit.project]
            if namesServer { detail.append(entry.profileName) }
            detail.append(ShippedReach(commit).words)
            detail.append(clock.day(commit.at, now: now))
            var keywords = [commit.short, commit.hash, commit.project]
            keywords.append(contentsOf: commit.paths.prefix(8).map { ($0 as NSString).lastPathComponent })
            return Item(
                identifier: link, title: ShippedWords.label(commit.subject),
                detail: detail.filter { !$0.isEmpty }.joined(separator: " · "),
                keywords: Array(NSOrderedSet(array: keywords.filter { !$0.isEmpty })) as? [String] ?? keywords,
                date: commit.at, sessionID: commit.sessionID, profileID: entry.profileID)
        }
    }

    /// `tailscode://session/<id>?profile=<profile>&commit=<hash>`: the session route every client
    /// already follows, which reads the path and passes over the rest.
    public static func link(sessionID: String, profileID: String, hash: String) -> String? {
        guard !sessionID.isEmpty else { return nil }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let encoded = sessionID.addingPercentEncoding(withAllowedCharacters: allowed) ?? sessionID
        var parts = URLComponents()
        parts.scheme = "tailscode"
        parts.host = "session"
        parts.percentEncodedPath = "/" + encoded
        parts.queryItems = [
            URLQueryItem(name: "profile", value: profileID), URLQueryItem(name: "commit", value: hash),
        ]
        return parts.string
    }

    /// The chat a result names, read back from its identifier.
    public static func session(in identifier: String) -> (sessionID: String, profileID: String?)? {
        guard let parts = URLComponents(string: identifier), parts.scheme == "tailscode",
            parts.host == "session"
        else { return nil }
        let raw = parts.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let id = raw.removingPercentEncoding ?? raw
        guard !id.isEmpty else { return nil }
        return (id, parts.queryItems?.first { $0.name == "profile" }?.value)
    }

    /// One string that changes when what would be indexed does, so an unchanged fleet is not
    /// indexed again. It is the same in every process (FNV-1a over the words), because a device
    /// keeps the last one it told across launches; Swift's `Hasher` is seeded anew in each.
    public static func digest(_ items: [Item]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix<S: Sequence>(_ bytes: S) where S.Element == UInt8 {
            for byte in bytes {
                hash ^= UInt64(byte)
                hash = hash &* 0x0000_0100_0000_01b3
            }
            hash ^= 0xff
            hash = hash &* 0x0000_0100_0000_01b3
        }
        mix(String(items.count).utf8)
        for item in items {
            mix(item.identifier.utf8)
            mix(item.title.utf8)
            mix(item.detail.utf8)
        }
        return String(hash, radix: 16)
    }
}
