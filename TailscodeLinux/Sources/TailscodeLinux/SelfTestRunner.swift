import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// KRunner's way in: the answer `Match` sends is built for the commits whose words were typed,
    /// in the shape KRunner reads, says nothing for too few letters, and the plugin file names the
    /// very object the app serves. The bus itself is proved in the harness, where the app owns
    /// its name (`gdbus call … org.kde.krunner1.Match`).
    static func checkRunner() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("runner: \(label)") }
            checks += 1
        }
        let matches = ShippedRunner.matches("the model pill", in: ShippedDemo.index())
        try expect(matches.count == 3, "three commits say the model pill")
        try expect(matches.first?.identifier.hasPrefix("tailscode://session/") == true, "a match runs as the chat's own link")
        try expect(ShippedRunner.matches("pi", in: ShippedDemo.index()).isEmpty, "two letters say nothing")
        try expect(ShippedRunner.matches("zebra quagga", in: ShippedDemo.index()).isEmpty, "the closest guesses are not offered")
        try expect(ShippedRunner.matches("4c1d9e7", in: ShippedDemo.index()).first?.exact == true, "a hash is an exact match")

        let held = ShippedDesk.shared.held
        ShippedDesk.shared.place(ShippedDemo.index())
        defer {
            if let held { ShippedDesk.shared.place(held) } else { ShippedDesk.shared.forget() }
        }
        KRunnerCommits.installHandlers()
        guard let raw = tailscode_runner_answer_text("model pill") else {
            throw SelfTestFailure("runner: Match did not answer")
        }
        let printed = String(cString: raw)
        g_free(raw)
        try expect(printed.hasPrefix("(@a(sssida{sv}) [") || printed.hasPrefix("([("), "Match answers in the shape KRunner reads: \(printed.prefix(40))")
        try expect(printed.contains("tailscode://session/demo-pill"), "a match runs as the chat's own link")
        try expect(printed.contains("Wrap the model pill onto a second line on a narrow phone"), "and says the commit's words")
        try expect(printed.contains("'subtext'") && printed.contains("'category'") && printed.contains("'actions'"), "with the properties KRunner reads")
        guard let none = tailscode_runner_answer_text("zz") else { throw SelfTestFailure("runner: no answer") }
        let empty = String(cString: none)
        g_free(none)
        try expect(!empty.contains("tailscode://"), "too few letters answer nothing: \(empty)")
        let plugin = DesktopIntegration.runnerPlugin
        try expect(plugin.contains("X-Plasma-DBusRunner-Path=\(KRunnerCommits.path)"), "the plugin names the runner's path")
        try expect(plugin.contains("X-Plasma-DBusRunner-Service=\(DesktopIntegration.appID)"), "and the app's bus name")
        return checks
    }
}
