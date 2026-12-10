import AppKit
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension SelfTest {
    /// The quick ask's effort scroll on a machine whose agent answers the ultracode word: the
    /// wheel walks the model's own ladder and then the power, which is the last rung — the same
    /// rule the chat composer's pill follows, over the quick ask's own aim.
    static func checkQuickAskEffort() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            if !condition { throw SelfTestFailure(label) }
            checks += 1
        }
        await settleQuickAsk()
        let server = ConnectionProfile(
            id: "selftest-qe-opencode", name: "qe-opencode", backend: .openCode,
            baseURL: URL(string: "http://127.0.0.1:9")!)
        let model = ModelInfo(
            id: "selftest-ultracode", name: "Ultracode Fixture", providerID: "opencode",
            variants: ["low", "high", "max"])
        ModelCatalogStore.store([model], for: server.id)
        QuickAskDefaults.recordModel(
            ModelSelection(providerID: model.providerID, modelID: model.id), forProfileID: server.id)
        QuickAskDefaults.recordEffort("high", forProfileID: server.id)
        defer {
            QuickAskDefaults.clearOwnAim(forProfileID: server.id)
            DraftStore.clear(.quickAsk(profileID: server.id))
            ModelCatalogStore.forget(server.id)
        }
        let panel = QuickAskPanel(
            servers: [server], preferredServer: server.id, recents: [],
            onAsk: { _, _, _, done in done(nil) }, onResume: { _ in },
            onAskParty: { _, done in done(nil) })
        defer { panel.close() }
        panel.aim(at: server.id)
        panel.refreshAim()

        try expect(
            QuickAskDefaults.effort(forProfileID: server.id) == "high",
            "the aim starts on a level the model names")

        scroll(panel, up: true)
        try expect(
            QuickAskDefaults.effort(forProfileID: server.id) == "max",
            "one wheel notch climbs to the hottest level the catalog names")

        scroll(panel, up: true)
        try expect(
            QuickAskDefaults.effort(forProfileID: server.id) == Ultracode.effortLevel,
            "the next wheel notch lands on ultracode")
        try expect(
            panel.partyInputs().now?.rungs.map(\.level)
                == ["low", "high", "max", Ultracode.effortLevel, nil],
            "the party's Now bar offers ultracode before the server's own choice")

        scroll(panel, up: true)
        try expect(
            QuickAskDefaults.effort(forProfileID: server.id) == Ultracode.effortLevel,
            "ultracode is the last rung, so the wheel pins there")

        scroll(panel, up: false)
        try expect(
            QuickAskDefaults.effort(forProfileID: server.id) == "max",
            "one notch down returns to the hottest catalog level")
        return checks
    }

    private static func scroll(_ panel: QuickAskPanel, up: Bool) {
        guard
            let event = CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                wheel1: up ? 1 : -1, wheel2: 0, wheel3: 0)
        else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 0)
        guard let wheel = NSEvent(cgEvent: event) else { return }
        panel.dialPill.scrollWheel(with: wheel)
    }
}
