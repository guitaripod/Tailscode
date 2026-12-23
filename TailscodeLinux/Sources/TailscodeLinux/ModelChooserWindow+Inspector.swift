import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The chooser's pane and what drives it: the row the arrows or a resting pointer are on is
/// read into the inspector, a level set there leaves with every pick, and a route pressed there
/// moves the list to the server that route names.
extension ModelChooserWindow {
    /// The pick with the level the inspector shows for it, once the person has set one there:
    /// the model and its level leave together, as a pinned pair does, so the caller sets both.
    /// A model that takes no level, and a pick made before the ladder was touched, go as they are.
    func levelled(_ chosen: ModelPick) -> ModelPick {
        guard setsLevel, chosen.preset == nil, let selection = chosen.selection,
            let row = chooser.focused, row.selection == selection,
            row.profileID == chosen.profileID, let reading = row.reading
        else { return chosen }
        return ModelPick(
            profileID: chosen.profileID, selection: selection, isElsewhere: chosen.isElsewhere,
            serverName: chosen.serverName, modelName: chosen.modelName,
            preset: ModelPreset(
                selection: selection, effort: reading.level.map { .level($0) } ?? .server))
    }

    /// How long the pointer rests on a row before the inspector reads it. A hand on its way to
    /// the pane crosses the rows between, and a pane that followed every one of them would have
    /// changed by the time the hand arrived.
    static let hoverIntent: UInt32 = 110

    func wireAsks() {
        var asks = ModelInspectorPane.Asks()
        asks.level = { [weak self] level in Gtk.onMain { [weak self] in self?.setLevel(level) } }
        asks.route = { [weak self] route in Gtk.onMain { [weak self] in self?.reveal(route) } }
        asks.take = { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, let row = self.chooser.focused else { return }
                self.pick(row.pick)
            }
        }
        if onAddToParty != nil {
            asks.party = { [weak self] in Gtk.onMain { [weak self] in self?.addFocusedToParty() } }
        }
        inspector.asks = asks
    }

    func watchPointer() {
        Gtk.onPointer(
            list,
            move: { [weak self] x, y in Gtk.onMain { [weak self] in self?.pointerMoved(x: x, y: y) } },
            leave: { [weak self] in
                Gtk.onMain { [weak self] in
                    self?.hoverToken += 1
                    self?.hoverRow = nil
                    self?.hoverAt = nil
                }
            })
    }

    /// The pane's way onto the week, offered only while the week has no column of its own.
    func wireWeek(fromPane: Bool) {
        inspector.invalidate()
        guard fromPane, chooser.knowsTheWeek else {
            inspector.asks.week = nil
            return
        }
        inspector.asks.week = { [weak self] hold in
            Gtk.onMain { [weak self] in
                guard let self, let button = hold.widget,
                    let at = Gtk.bounds(of: button, in: self.inspector.root)
                else { return }
                self.openWeek(
                    on: self.inspector.root, x: at.x + at.width / 2, y: at.y + at.height / 2)
            }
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

    var emptyWords: String {
        guard let row = chooser.focused else {
            return Localized.text("Walk the list to read a model here")
        }
        return row.isAuto
            ? Localized.text("The server decides: it runs whichever model its own settings name")
            : Localized.text("An id typed by hand is sent as written")
    }

    func verbs(for reading: ModelInspector?) -> ModelInspectorPane.Verbs {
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
    func setLevel(_ level: String?) {
        setsLevel = true
        chooser.setAim(ChooserAim(effort: level, agentOptions: chooser.aim?.agentOptions ?? []))
        refresh(keepingScroll: true, revealingCursor: false)
    }

    func stepLevel(by delta: Int) -> Bool {
        guard let reading = reading(), reading.takesLevels else { return false }
        if let rung = reading.level(stepping: delta) { setLevel(rung.level) }
        return true
    }

    /// The list, moved to the server and door a route names with the cursor on its row.
    func reveal(_ route: ModelRoute) {
        guard chooser.reveal(route) else { return }
        if let raw = gtk_editable_get_text(op(entry)), raw.pointee != 0 {
            gtk_editable_set_text(op(entry), "")
        }
        refresh(keepingScroll: false)
    }

    func turnRoute() -> Bool {
        guard let reading = reading() else { return false }
        if let next = chooser.nextRoute(after: reading) { reveal(next) }
        return true
    }

    /// The pointer resting on a row reads it, as the arrows do, without picking it.
    func pointerMoved(x: Double, y: Double) {
        let seen = (x: x, y: y - (scrollOffset() ?? 0))
        if let last = hoverAt, abs(last.x - seen.x) < 1, abs(last.y - seen.y) < 1 { return }
        hoverAt = seen
        let row = rowIndex(atY: y)
        guard row != hoverRow else { return }
        hoverRow = row
        hoverToken += 1
        guard let row, row != chooser.cursor else { return }
        let token = hoverToken
        Gtk.after(Self.hoverIntent) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.hoverToken == token else { return }
                self.inspect(row)
            }
        }
    }

    func rowIndex(atY y: Double) -> Int? {
        for (index, hold) in rowWidgets.enumerated() {
            guard let widget = hold.widget, let bounds = Gtk.bounds(of: widget, in: list) else {
                continue
            }
            if y < bounds.y { return nil }
            if y < bounds.y + bounds.height { return index }
        }
        return nil
    }

    /// Moves the cursor to a row without rebuilding the list under the pointer that asked.
    func inspect(_ index: Int) {
        guard index < rowWidgets.count, index != chooser.cursor else { return }
        isTouched = true
        let before = chooser.cursor
        chooser.focus(index)
        moveFocusMark(from: before)
        syncInspector()
    }

    /// Moves the focus mark from the row that wore it to the cursor's row. A walk changes nothing
    /// else a row draws, so the rows already on screen are kept rather than rebuilt.
    func moveFocusMark(from before: Int) {
        guard before != chooser.cursor else { return }
        if before < rowWidgets.count, let old = rowWidgets[before].widget {
            gtk_widget_remove_css_class(old, "row-focused")
        }
        if chooser.cursor < rowWidgets.count, let now = rowWidgets[chooser.cursor].widget {
            gtk_widget_add_css_class(now, "row-focused")
        }
    }
}
