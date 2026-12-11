import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

/// The pane beside the list and what drives it: the row under the cursor or a resting pointer
/// read into the inspector, the level set on its ladder, and the routes that move the list to
/// another server.
extension ModelChooserSheet {
    func wireInspector() {
        inspector.onLevel = { [weak self] level in self?.setLevel(level) }
        inspector.onRoute = { [weak self] route in self?.reveal(route) }
        inspector.onTake = { [weak self] in
            guard let self, let row = self.chooser.focused else { return }
            self.pick(row)
        }
        if onAddToParty != nil {
            inspector.onParty = { [weak self] in
                guard let self, let row = self.chooser.focused else { return }
                self.addToParty(row)
                self.syncInspector()
            }
        }
        table.onHover = { [weak self] row in self?.pointerRests(on: row) }
        if chooser.knowsTheWeek {
            inspector.onWeek = { [weak self] anchor in self?.openWeek(from: anchor) }
        }
    }

    func reading() -> ModelInspector? {
        chooser.inspector(
            effort: chooser.aim?.effort, agentOptions: chooser.aim?.agentOptions ?? [],
            contextTokens: contextTokens, quotas: quotas, context: context)
    }

    /// Reads the row in focus into the pane beside the list.
    func syncInspector() {
        let reading = reading()
        inspector.show(reading, verbs: verbs(for: reading), empty: emptyWords)
    }

    private var emptyWords: String {
        guard let row = chooser.focused else {
            return Localized.text("Walk the list to read a model here")
        }
        return row.isAuto
            ? Localized.text("The server decides: it runs whichever model its own settings name")
            : Localized.text("An id typed by hand is sent as written")
    }

    private func verbs(for reading: ModelInspector?) -> ModelInspectorPane.Verbs {
        let running = context == .chat && reading?.isRunning == true
        let take: String
        switch context {
        case .chat:
            if running {
                take = setsLevel ? Localized.text("Set the level") : Localized.text("In use")
            } else {
                take = chooser.focused.map(takeWord(for:)) ?? Localized.text("Switch to it")
            }
        default:
            take = chooser.focused.map(takeWord(for:)) ?? Localized.text("Use it")
        }
        return ModelInspectorPane.Verbs(
            take: take, canTake: !running || setsLevel,
            party: onAddToParty == nil ? nil : Localized.text("Add to party"))
    }

    /// What taking a row does here, said as the press that does it.
    func takeWord(for row: ModelChooserRow) -> String {
        switch context {
        case .chat:
            return row.pick.isElsewhere ? Localized.text("Continue there") : Localized.text("Switch to it")
        case .composer: return Localized.text("Use it")
        case .serverDefault: return Localized.text("Make it the default")
        case .branch: return Localized.text("Ask it instead")
        case .party: return Localized.text("Put it in the slot")
        }
    }

    /// The level every pick now runs at, as near as each model can take it. Told to the chooser
    /// as its aim, so each row carries the level through its own ladder.
    private func setLevel(_ level: String?) {
        setsLevel = true
        chooser.setAim(ChooserAim(effort: level, agentOptions: chooser.aim?.agentOptions ?? []))
        rebuildKeepingScroll()
    }

    func stepLevel(by delta: Int) -> Bool {
        guard let reading = reading(), reading.takesLevels else { return false }
        if let rung = reading.level(stepping: delta) { setLevel(rung.level) }
        return true
    }

    /// The list, moved to the server and door a route names with the cursor on its row.
    func reveal(_ route: ModelRoute) {
        guard chooser.reveal(route) else { return }
        field.stringValue = ""
        rebuildMachines()
        rebuild()
        revealCursor()
    }

    func turnRoute() -> Bool {
        guard let reading = reading() else { return false }
        if let next = chooser.nextRoute(after: reading) { reveal(next) }
        return true
    }

    /// How long the pointer rests on a row before the inspector reads it. A hand on its way to
    /// the pane crosses the rows between, and a pane that followed every one of them would have
    /// changed by the time the hand arrived.
    private static let hoverIntent = 0.11

    /// The pointer resting on a row reads it, as the arrows do, without picking it.
    private func pointerRests(on row: Int?) {
        guard row != hoverRow else { return }
        hoverRow = row
        hoverToken += 1
        guard let row, entries.indices.contains(row), case .row(_, let index) = entries[row],
            index != chooser.cursor
        else { return }
        let token = hoverToken
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hoverIntent) { [weak self] in
            guard let self, self.hoverToken == token else { return }
            self.chooser.focus(index)
            self.syncSelection()
            self.syncInspector()
        }
    }
}
