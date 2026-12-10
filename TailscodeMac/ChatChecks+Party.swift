import AppKit
import CodingAgentKit
import TailscodeCore

extension ChatChecks {
    private static let partyKey = "tailscode.modelParty"

    private static func partyPreset(_ provider: String, _ model: String, _ effort: PresetEffort)
        -> ModelPreset
    {
        ModelPreset(
            selection: ModelSelection(providerID: provider, modelID: model), effort: effort)
    }

    private static func settled(_ view: NSView) {
        view.layoutSubtreeIfNeeded()
        view.layoutSubtreeIfNeeded()
    }

    /// What the party's popover draws, from six held slots over the fixture fleet: six cards
    /// that say where each runs, the in-use mark on the one the chat runs and on no other, the
    /// bar that says what runs now with its ladder, a search that lists a model once and turns
    /// it between its servers, a slot filled from the list on the server it was picked on, the
    /// card's own menu, a rename, a swap, a release, and nothing overlapping or cut at the
    /// popover's width. The party is this device's, so the store is put back as it was found.
    static func party(_ expect: (Bool, String) throws -> Void) throws {
        let defaults = UserDefaults.standard
        let kept = defaults.string(forKey: partyKey)
        defer {
            if let kept {
                defaults.set(kept, forKey: partyKey)
            } else {
                defaults.removeObject(forKey: partyKey)
            }
        }
        defaults.set("[null,null,null,null,null,null]", forKey: partyKey)
        let opus = partyPreset("anthropic", "claude-opus-5", .level("high"))
        let sonnet = partyPreset("anthropic", "claude-sonnet-5", .level("low"))
        let qwen = partyPreset("ollama", "qwen3-coder:30b", .keep)
        let gemini = partyPreset("google", "gemini-3.5-pro-preview-0731", .server)
        let deepseek = partyPreset("deepseek", "deepseek-v4-pro", .level("medium"))
        let haiku = partyPreset("anthropic", "claude-haiku-4-5", .keep)
        ModelParty.replace(slot: 0, with: opus)
        ModelParty.replace(slot: 1, with: sonnet)
        ModelParty.replace(slot: 2, with: qwen)
        ModelParty.replace(slot: 3, with: gemini)
        ModelParty.replace(slot: 4, with: deepseek)
        ModelParty.replace(slot: 5, with: haiku, name: "The reviewer who reads everything twice")
        try expect(
            ModelParty.slot(5)?.name?.count == ModelParty.nameLimit,
            "a name is kept at most \(ModelParty.nameLimit) characters")

        let sources = ModelChooserDemo.sources()
        let running = opus.selection
        var effort: String? = "high"
        var taken: [PartyCard] = []
        var picked: [ModelPick] = []
        var browsed: [Int?] = []
        let model = PartyPanelModel(
            inputs: {
                PartyInputs(
                    sources: sources, model: running, effort: effort, agentOptions: [],
                    recent: ModelChooserDemo.recents)
            })
        let actions = PartyPanelActions(
            take: { taken.append($0) }, pick: { picked.append($0) }, fresh: { _ in },
            setEffort: { effort = $0 }, browse: { browsed.append($0) })
        let panel = PartyPanelView(model: model, actions: actions)
        panel.frame = NSRect(origin: .zero, size: panel.preferredSize)
        stage(panel)
        settled(panel)

        try expect(panel.cardViews.count == 6, "the party draws six cards")
        try expect(
            abs(panel.frame.width - PartyMetrics.width) < 1
                && abs(PartyMetrics.width - 684 * PartyMetrics.scale) < 4,
            "the popover is about 684 points wide at the type size in force, not \(panel.frame.width)")
        try expect(
            panel.cardViews.map(\.card.isInUse) == [true, false, false, false, false, false],
            "the in-use mark stands on the slot the chat runs and on no other")
        try expect(
            panel.cardViews[2].card.machine == sources[1].title
                && panel.cardViews[2].card.machine != nil
                && panel.cardViews[0].card.machine == nil,
            "a slot on another machine wears that machine and this machine's slot wears none")
        try expect(
            panel.cardViews.allSatisfy { view in
                view.card.isHollow || view.shownWords.contains(view.card.place)
            } && !panel.cardViews[0].card.place.isEmpty,
            "every held card says where it runs")
        try expect(
            panel.nowBar.now?.title == panel.cardViews[0].card.modelWord
                && !panel.nowBar.isHidden && panel.banner.isHidden,
            "the bar under the field says what the chat runs now")
        try expect(
            panel.nowBar.ladder.buttons.contains { $0.isOn && $0.rung.level == "high" },
            "and its ladder lights the level the chat holds")
        if let cooler = panel.nowBar.ladder.buttons.first(where: { $0.rung.level == "low" }) {
            cooler.onPress?()
            settled(panel)
            try expect(
                effort == "low"
                    && panel.nowBar.ladder.buttons.contains { $0.isOn && $0.rung.level == "low" },
                "a press on a rung sets the chat's level and the ladder follows")
            effort = "high"
            panel.refresh()
        }
        try separate(panel, expect, "a held party")
        try dumpParty(panel, "party.png")

        let size = panel.preferredSize
        panel.setQuery("sonnet")
        settled(panel)
        try expect(
            panel.showsResults && !panel.rowViews.isEmpty && panel.grid.isHidden,
            "typing lists models in place of the six")
        try expect(
            panel.preferredSize == size, "and the surface keeps its size while the list is up")
        let titles = panel.switcher.rows.map(\.title)
        try expect(
            Set(titles).count == titles.count,
            "a model several servers run is listed once: \(titles)")
        try expect(
            panel.switcher.rows.first?.slot == 1 && panel.rowViews.first?.isOn == true,
            "a model the party holds leads the list, wearing its slot, under the cursor")
        try expect(
            panel.rowViews.allSatisfy { row in
                row.wordFrames.allSatisfy { row.bounds.insetBy(dx: -1, dy: -1).contains($0) }
            },
            "no name or place in the list leaves its row")
        try expect(
            panel.hintWords.contains(Localized.text("Return: %@", panel.switcher.consequence ?? "?")),
            "the foot says what Return would do before it is pressed: \(panel.hintWords)")
        try dumpParty(panel, "party-search.png")
        panel.activateRow()
        try expect(
            taken.last?.slot == 1 && picked.isEmpty,
            "Return on a row the party holds takes its card, level and all")
        panel.setQuery("")
        settled(panel)
        try expect(!panel.showsResults && !panel.grid.isHidden, "an emptied field shows the six again")

        if let shared = panel.switcher.rows.first(where: { $0.routes.count > 1 }) {
            panel.setQuery(shared.title)
            let at = panel.switcher.rows.firstIndex { $0.id == shared.id } ?? 0
            panel.moveCursor(by: at)
            let before = panel.switcher.focused?.route.id
            panel.turnRoute(by: 1)
            try expect(
                panel.switcher.focused?.id == shared.id && panel.switcher.focused?.route.id != before,
                "Tab turns the row in focus to its next route and keeps it under the cursor")
            panel.setQuery("")
        }

        ModelParty.release(slot: 5)
        panel.reload()
        settled(panel)
        try expect(panel.cardViews[5].card.isHollow, "a released slot is hollow again")
        try separate(panel, expect, "a party with a hollow slot")
        panel.press(5)
        settled(panel)
        try expect(
            panel.mode == .fill(5) && panel.showsResults && !panel.banner.isHidden
                && panel.nowBar.isHidden
                && panel.banner.text == Localized.text("Pick a model for slot %d", 6),
            "a press on a hollow slot opens the list for that slot, and says so")
        try expect(
            panel.preferredSize == size, "asking for a model does not change the surface's size")
        try dumpParty(panel, "party-fill.png")
        panel.setQuery("haiku")
        let filed = panel.switcher.focused
        panel.activateRow()
        settled(panel)
        try expect(
            panel.mode == .party && ModelParty.slot(5)?.preset.selection == filed?.route.selection
                && ModelParty.slot(5)?.home == filed?.route.profileID && filed != nil,
            "the row taken goes into the slot, filed on the server it was picked on")
        try expect(
            panel.hintWords == Localized.text("Added to slot %d", 6),
            "and the foot says where it went")
        panel.escape()
        try expect(taken.count == 1, "nothing was taken for the chat while a slot was filled")

        let sprint = panel.cardViews[1]
        sprint.onRename?(sprint, "  Sprint   fast  ")
        try expect(
            ModelParty.slot(1)?.name == "Sprint fast"
                && panel.cardViews[1].card.title == "Sprint fast",
            "a rename is committed through the party, trimmed, and the card says it")
        sprint.onRename?(sprint, "   ")
        try expect(
            ModelParty.slot(1)?.name == nil
                && panel.cardViews[1].card.title == panel.cardViews[1].card.modelWord,
            "an emptied name gives the model's own word back")

        try cardMenu(panel, expect)

        let before0 = ModelParty.slot(0)
        let before2 = ModelParty.slot(2)
        ModelParty.swap(0, 2)
        panel.reload()
        settled(panel)
        try expect(
            ModelParty.slot(0) == before2 && ModelParty.slot(2) == before0
                && panel.cardViews[0].card.preset == before2?.preset
                && panel.cardViews[2].card.preset == before0?.preset,
            "a swap changes two slots' places and the cards follow")
        try expect(
            panel.cardViews.map(\.card.isInUse) == [false, false, true, false, false, false],
            "the in-use mark goes with the model it marks")
        ModelParty.swap(0, 2)
        panel.reload()

        let spare = partyPreset("anthropic", "claude-opus-4-8", .server)
        panel.add(spare, home: sources[0].profileID, title: "Opus 4.8")
        settled(panel)
        try expect(
            panel.mode == .room(spare, home: sources[0].profileID, title: "Opus 4.8")
                && panel.cardViews.allSatisfy(\.isAsking) && !panel.banner.isHidden,
            "with six held, one more turns the six into the question of which makes room")
        try dumpParty(panel, "party-room.png")
        let pickedBefore = picked.count
        panel.recentRows.first?.onPress?()
        try expect(
            picked.count == pickedBefore && !panel.banner.isHidden
                && panel.recentRows.allSatisfy { $0.alphaValue < 1 }
                && panel.hintWords.contains("Escape"),
            "while the six are asked, a recent model stands back and a press on it switches nothing")
        panel.press(3)
        settled(panel)
        try expect(
            panel.mode == .party && ModelParty.slot(3)?.preset == spare
                && ModelParty.slot(3)?.home == sources[0].profileID && taken.count == 1,
            "the card pressed makes room, and nothing is taken for the chat")
    }

    /// The card's own menu, where everything about a slot is changed with no mode to turn on:
    /// the level, the server it is filed on, its place among the six, and the way out.
    private static func cardMenu(
        _ panel: PartyPanelView, _ expect: (Bool, String) throws -> Void
    ) throws {
        let card = panel.cardViews[0].card
        guard let menu = panel.menu(for: card) else {
            try expect(false, "a held card has a menu")
            return
        }
        let titles = menu.items.map(\.title)
        for wanted in [
            Localized.text("In use"), Localized.text("New chat with it"), Localized.text("Rename…"),
            Localized.text("Level"), Localized.text("Move to slot"), Localized.text("Replace…"),
            Localized.text("Remove"),
        ] {
            try expect(titles.contains(wanted), "the card's menu offers “\(wanted)”: \(titles)")
        }
        try expect(
            menu.items.first?.isEnabled == false,
            "the card the chat already runs cannot be taken again")
        let levels = menu.items.first { $0.title == Localized.text("Level") }?.submenu?.items ?? []
        try expect(
            levels.filter { $0.state == .on }.count == 1,
            "the level menu checks the one level the slot holds")
        if let cooler = levels.first(where: { $0.state == .off }), let action = cooler.action {
            NSApp.sendAction(action, to: cooler.target, from: cooler)
            panel.reload()
            try expect(
                ModelParty.slot(0)?.preset.effort != card.preset?.effort,
                "a level picked from the menu is the slot's level")
            ModelParty.setEffort(slot: 0, card.preset?.effort ?? .keep)
            panel.reload()
        }
        if let shared = panel.cardViews.first(where: { $0.card.hasRoutes })?.card,
            let routes = panel.menu(for: shared)?.items
                .first(where: { $0.title == Localized.text("Runs on") })?.submenu?.items
        {
            try expect(
                routes.filter { !$0.isSeparatorItem }.count == shared.routes.count + 1
                    && routes.last?.title == Localized.text("Wherever I use it most")
                    && routes.last?.state == .on,
                "a model several servers run lists them, and follows its use until it is filed")
            let other = routes.first { $0.title != shared.server && !$0.isSeparatorItem }
            if let other, let action = other.action {
                NSApp.sendAction(action, to: other.target, from: other)
                panel.reload()
                let filed = panel.cardViews[shared.slot].card
                let checked = panel.menu(for: filed)?.items
                    .first(where: { $0.title == Localized.text("Runs on") })?.submenu?.items
                    .first(where: { $0.state == .on })?.title
                try expect(
                    ModelParty.slot(shared.slot)?.home != nil && checked == other.title,
                    "filing the slot on another server is kept and checked in its menu: \(other.title)")
                try expect(
                    filed.server == other.title
                        && filed.machine == (shared.machine == nil ? nil : other.title),
                    "a slot filed on another server is named there, while a chat that runs the model itself keeps the take and any other follows the filing")
                ModelParty.setHome(slot: shared.slot, nil)
                panel.reload()
            }
        }
    }

    private static func separate(
        _ panel: PartyPanelView, _ expect: (Bool, String) throws -> Void, _ what: String
    ) throws {
        settled(panel)
        let frames = panel.cardFrames()
        var apart = true
        for first in frames.indices {
            for second in frames.indices where second > first {
                if frames[first].intersects(frames[second]) { apart = false }
            }
        }
        try expect(apart, "\(what): no two cards overlap at \(Int(PartyMetrics.width)) points")
        try expect(
            panel.bounds.contains(panel.search.frame) && panel.bounds.contains(panel.headFrame)
                && !panel.search.frame.intersects(panel.headFrame)
                && frames.allSatisfy { !$0.intersects(panel.headFrame) },
            "\(what): the field and the bar stand above the cards, clear of them")
        try expect(
            panel.recentFrames.allSatisfy { row in
                panel.bounds.contains(row) && frames.allSatisfy { !$0.intersects(row) }
            },
            "\(what): every recent model stands inside the popover, under the cards")
        try expect(
            frames.allSatisfy { panel.bounds.contains($0) },
            "\(what): every card stands inside the popover")
        let floor = (frames + panel.recentFrames).map(\.maxY).max() ?? 0
        try expect(
            panel.footFrames.allSatisfy { panel.bounds.contains($0) && $0.minY >= floor },
            "\(what): the foot stands inside the popover, under everything else")
    }

    /// With `TAILSCODE_PARTY_OUT` set, the party drawn to a picture, so the look can be read
    /// without a screen.
    private static func dumpParty(_ panel: PartyPanelView, _ name: String) throws {
        settled(panel)
        try picture(of: panel, named: name)
    }

    /// A view drawn to a picture in the directory the environment variable names, on the theme's
    /// canvas: a popover's content and a sheet's stand on a ground their window supplies, and
    /// drawn bare they are light words on nothing. The view wears the canvas for the length of
    /// the picture and is given back as it was.
    static func picture(
        of view: NSView, named name: String, variable: String = "TAILSCODE_PARTY_OUT"
    ) throws {
        guard let directory = ProcessInfo.processInfo.environment[variable] else { return }
        let look = MacTheme.Chrome.appearance ?? view.effectiveAppearance
        view.window?.appearance = look
        view.wantsLayer = true
        let kept = view.layer?.backgroundColor
        look.performAsCurrentDrawingAppearance {
            view.layer?.backgroundColor = MacTheme.Color.canvas.cgColor
        }
        defer { view.layer?.backgroundColor = kept }
        view.layoutSubtreeIfNeeded()
        view.window?.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name))
    }
}
