import CodingAgentKit
import Foundation

@testable import TailscodeCore

/// A Wednesday in a zone without summer time, half past two in the afternoon.
enum JournalFixtures {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        calendar.locale = Locale(identifier: "en_GB")
        calendar.firstWeekday = 2
        return calendar
    }()
    static let today = ChatDay(Date(timeIntervalSince1970: 1_799_850_600), calendar: calendar)
    static let now = today.start(in: calendar).addingTimeInterval(14.5 * 3_600)

    static func at(_ hour: Double, day: Int = 0) -> Date {
        today.adding(days: day, calendar: calendar).start(in: calendar).addingTimeInterval(hour * 3_600)
    }

    static func entry(
        _ hash: String, _ subject: String, at date: Date, chat: String = "s1", title: String = "Tide charts",
        project: String = "harbor", machine: String = "arch", paths: [String] = ["a.swift"], pushed: Bool? = true,
        release: String? = nil
    ) -> ShippedSearch.Entry {
        ShippedSearch.Entry(
            profileID: machine, profileName: machine,
            commit: WorkCommit(
                hash: hash, short: hash, subject: subject, at: date, root: "/home/m/" + project, sessionID: chat,
                title: title, directory: nil, files: paths.count, paths: paths, pushed: pushed, release: release))
    }

    static func chat(
        _ id: String, _ title: String, from: Date, to: Date, machine: String = "arch", parent: String? = nil,
        asks: String? = nil, active: Bool? = nil, lastWords: String? = nil
    ) -> JournalEvidence.Chat {
        var session = AgentSession(id: id, agentType: .claudeCode, title: title, createdAt: from, updatedAt: to)
        session.parentID = parent
        session.asks = asks.map { AskedQuestion(id: "q", text: $0) }
        session.isActive = active
        session.lastWords = lastWords
        return .init(profileID: machine, machine: machine, session: session)
    }

    static func page(_ evidence: JournalEvidence, _ span: JournalSpan? = nil) -> JournalPage {
        JournalGather.page(span ?? .day(today), from: evidence, now: now, calendar: calendar)
    }

    /// Three chats in two projects and one that only talked.
    static let busy = JournalEvidence(
        commits: [
            entry("a1", "feat(ios): draw the week's tides as one curve", at: at(9), paths: ["a.swift", "b.swift"], release: "v3.1"),
            entry("a2", "Mark high and low water on the curve", at: at(9.5), paths: ["b.swift"]),
            entry("a3", "Read the tide tables once a day", at: at(11), paths: ["c.swift"], pushed: false),
            entry("b1", "Keep the session when the page reloads", at: at(13), chat: "s2", title: "Sign-in loops", paths: ["d.swift"]),
            entry("c1", "Show the last map while the new one loads", at: at(10), chat: "s3", title: "Map on a train", project: "atlas"),
            entry("c2", "Fetch only the tiles in view", at: at(10.2), chat: "s3", title: "Map on a train", project: "atlas"),
        ],
        chats: [
            chat("s1", "Tide charts", from: at(8), to: at(11)),
            chat("s2", "Sign-in loops", from: at(12), to: at(13), asks: "Which iPad?"),
            chat("s3", "Map on a train", from: at(10), to: at(10.2), active: true),
            chat("s4", "Which radio fits a small boat", from: at(12), to: at(12.4), lastWords: "One that floats."),
            chat("s5", "A helper", from: at(12), to: at(12.4), parent: "s1"),
        ])
}

/// A writer that answers from a script and remembers what it was asked.
final class ScriptedWriter: JournalWriter, @unchecked Sendable {
    let name = "Apple Intelligence"
    let place = "this iPhone"
    let language: String? = nil
    private let lock = NSLock()
    private var quiet: JournalSilence?
    private var heard: [JournalAsk] = []
    private let answer: @Sendable (JournalAsk) throws -> [JournalStroke]

    init(silence: JournalSilence? = nil, answer: @escaping @Sendable (JournalAsk) throws -> [JournalStroke]) {
        quiet = silence
        self.answer = answer
    }

    var silence: JournalSilence? {
        get { lock.withLock { quiet } }
        set { lock.withLock { quiet = newValue } }
    }
    var asks: [JournalAsk] { lock.withLock { heard } }

    func warm(_ rules: String) {}

    func write(_ ask: JournalAsk) -> AsyncThrowingStream<JournalStroke, any Error> {
        lock.withLock { heard.append(ask) }
        return AsyncThrowingStream { continuation in
            do {
                for stroke in try answer(ask) { continuation.yield(stroke) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }

    /// Says something true of every ask.
    static func plain(_ ask: JournalAsk) -> [JournalStroke] {
        switch ask.part {
        case .headline: [.text("Harbors now show"), .text("Harbors now show the tides.")]
        case .lede: [.text("The map opened at once and the sign-in held")]
        case .names: [.names(["Tide charts", "Sign-in loops"])]
        case .piece: [.kind(.feature), .text("Added"), .text("Added the tides")]
        }
    }
}

/// A writer that says one word and holds the pen until it is taken from it.
final class HeldWriter: JournalWriter {
    let name = "Apple Intelligence"
    let place = "this iPhone"
    let language: String? = nil
    let silence: JournalSilence? = nil
    /// Speaks once the pen is taken.
    let letGo: AsyncStream<Void>
    private let taken: AsyncStream<Void>.Continuation

    init() { (letGo, taken) = AsyncStream.makeStream() }

    func warm(_ rules: String) {}

    func write(_ ask: JournalAsk) -> AsyncThrowingStream<JournalStroke, any Error> {
        AsyncThrowingStream { continuation in
            continuation.onTermination = { [taken] _ in taken.yield() }
            continuation.yield(.text("Added"))
        }
    }
}

extension JournalDesk {
    /// A desk over what a test says the servers answered, with a shelf of its own.
    static func test(
        _ evidence: JournalEvidence, shelf: JournalShelf = .scratch(), clock: @escaping @Sendable () -> Date = { JournalFixtures.now }
    ) -> JournalDesk {
        var reach = Reach(
            evidence: { _, _ in evidence },
            tally: { _, _ in JournalTally(hours: nil, figures: .init(turns: 9, tools: 20, estimateUSD: 1.5)) },
            words: { _, _ in ("Which one floats?", "The orange one floats.") })
        reach.needsServers = false
        return JournalDesk(shelf: shelf, reach: reach, clock: clock, calendar: { JournalFixtures.calendar })
    }

    /// Everything a reading showed, from its first moment to its last.
    func told(_ span: JournalSpan = .day(JournalFixtures.today), anew: Bool = false) async -> [JournalReading] {
        var told: [JournalReading] = []
        for await next in read(span, sources: [], anew: anew) { told.append(next) }
        return told
    }
}

extension JournalShelf {
    static func scratch() -> JournalShelf {
        JournalShelf(folder: FileManager.default.temporaryDirectory.appendingPathComponent("journal-\(UUID().uuidString)"))
    }
}
