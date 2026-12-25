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
            quotas: ModelChooserDemo.quotas(), recents: ModelChooserDemo.recents, reached: []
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
        let free = rows.filter { $0.sectionID == ModelChooser.freeID }
        try expect(
            free.count == 3 && free.allSatisfy { !$0.detail.isEmpty },
            "the list shows the best three of what costs nothing, each with its score: \(free.map(\.detail))")
        if !ModelIntelDesk.shared.isResting() {
            let suggested = ModelChooserWindow.openSuggestion
            try expect(
                suggested.map { !$0.detail.isEmpty && $0.pulse == nil } == true,
                "one model is suggested, saying why in words and wearing no second mark: \(suggested?.detail ?? "none")")
            if let rail = ModelChooserWindow.openRail {
                try expect(
                    !rows.contains { $0.sectionID == ModelChooser.lookID },
                    "a room wide enough for the week's column takes the suggestion out of the list")
                let entries = rail.board.board.reachable + rail.board.board.elsewhere
                try expect(
                    !entries.isEmpty && entries.allSatisfy { $0.mark != nil },
                    "every model on the column's board wears its maker's mark: \(entries.filter { $0.mark == nil }.map(\.title))")
            } else {
                let firstModels = rows.first { $0.sectionID != "·new" }
                try expect(
                    firstModels?.sectionID == ModelChooser.lookID,
                    "a narrow room leads its list with the suggestion: \(firstModels?.title ?? "none")")
            }
        }
        try railFollowsTheRoom(expect, pump)
        if let list = ModelChooserWindow.openList {
            var least: Int32 = 0
            var natural: Int32 = 0
            var ignoredA: Int32 = 0
            var ignoredB: Int32 = 0
            gtk_widget_measure(list, GTK_ORIENTATION_HORIZONTAL, -1, &least, &natural, &ignoredA, &ignoredB)
            ModelIntelDesk.shared.plant(nil)
            ModelChooserWindow.present(
                sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, parent: nil,
                quotas: ModelChooserDemo.quotas(), recents: ModelChooserDemo.recents, reached: []
            ) { _ in }
            pump(0.3)
            var plainLeast: Int32 = 0
            var plainNatural: Int32 = 0
            if let plain = ModelChooserWindow.openList {
                gtk_widget_measure(
                    plain, GTK_ORIENTATION_HORIZONTAL, -1, &plainLeast, &plainNatural, &ignoredA, &ignoredB)
            }
            try expect(
                least <= plainLeast,
                "the marks never make the list's narrowest width wider: \(least) against \(plainLeast)")
            ModelIntelDesk.shared.plant(ModelIntelDemo.book())
            ModelChooserWindow.present(
                sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, parent: nil,
                quotas: ModelChooserDemo.quotas(), recents: ModelChooserDemo.recents, reached: []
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
        board.show(.free)
        pump(0.05)
        try expect(
            !board.board.reachable.isEmpty && !board.board.elsewhere.isEmpty && board.board.captionStands,
            "the free board says what the machines run, what they could, and what an offer is worth: \(board.board.reachable.map(\.title)) and \(board.board.elsewhere.map(\.title))")
        let figures = board.board.reachable.map { Int($0.figure) ?? -1 }
        try expect(figures == figures.sorted(by: >), "best first: \(board.board.reachable.map(\.figure))")
        board.show(.rising)
        if let entry = board.board.reachable.first(where: { $0.relation != .yours }), let route = entry.route {
            try expect(ModelChooserWindow.reachForCheck(route), "a press on a reachable model moves the list onto it")
            pump(0.2)
            try expect(
                ModelChooserWindow.openMachine == route.profileID && ModelChooserWindow.openWeekBoard == nil,
                "on its machine, with the board closed: \(ModelChooserWindow.openMachine ?? "none")")
        }
        try roomInTheSheet(expect, pump)
        return claims
    }

    /// The week's column comes with a wide room and goes with a narrow one, the suggestion moving
    /// between it and the list's head; its card reads the model into the pane and turns it down.
    private static func railFollowsTheRoom(
        _ expect: (Bool, String) throws -> Void, _ pump: (Double) -> Void
    ) throws {
        guard let window = ModelChooserWindow.openWindow, !ModelIntelDesk.shared.isResting() else { return }
        gtk_window_set_default_size(ptr(window), ModelChooserWindow.windowSize.width, ModelChooserWindow.windowSize.height)
        pump(0.4)
        try expect(ModelChooserWindow.openRail != nil, "a window of the chooser's own size holds the week's column")
        gtk_window_set_default_size(ptr(window), 900, ModelChooserWindow.windowSize.height)
        pump(0.4)
        try expect(
            ModelChooserWindow.openRail == nil
                && ModelChooserWindow.openRows.contains { $0.sectionID == ModelChooser.lookID },
            "a narrow window gives the column up and the suggestion goes back to the list")
        gtk_window_set_default_size(ptr(window), ModelChooserWindow.windowSize.width, ModelChooserWindow.windowSize.height)
        pump(0.4)
        guard ModelChooserWindow.openRail != nil, let suggested = ModelChooserWindow.openSuggestion else {
            try expect(false, "the column comes back when the window widens again")
            return
        }
        ModelChooserWindow.inspectSuggestionForCheck()
        pump(0.2)
        try expect(
            ModelChooserWindow.openInspector?.title == suggested.title,
            "the suggestion's card reads it into the pane: \(ModelChooserWindow.openInspector?.title ?? "nothing")")
        let key = ModelIntelDesk.shared.book()?.intel(for: suggested.selection?.modelID ?? "")?.key
        ModelChooserWindow.skipSuggestionForCheck()
        pump(0.1)
        try expect(
            ModelChooserWindow.openSuggestion?.title != suggested.title,
            "turned down from its card, it is not suggested again")
        if let key { ModelIntelDesk.shared.unskip(key) }
    }

    /// In the main window the chooser rises in the sheet the Studio rises in, and leaves it on Esc.
    private static func roomInTheSheet(
        _ expect: (Bool, String) throws -> Void, _ pump: (Double) -> Void
    ) throws {
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 1500, 940)
        let overlay = gtk_overlay_new()!
        let content = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(content, 1)
        gtk_widget_set_vexpand(content, 1)
        let anchor = gtk_entry_new()!
        gtk_box_append(ptr(content), anchor)
        gtk_overlay_set_child(op(overlay), content)
        gtk_window_set_child(ptr(window), overlay)
        let studio = StudioSheet(overlay: overlay, content: content, window: window, titlebar: { 46 })
        defer {
            studio.retire()
            gtk_window_destroy(ptr(window))
            pump(0.2)
        }
        gtk_window_present(ptr(window))
        pump(0.8)
        ModelChooserWindow.present(
            sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, parent: anchor,
            quotas: ModelChooserDemo.quotas(), recents: ModelChooserDemo.recents, reached: []
        ) { _ in }
        pump(0.8)
        try expect(
            ModelChooserWindow.openInSheet && ModelChooserWindow.openWindow == nil
                && studio.stack.chooserLayer.isUp,
            "from the main window the chooser rises in the Studio's sheet, not a window of its own")
        try expect(
            ModelChooserWindow.openRail != nil,
            "the sheet of a wide window holds the week's column")
        _ = studio.stack.handleKey(keyval: Keymap.escape, state: 0)
        pump(0.6)
        try expect(
            !ModelChooserWindow.openInSheet && !studio.stack.chooserLayer.isUp,
            "Esc takes the sheet down and lets the chooser go")
    }
}
