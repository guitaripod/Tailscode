import AppKit
import CodingAgentKit
import TailscodeCore

extension SelfTest {
    /// OpenRouter's week over the fixture fleet: a few rows wear one short word and never squeeze
    /// the name, one model is suggested under Yours, the pane compares a model with the person's
    /// own, and the week's board leads with what their machines run and moves the list onto it.
    static func checkModelIntel() async throws -> Int {
        try await checkModelIntelInList() + checkWeekRail()
    }

    private static func checkModelIntelInList() async throws -> Int {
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
            quotas: ModelChooserDemo.quotas(), reached: []
        ) { _ in }
        defer { sheet.dismiss() }
        try expect(sheet.risesInSheet, "on a window with room the chooser rises in the window's own sheet, as the Studio does")
        try expect(
            sheet.shownRail == nil && sheet.shownWeekButton,
            "a room too narrow for the week's column keeps the week one press away")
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
        let free = rows.filter { $0.sectionID == ModelChooser.freeID }
        try expect(
            free.count == 3 && free.allSatisfy { !$0.detail.isEmpty },
            "the list shows the best three of what costs nothing, each with its score: \(free.map(\.detail))")
        if !ModelIntelDesk.shared.isResting() {
            let looks = rows.filter { $0.sectionID == ModelChooser.lookID }
            try expect(looks.count == 1, "one model is suggested: \(looks.map(\.title))")
            let lead = rows.firstIndex { $0.sectionID == ModelChooser.lookID }
            let yours = rows.firstIndex { $0.sectionID == "·yours" }
            try expect(
                lead != nil && (yours == nil || lead! < yours!),
                "and it leads the list, in view without a scroll: row \(lead ?? -1), Yours at \(yours ?? -1)")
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
        board.show(.free)
        board.view.layoutSubtreeIfNeeded()
        try expect(
            !board.board.reachable.isEmpty && !board.board.elsewhere.isEmpty && board.board.captionStands,
            "the free board says what the machines run, what they could, and what an offer is worth: \(board.board.reachable.map(\.title)) and \(board.board.elsewhere.map(\.title))")
        let figures = board.board.reachable.map { Int($0.figure) ?? -1 }
        try expect(figures == figures.sorted(by: >), "best first: \(board.board.reachable.map(\.figure))")
        if let content = board.view.window?.contentView {
            content.layoutSubtreeIfNeeded()
            try ChatChecks.picture(of: content, named: "models-free.png")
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

    /// The week's column on a wide window: Worth a look leaves the list for a card at the column's
    /// head, the board under it wears each maker's mark, the card reads its model into the pane and
    /// turns it down, and a narrower window gives the column back to the list.
    private static func checkWeekRail() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            if !condition { throw SelfTestFailure("week rail: " + label) }
            checks += 1
        }
        ModelIntelDesk.shared.plant(ModelIntelDemo.book())
        defer { ModelIntelDesk.shared.plant(nil) }
        let wide = NSSize(width: 1_760, height: 1_020)
        let host = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -9_000, y: -6_000), size: wide),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        defer { host.close() }
        let sheet = ModelChooserSheet.present(
            on: host, sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected,
            quotas: ModelChooserDemo.quotas(), reached: []
        ) { _ in }
        defer { sheet.dismiss() }
        host.contentView?.layoutSubtreeIfNeeded()
        try expect(sheet.risesInSheet, "the chooser rises in the window's own sheet")
        guard let rail = sheet.shownRail else {
            try expect(false, "a room this wide gives the week a column: \(sheet.contentForPicture?.frame.width ?? 0)")
            return checks
        }
        try expect(!sheet.shownWeekButton, "with the week beside the list, the band's way onto it steps aside")
        try expect(
            !sheet.shownRows.contains { $0.sectionID == ModelChooser.lookID },
            "Worth a look leaves the list for the column's card")
        let entries = rail.board.board.reachable + rail.board.board.elsewhere
        try expect(
            !entries.isEmpty && entries.allSatisfy { $0.mark != nil },
            "every model on the week's board wears its maker's mark: \(entries.filter { $0.mark == nil }.map(\.title))")
        host.setContentSize(NSSize(width: 1_200, height: wide.height))
        host.contentView?.layoutSubtreeIfNeeded()
        try expect(
            sheet.shownRail == nil && sheet.shownWeekButton
                && sheet.shownRows.contains { $0.sectionID == ModelChooser.lookID },
            "a narrower window gives the column up and the suggestion goes back to the list: rail \(sheet.shownRail != nil), "
                + "button \(sheet.shownWeekButton), room \(sheet.contentForPicture?.frame.width ?? 0), suggestion \(sheet.suggestedRow?.title ?? "none")")
        host.setContentSize(wide)
        host.contentView?.layoutSubtreeIfNeeded()
        try expect(sheet.shownRail != nil, "and the column comes back when it widens again")
        guard !ModelIntelDesk.shared.isResting() else { return checks }
        guard let spot = rail.spot, let suggested = sheet.suggestedRow else {
            try expect(
                false,
                "the column leads with the suggestion's card: card \(rail.spot != nil), suggestion \(sheet.suggestedRow?.title ?? "none"), "
                    + "first sections \(sheet.shownRows.prefix(4).map(\.sectionID))")
            return checks
        }
        let placed = spot.convert(spot.bounds, to: rail)
        try expect(
            rail.bounds.insetBy(dx: -1, dy: -1).contains(placed) && placed.maxY < rail.bounds.height * 0.6,
            "the card stands whole at the column's head: \(placed) in \(rail.bounds)")
        try expect(!spot.take.title.isEmpty, "the card's press says what taking it does: \(spot.take.title)")
        if let content = sheet.contentForPicture {
            content.layoutSubtreeIfNeeded()
            try ChatChecks.picture(of: content, named: "models-rail.png")
        }
        if let whole = host.contentView { try ChatChecks.picture(of: whole, named: "models-room.png") }
        spot.head.onPress?()
        try expect(
            sheet.focusedRow?.title == suggested.title && sheet.inspectorPane.shownInspector?.title == suggested.title,
            "a press on the card puts the cursor on its model and the pane reads it: \(sheet.focusedRow?.title ?? "none")")
        let key = ModelIntelDesk.shared.book()?.intel(for: suggested.selection?.modelID ?? "")?.key
        spot.skip.performClick(nil)
        try expect(
            sheet.suggestedRow?.title != suggested.title,
            "turned down from its card, it is not suggested again")
        if let key { ModelIntelDesk.shared.unskip(key) }
        return checks
    }
}
