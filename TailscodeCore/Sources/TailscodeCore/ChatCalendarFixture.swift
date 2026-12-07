import CodingAgentKit
import Foundation

/// A year and more of made-up chats for a calendar to be drawn from without a server: busy
/// weekdays, quiet weekends, a few chats that ran over several days, some unread in the last
/// fortnight and one waiting today. Seeded, so every picture of it is the same picture. The chats
/// are the demo world's: nothing in it is anyone's conversation.
public enum ChatCalendarFixture {
    /// The days back from today the fixture fills.
    public static let span = 420

    public static func models(now: Date = Date(), calendar: Calendar = .current) -> [SessionRowModel] {
        var dice = Dice(seed: 0x7A11_5C0D)
        let today = ChatDay(now, calendar: calendar)
        var rows: [SessionRowModel] = []
        rows.reserveCapacity(span * 4)
        for back in 0..<span {
            let day = today.adding(days: -back, calendar: calendar)
            let start = day.start(in: calendar)
            let weekday = calendar.component(.weekday, from: start)
            let weekend = weekday == 1 || weekday == 7
            if back > 0, dice.unit() < (weekend ? 0.55 : 0.1) { continue }
            let count = weekend ? 1 + Int(dice.unit() * 3) : 1 + Int(dice.unit() * dice.unit() * 12)
            let firstTitle = Int(dice.unit() * Double(titles.count))
            for index in 0..<count {
                let id = "cal-\(back)-\(index)"
                var began = start.addingTimeInterval(8 * 3600 + dice.unit() * 13 * 3600)
                let earlier = dice.unit()
                if began > now { began = now.addingTimeInterval(-earlier * 3 * 3600 - 60) }
                let runs = dice.unit() < 0.16 && back > 0
                let moved = min(
                    began.addingTimeInterval(runs ? Double(1 + Int(dice.unit() * 4)) * 86_400 : dice.unit() * 3 * 3600),
                    now)
                let title = titles[(firstTitle + index) % titles.count]
                let project = projects[Int(dice.unit() * Double(projects.count))]
                let machine = dice.unit() < 0.7 ? "studio" : "workshop"
                let entry = SessionEntry(
                    profileID: machine, profileName: machine, host: machine, backendType: .claudeCode,
                    session: AgentSession(
                        id: id, agentType: .claudeCode, title: title, directory: "/Users/demo/dev/\(project)",
                        createdAt: began, updatedAt: moved, model: "claude-opus-5",
                        reasoningEffort: dice.unit() < 0.6 ? "xhigh" : "high"))
                let freshRoll = dice.unit()
                let fresh = now.timeIntervalSince(moved) < 12 * 86_400 && freshRoll < 0.3
                let waiting = back == 0 && index == 0
                rows.append(
                    SessionRowModel(
                        entry: entry, unreachable: false, unread: fresh, saved: false, pinned: false,
                        presence: waiting ? .awaitingApproval : .unobserved,
                        observedAt: now.addingTimeInterval(-60), now: now))
            }
        }
        return rows
    }

    /// The busiest day two to three weeks back, so a picture of a past day always shows chats.
    public static func showcaseDay(now: Date = Date(), calendar: Calendar = .current) -> ChatDay {
        let today = ChatDay(now, calendar: calendar)
        let counts = Dictionary(grouping: models(now: now, calendar: calendar)) {
            ChatDay($0.entry.session.createdAt, calendar: calendar)
        }.mapValues(\.count)
        let window = (12...20).map { today.adding(days: -$0, calendar: calendar) }
        return window.max { (counts[$0] ?? 0, $1) < (counts[$1] ?? 0, $0) } ?? today
    }

    private static let projects = ["pulse-server", "pulse-ios", "acme-api", "acme-web", "acme-ml", "pulse-infra"]

    private static let titles = [
        "Cut the release branch", "Fix the flaky reconnect test", "Dark mode for settings",
        "Migrate CI to self-hosted runners", "Hunt the leak in ImagePipeline", "Redesign the composer",
        "Write the release notes", "Ship the pricing page test", "Explain the token refresh flow",
        "Refactor auth to async/await", "Add the jitter bound test", "Benchmark the new tokenizer",
        "Profile the cold start", "Port the parser to Rust", "Triage the crash reports",
        "Tighten the rate limiter", "Draft the onboarding copy", "Split the settings screen",
        "Cache the avatar fetches", "Audit the permission prompts", "Speed up the test suite",
        "Plan the database migration", "Review the accessibility labels", "Trim the bundle size",
    ]

    /// SplitMix64: small, fast and the same on every platform.
    private struct Dice {
        var state: UInt64

        init(seed: UInt64) { state = seed }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func unit() -> Double { Double(next() >> 11) / Double(UInt64(1) << 53) }
    }
}
