import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// The check below as the whole selftest runs it: what it found, and how many of it failed.
    static func reportPage() -> Int {
        do {
            report("page: \(try checkPageStaysShown()) claims hold: a page that holds a prompt is shown again after it is drawn again, busy or calm, and news about money leaves every row standing")
            return 0
        } catch {
            report("\(error)")
            return 1
        }
    }

    /// A conversation on the page stays on the page: while it holds a just-sent prompt at the top,
    /// a page emptied and drawn again is shown again, at every level of load, and news about money
    /// neither empties it, hides it nor moves it.
    static func checkPageStaysShown() throws -> Int {
        guard Gtk.hasDisplay else { return 0 }
        adw_init()
        Gtk.installStyle()
        tailscode_set_animations_enabled(0)
        let level = (budget: CascadeBudget.budget, level: CascadeBudget.level)
        defer {
            CascadeBudget.apply(level.budget, level: level.level)
            tailscode_set_animations_enabled(1)
        }
        var claims = 0
        func expect(_ condition: Bool, _ label: @autoclosure () -> String) throws {
            guard condition else { throw SelfTestFailure("page: \(label())") }
            claims += 1
        }
        for load in [ShedLevel.calm, .critical] {
            CascadeBudget.apply(TileGovernor.animation(level: load, reducedMotion: false), level: load)
            try aHeldPromptSurvives(at: load, expect)
        }
        return claims
    }

    private static func aHeldPromptSurvives(
        at load: ShedLevel, _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        let host = MainWindow()
        let known = mainWindow
        mainWindow = host
        let tile = TileHost(host: host)
        host.installTiling(tile)
        let pane = tile.activePane
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 1000, 900)
        gtk_window_set_child(ptr(window), tile.container)
        host.window = window
        gtk_window_present(ptr(window))
        defer {
            Seatbelts.shared.onDecision = nil
            host.window = nil
            gtk_window_destroy(ptr(window))
            mainWindow = known
        }
        _ = brainPump(0.3)
        pane.detachStreamForScript()
        let isShown = { gtk_widget_get_opacity(pane.transcriptBox) == 1 && !pane.pendingReveal }

        let promptIsAtTheTop = {
            pane.canvasPrompt().map { abs($0.top - pane.pagePlace - FreshCanvas.headroom) < 3 } == true
        }

        let settled = pageState(turns: 14, asking: nil)
        pane.apply(state: settled, rows: pane.paneRows(for: settled))
        try expect(brainPump(20, until: isShown), "\(load): the chat is shown when it opens")

        let send = pane.pending.begin(text: "And the last one?", userMessages: 14)
        pane.redrawPending()
        pane.raiseFreshCanvas(for: send.id)
        try expect(
            brainPump(10) { pane.canvasPinned && pane.canvasSettle == nil && !pane.canvasRising },
            "\(load): the prompt rises: \(pane.freshCanvasReading)")
        let running = pageState(turns: 14, asking: "And the last one?")
        pane.apply(state: running, rows: pane.paneRows(for: running))
        _ = brainPump(0.4)
        try expect(pane.canvasPromptKey != nil && isShown(), "\(load): the page holds the prompt: \(pane.freshCanvasReading)")

        let widgets = pane.rowWidgets
        let began = CascadePainter.now
        pane.restateMoney()
        let spent = (CascadePainter.now - began) * 1000
        try expect(
            isShown() && pane.rowWidgets.suffix(widgets.count).elementsEqual(widgets),
            "\(load): news about money leaves every row standing: \(widgets.count) before, \(pane.rowWidgets.count) after")
        _ = brainPump(0.4)
        try expect(isShown() && promptIsAtTheTop(), "\(load): and the page where it was: \(pane.freshCanvasReading)")

        let emptied = CascadePainter.now
        pane.applyLayoutPreferences()
        let isBack = brainPump(1.2, until: isShown)
        let hidden = (CascadePainter.now - emptied) * 1000
        try expect(
            isBack,
            "\(load): a page drawn again is shown again: rows=\(pane.renderedRows.count) filled=\(pane.fillComplete) "
                + "place=\(Int(pane.pagePlace)) \(pane.freshCanvasReading)")
        try expect(
            brainPump(5, until: promptIsAtTheTop),
            "\(load): with the prompt back at the top: \(pane.freshCanvasReading)")
        report(
            "page at \(load): money said again in \(String(format: "%.1f", spent)) ms over \(widgets.count) rows, "
                + "a whole page drawn again in \(Int(hidden)) ms")
        withExtendedLifetime(host) {}
    }

    /// A chat of questions and answers, and the question being asked under them.
    private static func pageState(turns: Int, asking question: String?) -> ConversationState {
        let start = Date(timeIntervalSince1970: 1_780_000_000)
        func message(_ id: String, _ role: MessageRole, _ text: String, _ at: Int) -> ChatMessage {
            ChatMessage(
                id: id, role: role, agentType: .claudeCode, parts: [MessagePart(id: "t", kind: .text(text))],
                createdAt: start.addingTimeInterval(Double(at)))
        }
        var messages: [ChatMessage] = []
        for turn in 0..<turns {
            messages.append(message("page-u\(turn)", .user, "Question \(turn)?", turn * 20))
            messages.append(
                message(
                    "page-a\(turn)", .assistant,
                    "Answer \(turn) in a few lines.\n\nIt has a second paragraph, so that the chat is taller than the page.\n\n- one\n- two",
                    turn * 20 + 10))
        }
        if let question { messages.append(message("page-u\(turns)", .user, question, turns * 20)) }
        return brainState(messages, running: question != nil)
    }
}

extension ChatPane {
    /// How far down the page stands, for the checks.
    var pagePlace: Double {
        transcriptScroller.flatMap { gtk_scrolled_window_get_vadjustment(op($0)) }.map { gtk_adjustment_get_value($0) } ?? 0
    }
}
