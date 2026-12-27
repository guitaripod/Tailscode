import CodingAgentKit
import Foundation

/// A made-up day for a demo, a picture or a check, with every state the page has. Nothing in it is
/// anybody's.
public enum JournalDemo {
    /// The states a surface is looked at in.
    public enum State: String, CaseIterable, Sendable {
        case gathering, writing, written, plain, off, hot, quiet, unreachable, empty, week
        /// Seven days of many agents at once, with more on them than a page holds.
        case busy
    }

    private struct Work {
        let id: String
        let title: String
        let project: String
        let model: String
        let line: String
        let kind: JournalKind
        let hours: [Double]
        let subjects: [String]
        var unsent = 0
        var asks: String?
    }

    private static let works: [Work] = [
        Work(
            id: "demo-tide", title: "Tide charts for the week ahead", project: "harbor", model: "claude-opus-5-6",
            line: "Added tide charts for the week ahead to every harbor page.", kind: .feature,
            hours: [8.2, 8.6, 9.1, 9.4, 9.5, 9.9, 10.2, 10.3, 10.8, 11.1, 14.1, 14.4],
            subjects: [
                "Draw the week's tides as one curve", "Mark high and low water on the curve", "Read the tide tables once a day",
                "Say when the next low water is", "Keep the chart readable at night",
            ]),
        Work(
            id: "demo-login", title: "Sign-in loops on older iPads", project: "harbor", model: "claude-sonnet-5-6",
            line: "Fixed the sign-in loop that kept older iPads out.", kind: .repair, hours: [13.2, 13.5, 13.9, 15.1],
            subjects: ["Keep the session when the page reloads", "Stop asking for the password twice"], unsent: 2),
        Work(
            id: "demo-map", title: "Map opens slowly on a train", project: "atlas", model: "gpt-5.2",
            line: "Made the map open at once from what it showed last.", kind: .speed, hours: [15.4, 15.8, 16.2, 16.3, 16.9],
            subjects: ["Show the last map while the new one loads", "Fetch only the tiles in view"]),
        Work(
            id: "demo-icons", title: "New icons for the ferry lines", project: "atlas", model: "claude-opus-5-6",
            line: "Redrew the ferry icons so each line has a colour of its own.", kind: .design,
            hours: [19.6, 20.1, 20.3, 20.9, 21.2],
            subjects: ["Give every ferry line a colour", "Draw the icons at three sizes"], asks: "Blue or green for the night ferry?"),
        Work(
            id: "demo-words", title: "Release notes for 3.2", project: "site", model: "claude-haiku-5-5",
            line: "Wrote the notes for the next version in plain words.", kind: .writing, hours: [22.1, 22.4],
            subjects: ["Write the notes for the next version", "Say what changed for people who sail at night"]),
    ]

    private static let talks = [
        (title: "Which radio fits a small boat", line: "Settled on a handheld radio that floats."),
        (title: "Plan for the winter berths", line: "The berths stay open until the ice comes, and the crane moves in March."),
    ]
    private static let days = [
        "The map opens at once on a train", "Every harbor now shows the week's tides", "Each ferry line has a colour of its own",
        "Older iPads can sign in again", "The notes for 3.2 are ready", "Low water is marked on the curve", "Tiles load only where you look",
    ]

    static let headline = "Every harbor now shows the week's tides"
    static let lede =
        "The map opens at once from what it showed last, the ferries got icons of their own, and the sign-in loop on older iPads is gone."
    static let names = ["Tide charts", "Ferry icons", "Sign-in", "Map"]

    public static func page(_ span: JournalSpan, state: State = .written, now: Date = Date()) -> JournalPage {
        let interval = span.interval()
        guard state != .quiet else {
            return JournalGather.page(span, from: JournalEvidence(), now: now)
        }
        guard state != .busy else {
            var counted = JournalGather.page(span, from: busyEvidence(span, now: now), now: now)
            for index in counted.days.indices where index % 3 != 1 { counted.days[index].headline = days[index % days.count] }
            return JournalGather.page(counted, with: tally(counted))
        }
        var entries: [ShippedSearch.Entry] = []
        var chats: [JournalEvidence.Chat] = []
        let isLived = now >= interval.end
        for day in 0..<span.dayCount {
            for (order, work) in works.enumerated() where !span.isWeek || (order + day) % 3 != 1 {
                let start = interval.start.addingTimeInterval(Double(day) * 86_400)
                let pace = isLived ? 1 : min(max(now.timeIntervalSince(start) / 3_600 / 23, 0.05), 1)
                let session = span.isWeek ? work.id + "-\(day)" : work.id
                for (index, hour) in work.hours.enumerated() {
                    entries.append(
                        ShippedSearch.Entry(
                            profileID: "demo", profileName: "studio",
                            commit: WorkCommit(
                                hash: "\(session)-\(index)", short: "\(index)", subject: work.subjects[index % work.subjects.count],
                                at: start.addingTimeInterval(hour * pace * 3_600), root: "/home/you/" + work.project,
                                sessionID: session, title: work.title, directory: "/home/you/" + work.project, files: 3,
                                paths: (0..<3).map { "Sources/\(work.id)/\((index * 2 + $0) % 9).swift" }, pushed: index >= work.unsent)))
                }
                var chat = AgentSession(
                    id: session, agentType: .claudeCode, title: work.title,
                    createdAt: start.addingTimeInterval((work.hours.first ?? 9) * pace * 3_600),
                    updatedAt: start.addingTimeInterval((work.hours.last ?? 10) * pace * 3_600))
                chat.model = work.model
                chat.asks = work.asks.map { AskedQuestion(id: "ask", text: $0) }
                chats.append(.init(profileID: "demo", machine: "studio", session: chat))
            }
        }
        let pace = isLived ? 1 : min(max(now.timeIntervalSince(interval.start) / 3_600 / 23, 0.05), 1)
        for (index, talk) in talks.enumerated() {
            var chat = AgentSession(
                id: "demo-talk-\(index)", agentType: .claudeCode, title: talk.title,
                createdAt: interval.start.addingTimeInterval(12 * pace * 3_600),
                updatedAt: interval.start.addingTimeInterval((12.5 + Double(index) * 5) * pace * 3_600))
            chat.model = "claude-opus-5-6"
            chats.append(.init(profileID: "demo", machine: "studio", session: chat))
        }
        var counted = JournalGather.page(span, from: JournalEvidence(commits: entries, chats: chats), now: now)
        for index in counted.days.indices { counted.days[index].headline = days[index % days.count] }
        return JournalGather.page(counted, with: tally(counted))
    }

    private static func tally(_ page: JournalPage) -> JournalTally {
        let turns = page.hours.map { $0.changes == 0 ? 0 : $0.changes + 2 }
        return JournalTally(hours: turns, figures: .init(turns: turns.reduce(0, +), tools: 1_204, estimateUSD: page.span.isWeek ? 214.6 : 38.2))
    }

    public static func telling(_ page: JournalPage) -> JournalTelling {
        var telling = JournalTelling(
            headline: headline, lead: page.ranked.first?.id, lede: lede, names: names, writer: "Apple Intelligence",
            place: "this iPhone", language: "English", writtenAt: Date())
        let told = JournalPlan(page).ids
        for piece in page.pieces {
            if piece.sessionID.hasPrefix("busy") {
                let work = works[(piece.changes.count + piece.title.count) % works.count]
                if told.contains(piece.id) { telling.lines[piece.id] = .init(text: work.line, kind: work.kind, weight: piece.weight) }
            } else if let work = works.first(where: { piece.sessionID.hasPrefix($0.id) }) {
                telling.lines[piece.id] = .init(text: work.line, kind: work.kind, weight: piece.weight)
            } else if let talk = talks.first(where: { $0.title == piece.title }) {
                telling.lines[piece.id] = .init(text: talk.line, kind: .research, weight: piece.weight)
            }
        }
        return telling
    }

    public static func reading(_ state: State, now: Date = Date()) -> JournalReading {
        let today = JournalSpan.today(now: now)
        let span =
            state == .busy ? today.turned(now: now) : state == .week ? today.turned(now: now).stepped(by: -1) : state == .written ? today.stepped(by: -1) : today
        var page = page(span, state: state, now: now)
        if state == .quiet { page.lastMoved = today.stepped(by: -1).first }
        switch state {
        case .gathering: return JournalReading(span: span, phase: .gathering)
        case .quiet: return JournalReading(span: span, phase: .quiet, page: page)
        case .unreachable: return JournalReading(span: span, phase: .unreachable)
        case .empty: return JournalReading(span: span, phase: .noServers)
        case .plain: return JournalReading(span: span, phase: .plain(.missing), page: page)
        case .off: return JournalReading(span: span, phase: .plain(.off), page: page)
        case .hot: return JournalReading(span: span, phase: .plain(.hot), page: page)
        case .writing:
            var telling = telling(page)
            telling.lede = nil
            telling.names = []
            let kept = page.ranked.prefix(1).map(\.id)
            telling.lines = telling.lines.filter { kept.contains($0.key) }
            return JournalReading(span: span, phase: .writing, page: page, telling: telling, pen: .lede)
        case .written, .week, .busy:
            return JournalReading(span: span, phase: .written, page: page, telling: telling(page))
        }
    }

    /// A desk that counts the made-up day and has it written by a hand that types.
    public static func desk(silence: JournalSilence? = nil, state: State = .written) -> JournalDesk {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("journal-demo-\(UUID().uuidString)")
        var reach = JournalDesk.Reach(
            evidence: { span, _ in
                try? await Task.sleep(for: .seconds(1.6))
                return evidence(page(span, state: state))
            },
            tally: { span, _ in
                try? await Task.sleep(for: .seconds(2.4))
                return tally(page(span, state: state))
            },
            words: { _, _ in (nil, "A handheld one with a floating body.") })
        reach.needsServers = false
        let desk = JournalDesk(shelf: JournalShelf(folder: folder), reach: reach)
        desk.use(JournalDemoWriter(silence: silence))
        return desk
    }

    private static func evidence(_ page: JournalPage) -> JournalEvidence {
        JournalEvidence(
            commits: page.pieces.flatMap { piece in
                piece.changes.map { change in
                    ShippedSearch.Entry(
                        profileID: piece.profileID, profileName: piece.machine,
                        commit: WorkCommit(
                            hash: change.hash, short: "", subject: change.subject, at: change.at,
                            root: "/home/you/" + change.project, sessionID: piece.sessionID, title: piece.title,
                            directory: nil, files: 3,
                            paths: (0..<3).map { "\(piece.sessionID)/\((change.hash.utf8.reduce(0) { $0 &+ Int($1) } * 2 + $0) % 9)" },
                            pushed: change.pushed))
                }
            },
            chats: page.pieces.map { piece in
                var chat = AgentSession(
                    id: piece.sessionID, agentType: .claudeCode, title: piece.title, createdAt: piece.first,
                    updatedAt: piece.last)
                chat.model = piece.model
                if case .waiting(let question) = piece.standing { chat.asks = AskedQuestion(id: "ask", text: question) }
                return .init(profileID: piece.profileID, machine: piece.machine, session: chat)
            })
    }

    static func words(for ask: JournalAsk) -> (String, JournalKind?) {
        switch ask.part {
        case .headline: (headline, nil)
        case .lede: (lede, nil)
        case .names: ("", nil)
        case .piece(let id):
            works.first { id.contains($0.id) }.map { ($0.line, $0.kind) }
                ?? (talks[id.hasSuffix("1") ? 1 : 0].line, .research)
        }
    }
}

/// Writes the made-up day a word at a time, at about the speed a phone does.
public struct JournalDemoWriter: JournalWriter {
    public let name = "Apple Intelligence"
    public let place: String
    public let silence: JournalSilence?
    public let language: String? = nil

    public init(place: String = "this iPhone", silence: JournalSilence? = nil) {
        self.place = place
        self.silence = silence
    }

    public func warm(_ rules: String) {}

    public func write(_ ask: JournalAsk) -> AsyncThrowingStream<JournalStroke, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                try? await Task.sleep(for: .milliseconds(350))
                if ask.part == .names {
                    for count in 1...JournalDemo.names.count {
                        continuation.yield(.names(Array(JournalDemo.names.prefix(count))))
                        try? await Task.sleep(for: .milliseconds(120))
                    }
                    return continuation.finish()
                }
                let (text, kind) = JournalDemo.words(for: ask)
                if let kind { continuation.yield(.kind(kind)) }
                var written = ""
                for word in text.split(separator: " ") {
                    guard !Task.isCancelled else { break }
                    written += (written.isEmpty ? "" : " ") + word
                    continuation.yield(.text(written))
                    try? await Task.sleep(for: .milliseconds(55))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
