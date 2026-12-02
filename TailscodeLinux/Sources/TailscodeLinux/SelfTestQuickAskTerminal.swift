import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// The quick ask's shell: a chip on the aim row raises the same server-held terminal the
    /// window's pane shows from the foot of the list, at a share of the list Core chose; it is
    /// lit while up, the card keeps its size and its foot, and a second press puts it away.
    static func checkQuickAskTerminal() throws -> Int {
        guard gtk_init_check() != 0 else { return 0 }
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("quick ask terminal: \(label)") }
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
        defer {
            QuickAskWindow.open?.close()
            QuickAskPartyDemo.restore()
            SettingsFile.capture()
        }
        guard let ask = QuickAskPartyDemo.present(parent: nil) else {
            throw SelfTestFailure("quick ask terminal: the quick ask did not open")
        }
        pump(0.4)
        ask.retarget(to: 2)
        pump(0.3)
        try expect(
            gtk_widget_get_visible(ask.terminalChip) != 0,
            "the aim row offers a shell on a machine that holds one")
        let room = gtk_widget_get_height(ask.terminalWell)
        try expect(room > Int32(QuickAskTerminal.minimumHeight), "the list has room for a drawer")

        ask.toggleTerminal()
        pump(0.5)
        try expect(ask.terminal.isUp, "the chip raises the drawer")
        try expect(
            gtk_revealer_get_reveal_child(op(ask.terminal.revealer)) != 0,
            "the revealer is out")
        try expect(
            gtk_widget_has_css_class(ask.terminalChip, "qa-terminal-on") != 0,
            "the chip is lit while the shell is up")
        try expect(ask.terminal.diagnostics.contains("pane=true"), "the terminal view is built")
        let wanted = Int32(QuickAskTerminal.height(room: Double(room)))
        try expect(
            abs(ask.terminal.height - wanted) <= 2,
            "the drawer is the share of the list Core chose: \(ask.terminal.height) of \(wanted)")
        try expect(
            gtk_widget_get_height(ask.terminalWell) == room,
            "the drawer covers the list rather than moving it")
        try expect(gtk_widget_get_height(ask.footKeys) > 0, "the foot of keys is still there")
        try expect(
            ask.footShown.map(\.keys) == QuickAskFooter.shell(platform: .linux).map(\.keys),
            "the foot says the shell's way out")

        ask.toggleTerminal()
        pump(0.5)
        try expect(!ask.terminal.isUp, "a second press lowers the drawer")
        try expect(
            gtk_revealer_get_reveal_child(op(ask.terminal.revealer)) == 0,
            "the revealer is back in")
        try expect(
            gtk_widget_has_css_class(ask.terminalChip, "qa-terminal-on") == 0,
            "and the chip goes quiet")
        try expect(gtk_widget_get_height(ask.terminalWell) == room, "the list is where it was")
        return claims
    }
}
