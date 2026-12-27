import CodingAgentKit
import Foundation

extension JournalDemo {
    /// The seven days of somebody who runs many agents at once: more projects, chats and questions
    /// than a page can hold, and titles and changes as long as real ones get. What a page is laid
    /// out and measured against, because the tidy one hides every fault of a full one.
    static func busyEvidence(_ span: JournalSpan, now: Date) -> JournalEvidence {
        let start = span.interval().start
        let lived = min(now.timeIntervalSince(start), Double(span.dayCount) * 86_400)
        var evidence = JournalEvidence()
        for index in 0..<180 {
            let own = JournalLake.seed("busy-\(index)")
            let chance = { (part: UInt64) in JournalLake.chance(own &+ part) }
            let place = min(Int(pow(chance(1), 2.1) * Double(folders.count)), folders.count - 1)
            let begun = start.addingTimeInterval(max(lived - 9_000, 0) * chance(2))
            let changes = index % 3 == 2 ? 0 : 1 + Int(pow(chance(3), 3) * 26)
            let title = titles[index % titles.count] + (index >= titles.count ? " \(index)" : "")
            let ended = begun.addingTimeInterval(9_000 * chance(4))
            for change in 0..<changes {
                let subject = subjects[Int(chance(20 &+ UInt64(change)) * Double(subjects.count)) % subjects.count]
                evidence.commits.append(
                    ShippedSearch.Entry(
                        profileID: "demo", profileName: "studio",
                        commit: WorkCommit(
                            hash: "busy-\(index)-\(change)", short: "\(change)", subject: subject,
                            at: begun.addingTimeInterval(ended.timeIntervalSince(begun) * Double(change + 1) / Double(changes)),
                            root: "/home/you/" + folders[place], sessionID: "busy-\(index)", title: title, files: 3,
                            paths: (0..<3).map { "Sources/\(index % 40)/\((change * 2 + $0) % 31).swift" },
                            pushed: chance(5) > 0.12)))
            }
            var chat = AgentSession(id: "busy-\(index)", agentType: .claudeCode, title: title, createdAt: begun, updatedAt: ended)
            chat.model = "claude-opus-5-6"
            if index % 16 == 5 { chat.asks = AskedQuestion(id: "ask", text: questions[index / 16 % questions.count]) }
            evidence.chats.append(.init(profileID: "demo", machine: "studio", session: chat))
        }
        return evidence
    }

    private static let folders = [
        "harbor", "atlas", "site", "ferry-timetable", "lighthouse", "tide-tables", "harbor-week-layout", "charts-render-experiments",
        "dotfiles", "berth-booking", "signal-flags", "notes", "weather-buoys", "customs-forms", "knots", "radio", "winter-storage",
    ]
    private static let titles = [
        "Tide charts for the week ahead", "Sign-in loops on older iPads and what the server says about it", "fix", "Map opens slowly on a train",
        "New icons for the ferry lines", "Release notes for 3.2", "Look into why the night timetable is an hour off after the clocks change",
        "Which radio fits a small boat", "the harbor page lays out badly on a small phone…", "Plan for the winter berths",
        "Buoy readings arrive twice", "Move the customs forms to the new template", "Untitled", "Chart rendering on the old tablet",
        "Speed up the search for a berth", "Translate the ferry pages",
    ]
    private static let subjects = [
        "Draw the week's tides as one curve",
        "Keep the session when the page reloads, because an older iPad throws it away with the first page it leaves and then asks for the password at every step",
        "fix(map): show the last map while the new one loads", "Give every ferry line a colour", "Bump version",
        "Read the night timetable in the harbor's own zone: it was read in the server's, an hour off for half of the year",
        "Say what changed for people who sail at night", "Count a buoy's reading once", "Fetch only the tiles in view",
        "Lay the berth list out for a phone held sideways, where the price stood on top of the name", "Update tests",
    ]
    private static let questions = [
        "Blue or green for the night ferry?",
        "The old template still has forty forms in it. Should I move all of them now, or only the ones used this year and leave the rest where they are?",
        "Ship it?", "Which of the two radios should the page name first?",
    ]
}
