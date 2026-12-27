import CodingAgentKit
import Foundation

/// What the demo's chats changed, over the days before the demo was opened: the Journal is a page of
/// it, and the search for what was shipped finds it. Every commit belongs to a chat the demo lists.
extension DemoWorld {
    private struct Labour {
        let chat: String
        let title: String
        let root: String
        /// How many days before today, 0 for today.
        let days: Int
        let hours: [Double]
        let subjects: [String]
        var unsent = 0
        var release: String?
    }

    static let claudeWork = WorkLedger(
        commits: commits(of: [
            Labour(
                chat: "demo-c1", title: "Fix the flaky WebSocket reconnect test", root: "/Users/demo/dev/pulse-server", days: 0,
                hours: [9.4, 10.1, 10.6, 11.0, 14.2, 15.7],
                subjects: [
                    "Inject the jitter so the reconnect test can wait for a known moment", "Bound the backoff at thirty seconds",
                    "Close the old socket before the new one opens", "Say which attempt a reconnect was in the log",
                ], unsent: 2),
            Labour(
                chat: "demo-c3", title: "Dark mode for the settings screen", root: "/Users/demo/dev/pulse-ios", days: 0,
                hours: [16.3, 16.9, 17.4, 18.0, 18.2, 19.1, 19.6, 20.4],
                subjects: [
                    "Read every settings row from the palette", "Drop the two greys written into the settings screen",
                    "Follow the system between light and dark while settings are open", "Check the contrast of small print in both",
                ]),
            Labour(
                chat: "demo-c2", title: "Migrate CI to self-hosted runners", root: "/Users/demo/dev/pulse-infra", days: 0,
                hours: [12.2, 12.9, 13.3],
                subjects: ["Run all four jobs on our own runners", "Put the runner's image in the cache key"]),
            Labour(
                chat: "demo-c3", title: "Dark mode for the settings screen", root: "/Users/demo/dev/pulse-ios", days: 1,
                hours: [9.1, 9.6, 10.2, 10.4, 11.3],
                subjects: ["Name every colour the settings screen uses", "Give the palette a dark side"]),
            Labour(
                chat: "demo-c2", title: "Migrate CI to self-hosted runners", root: "/Users/demo/dev/pulse-infra", days: 1,
                hours: [13.5, 14.1, 14.4, 15.2, 15.9, 16.4, 17.0],
                subjects: ["Register the runner pool with its labels", "Keep the build cache between jobs", "Fall back to the hosted runners when the pool is asleep"]),
            Labour(
                chat: "demo-c5", title: "Redesign the composer", root: "/Users/demo/dev/pulse-ios", days: 2,
                hours: [10.0, 10.8, 11.6, 14.0, 14.7, 15.3, 16.1, 21.0, 21.4],
                subjects: ["Dock the composer at the foot of the chat", "Keep the send button under the thumb", "Grow the box with what is written in it"]),
            Labour(
                chat: "demo-c1", title: "Fix the flaky WebSocket reconnect test", root: "/Users/demo/dev/pulse-server", days: 4,
                hours: [9.8, 11.2, 13.1, 13.8], subjects: ["Count reconnects by their reason", "Give up after the server says goodbye"]),
            Labour(
                chat: "demo-c5", title: "Redesign the composer", root: "/Users/demo/dev/pulse-ios", days: 5,
                hours: [15.0, 15.5, 16.6, 17.2, 18.8, 19.3], subjects: ["Try the composer in three places", "Measure how far a thumb has to go"]),
        ]))

    static let openCodeWork = WorkLedger(
        commits: commits(of: [
            Labour(
                chat: "demo-o1", title: "Refactor the auth module to async/await", root: "/home/demo/dev/acme-api", days: 0,
                hours: [8.6, 9.0, 9.9, 11.5, 13.0, 14.8, 15.1],
                subjects: [
                    "Await the token instead of passing a callback", "Refresh a token once for everybody who waits for it",
                    "Cancel the refresh when the last caller leaves",
                ]),
            Labour(
                chat: "demo-o2", title: "Ship the pricing page A/B test", root: "/home/demo/dev/acme-web", days: 0,
                hours: [12.0, 12.4], subjects: ["Show each visitor one of the two pricing pages", "Count which page people buy from"]),
            Labour(
                chat: "demo-o3", title: "Hunt the memory leak in ImagePipeline", root: "/home/demo/dev/acme-ios", days: 1,
                hours: [19.0, 20.2, 20.9, 21.5, 22.3], subjects: ["Let go of a picture once its row has left", "Hold thumbnails by their bytes, not their number"]),
            Labour(
                chat: "demo-o4", title: "Write the v2.3 release notes", root: "/home/demo/dev/acme-api", days: 3,
                hours: [14.0, 14.3], subjects: ["Write the notes for 2.3", "Lead the notes with what a person sees"], release: "2.3.0"),
            Labour(
                chat: "demo-o1", title: "Refactor the auth module to async/await", root: "/home/demo/dev/acme-api", days: 3,
                hours: [9.2, 10.5, 11.0, 11.7, 13.4], subjects: ["Move sign-in to its own module", "Test sign-in without a network"], release: "2.3.0"),
        ]))

    /// The commits of some days' work, newest first. Today's are packed into the part of today that is over, so a
    /// demo opened at breakfast has a morning in it and nothing that is still to come.
    private static func commits(of labours: [Labour], calendar: Calendar = .journal) -> [WorkCommit] {
        let today = ChatDay(now, calendar: calendar)
        let lived = min(max(now.timeIntervalSince(today.start(in: calendar)) / 3_600 / 22.5, 0.02), 1)
        return labours.flatMap { labour in
            let start = today.adding(days: -labour.days, calendar: calendar).start(in: calendar)
            return labour.hours.enumerated().map { index, hour in
                let name = "\(labour.chat)\(labour.days)\(index)"
                let hash = String(format: "%016llx", JournalLake.seed(name))
                return WorkCommit(
                    hash: hash, short: String(hash.prefix(8)), subject: labour.subjects[index % labour.subjects.count],
                    at: start.addingTimeInterval(hour * 3_600 * (labour.days == 0 ? lived : 1)), root: labour.root, sessionID: labour.chat,
                    title: labour.title, directory: labour.root, files: 1 + index % 4,
                    paths: (0...(index % 4)).map { "Sources/\(labour.chat)/\((index + $0) % 7).swift" },
                    pushed: index < labour.hours.count - labour.unsent, release: labour.release)
            }
        }
        .sorted { $0.at > $1.at }
    }
}
