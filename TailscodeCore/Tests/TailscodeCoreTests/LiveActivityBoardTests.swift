import Foundation
import Testing

@testable import TailscodeCore

@Suite("One board follows every chat of a server")
struct LiveActivityBoardTests {
    private struct Row: Equatable {
        let id: String
        let detail: LiveActivityDetail
        let began: TimeInterval
        var weight = 400
    }

    private static func standing(_ row: Row) -> LiveActivityBoard.Standing {
        LiveActivityBoard.Standing(
            id: row.id, detail: row.detail, settled: row.detail.relevance <= 20,
            startedAt: Date(timeIntervalSince1970: row.began))
    }

    @Test("What waits on the person leads, then what moves, then what went wrong, then what finished")
    func bands() {
        let rows = [
            Row(id: "done", detail: .finished, began: 1),
            Row(id: "broke", detail: .failed, began: 2),
            Row(id: "busy", detail: .tool, began: 3),
            Row(id: "asks", detail: .approval, began: 4),
        ]
        let ranked = LiveActivityBoard.ranked(rows, by: Self.standing).map(\.id)
        #expect(ranked == ["asks", "busy", "broke", "done"])
    }

    @Test("News never moves a row out of its slot: within a band the turn that began first stays first")
    func slotsHold() {
        let first = Row(id: "first", detail: .thinking, began: 10)
        let second = Row(id: "second", detail: .writing, began: 20)
        #expect(LiveActivityBoard.ranked([second, first], by: Self.standing).map(\.id) == ["first", "second"])
        let busier = Row(id: "second", detail: .tool, began: 20)
        #expect(LiveActivityBoard.ranked([busier, first], by: Self.standing).map(\.id) == ["first", "second"])
    }

    @Test("The board carries six rows at most and fewer while they weigh too much, never none")
    func fitted() {
        let rows = (0..<9).map { Row(id: "r\($0)", detail: .thinking, began: Double($0)) }
        let six = LiveActivityBoard.fitted(rows) { $0.reduce(0) { $0 + $1.weight } }
        #expect(six.shown.count == LiveActivityBoard.rowLimit)
        #expect(six.hidden == 3)
        let heavy = rows.map { Row(id: $0.id, detail: $0.detail, began: $0.began, weight: 1_000) }
        let three = LiveActivityBoard.fitted(heavy) { $0.reduce(0) { $0 + $1.weight } }
        #expect(three.shown.count == 3)
        #expect(three.hidden == 6)
        let huge = [Row(id: "only", detail: .thinking, began: 0, weight: 10_000)]
        #expect(LiveActivityBoard.fitted(huge) { $0.reduce(0) { $0 + $1.weight } }.shown.count == 1)
    }

    @Test("A row beside others keeps its pulse and clock; a board of one keeps the whole brief")
    func briefs() {
        let brief = LiveActivityBrief(
            said: "Done.", files: 2, beat: "0123", moved: Date(timeIntervalSince1970: 5),
            model: "claude-opus-4-5", ultra: true, fill: 0.4, ask: "rm -rf build")
        #expect(LiveActivityBoard.rowBrief(brief, alone: true) == brief)
        let cut = LiveActivityBoard.rowBrief(brief, alone: false)
        #expect(cut == LiveActivityBrief(beat: "0123", moved: Date(timeIntervalSince1970: 5), ultra: true, fill: 0.4))
        #expect(LiveActivityBoard.rowBrief(LiveActivityBrief(said: "Done."), alone: false) == nil)
    }

    @Test("The board is the fourth size, the one a person who never chose gets, and draws a chat as the large card")
    func defaultSize() {
        let suite = "board-size-\(UUID().uuidString)"
        let previous = LiveActivitySettings.suiteName
        LiveActivitySettings.suiteName = suite
        defer {
            UserDefaults().removePersistentDomain(forName: suite)
            LiveActivitySettings.suiteName = previous
        }
        #expect(LiveActivitySize.allCases.last == .board)
        #expect(LiveActivitySettings.size == .board)
        #expect(LiveActivitySize.board.cardSize == .large)
        #expect(LiveActivitySize.standard.cardSize == .standard)
        LiveActivitySettings.set(.standard)
        #expect(LiveActivitySettings.size == .standard)
    }
}

@Suite("The board's header counts its bands as the Agents board does")
struct LiveActivityBoardBandTests {
    @Test("Each row stands in one band, and the header counts them leading band first")
    func bands() {
        let bands = [
            LiveActivityBoard.Band(detail: .finished, settled: true),
            LiveActivityBoard.Band(detail: .tool, settled: false),
            LiveActivityBoard.Band(detail: .question, settled: true),
            LiveActivityBoard.Band(detail: .writing, settled: false),
            LiveActivityBoard.Band(detail: .failed, settled: true),
            LiveActivityBoard.Band(detail: nil, settled: false),
        ]
        let counts = LiveActivityBoard.counts(bands)
        #expect(counts.map(\.band) == [.needsYou, .working, .failed, .done])
        #expect(counts.map(\.count) == [1, 3, 1, 1])
        #expect(LiveActivityBoard.counts([.done]).map(\.band) == [.done])
    }
}
