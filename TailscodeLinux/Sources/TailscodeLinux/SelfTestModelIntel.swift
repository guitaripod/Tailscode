import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// OpenRouter's week over the fixture fleet: a few rows wear one short word and never widen
    /// the list, one model is suggested under Yours, the pane compares a model with the person's
    /// own, and the week's board leads with what their machines run and moves the list onto it.
    static func checkModelIntel() throws -> Int {
        guard gtk_init_check() != 0 else { return 0 }
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("model intel: \(label)") }
            claims += 1
        }
        func pump(_ seconds: Double) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                while g_main_context_iteration(nil, 0) != 0 {}
                usleep(4000)
            }
        }
        MatrixTheme.install()
        ModelIntelDesk.shared.plant(ModelIntelDemo.book())
        defer { ModelIntelDesk.shared.plant(nil) }
        ModelChooserWindow.present(
            sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, parent: nil,
            quotas: ModelChooserDemo.quotas(), recents: ModelChooserDemo.recents
        ) { _ in }
        defer { ModelChooserWindow.dismissOpen() }
        pump(0.4)
        let rows = ModelChooserWindow.openRows
        let pulsed = rows.filter { $0.pulse != nil }
        try expect(!pulsed.isEmpty, "the week marks some rows: none of \(rows.count) did")
        let byMachine = Dictionary(grouping: pulsed, by: \.profileID)
        try expect(
            byMachine.values.allSatisfy { $0.count <= 3 },
            "no machine's list wears more than three marks: \(byMachine.mapValues(\.count))")
        try expect(
            pulsed.allSatisfy { ($0.pulse?.word.count ?? 99) <= 5 },
            "every mark is a word of five characters at most: \(pulsed.compactMap { $0.pulse?.word })")
        try expect(
            pulsed.allSatisfy { !$0.isSelected && !$0.isPinned },
            "a mark is never worn by the model this chat runs or one pinned")
        if !ModelIntelDesk.shared.isResting() {
            let looks = rows.filter { $0.sectionID == ModelChooser.lookID }
            try expect(looks.count == 1, "one model is suggested under Yours: \(looks.map(\.title))")
            try expect(
                looks.first.map { !$0.detail.isEmpty && $0.pulse == nil } == true,
                "the suggestion says why in words and wears no second mark: \(looks.first?.detail ?? "")")
        }
        if let window = ModelChooserWindow.openWindow {
            var least: Int32 = 0
            var natural: Int32 = 0
            var ignoredA: Int32 = 0
            var ignoredB: Int32 = 0
            gtk_widget_measure(window, GTK_ORIENTATION_HORIZONTAL, -1, &least, &natural, &ignoredA, &ignoredB)
            ModelIntelDesk.shared.plant(nil)
            ModelChooserWindow.present(
                sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, parent: nil,
                quotas: ModelChooserDemo.quotas(), recents: ModelChooserDemo.recents
            ) { _ in }
            pump(0.3)
            var plainLeast: Int32 = 0
            var plainNatural: Int32 = 0
            if let plain = ModelChooserWindow.openWindow {
                gtk_widget_measure(
                    plain, GTK_ORIENTATION_HORIZONTAL, -1, &plainLeast, &plainNatural, &ignoredA, &ignoredB)
            }
            try expect(
                least <= plainLeast,
                "the marks never make the window's narrowest width wider: \(least) against \(plainLeast)")
            ModelIntelDesk.shared.plant(ModelIntelDemo.book())
            ModelChooserWindow.present(
                sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, parent: nil,
                quotas: ModelChooserDemo.quotas(), recents: ModelChooserDemo.recents
            ) { _ in }
            pump(0.3)
        }

        guard let marked = ModelChooserWindow.openRows.first(where: { $0.pulse != nil }) else { return claims }
        try expect(ModelChooserWindow.focusForCheck(marked), "the cursor reaches a marked row")
        pump(0.1)
        let card = ModelChooserWindow.openInspector?.intel
        try expect(card != nil, "the pane reads the world's facts for \(marked.title)")
        try expect(
            card.map { !$0.lines.isEmpty && $0.source.contains("OpenRouter") } == true,
            "with figures and where they come from: \(card?.spoken ?? "")")

        ModelChooserWindow.openWeekForCheck()
        pump(0.2)
        guard let board = ModelChooserWindow.openWeekBoard else {
            throw SelfTestFailure("model intel: the week's board opens from the pane")
        }
        try expect(
            !board.board.reachable.isEmpty && board.board.reachable.count <= 24,
            "the board leads with what the fleet can reach: \(board.board.reachable.map(\.title))")
        try expect(
            board.board.reachable.allSatisfy { $0.route != nil },
            "every reachable model on it knows the machine that runs it")
        for order in ModelIntelBoard.Order.allCases {
            board.show(order)
            pump(0.05)
            try expect(board.board.order == order, "the \(order.title) order answers its switch")
        }
        board.show(.rising)
        if let entry = board.board.reachable.first(where: { $0.relation != .yours }), let route = entry.route {
            try expect(ModelChooserWindow.reachForCheck(route), "a press on a reachable model moves the list onto it")
            pump(0.2)
            try expect(
                ModelChooserWindow.openMachine == route.profileID && ModelChooserWindow.openWeekBoard == nil,
                "on its machine, with the board closed: \(ModelChooserWindow.openMachine ?? "none")")
        }
        return claims
    }
}
