import AppKit
import CodingAgentKit
import TailscodeCore

extension SelfTest {
    /// OpenRouter's week over the fixture fleet: a few rows wear one short word and never squeeze
    /// the name, one model is suggested under Yours, the pane compares a model with the person's
    /// own, and the week's board leads with what their machines run and moves the list onto it.
    static func checkModelIntel() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            if !condition { throw SelfTestFailure("model intel: " + label) }
            checks += 1
        }
        ModelIntelDesk.shared.plant(ModelIntelDemo.book())
        defer { ModelIntelDesk.shared.plant(nil) }
        let host = NSWindow(
            contentRect: NSRect(x: -6_000, y: -6_000, width: 1_200, height: 820),
            styleMask: [.titled], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        defer { host.close() }
        let sheet = ModelChooserSheet.present(
            on: host, sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected,
            quotas: ModelChooserDemo.quotas()
        ) { _ in }
        defer { sheet.dismiss() }
        let rows = sheet.shownRows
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
        let cells = sheet.visibleRowViews
        try expect(
            cells.allSatisfy { view in
                view.subviews.allSatisfy { view.bounds.insetBy(dx: -1, dy: -1).contains($0.frame) }
            },
            "every row's parts stay inside the row")

        guard let marked = pulsed.first else { return checks }
        try expect(sheet.demonstrateFocus(on: marked), "the cursor reaches a marked row")
        let pane = sheet.inspectorPane
        pane.superview?.layoutSubtreeIfNeeded()
        let card = pane.shownInspector?.intel
        try expect(card != nil, "the pane reads the world's facts for \(marked.title)")
        try expect(
            card.map { !$0.lines.isEmpty && $0.source.contains("OpenRouter") } == true,
            "with figures and where they come from: \(card?.spoken ?? "")")
        try expect(
            pane.spoken.contains(where: { $0 == card?.spoken }),
            "and a reader hears them: \(pane.spoken.suffix(1))")
        if let content = sheet.contentForPicture {
            content.layoutSubtreeIfNeeded()
            try ChatChecks.picture(of: content, named: "models-intel.png")
        }

        sheet.demonstrateWeek()
        guard let board = sheet.shownWeek else {
            try expect(false, "the week's board opens from the pane")
            return checks
        }
        try expect(
            !board.board.reachable.isEmpty && board.board.reachable.count <= 24,
            "the board leads with what the fleet can reach: \(board.board.reachable.map(\.title))")
        try expect(
            board.board.reachable.allSatisfy { $0.route != nil },
            "every reachable model on it knows the machine that runs it")
        for order in ModelIntelBoard.Order.allCases {
            board.show(order)
            board.view.layoutSubtreeIfNeeded()
            try expect(
                board.view.fittingSize.width <= ModelIntelBoardController.width + 1,
                "the \(order.title) board keeps its width: \(board.view.fittingSize.width)")
        }
        board.show(.rising)
        if let content = board.view.window?.contentView {
            content.layoutSubtreeIfNeeded()
            try ChatChecks.picture(of: content, named: "models-week.png")
        }
        if let entry = board.board.reachable.first(where: { $0.relation != .yours }), let route = entry.route {
            try expect(sheet.demonstrateReach(route), "a press on a reachable model moves the list onto it")
            try expect(
                sheet.shownServer == route.profileID && sheet.shownWeek == nil,
                "on its machine, with the board closed: \(sheet.shownServer ?? "none")")
        }
        return checks
    }
}
