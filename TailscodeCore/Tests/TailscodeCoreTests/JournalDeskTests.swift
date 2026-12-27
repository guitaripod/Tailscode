import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("The Journal is written once, a sentence at a time, and is whole without a writer")
struct JournalDeskTests {
    private typealias Fixtures = JournalFixtures
    private let day = JournalSpan.day(JournalFixtures.today)

    @Test("the page is there before the first word, the words come in the order they are read, and it ends written")
    func written() async {
        let writer = ScriptedWriter { ScriptedWriter.plain($0) }
        let desk = JournalDesk.test(Fixtures.busy)
        desk.use(writer)
        let told = await desk.told()
        guard let last = told.last else { return #expect(Bool(false)) }
        #expect(last.phase == .written && last.pen == nil)
        #expect(last.telling?.headline == "Harbors now show the tides")
        #expect(last.telling?.lede == "The map opened at once and the sign-in held.")
        #expect(last.telling?.names == ["Tide charts", "Sign-in loops"])
        #expect(last.telling?.lines["arch/s1"]?.text == "Added the tides.")
        #expect(last.telling?.lines["arch/s1"]?.kind == .feature)
        #expect(last.telling?.lines["arch/s2"] == nil, "one change needs no sentence")
        #expect(last.page?.figures?.turns == 9)
        #expect(writer.asks.map(\.part) == [.piece("arch/s1"), .headline, .piece("arch/s3"), .piece("arch/s4"), .lede, .names])
        #expect(writer.asks.first { $0.part == .piece("arch/s4") }?.evidence.contains("The orange one floats.") == true)
        #expect(desk.requests == 6)
    }

    @Test("a page written once is not written again, and writing it again is asked for")
    func kept() async {
        let writer = ScriptedWriter { ScriptedWriter.plain($0) }
        let desk = JournalDesk.test(Fixtures.busy)
        desk.use(writer)
        _ = await desk.told()
        let again = await desk.told()
        #expect(desk.requests == 6 && again.last?.phase == .written)
        #expect(again.last?.telling?.headline == "Harbors now show the tides")
        #expect(again.first { $0.page != nil }?.telling?.headline != nil, "what was kept is there with the page")
        _ = await desk.told(anew: true)
        #expect(desk.requests == 12)
    }

    @Test("a chat that went on is written about again, and the others are left as they were")
    func movedOn() async {
        let shelf = JournalShelf.scratch()
        let first = JournalDesk.test(Fixtures.busy, shelf: shelf)
        first.use(ScriptedWriter { ScriptedWriter.plain($0) })
        _ = await first.told()
        var more = Fixtures.busy
        more.commits += (3..<6).map {
            Fixtures.entry("c\($0)", "Tiles \($0)", at: Fixtures.at(12 + Double($0) / 10), chat: "s3", title: "Map on a train", project: "atlas")
        }
        let writer = ScriptedWriter { ScriptedWriter.plain($0) }
        let second = JournalDesk.test(more, shelf: shelf)
        second.use(writer)
        let last = await second.told().last
        #expect(writer.asks.map(\.part) == [.piece("arch/s3"), .headline, .lede, .names])
        #expect(last?.telling?.lead == "arch/s3")
    }

    @Test("nobody to write: everything counted is there, with the reason")
    func silences() async {
        for silence in [JournalSilence.off, .hot, .lowPower, .fetching, .behind] {
            let desk = JournalDesk.test(Fixtures.busy)
            desk.use(ScriptedWriter(silence: silence) { _ in [] })
            let last = await desk.told().last
            #expect(last?.phase == .plain(silence) && last?.page?.changes == 6 && desk.requests == 0)
        }
        let without = JournalDesk.test(Fixtures.busy)
        #expect(await without.told().last?.phase == .plain(.missing))
        without.isMuted = true
        without.use(ScriptedWriter { ScriptedWriter.plain($0) })
        #expect(await without.told().last?.phase == .plain(.muted) && without.requests == 0)
    }

    @Test("a refusal costs one sentence and the page goes on")
    func refusal() async {
        let desk = JournalDesk.test(Fixtures.busy)
        desk.use(
            ScriptedWriter { ask in
                if ask.part == .piece("arch/s3") { throw JournalFailure.refused }
                return ScriptedWriter.plain(ask)
            })
        let last = await desk.told().last
        #expect(last?.phase == .written && last?.telling?.lines["arch/s3"] == nil && last?.telling?.lede != nil)
    }

    @Test("a model that grows warm halfway keeps what it wrote, and the next look goes on from there")
    func halfway() async {
        let shelf = JournalShelf.scratch()
        let desk = JournalDesk.test(Fixtures.busy, shelf: shelf)
        nonisolated(unsafe) weak var writer: ScriptedWriter?
        let hand = ScriptedWriter { ask in
            if ask.part == .headline { writer?.silence = .hot }
            return ScriptedWriter.plain(ask)
        }
        writer = hand
        desk.use(hand)
        let last = await desk.told().last
        #expect(last?.phase == .plain(.hot) && last?.telling?.headline != nil && last?.telling?.lede == nil)
        hand.silence = nil
        let next = await desk.told().last
        #expect(next?.phase == .written && next?.telling?.lede != nil)
        #expect(hand.asks.count { $0.part == .piece("arch/s1") } == 1)
    }

    @Test("told to leave the system alone, or failing twice, it stops and says so")
    func stopping() async {
        let held = JournalDesk.test(Fixtures.busy)
        held.use(ScriptedWriter { _ in throw JournalFailure.heldBack })
        #expect(await held.told().last?.phase == .plain(.heldBack) && held.requests == 1)
        let broken = JournalDesk.test(Fixtures.busy)
        broken.use(ScriptedWriter { _ in throw JournalFailure.broken("no") })
        let last = await broken.told().last
        #expect(last?.phase == .plain(.failed) && broken.requests == JournalDesk.mostFailures)
        #expect(last?.telling?.isEmpty == true)
    }

    @Test("a number the model made up is on no page, not even for the moment it is written")
    func madeUp() async {
        let desk = JournalDesk.test(Fixtures.busy)
        desk.use(
            ScriptedWriter { ask in
                if case .piece = ask.part { return [.text("Fixed"), .text("Fixed 40"), .text("Fixed 40 things")] }
                return ScriptedWriter.plain(ask)
            })
        let told = await desk.told()
        #expect(told.allSatisfy { $0.telling?.lines.values.allSatisfy { !$0.text.contains("40") } ?? true })
        #expect(told.last?.telling?.lines.isEmpty == true)
    }

    @Test("a quiet day, silent servers and none at all are each said, and ask nobody")
    func empty() async {
        let writer = ScriptedWriter { ScriptedWriter.plain($0) }
        let quiet = JournalDesk.test(JournalEvidence())
        quiet.use(writer)
        #expect(await quiet.told().last?.phase == .quiet)
        let silent = JournalDesk.test(JournalEvidence(answered: false))
        silent.use(writer)
        #expect(await silent.told().last?.phase == .unreachable)
        let none = JournalDesk(shelf: .scratch())
        none.use(writer)
        #expect(await none.told().last?.phase == .noServers)
        #expect(writer.asks.isEmpty)
    }

    @Test("a page let go of stops being written")
    func letGo() async throws {
        let desk = JournalDesk.test(Fixtures.busy)
        let writer = HeldWriter()
        desk.use(writer)
        for await next in desk.read(day, sources: []) where next.pen != nil { break }
        for await _ in writer.letGo { break }
        try await Task.sleep(for: .milliseconds(100))
        #expect(desk.requests == 1)
    }

    @Test("a day's headline stands beside it in its week")
    func headed() async {
        let shelf = JournalShelf.scratch()
        let desk = JournalDesk.test(Fixtures.busy, shelf: shelf)
        desk.use(ScriptedWriter { ScriptedWriter.plain($0) })
        _ = await desk.told()
        let week = await desk.told(.week(of: Fixtures.today, now: Fixtures.now, calendar: Fixtures.calendar)).last?.page
        #expect(week?.days.first { $0.day == Fixtures.today }?.headline == "Harbors now show the tides")
        #expect(week?.days.count { $0.headline != nil } == 1)
    }

    @Test("a chat told on one page is not told again on another, and is once it has gone on")
    func lent() async {
        let shelf = JournalShelf.scratch()
        let writer = ScriptedWriter { ScriptedWriter.plain($0) }
        let first = JournalDesk.test(Fixtures.busy, shelf: shelf)
        first.use(writer)
        let week = JournalSpan.week(of: Fixtures.today, now: Fixtures.now, calendar: Fixtures.calendar)
        _ = await first.told(week)
        func told(_ asks: [JournalAsk]) -> Set<String> {
            Set(asks.compactMap { if case .piece(let id) = $0.part { id } else { nil } })
        }
        #expect(told(writer.asks) == ["arch/s1", "arch/s3", "arch/s4"])
        var evidence = Fixtures.busy
        evidence.commits.append(Fixtures.entry("c3", "Keep a tile", at: Fixtures.at(13), chat: "s3", title: "Map on a train", project: "atlas"))
        let before = writer.asks.count
        let next = JournalDesk.test(evidence, shelf: shelf, clock: { Fixtures.now.addingTimeInterval(86_400) })
        next.use(writer)
        let last = await next.told(week.renewed(now: Fixtures.now.addingTimeInterval(86_400), calendar: Fixtures.calendar)).last
        #expect(told(Array(writer.asks.dropFirst(before))) == ["arch/s3"])
        #expect(last?.telling?.lines["arch/s1"]?.text == "Added the tides." && last?.phase == .written)
        let again = writer.asks.count
        _ = await next.told(week, anew: true)
        #expect(told(Array(writer.asks.dropFirst(again))).contains("arch/s1"), "asked to write it again, it does")
    }

    @Test("the shelf keeps a page in its language, and forgets it after a season")
    func shelf() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("journal-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = JournalShelf(folder: folder)
        let telling = JournalTelling(headline: "One", writer: "A", place: "B", language: "English", writtenAt: Fixtures.now)
        shelf.keep(telling, for: day)
        #expect(shelf.telling(day, language: "English") == telling)
        #expect(shelf.telling(day, language: "German") == nil)
        shelf.prune(now: Date().addingTimeInterval(JournalShelf.keep - 60))
        #expect(shelf.telling(day, language: "English") != nil)
        shelf.prune(now: Date().addingTimeInterval(JournalShelf.keep + 60))
        #expect(shelf.telling(day, language: "English") == nil)
        shelf.keep(JournalTelling(writer: "A", place: "B", language: "English", writtenAt: Fixtures.now), for: day)
        #expect(shelf.telling(day, language: "English") == nil, "nothing written is nothing kept")
    }
}
