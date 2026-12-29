import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// A peer run that is over is one line in the turn it began in, whatever tool began it, and opens
    /// to its card (docs/model-swarm.md §7.1).
    static func checkPeers() throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("peers: " + label) }
            claims += 1
        }
        func run(_ id: String, _ state: PeerRunState, at seconds: TimeInterval) -> PeerRun {
            PeerRun(
                run: id, handle: "opus", name: "Opus", role: .work, model: "claude-opus-4-8", machine: "arch",
                server: "here", state: state,
                headline: state == .done ? "The `-vsync` flag is passed twice, so the last buffer is never flushed." : nil,
                startedAt: Date(timeIntervalSince1970: seconds), settledAt: Date(timeIntervalSince1970: seconds + 90))
        }
        func message(_ id: String, _ role: MessageRole, at seconds: TimeInterval, _ kinds: MessagePart.Kind...) -> ChatMessage {
            ChatMessage(
                id: id, role: role, agentType: .omp,
                parts: kinds.enumerated().map { MessagePart(id: "p\($0.offset)", kind: $0.element) },
                createdAt: Date(timeIntervalSince1970: seconds))
        }
        let start = ToolCall(
            id: "w", name: "Bash", status: .completed, output: "opus#1 started on arch (work).\nResults come back by themselves.")
        let talk = [
            message("u1", .user, at: 10, .text("why does it stall?")),
            message("a1", .assistant, at: 11, .tool(start), .text("It is the flag.")),
            message("u2", .user, at: 40, .text("take it out")), message("a2", .assistant, at: 41, .text("Done.")),
        ]
        let rows = TranscriptRowBuilder().rows(for: talk)
        try expect(
            rows.contains { if case .peerStart(let call) = $0.kind { return call.id == "w" } else { return false } },
            "a start is known by its answer")
        let runs = [run("opus#1", .done, at: 12), run("opus#2", .done, at: 13)]
        let seating = PeerSeat.seat(runs, calls: [start], in: talk)
        try expect(seating.byCall["w"]?.count == 1 && seating.unseated.isEmpty, "none stands under the talk")
        let placed = seating.placing(in: rows, key: \.key, make: { TranscriptRow(key: $0, kind: .peerUnseated) })
        let place = PeerSeating.key(before: "u2")
        let at = placed.firstIndex { $0.key == place }
        try expect(at.map { placed[$0 + 1].kind } == .turnBreak, "the one no call names is over the next message's rule")
        try expect(ChatPane.withoutDocked(placed) == placed, "and is not one of the rows docked at the end")

        let context = TranscriptContext()
        context.peerSeating = seating
        context.peerHome = "here"
        func height(_ widget: UnsafeMutablePointer<GtkWidget>) -> Int32 {
            var least: Int32 = 0
            var natural: Int32 = 0
            gtk_widget_measure(widget, GTK_ORIENTATION_VERTICAL, 700, &least, &natural, nil, nil)
            return natural
        }
        func names(_ widget: UnsafeMutablePointer<GtkWidget>) -> String { Gtk.spokenText(of: widget) }
        let line = PeerCardView.unseated(key: place, context: context)
        g_object_ref_sink(ptr(line))
        defer { g_object_unref(ptr(line)) }
        try expect(height(line) <= 34, "a run that is over is one line: \(height(line))")
        try expect(names(line).contains("The -vsync flag"), "its words are plain: \(names(line))")
        guard let card = gtk_widget_get_first_child(line), let disclosure = gtk_widget_get_first_child(card),
            let button = gtk_widget_get_first_child(disclosure)
        else { throw SelfTestFailure("peers: the line has its button") }
        try expect(gtk_widget_has_css_class(card, "peer-card") == 0, "and wears no card")
        tailscode_emit_clicked(button)
        try expect(gtk_widget_has_css_class(card, "peer-card") != 0 && height(line) > 60, "pressed, it is the card")
        tailscode_emit_clicked(button)
        try expect(gtk_widget_has_css_class(card, "peer-card") == 0 && height(line) <= 34, "and folds back to its line")
        return claims
    }
}
