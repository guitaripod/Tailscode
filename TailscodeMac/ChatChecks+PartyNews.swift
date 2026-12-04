import AppKit
import CodingAgentKit
import TailscodeCore

extension ChatChecks {
    /// Catalog news at the head of the party over the fixture fleet: three lines with their
    /// presses, the panel taller by the strip and no taller, the spark out once the party is
    /// shown, Add to party filling the hollow slot and taking its line away, a close taking a line
    /// away for good, and the strip gone with the panel shorter once nothing is left to say. The
    /// device's party and news are put back as they were found.
    static func partyNews(_ expect: (Bool, String) throws -> Void) throws {
        let defaults = UserDefaults.standard
        let partyKey = "tailscode.modelParty"
        let kept = defaults.string(forKey: partyKey)
        ModelNewsDemo.plant()
        defer {
            ModelNewsDemo.restore()
            if let kept { defaults.set(kept, forKey: partyKey) } else { defaults.removeObject(forKey: partyKey) }
        }
        defaults.set("[null,null,null,null,null,null]", forKey: partyKey)
        ModelParty.replace(
            slot: 0,
            with: ModelPreset(
                selection: ModelSelection(providerID: "anthropic", modelID: "claude-opus-5"),
                effort: .level("high")))
        ModelParty.replace(
            slot: 4,
            with: ModelPreset(
                selection: ModelSelection(providerID: "google", modelID: "gemini-3.5-pro-preview-0731"),
                effort: .server))
        try expect(ModelNews.hasUnseen(), "the pill's spark is lit before the party is shown")

        let sources = ModelChooserDemo.sources()
        var picked: [ModelPick] = []
        var filled: [Int?] = []
        let model = PartyPanelModel(
            inputs: {
                PartyInputs(
                    sources: sources, model: ModelChooserDemo.selected, effort: "high",
                    agentOptions: [], recent: ModelChooserDemo.recents)
            })
        let actions = PartyPanelActions(
            take: { _ in }, pick: { picked.append($0) }, fresh: { _ in },
            setEffort: { _ in }, browse: { filled.append($0) })
        let panel = PartyPanelView(model: model, actions: actions)
        panel.frame = NSRect(origin: .zero, size: panel.preferredSize)
        stage(panel)
        panel.layoutSubtreeIfNeeded()

        try expect(!ModelNews.hasUnseen(), "showing the party puts the spark out")
        try expect(
            !panel.news.isHidden && panel.news.lines.map(\.title) == ["GLM-5 Air", "Kimi K3", "Gemini 3.5 Pro"],
            "the strip draws three lines: \(panel.news.lines.map(\.title))")
        try expect(
            panel.news.lines.map(\.detail) == [
                "New on arch · newer than GLM-4.6 Air", "Replaces Kimi K2.5 on arch",
                "Gone from arch · slot 5 ran it",
            ], "each line says what happened where")
        try expect(
            panel.news.frame.minY > panel.nowBar.frame.maxY && panel.grid.frame.minY > panel.news.frame.maxY,
            "the strip stands between what runs now and the six")
        let tall = panel.preferredSize.height
        try picture(of: panel, named: "party-news.png")

        panel.pressNews(panel.news.lines[0], panel.news.lines[0].secondary!.action)
        panel.frame.size = panel.preferredSize
        panel.layoutSubtreeIfNeeded()
        try expect(
            ModelParty.slot(1)?.preset.selection.modelID == "glm-5-air",
            "Add to party fills the first hollow slot")
        try expect(panel.news.lines.count == 2, "and the line goes")
        try expect(panel.preferredSize.height < tall, "the panel is shorter by the line")

        panel.pressNews(panel.news.lines[1], panel.news.lines[1].primary!.action)
        try expect(
            filled.isEmpty && panel.mode == .fill(4) && panel.news.lines.count == 1,
            "Pick another opens the list for slot 5 in place")
        ModelNews.dismiss(panel.news.lines[0].id)
        panel.frame.size = panel.preferredSize
        panel.layoutSubtreeIfNeeded()
        try expect(panel.news.isHidden && panel.news.lines.isEmpty, "with nothing to say the strip is gone")
        return
    }
}
