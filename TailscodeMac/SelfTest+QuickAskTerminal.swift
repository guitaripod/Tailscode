import AppKit
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension SelfTest {
    /// The quick ask's shell: the aim row offers the same server-held terminal the window's pane
    /// shows, a chip raises it from the foot of the list and lights while it is up, it is a share
    /// of the list Core chose rather than a number of its own, a lower takes it back to the
    /// question, and a machine that holds no shell does not offer one at all.
    static func checkQuickAskTerminal() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            if !condition { throw SelfTestFailure(label) }
            checks += 1
        }
        let profile = ConnectionProfile(
            id: "selftest-terminal", name: "Terminal", backend: .claudeCode,
            baseURL: URL(string: "http://127.0.0.1:9")!)
        let panel = QuickAskPanel(
            servers: [profile], preferredServer: profile.id, recents: [],
            onAsk: { _, _, _, done in done(nil) }, onResume: { _ in },
            onAskParty: { _, done in done(nil) })
        defer { panel.close() }
        panel.orderFrontRegardless()
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.refreshAim()
        try expect(!panel.terminalChip.isHidden, "the aim row offers a shell on a machine that holds one")
        let room = panel.listWell.bounds.height
        try expect(room > QuickAskTerminal.minimumHeight, "the list has room for a drawer")

        panel.raiseTerminal()
        try expect(panel.terminalUp, "the chip raises the drawer")
        try expect(panel.terminalChip.accented, "the chip is lit while the shell is up")
        let wanted = CGFloat(QuickAskTerminal.height(room: Double(room)))
        let standing = panel.terminalHeightConstraint?.constant ?? 0
        try expect(abs(standing - wanted) <= 1, "the drawer is the share of the list Core chose: \(standing) of \(wanted)")
        try expect(panel.terminalDrawer?.isUp == true, "the terminal view is up")
        try expect(panel.terminalUp, "the shell has the panel without taking the question away")
        try expect(
            panel.footShown.map(\.keys) == QuickAskFooter.shell(platform: .apple).map(\.keys),
            "the foot says the shell's way out rather than the list's keys")
        try dumpTerminal(panel, "quickask-terminal.png")

        panel.lowerTerminal()
        try expect(!panel.terminalUp, "the chip lowers the drawer again")
        try expect(!panel.terminalChip.accented, "and the chip goes quiet")
        try expect(panel.terminalHeightConstraint?.constant == 0, "the drawer takes no room when it is down")

        let opencode = ConnectionProfile(
            id: "selftest-terminal-none", name: "No Shell", backend: .openCode,
            baseURL: URL(string: "http://127.0.0.1:9")!)
        let other = QuickAskPanel(
            servers: [opencode], preferredServer: opencode.id, recents: [],
            onAsk: { _, _, _, done in done(nil) }, onResume: { _ in },
            onAskParty: { _, done in done(nil) })
        defer { other.close() }
        other.refreshAim()
        try expect(other.terminalChip.isHidden, "a machine that holds no shell does not offer one")
        return checks
    }

    private static func dumpTerminal(_ panel: QuickAskPanel, _ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["TAILSCODE_QUICKASK_OUT"],
            let view = panel.contentView
        else { return }
        try? FileManager.default.createDirectory(
            atPath: directory, withIntermediateDirectories: true)
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name))
    }
}
