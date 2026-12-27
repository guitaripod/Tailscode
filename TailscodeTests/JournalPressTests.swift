import Testing
import UIKit

@testable import Tailscode
@testable import TailscodeCore

/// Every row of the Journal answers a finger. A plain control never says `primaryActionTriggered`,
/// only a button does, so the days of a week and every chat were rows that did nothing.
@MainActor
struct JournalPressTests {
    private let board = JournalBoard(JournalDemo.reading(.busy), open: [], device: "this iPhone")

    private func controls<Control: UIControl>(_ kind: Control.Type, in view: UIView) -> [Control] {
        view.subviews.flatMap { part in (part as? Control).map { [$0] } ?? controls(kind, in: part) }
    }

    @Test func aDayOpensAsAPageOfItsOwn() throws {
        let block = try #require(board.blocks.first { if case .days = $0 { true } else { false } })
        guard case .days(let days) = block else { return }
        let view = JournalDaysView()
        var opened: [JournalSpan] = []
        view.onOpen = { opened.append($0) }
        view.show(block)
        controls(JournalPress.self, in: view).forEach { $0.sendActions(for: .touchUpInside) }
        #expect(opened == days.map(\.span))
    }

    @Test func aSmallProjectOpensAsAChapter() throws {
        let block = try #require(board.blocks.first { if case .projects = $0 { true } else { false } })
        guard case .projects(let projects, _, _) = block else { return }
        let view = JournalProjectsView()
        var opened: [String] = []
        view.onOpen = { opened.append($0) }
        view.show(block)
        controls(JournalPress.self, in: view).forEach { $0.sendActions(for: .touchUpInside) }
        #expect(opened == projects.map(\.id))
    }

    @Test func aChatOpens() throws {
        let block = try #require(board.blocks.first { if case .chapter = $0 { true } else { false } })
        guard case .chapter(let chapter) = block else { return }
        let view = JournalChapterView()
        var opened: [String] = []
        view.onOpen = { opened.append($0.id) }
        view.show(block)
        view.rows.forEach { $0.sendActions(for: .touchUpInside) }
        #expect(opened == chapter.rows.map(\.id))
    }
}
