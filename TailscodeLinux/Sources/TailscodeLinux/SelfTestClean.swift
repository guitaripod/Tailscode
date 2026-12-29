import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// Clean's two screen-facing promises: opening a reply from history or collapsing it back is a
    /// main-loop row change, not a pump-and-frame rebuild, and an opened reply stays open when the
    /// state is read again; `CleanTranscript.affects` names the chat a change belongs to and never
    /// lets a settings preview reach a transcript.
    static func checkClean() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("clean: \(label)") }
            checks += 1
        }
        let chat = "selftest-clean-\(UUID().uuidString)"
        let messageID = "selftest-clean-\(UUID().uuidString)"
        let key = "\(messageID):a"
        let marker = "violet lantern"
        let reply =
            "The sync now retries a dropped link with a capped backoff and keeps its cursor between launches. "
            + String(repeating: "The worker reports progress only when the row actually changed. ", count: 8)
            + "The \(marker) stays lit until the harbor wakes."
        let messages = {
            var list: [ChatMessage] = []
            for index in 0..<70 {
                list.append(
                    ChatMessage(
                        id: "\(messageID)-u\(index)", role: .user, agentType: .claudeCode,
                        parts: [MessagePart(id: "p", kind: .text("Question \(index)."))],
                        createdAt: Date(timeIntervalSince1970: 1_780_000_000 + Double(index * 2))))
                list.append(
                    ChatMessage(
                        id: "\(messageID)-a\(index)", role: .assistant, agentType: .claudeCode,
                        parts: [MessagePart(id: "a", kind: .text("Done."))],
                        createdAt: Date(timeIntervalSince1970: 1_780_000_001 + Double(index * 2))))
            }
            list.append(
                ChatMessage(
                    id: messageID, role: .assistant, agentType: .claudeCode,
                    parts: [MessagePart(id: "a", kind: .text(reply))],
                    createdAt: Date(timeIntervalSince1970: 1_780_000_500)))
            return list
        }()
        try expect(
            !CleanTranscript.affects("preview", messages: messages),
            "a settings preview is no transcript's change")
        try expect(
            CleanTranscript.affects(key, messages: messages),
            "a reply key names its own conversation")
        try expect(
            !CleanTranscript.affects("another-message:a", messages: messages),
            "and another conversation's reply key does not")

        try checkUpdates(expect)

        let previous = CleanChatLevels.level(for: chat)
        CleanChatLevels.set(.telegram, for: chat)
        defer {
            if CleanUnfold.isOpen(key) {
                CleanUnfold.toggle(key)
            }
            CleanChatLevels.set(previous, for: chat)
        }
        guard Gtk.hasDisplay else { return checks }
        Gtk.installStyle()
        tailscode_set_animations_enabled(0)
        let host = MainWindow()
        defer { Seatbelts.shared.onDecision = nil }
        let pane = ChatPane(id: PaneID(), host: host)
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 1000, 900)
        gtk_window_set_child(ptr(window), pane.root)
        gtk_window_present(ptr(window))
        _ = brainPump(0.3)
        pane.detachStreamForScript()
        pane.rowBuilder.setCleanChat(chat)
        let state = ConversationState(
            messages: messages, status: .idle, connection: .live, hasLoadedTranscript: true)
        let rows = pane.rowBuilder.rows(state: state)
        pane.apply(state: state, rows: rows)
        try expect(brainPump(30, until: { pane.renderedRows.count >= rows.count }), "the long chat fills")
        _ = brainPump(0.4)
        let showsMarker: () -> Bool = {
            pane.renderedRows.contains { row in
                if case .agentProse(let text, _) = row.kind { return text.contains(marker) }
                return false
            }
        }
        try expect(!showsMarker(), "a tidied reply hides the sentence the stop cut")
        try checkMarkTarget(in: pane, expect)
        func pumpUntil(_ seconds: Double, _ done: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                while g_main_context_iteration(nil, 0) != 0 {}
                if done() { return true }
                usleep(1000)
            }
            return done()
        }
        let openBegan = Date()
        CleanUnfold.toggle(key)
        let opened = pumpUntil(1) { showsMarker() }
        let openSeconds = Date().timeIntervalSince(openBegan)
        try expect(opened, "opening the reply draws every word")
        try expect(openSeconds < 0.12, "opening stays inside a few frames in an unoptimised build (\(Int(openSeconds * 1000)) ms)")
        CleanUnfold.reload()
        try expect(CleanUnfold.isOpen(key), "and the open state survives a reload")
        let closeBegan = Date()
        CleanUnfold.toggle(key)
        let closed = pumpUntil(1) { !showsMarker() }
        let closeSeconds = Date().timeIntervalSince(closeBegan)
        try expect(closed, "collapsing tidies the reply again")
        try expect(closeSeconds < 0.12, "collapsing stays inside a few frames in an unoptimised build (\(Int(closeSeconds * 1000)) ms)")
        CleanUnfold.reload()
        try expect(!CleanUnfold.isOpen(key), "and the closed state survives a reload")
        withExtendedLifetime(host) {}
        return checks
    }

    /// The mark a tidied reply ends on takes a press well past its glyph, and a line without one
    /// widens nothing.
    private static func checkMarkTarget(in pane: ChatPane, _ expect: (Bool, String) throws -> Void) throws {
        var x = 0.0, y = 0.0, width = 0.0, height = 0.0
        let widened = pane.rowWidgets.compactMap { UnsafeMutableRawPointer(bitPattern: $0) }.filter {
            tailscode_label_last_link_target(ptr($0), LabelLinks.cleanScheme, &x, &y, &width, &height) != 0
        }
        try expect(widened.count == 1, "one reply of the chat ends on a mark: \(widened.count)")
        try expect(width >= 64 && height >= 28, "the mark takes a press over \(Int(width))×\(Int(height)) points")
    }

    /// Lines background work reports back with read as the newest one, whose last word opens the
    /// ones before it, and take no line of their own to say so.
    private static func checkUpdates(_ expect: (Bool, String) throws -> Void) throws {
        let chat = "selftest-updates-\(UUID().uuidString)"
        CleanChatLevels.set(.briefing, for: chat)
        defer { CleanChatLevels.set(nil, for: chat) }
        func words(_ id: String, _ role: MessageRole, _ text: String) -> ChatMessage {
            ChatMessage(
                id: "\(chat)-\(id)", role: role, agentType: .claudeCode,
                parts: [MessagePart(id: "x", kind: .text(text))], createdAt: Date(timeIntervalSince1970: 1_780_000_000))
        }
        let messages = [
            words("q", .user, "Rebuild the sync."), words("r", .assistant, "The builder runs."),
            words("p1", .assistant, "The builder is at three of nine."),
            words("p2", .assistant, "The builder is at nine of nine."),
        ]
        let builder = TranscriptRowBuilder()
        builder.setCleanChat(chat)
        func read() -> (prose: [String], marks: Int, mark: URL?) {
            var found = (prose: [String](), marks: 0, mark: URL?.none)
            for row in builder.rows(for: messages) {
                guard case .agentProse(let text, let markup) = row.kind else { continue }
                found.prose.append(text)
                if markup.contains("tailscode-clean:") {
                    found.marks += 1
                    found.mark = PangoLinks.address(at: text.unicodeScalars.count + 1, in: markup).flatMap { URL(string: $0) }
                }
            }
            return found
        }
        let folded = read()
        try expect(
            folded.prose == ["The builder runs.", "The builder is at nine of nine."]
                && folded.marks == 1,
            "a run of updates reads as its newest line ending on the mark: \(folded)")
        let choices = folded.mark.map { CleanMark.choices($0, surface: .regular).map(\.act) } ?? []
        try expect(choices == [.toggle, .shorter, .fuller], "a click on the mark finds what moves the chat a stop: \(choices)")
        let key = "updates:\(chat)-p1"
        CleanUnfold.toggle(key)
        let opened = read()
        CleanUnfold.toggle(key)
        try expect(opened.prose.count == 3, "opened, every update stands: \(opened)")
    }
}
