import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// The party, built over the demo fleet in a real popover: the one the chat runs wears its
    /// marker and its ring, the arrows walk from card to card, typing lists a model once and puts
    /// the list where the six were without the surface growing, a card's panel opens beside it, a
    /// name is kept and an emptied one given back, two cards swap and one moves, a level steps
    /// through the model's own and round to the server's, a hollow slot is filled from the list
    /// on the server the row names, a seventh model asks which slot makes room, and at the
    /// popover's own width no card sits on another. The device's own party is put aside while
    /// this runs and put back after.
    static func checkPartyCards() throws -> Int {
        guard gtk_init_check() != 0 else { return 0 }
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("party: \(label)") }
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
        PartyDemo.seed()
        defer {
            PartyDemo.restore()
            SettingsFile.capture()
        }

        let cards = PartyDemo.inputs().cards
        try expect(cards.count == 6, "six cards are read, filled or hollow: \(cards.count)")
        try expect(
            cards.map(\.isHollow) == [false, false, false, false, false, true],
            "five slots are held and the sixth is hollow: \(PartyDemo.summary(cards))")
        try expect(
            cards.map(\.isInUse) == [true, false, false, false, false, false],
            "the slot the chat runs is the one marked in use")
        try expect(cards[2].machine != nil, "a slot on another machine wears that machine")

        let levels = ["low", "medium", "high"]
        try expect(
            PartyEdits.nextLevel(after: .level("low"), options: levels) == .level("medium")
                && PartyEdits.nextLevel(after: .level("high"), options: levels) == .server
                && PartyEdits.nextLevel(after: .server, options: levels) == .level("low")
                && PartyEdits.nextLevel(after: .keep, options: levels) == .level("low")
                && PartyEdits.nextLevel(after: .server, options: []) == nil,
            "a ball steps low, medium, high, the server's choice and round again; a model with no levels does not move")

        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(UnsafeMutableRawPointer(window)), 640, 520)
        let host = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_window_set_child(ptr(UnsafeMutableRawPointer(window)), host)
        defer { gtk_window_destroy(ptr(UnsafeMutableRawPointer(window))) }
        let party = PartyPopover(hooks: PartyDemo.hooks { _ in })
        let shell = party.prepare()
        defer { party.retire() }
        gtk_box_append(ptr(host), shell)
        gtk_window_present(ptr(UnsafeMutableRawPointer(window)))
        pump(0.5)
        guard let grid = party.gridView else { throw SelfTestFailure("party: the popover drew no grid") }
        var least: Int32 = 0
        var natural: Int32 = 0
        var ignoredA: Int32 = 0
        var ignoredB: Int32 = 0
        gtk_widget_measure(
            shell, GTK_ORIENTATION_HORIZONTAL, -1, &least, &natural, &ignoredA, &ignoredB)
        try expect(
            least == PartyPopover.width && natural == PartyPopover.width,
            "the popover is one width, whatever its cards and rows say: \(least) to \(natural)")

        func boxes() throws -> [(x: Double, y: Double, width: Double, height: Double)] {
            try grid.views.map { view in
                guard let body = view.anchor, let found = Gtk.bounds(of: body, in: grid.widget)
                else { throw SelfTestFailure("party: a card has no place in the grid") }
                return found
            }
        }
        func overlaps(_ one: (x: Double, y: Double, width: Double, height: Double),
            _ other: (x: Double, y: Double, width: Double, height: Double)) -> Bool {
            one.x < other.x + other.width - 0.5 && other.x < one.x + one.width - 0.5
                && one.y < other.y + other.height - 0.5 && other.y < one.y + one.height - 0.5
        }
        func clear(_ label: String) throws {
            let placed = try boxes()
            for (index, one) in placed.enumerated() {
                try expect(
                    one.width >= 205 && one.height >= 101,
                    "\(label): card \(index + 1) is at least 206 by 102: \(one.width) by \(one.height)")
                for other in placed[(index + 1)...] {
                    try expect(!overlaps(one, other), "\(label): no card sits on another")
                }
            }
        }
        try clear("taking")

        let first = grid.views[0]
        try expect(
            first.noteWords == Localized.text("in use"),
            "the card in use says so at its foot: \(first.noteWords ?? "nil")")
        try expect(
            grid.views[1].noteWords == nil, "the others say nothing there: \(grid.views[1].noteWords ?? "nil")")
        try expect(
            !party.currentCards[0].place.isEmpty && party.currentCards[0].level == "high",
            "a card says where it runs and how hard: \(party.currentCards[0].place), \(party.currentCards[0].level ?? "nil")")
        try expect(
            first.anchor.map { gtk_widget_has_css_class($0, "party-card-use") != 0 } ?? false
                && grid.views[1].anchor.map { gtk_widget_has_css_class($0, "party-card-use") == 0 } ?? false,
            "only the card in use wears the ring")

        gtk_widget_grab_focus(first.anchor!)
        pump(0.1)
        _ = gtk_widget_child_focus(shell, GTK_DIR_RIGHT)
        pump(0.1)
        try expect(grid.focused?.slot == 1, "the right arrow moves the focus to the next card: \(grid.focused?.slot ?? -1)")
        _ = gtk_widget_child_focus(shell, GTK_DIR_DOWN)
        pump(0.1)
        try expect(grid.focused?.slot == 4, "the down arrow moves it to the card below: \(grid.focused?.slot ?? -1)")

        var heightBefore: Int32 = 0
        var heightAfter: Int32 = 0
        gtk_widget_measure(
            shell, GTK_ORIENTATION_VERTICAL, PartyPopover.width, &least, &heightBefore, &ignoredA,
            &ignoredB)
        party.setQuery("son")
        pump(0.2)
        try expect(party.showsList, "typing puts the list where the six were")
        try expect(
            party.switcher?.rows.first?.title.contains("Sonnet") == true,
            "and the list answers the query: \(party.switcher?.rows.map(\.title) ?? [])")
        try expect(
            Set(party.switcher?.rows.map(\.id) ?? []).count == party.switcher?.rows.count,
            "a model several machines run is listed once")
        try expect(
            party.hintWords.hasPrefix("Enter: "),
            "the foot says what Enter would do to the row in focus: \(party.hintWords)")
        gtk_widget_measure(
            shell, GTK_ORIENTATION_VERTICAL, PartyPopover.width, &least, &heightAfter, &ignoredA,
            &ignoredB)
        try expect(
            heightAfter == heightBefore,
            "the list takes the room the six had, so the surface never has to grow: \(heightBefore) then \(heightAfter)")
        party.setQuery("")
        pump(0.2)
        try expect(!party.showsList, "an emptied field gives the six back")

        party.actions.menu(1, false)
        pump(0.3)
        var panel: UnsafeMutablePointer<GtkWidget>?
        var child = gtk_widget_get_first_child(grid.views[1].cell)
        while let found = child {
            if gtk_widget_has_css_class(found, "party-menu") != 0 { panel = found }
            child = gtk_widget_get_next_sibling(found)
        }
        try expect(panel != nil, "a card's panel opens beside the card")
        if let panel { gtk_popover_popdown(ptr(panel)) }
        pump(0.2)

        party.actions.rename(1, "Prime")
        pump(0.2)
        try expect(ModelParty.slot(1)?.name == "Prime", "a name given to a card is kept: \(ModelParty.slot(1)?.name ?? "nil")")
        try expect(party.currentCards[1].title == "Prime", "and the card wears it")
        try expect(
            party.currentCards[1].place.hasPrefix("Sonnet"),
            "a named card leads its place with the model: \(party.currentCards[1].place)")
        party.actions.rename(1, nil)
        pump(0.2)
        try expect(ModelParty.slot(1)?.name == nil, "an emptied name is no name")
        try expect(
            party.currentCards[1].title == "Sonnet",
            "and the card gives the model's own word back: \(party.currentCards[1].title)")

        let daily = ModelParty.slot(0)?.preset
        let local = ModelParty.slot(2)?.preset
        party.actions.swap(0, 2)
        pump(0.2)
        try expect(
            ModelParty.slot(0)?.preset == local && ModelParty.slot(2)?.preset == daily,
            "two cards swap places")
        try expect(
            party.currentCards[2].title == "Daily" && party.currentCards[0].title == "Local",
            "and the names go with them")
        party.actions.swap(0, 2)
        pump(0.2)
        PartyEdits.move(0, to: 2)
        pump(0.2)
        try expect(
            party.currentCards.prefix(3).map(\.title) == ["Sonnet", "Local", "Daily"],
            "a card moved to a place takes it and the ones between close up: \(PartyDemo.summary(party.currentCards))")
        PartyEdits.move(2, to: 0)
        pump(0.2)

        party.actions.stepLevel(0)
        pump(0.1)
        try expect(ModelParty.slot(0)?.preset.effort == .server, "a ball on high steps to the server's choice")
        party.actions.stepLevel(0)
        pump(0.1)
        try expect(ModelParty.slot(0)?.preset.effort == .level("low"), "and from there round to low")
        party.actions.stepLevel(2)
        pump(0.1)
        try expect(
            ModelParty.slot(2)?.preset.effort == .keep, "a model with no levels does not move")

        party.actions.release(1)
        pump(0.3)
        try expect(ModelParty.slot(1) == nil && party.currentCards[1].isHollow, "a released slot goes hollow")
        try clear("after a release")

        party.actions.activate(1)
        pump(0.2)
        try expect(
            party.mode == .fill(1) && party.showsList,
            "a hollow card opens the list, aimed at its slot")
        party.setQuery("haiku")
        pump(0.2)
        let offeredRow = party.switcher?.focused
        party.activateRow()
        pump(0.3)
        try expect(
            ModelParty.slot(1)?.preset.selection == offeredRow?.route.selection
                && ModelParty.slot(1)?.home == offeredRow?.route.profileID && offeredRow != nil,
            "the row taken fills the slot, filed on the server it names: \(String(describing: ModelParty.slot(1)))")
        try expect(
            party.mode == .browse && !party.showsList && party.hintWords == Localized.text("Added to slot %d", 2),
            "and the six come back saying so: \(party.hintWords)")
        party.actions.release(1)
        pump(0.2)

        let inputs = PartyDemo.inputs()
        let sonnet = ModelSelection(providerID: "anthropic", modelID: "claude-sonnet-5")
        let carried = PartyEdits.preset(
            for: ModelPick(profileID: "arch", selection: sonnet, isElsewhere: false, serverName: ""),
            inputs: inputs)
        try expect(
            carried == ModelPreset(selection: sonnet, effort: .level("high")),
            "a model offered to the party takes the level this chat holds, carried onto its own: \(String(describing: carried))")
        let paired = ModelPreset(selection: sonnet, effort: .level("low"))
        try expect(
            PartyEdits.preset(
                for: ModelPick(
                    profileID: "arch", selection: sonnet, isElsewhere: false, serverName: "",
                    preset: paired), inputs: inputs) == paired,
            "a pinned pair keeps its own level")
        let qwen = ModelSelection(providerID: "ollama", modelID: "qwen3-coder:30b")
        try expect(
            PartyEdits.preset(
                for: ModelPick(profileID: "macbook", selection: qwen, isElsewhere: true, serverName: "macbook"),
                inputs: inputs)?.effort == .server,
            "a model with no levels is kept at the server's choice")

        let tell = Told()
        PartyRoom.offer(carried!, on: host, inputs: inputs) { tell.say($0) }
        let told = tell.words
        try expect(
            told == [Localized.text("Added to slot %d", 2)] && ModelParty.presets().contains(carried!),
            "offering a model puts it in the first hollow slot and says which: \(told)")
        let haiku = ModelPreset(
            selection: ModelSelection(providerID: "anthropic", modelID: "claude-haiku-4-5"),
            effort: .server)
        try expect(PartyEdits.place(haiku) == .placed(5), "the last hollow slot takes the next model")
        try expect(PartyEdits.place(haiku) == .placed(5), "and the same model at the same level is never placed twice")
        let spare = ModelPreset(selection: qwen, effort: .server)
        PartyRoom.offer(spare, on: host, inputs: inputs) { tell.say($0) }
        pump(0.1)
        try expect(
            !ModelParty.presets().contains(spare) && tell.words.count == 1,
            "offering a seventh model to six held changes nothing until one is chosen to make room")
        party.add(spare, home: "macbook", title: "Qwen")
        pump(0.2)
        try expect(
            party.mode == .room(spare, home: "macbook", title: "Qwen"),
            "the party asks which slot makes room when it is offered a seventh")
        try expect(
            !party.recentsTakePresses,
            "while the six are asked, the recent models stand back and take no press")
        party.actions.activate(5)
        pump(0.2)
        try expect(
            ModelParty.slot(5)?.preset == spare && ModelParty.slot(5)?.home == "macbook"
                && party.mode == .browse && party.recentsTakePresses,
            "and the card pressed is the one replaced, the recent models back in reach")

        party.retire()
        gtk_box_remove(ptr(host), shell)
        PartyDemo.seed()
        let stranded = PartyPopover(hooks: PartyDemo.hooks(onlyOn: ["arch"]) { _ in })
        let strandedShell = stranded.prepare()
        defer { stranded.retire() }
        gtk_box_append(ptr(host), strandedShell)
        pump(0.5)
        try expect(
            stranded.currentCards.contains { $0.isAway },
            "slots no machine here runs are away: \(PartyDemo.summary(stranded.currentCards))")
        var leastAway: Int32 = 0
        var naturalAway: Int32 = 0
        gtk_widget_measure(
            strandedShell, GTK_ORIENTATION_HORIZONTAL, -1, &leastAway, &naturalAway, &ignoredA,
            &ignoredB)
        try expect(
            naturalAway == PartyPopover.width,
            "away cards and their long words wrap rather than widen the popover: \(naturalAway)")

        claims += try checkPartyPill(pump: pump)
        claims += try checkChooserInspector(pump: pump)
        return claims
    }

    /// The pane beside the full list: it reads the row in focus, lists every server that runs the
    /// model, and its two keys set the level a pick carries and walk those servers.
    private static func checkChooserInspector(pump: (Double) -> Void) throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("chooser inspector: \(label)") }
            claims += 1
        }
        let picked = Picked()
        ModelChooserWindow.present(
            sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, parent: nil,
            quotas: ModelChooserDemo.quotas(), recents: ModelChooserDemo.recents,
            aim: ChooserAim(effort: "high", agentOptions: [])
        ) { pick in picked.pick = pick }
        defer { ModelChooserWindow.dismissOpen() }
        pump(0.4)
        guard let first = ModelChooserWindow.openInspector else {
            throw SelfTestFailure("chooser inspector: the pane read nothing for the running model")
        }
        try expect(
            first.isRunning && first.id == ModelChooserDemo.selected.rawValue,
            "it opens on the model the chat runs: \(first.id)")
        let servers = Set(first.routes.map(\.profileID))
        try expect(
            first.routes.count >= 2 && servers.count >= 2,
            "a model more than one server runs lists every one of them: \(first.routes.map(\.place))")
        try expect(
            first.routes.first { $0.id == first.route }?.isCurrent == true,
            "and the row's own server is the one lit: \(String(describing: first.route))")
        try expect(first.rung == "high", "the ladder shows the level the chat holds: \(String(describing: first.rung))")

        let control = KeyChord.controlMask
        ModelChooserWindow.pressOpen(keyval: Keymap.down, state: control)
        pump(0.2)
        try expect(
            ModelChooserWindow.openInspector?.rung == "medium",
            "Ctrl+Down cools the level a pick will run at: \(String(describing: ModelChooserWindow.openInspector?.rung))")

        let start = ModelChooserWindow.openMachine
        var seen: [String] = [first.route ?? ""]
        for _ in 1..<first.routes.count {
            ModelChooserWindow.pressOpen(keyval: UInt32(UInt8(ascii: "r")), state: control)
            pump(0.2)
            seen.append(ModelChooserWindow.openInspector?.route ?? "")
        }
        try expect(
            Set(seen) == Set(first.routes.map(\.id)),
            "Ctrl+R walks every route the model has: \(seen)")
        try expect(
            ModelChooserWindow.openMachine != start,
            "and the list follows to the other server: \(String(describing: ModelChooserWindow.openMachine))")
        ModelChooserWindow.pressOpen(keyval: UInt32(UInt8(ascii: "r")), state: control)
        pump(0.2)
        try expect(
            ModelChooserWindow.openInspector?.route == first.route
                && ModelChooserWindow.openMachine == start
                && ModelChooserWindow.openInspector?.rung == "medium",
            "it comes round to where it started, still at the level the ladder was set to: \(String(describing: ModelChooserWindow.openInspector?.route)) \(String(describing: ModelChooserWindow.openInspector?.rung))")

        ModelChooserWindow.pressOpen(keyval: Keymap.enter)
        pump(0.2)
        try expect(
            picked.pick?.selection == ModelChooserDemo.selected
                && picked.pick?.preset?.effort == .level("medium"),
            "Enter takes the model with the level the ladder showed: \(String(describing: picked.pick?.preset))")
        return claims
    }

    /// The party on the real pill, pressed the way a person presses it: every press after a take,
    /// after the dial beside it was put away, after a fill and after another press opens it at
    /// once, never needing a second.
    private static func checkPartyPill(pump: (Double) -> Void) throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("party pill: \(label)") }
            claims += 1
        }
        PartyDemo.seed()
        let heard = Told()
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(UnsafeMutableRawPointer(window)), 900, 760)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        let spacer = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_vexpand(spacer, 1)
        gtk_box_append(ptr(column), spacer)
        gtk_window_set_child(ptr(UnsafeMutableRawPointer(window)), column)
        defer { gtk_window_destroy(ptr(UnsafeMutableRawPointer(window))) }
        let party = PartyPopover(hooks: PartyDemo.hooks { heard.say($0) })
        let pill = DialPill(
            dial: ModelDialPopover(
                makeState: {
                    ModelDialState(
                        sources: [], selected: nil, effort: nil, options: [], modelWord: "")
                }, onPick: { _, _, _ in }, onEffort: { _ in }, onOpenCatalog: {}),
            party: party, onStep: { _ in })
        gtk_widget_set_halign(pill.button, GTK_ALIGN_START)
        gtk_box_append(ptr(column), pill.button)
        gtk_window_present(ptr(UnsafeMutableRawPointer(window)))
        pump(0.4)

        func isOpen() -> Bool { gtk_widget_get_mapped(party.popover) != 0 }
        func press() {
            _ = gtk_widget_activate(pill.button)
            pump(0.3)
        }

        press()
        pump(0.4)
        try expect(isOpen(), "the first press opens the party")
        try expect(party.gridView?.views.count == 6, "with its six cards drawn")
        press()
        try expect(!isOpen(), "a press on the open pill closes it")
        press()
        try expect(isOpen(), "and the next press opens it again, in one press")

        party.actions.activate(1)
        pump(0.3)
        try expect(
            !isOpen() && heard.words.last?.hasPrefix("take slot=2") == true,
            "a card taken puts the popover away and names the slot: \(heard.words)")
        press()
        try expect(isOpen(), "and the press after a take opens the party in one press")

        party.close()
        pump(0.15)
        pill.openDial()
        pump(0.3)
        try expect(gtk_widget_get_mapped(pill.dial.popover) != 0, "the dial opens beside the pill")
        gtk_popover_popdown(ptr(pill.dial.popover))
        pump(0.15)
        press()
        try expect(isOpen(), "and the press after the dial is put away opens the party in one press")

        party.actions.activate(5)
        pump(0.3)
        try expect(
            isOpen() && party.mode == .fill(5) && party.showsList,
            "a hollow card keeps the party open and turns it to the list for that slot")
        party.setQuery("zzzz-no-such-model")
        pump(0.3)
        try expect(isOpen(), "and a search that fills and empties the list never closes the surface")
        party.close()
        pump(0.15)
        pill.open()
        pump(0.4)
        try expect(isOpen() && party.mode == .browse, "opening the party again starts from the six")
        press()
        try expect(!isOpen(), "and a press closes it")
        pill.open()
        pump(0.4)
        try expect(isOpen(), "a second programmatic open stays open as well")
        party.close()
        pump(0.15)
        PartyDemo.restore()
        return claims
    }
}

private final class Picked: @unchecked Sendable {
    var pick: ModelPick?
}

private final class Told: @unchecked Sendable {
    private(set) var words: [String] = []
    func say(_ text: String) { words.append(text) }
}
