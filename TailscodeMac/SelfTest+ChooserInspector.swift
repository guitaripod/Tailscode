import AppKit
import CodingAgentKit
import TailscodeCore

extension SelfTest {
    /// The pane beside the full list, over the fixture fleet: it reads the row under the cursor,
    /// follows the arrows, climbs the level a pick will run at, walks the servers that run the
    /// model, and a pick made after the ladder was touched leaves with its level, as a pair.
    static func checkChooserInspector() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            if !condition { throw SelfTestFailure("chooser inspector: " + label) }
            checks += 1
        }
        let host = NSWindow(
            contentRect: NSRect(x: -6_000, y: -6_000, width: 1_200, height: 820),
            styleMask: [.titled], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        defer { host.close() }
        var picked: [ModelPick] = []
        let sheet = ModelChooserSheet.present(
            on: host, sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected,
            quotas: ModelChooserDemo.quotas(), aim: ChooserAim(effort: "high", agentOptions: []),
            onAddToParty: { _ in nil }
        ) { picked.append($0) }
        let pane = sheet.inspectorPane
        pane.superview?.layoutSubtreeIfNeeded()

        let first = pane.shownInspector
        try expect(
            first != nil && first?.id == sheet.focusedRow?.selection?.rawValue,
            "the pane reads the row under the cursor: \(first?.id ?? "nothing")")
        try expect(
            first?.isRunning == true && pane.spoken.contains(first?.title ?? "?"),
            "and says the chat already runs it: \(pane.spoken)")
        try expect(
            abs(pane.frame.width - ModelInspectorPane.width) < 1
                && (pane.superview?.bounds.insetBy(dx: -1, dy: -1).contains(pane.frame) ?? false),
            "the pane stands beside the list at its own width, inside the sheet: \(pane.frame)")
        try expect(
            first?.routes.isEmpty == false && first?.route != nil,
            "it lists the servers that run the model, the row's own among them")
        if let content = sheet.contentForPicture {
            content.layoutSubtreeIfNeeded()
            try ChatChecks.picture(of: content, named: "models.png")
        }

        let rung = first?.rung
        try expect(sheet.demonstrateLevel(by: -1), "a model that takes levels answers the level key")
        let cooler = pane.shownInspector
        try expect(
            cooler?.rung != rung && cooler?.id == first?.id,
            "one step down lights a cooler rung for the same model: \(cooler?.rung ?? "none")")
        let held = cooler?.rungs.first { $0.id == cooler?.rung }?.level
        try expect(
            sheet.focusedRow?.reading?.level == held,
            "and the row itself now says the level a pick would run at")

        let wanted = pane.shownInspector
        pane.onTake?()
        try expect(
            picked.count == 1 && picked.first?.selection?.rawValue == wanted?.id
                && held != nil && picked.first?.preset?.effort == held.map { .level($0) },
            "a pick made after the ladder was touched leaves with its level, as a pair: "
                + "\(String(describing: picked.first?.preset?.effort)) for \(held ?? "none")")
        await settleQuickAsk()

        let again = ModelChooserSheet.present(
            on: host, sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected,
            quotas: ModelChooserDemo.quotas(), aim: ChooserAim(effort: "high", agentOptions: [])
        ) { picked.append($0) }
        if let shared = again.inspectorPane.shownInspector, shared.routes.count > 1,
            let at = shared.routes.firstIndex(where: { $0.id == shared.route })
        {
            let next = shared.routes[(at + 1) % shared.routes.count]
            try expect(again.demonstrateNextRoute(), "a model on several routes answers the route key")
            let turned = again.inspectorPane.shownInspector
            try expect(
                again.shownServer == next.profileID && turned?.route == next.id,
                "the next route moves the list to its server and door, with the cursor on its row: "
                    + "\(turned?.route ?? "none") for \(next.id)")
            if let content = again.contentForPicture {
                content.layoutSubtreeIfNeeded()
                try ChatChecks.picture(of: content, named: "models-route.png")
            }
        }
        again.inspectorPane.onTake?()
        try expect(
            picked.count == 2 && picked.last?.preset == nil,
            "a pick made with the ladder untouched leaves as the model alone")
        await settleQuickAsk()
        checks += try await checkHandingOver(on: host)
        return checks
    }

    /// The list a chat with the model inside this Mac hands over from: it has no server default to
    /// offer, opens on a machine with agents, and a pick there is a chat elsewhere.
    private static func checkHandingOver(on host: NSWindow) async throws -> Int {
        let model = ModelInfo(id: DeviceChat.modelID, name: DeviceChatWords.model, providerID: DeviceChat.agentID)
        let own = ModelSource(
            profileID: DeviceChat.profileID, name: DeviceChat.agentName, backend: .claudeCode, models: [model],
            isCurrent: true, allowsServerDefault: false, acceptsAnyModelID: false)
        let servers = ModelChooserDemo.sources().map {
            ModelSource(
                profileID: $0.profileID, name: $0.name, backend: $0.backend, models: $0.models, isCurrent: false,
                allowsServerDefault: $0.allowsServerDefault, acceptsAnyModelID: $0.acceptsAnyModelID)
        }
        var picked: [ModelPick] = []
        let sheet = ModelChooserSheet.present(
            on: host, sources: [own] + servers, selected: nil, quotas: [],
            aim: ChooserAim(effort: nil, agentOptions: [])
        ) { picked.append($0) }
        guard sheet.shownServer == DeviceChat.profileID, sheet.focusedRow?.selection == DeviceChat.selection else {
            throw SelfTestFailure("handing over: the list opens on \(sheet.focusedRow?.title ?? "nothing")")
        }
        sheet.showAgents()
        guard sheet.shownServer == servers.first?.profileID, sheet.focusedRow != nil else {
            throw SelfTestFailure("handing over: the list went to \(sheet.shownServer ?? "nothing")")
        }
        sheet.inspectorPane.onTake?()
        guard picked.count == 1, picked.first?.isElsewhere == true else {
            throw SelfTestFailure("handing over: the pick stayed with the model inside this Mac")
        }
        await settleQuickAsk()
        return 3
    }
}
