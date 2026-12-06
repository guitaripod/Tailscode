import AppKit
import CodingAgentKit
import TailscodeCore

/// `--bench sidebar-rows` times what the chat list's table costs to lay out, with no server: a
/// fleet of 2,100 made-up chats in a 300 by 900 point list parked off every screen, then three
/// passes of 300 draws each. Steps: eight working chats say a new step, the rows staying where
/// they are. Moves: the same eight trade between working and waiting, so rows change heading and
/// height. Scroll: the list steps seven rows at a time, recycling cells. Each draw is timed through
/// the table's layout and display, split into the draw, the layout and the display.
@MainActor
enum SidebarRowsBench {
    static func run() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            print(measure())
            exit(0)
        }
        app.run()
        exit(0)
    }

    private static func measure() -> String {
        let fleet = (0..<2_100).map(chat)
        var presence: [String: SessionPresence] = [:]
        let list = SidebarViewController()
        list.presenceSource = { presence }
        let frame = NSRect(x: -30_000, y: -30_000, width: 300, height: 900)
        let stage = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        stage.isReleasedWhenClosed = false
        stage.contentViewController = list
        stage.setFrame(frame, display: true)
        defer { stage.orderOut(nil) }
        list.entries = fleet
        for index in 0..<8 { presence[ChatSelection.key(fleet[index])] = .running("step 0") }
        list.render()
        list.view.layoutSubtreeIfNeeded()
        list.view.displayIfNeeded()
        let table = list.tableView

        var parts: [String: [Double]] = [:]
        func timed(_ pass: String, _ body: () -> Void) {
            let began = CACurrentMediaTime()
            body()
            let drawn = CACurrentMediaTime()
            table.layoutSubtreeIfNeeded()
            let laid = CACurrentMediaTime()
            list.view.displayIfNeeded()
            let shown = CACurrentMediaTime()
            parts[pass, default: []].append((shown - began) * 1000)
            parts[pass + ".draw", default: []].append((drawn - began) * 1000)
            parts[pass + ".layout", default: []].append((laid - drawn) * 1000)
            parts[pass + ".display", default: []].append((shown - laid) * 1000)
        }
        for round in 1...300 {
            for index in 0..<8 {
                presence[ChatSelection.key(fleet[index])] = .running("step \(round) of \(index)")
            }
            timed("steps") { list.render() }
        }
        for round in 1...300 {
            for index in 0..<8 {
                presence[ChatSelection.key(fleet[index])] =
                    (index + round) % 2 == 0 ? .running("step \(round)") : .awaitingApproval
            }
            timed("moves") { list.render() }
        }
        for round in 0..<300 {
            let row = (round * 7) % max(1, list.rows.count)
            timed("scroll") { table.scrollRowToVisible(row) }
        }
        return ["steps", "moves", "scroll"].flatMap { pass in
            ["", ".draw", ".layout", ".display"].map { part in summary(pass + part, parts[pass + part] ?? []) }
        }.joined(separator: "\n")
    }

    private static func chat(_ index: Int) -> SessionEntry {
        let updated = Date().addingTimeInterval(-Double(index) * 600)
        let said: String? =
            index % 3 == 0
            ? "Uploaded 1.84 (222); App Store Connect reports it VALID, and the old review was left alone."
            : nil
        let session = AgentSession(
            id: "bench-\(index)", agentType: .claudeCode, title: "Bench chat \(index) with a title",
            directory: "/tmp/Tailscode", createdAt: updated.addingTimeInterval(-60), updatedAt: updated,
            model: "claude-opus-5", reasoningEffort: "high", lastWords: said)
        return SessionEntry(
            profileID: "bench", profileName: "macbook", host: "macbook", backendType: .claudeCode,
            session: session)
    }

    private static func summary(_ name: String, _ values: [Double]) -> String {
        guard !values.isEmpty else { return "sidebar-rows: \(name) not measured" }
        let sorted = values.sorted()
        return String(
            format: "sidebar-rows: %@ median %.2f ms, p90 %.2f ms, worst %.2f ms", name,
            sorted[sorted.count / 2], sorted[Int(Double(sorted.count) * 0.9)], sorted.last ?? 0)
    }
}
