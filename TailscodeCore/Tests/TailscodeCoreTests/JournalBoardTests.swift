import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("The Journal's page, laid out the same for every client")
struct JournalBoardTests {
    private typealias Fixtures = JournalFixtures
    private let day = JournalSpan.day(JournalFixtures.today)

    private func board(
        _ phase: JournalReading.Phase, _ evidence: JournalEvidence? = JournalFixtures.busy, telling: JournalTelling? = nil,
        pen: JournalAsk.Part? = nil, open: Set<String> = []
    ) -> JournalBoard {
        let page = evidence.map { Fixtures.page($0) }
        return JournalBoard(
            JournalReading(span: day, phase: phase, page: page, telling: telling, pen: pen), open: open, device: "this iPhone",
            now: Fixtures.now, calendar: Fixtures.calendar)
    }

    private func telling(headline: String? = nil, lede: String? = nil, lines: [String: String] = [:]) -> JournalTelling {
        JournalTelling(
            headline: headline, lede: lede, lines: lines.mapValues { .init(text: $0, kind: .repair) }, writer: "Apple Intelligence",
            place: "this iPhone", language: "English", writtenAt: Fixtures.now)
    }

    private func rows(_ board: JournalBoard) -> [String: JournalBoard.Row] {
        var rows: [String: JournalBoard.Row] = [:]
        for block in board.blocks {
            switch block {
            case .chapter(let chapter): for row in chapter.rows { rows[row.sessionID] = row }
            case .talks(let talks, _, _): for row in talks { rows[row.sessionID] = row }
            default: break
            }
        }
        return rows
    }

    @Test("before anything is counted the page keeps room for all of it")
    func gathering() {
        let board = board(.gathering, nil)
        #expect(board.headline == .awaited && board.lede == .awaited && board.blocks == [.awaited])
        #expect(!board.canShare && !board.canRewrite)
    }

    @Test("while it is written: the word being written, the words that stand, and a stand-in for what is still to come")
    func writing() {
        let board = board(
            .writing, telling: telling(headline: "Harbors show", lines: ["arch/s1": "Added the tides."]), pen: .headline)
        #expect(board.headline == .writing("Harbors show") && board.lede == .awaited && board.isWriting)
        let rows = rows(board)
        #expect(rows["s1"]?.words == .settled("Added the tides.") && rows["s1"]?.kind == .repair)
        #expect(rows["s3"]?.words == .standIn("Show the last map while the new one loads"))
        #expect(rows["s2"]?.words == .settled("Keep the session when the page reloads"), "one change is its own sentence")
        #expect(!board.blocks.contains { if case .foot = $0 { true } else { false } })
    }

    @Test("written: signed, and it can be sent on or written again")
    func written() {
        let board = board(.written, telling: telling(headline: "Harbors show the tides", lede: "And more."))
        #expect(board.headline == .settled("Harbors show the tides") && board.lede == .settled("And more."))
        #expect(board.canShare && board.canRewrite)
        guard case .foot(let lines)? = board.blocks.last else { return #expect(Bool(false)) }
        #expect(lines.last?.contains("Apple Intelligence") == true)
    }

    @Test("without a writer the counts speak for the day, the reason is said, and nothing waits for words")
    func plain() {
        let board = board(.plain(.off))
        #expect(board.headline == .settled("6 changes across harbor and atlas"))
        #expect(board.lede == nil && !board.canRewrite && board.canShare)
        guard case .notice(let notice)? = board.blocks.first else { return #expect(Bool(false)) }
        #expect(notice.act == .openSettings && notice.text.contains("this iPhone") && !notice.isWait)
        for silence in [JournalSilence.hot, .lowPower, .fetching] {
            guard case .notice(let notice)? = self.board(.plain(silence)).blocks.first else { return #expect(Bool(false)) }
            #expect(notice.isWait && notice.act == nil && !notice.text.isEmpty)
        }
        let reasons = [JournalSilence.missing, .foreign].compactMap { silence -> String? in
            guard case .notice(let notice)? = self.board(.plain(silence)).blocks.first, !notice.isWait else { return nil }
            return notice.text
        }
        #expect(reasons.count == 2 && !reasons[0].contains("language") && reasons[1].contains("language"))
        for silence in [JournalSilence.behind, .muted] {
            #expect(!self.board(.plain(silence)).blocks.contains { if case .notice = $0 { true } else { false } })
        }
    }

    @Test("a chat that waits is told by its question, above everything that moved")
    func waiting() {
        let blocks = board(.written, telling: telling(headline: "x")).blocks
        guard let at = blocks.firstIndex(where: { $0.id == "waiting" }), case .waiting(let rows, let hidden, _) = blocks[at] else {
            return #expect(Bool(false))
        }
        #expect(rows.map(\.words) == [.settled("Which iPad?")] && hidden == 0 && rows[0].isAsking && rows[0].title == "Sign-in loops")
        #expect(at < blocks.firstIndex { $0.id == "chapter/harbor" } ?? 0)
        #expect(rows[0].spoken.hasPrefix(JournalWords.waiting))
    }

    @Test("a long chapter folds, and opens to every row it has")
    func folding() {
        let entries = (0..<9).map { Fixtures.entry("\($0)", "Change \($0)", at: Fixtures.at(9), chat: "c\($0)", title: "Chat \($0)") }
        let folded = board(.written, JournalEvidence(commits: entries))
        guard case .chapter(let chapter)? = folded.blocks.first(where: { $0.id == "chapter/harbor" }) else { return #expect(Bool(false)) }
        #expect(chapter.rows.count == JournalBoard.rowsShown && chapter.hidden == 5 && !chapter.isOpen && chapter.share == 1)
        guard case .chapter(let all)? = board(.written, JournalEvidence(commits: entries), open: ["harbor"]).blocks
            .first(where: { $0.id == "chapter/harbor" })
        else { return #expect(Bool(false)) }
        #expect(all.rows.count == 9 && all.hidden == 0 && all.isOpen)
    }

    @Test("a full week is read to its end: a few rows of the largest projects, a line for the others, and all of it a press away")
    func fullWeek() {
        let reading = JournalDemo.reading(.busy)
        func blocks(_ open: Set<String> = []) -> [JournalBoard.Block] { JournalBoard(reading, open: open, device: "this iPhone").blocks }
        func chapters(_ blocks: [JournalBoard.Block]) -> [JournalBoard.Chapter] {
            blocks.compactMap { if case .chapter(let chapter) = $0 { chapter } else { nil } }
        }
        let folded = blocks()
        #expect(chapters(folded).count == JournalBoard.weekChaptersShown)
        #expect(chapters(folded).allSatisfy { $0.rows.count <= JournalBoard.weekRowsShown + 1 })
        var days = 0, rows = 0
        for block in folded {
            switch block {
            case .days(let shown): days = shown.count
            case .waiting(let shown, let hidden, _):
                rows += shown.count
                #expect(hidden > 0 && shown.allSatisfy { $0.words.text.count <= JournalBoard.questionShown + 1 })
            case .chapter(let chapter): rows += chapter.rows.count
            case .projects(let shown, let hidden, _): rows += shown.count + (hidden > 0 ? 1 : 0)
            case .talks(let shown, _, _): rows += shown.count
            default: break
            }
        }
        #expect(days == 7 && rows <= 28)
        guard case .projects(let lines, let hidden, false)? = folded.first(where: { $0.id == "projects" }) else { return #expect(Bool(false)) }
        #expect(chapters(folded).count + lines.count + hidden == reading.page?.chapters.count)
        let opened = blocks([lines[0].id])
        #expect(chapters(opened).last?.id == lines[0].id && chapters(opened).last?.isOpen == true)
        #expect(chapters(opened).last?.rows.count == reading.page?.chapters.first { $0.id == lines[0].id }?.pieces.count)
        let all = blocks([JournalBoard.projects, JournalBoard.waiting, JournalBoard.talks])
        guard case .waiting(let asking, 0, true)? = all.first(where: { $0.id == "waiting" }) else { return #expect(Bool(false)) }
        #expect(asking.count == reading.page?.waiting.count)
    }

    @Test("a list one longer than it may be is shown whole: a line that says so would take the row's room")
    func oneMore() {
        let entries = (0..<JournalBoard.rowsShown + 1).map { Fixtures.entry("\($0)", "Change \($0)", at: Fixtures.at(9), chat: "c\($0)") }
        guard case .chapter(let chapter)? = board(.written, JournalEvidence(commits: entries)).blocks.first(where: { $0.id == "chapter/harbor" })
        else { return #expect(Bool(false)) }
        #expect(chapter.rows.count == entries.count && chapter.hidden == 0 && !chapter.isOpen)
    }

    @Test("an empty page says why, and always has somewhere to go")
    func empty() {
        let quiet = JournalSpan.day(Fixtures.today.adding(days: 3, calendar: Fixtures.calendar))
        let page = Fixtures.page(Fixtures.busy, quiet)
        let board = JournalBoard(
            JournalReading(span: quiet, phase: .quiet, page: page), device: "x", now: Fixtures.at(9, day: 4), calendar: Fixtures.calendar)
        #expect(board.headline == .settled("A quiet day"))
        guard case .notice(let notice)? = board.blocks.first else { return #expect(Bool(false)) }
        #expect(notice.act == .turn(day))
        for (phase, act) in [(JournalReading.Phase.unreachable, JournalBoard.Notice.Act.retry), (.noServers, .addServer)] {
            guard case .notice(let notice)? = self.board(phase, nil).blocks.first else { return #expect(Bool(false)) }
            #expect(notice.act == act && notice.button?.isEmpty == false)
        }
    }

    @Test("every made-up state lays out, with a block of each name once")
    func states() {
        for state in JournalDemo.State.allCases {
            let board = JournalBoard(JournalDemo.reading(state), device: "this iPhone")
            #expect(Set(board.blocks.map(\.id)).count == board.blocks.count, "\(state)")
            #expect(!board.date.isEmpty && (state == .gathering || state == .writing || !board.headline.text.isEmpty), "\(state)")
        }
    }

    @Test("the page as text: the day, its headline, and a line for each chat")
    func text() {
        let reading = JournalReading(
            span: day, phase: .written, page: Fixtures.page(Fixtures.busy),
            telling: telling(headline: "Harbors show the tides", lines: ["arch/s1": "Added the tides."]))
        let text = JournalWords.plain(reading)
        #expect(text.contains("Harbors show the tides") && text.contains("• Added the tides.") && text.contains("atlas · 2 changes"))
        #expect(JournalWords.plain(JournalReading(span: day, phase: .gathering)).isEmpty)
    }

    @Test("an hour says what it held, that nothing did, or that it is still to come")
    func hours() {
        let page = Fixtures.page(Fixtures.busy)
        #expect(JournalWords.hour(page, at: 9, calendar: Fixtures.calendar).detail == "2 changes · harbor")
        #expect(JournalWords.hour(page, at: 3, calendar: Fixtures.calendar).detail == "Nothing moved")
        #expect(JournalWords.hour(page, at: 20, calendar: Fixtures.calendar).detail == "Still to come")
        #expect(JournalWords.land(page, calendar: Fixtures.calendar).contains("2 changes"))
    }

    @Test("a machine that did not answer is named on the page")
    func caveats() {
        var evidence = Fixtures.busy
        evidence.missing = ["laptop"]
        evidence.isShort = true
        guard case .foot(let lines)? = board(.written, evidence).blocks.last else { return #expect(Bool(false)) }
        #expect(lines.count == 2 && lines[0].contains("laptop"))
    }

    @Test("the demo's own servers have a week of changes, each by a chat the demo lists")
    func demo() async throws {
        for backend in [DemoWorld.claude, DemoWorld.openCode] {
            let chats = Set(try await backend.listSessions().map(\.id))
            let work = try #require(try await backend.work(since: nil, limit: 200, sessionID: nil, hash: nil))
            #expect(work.commits.count > 10)
            #expect(work.commits.allSatisfy { chats.contains($0.sessionID) && $0.at <= Date() })
            #expect(Set(work.commits.map(\.hash)).count == work.commits.count)
        }
    }
}
