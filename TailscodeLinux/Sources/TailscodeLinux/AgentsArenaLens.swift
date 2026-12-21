import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The Agents window's Arena lens: every agent the tower watches as a fighter on a stage the GPU
/// draws, each move the work it is doing and its health the share of its window left, with the
/// roster over it holding the approvals and the stands holding every other running agent. A press
/// on a fighter or a card puts its peek in the inspector. It reads its own wall from the boards the
/// window is handed and draws only while the lens is showing and the window can be seen.
final class AgentsArenaLens: @unchecked Sendable {
    let widget = gtk_overlay_new()!
    let stage = AgentsArenaStage()
    var onSelect: ((String) -> Void)?
    var onOpenChat: ((String) -> Void)?

    private let chrome = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
    private let headline = Gtk.label("", css: "agents-arena-headline", selectable: false)
    private let scroller = gtk_scrolled_window_new()!
    private let roster = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
    private let more = Gtk.word("", css: "agents-arena-more")
    private let actions: AgentsActions
    private let select: @Sendable (String) -> Void
    private var cards: [String: AgentsArenaCard] = [:]
    private var seatCards: [String: AgentsArenaCard] = [:]
    private var shown: [ArenaCard] = []
    private var seated: [WallChip] = []
    private(set) var wall = AgentWall.empty
    private var previous: AgentWall?
    private(set) var board = AgentBoard.empty
    private(set) var isLive = false
    private var isVisible = true
    private var wantsLive = false
    private var scriptToken = 0
    private(set) var selected: String?

    /// Whether the fight is the demo world's scripted cast rather than the boards it is handed.
    var isScripted = false

    /// The least room the roster keeps over the ground: its headline, a card and a two-line ask.
    static let reserve = 236.0

    init(actions: AgentsActions, select: @escaping @Sendable (String) -> Void) {
        self.actions = actions
        self.select = select
        Gtk.addClass(widget, "agents-arena")
        gtk_overlay_set_child(op(widget), stage.widget)
        gtk_widget_set_valign(chrome, GTK_ALIGN_START)
        gtk_widget_set_halign(chrome, GTK_ALIGN_FILL)
        Gtk.margins(chrome, top: 14, bottom: 0, leading: 16, trailing: 16)
        gtk_box_append(ptr(chrome), headline)
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_AUTOMATIC, GTK_POLICY_NEVER)
        gtk_scrolled_window_set_propagate_natural_height(op(scroller), 1)
        gtk_scrolled_window_set_child(op(scroller), roster)
        gtk_widget_set_halign(roster, GTK_ALIGN_START)
        gtk_widget_set_valign(roster, GTK_ALIGN_START)
        tailscode_set_accessible_label(roster, Localized.text("Fighters"))
        gtk_box_append(ptr(roster), more)
        gtk_widget_set_visible(more, 0)
        gtk_box_append(ptr(chrome), scroller)
        gtk_overlay_add_overlay(op(widget), chrome)
        gtk_widget_set_visible(scroller, 0)
        gtk_widget_set_visible(headline, 0)
        stage.onHUD = { [weak self] hud in self?.show(hud) }
        Gtk.onPressCapture(stage.widget) { [weak self] x, y in
            Gtk.onMain { [weak self] in
                guard let self, let key = stage.fighter(at: x, y) else { return }
                onSelect?(key)
            }
        }
        Gtk.onAreaResize(stage.widget) { [weak self] _, _ in
            Gtk.onMain { [weak self] in self?.resized() }
        }
        paint()
    }

    /// Draws while the lens shows and the window can be seen; lets the GPU and the clock rest otherwise.
    func setLive(_ on: Bool) {
        wantsLive = on
        settleLive()
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        settleLive()
    }

    private func settleLive() {
        let on = wantsLive && isVisible
        guard on != isLive else { return }
        isLive = on
        if on {
            stage.start()
            if isScripted { startScript() } else { reread() }
        } else {
            scriptToken += 1
            stage.stop()
        }
    }

    func apply(board next: AgentBoard) {
        guard !isScripted else { return }
        board = next
        guard isLive else { return }
        reread()
    }

    /// A second passed: the wall's ages and the cooling of what ended move with it.
    func tick(now: Date) {
        for card in cards.values { card.tick(now: now) }
        guard isLive, !isScripted else { return }
        reread()
    }

    /// The theme changed, or the desk's mind about motion did.
    func paint() {
        stage.paint(palette: MatrixTheme.palette(for: Preferences.themeID, dark: true))
        stage.hold(still: !RepeatingMotion.deskAllows)
    }

    /// The answers on a card moved on.
    func refresh(key: String) {
        cards[key]?.refreshAnswers()
    }

    /// Lights the card of the agent whose peek is open.
    func select(key: String?) {
        selected = key
        for (id, card) in cards { card.isSelected = id == key }
        for (id, card) in seatCards { card.isSelected = id == key }
    }

    /// Every card's id in the order they stand, fighters then the stands.
    var order: [String] { shown.map(\.id) + seated.map(\.id) }

    /// The fighters' cards in the order they stand.
    var cardViews: [AgentsArenaCard] { shown.compactMap { cards[$0.id] } }

    /// The seats in the stands, after the fighters.
    var seatViews: [AgentsArenaCard] { seated.compactMap { seatCards[$0.id] } }

    /// How tall the headline and the roster stand over the stage, for a check that the ground keeps below them.
    var chromeHeight: Double { Double(gtk_widget_get_height(chrome)) + 14 }

    var headlineText: String { gtk_label_get_text(op(headline)).map { String(cString: $0) } ?? "" }

    /// The arrows walk the roster, Return opens the chat of the one selected.
    func handleKey(keyval: UInt32) -> Bool {
        let keys = order
        switch keyval {
        case Keymap.left, Keymap.right:
            guard !keys.isEmpty else { return false }
            let step = keyval == Keymap.right ? 1 : -1
            let at = selected.flatMap { keys.firstIndex(of: $0) }
            let next = at.map { ($0 + step + keys.count) % keys.count } ?? (step > 0 ? 0 : keys.count - 1)
            onSelect?(keys[next])
            return true
        case Keymap.enter, Keymap.keypadEnter:
            guard let selected else { return false }
            onOpenChat?(selected)
            return true
        default:
            return false
        }
    }

    private func resized() {
        settleChromeTop()
        guard isLive, !isScripted else { return }
        reread()
    }

    private func reread() {
        let width = Double(gtk_widget_get_width(stage.widget)), height = Double(gtk_widget_get_height(stage.widget))
        let aspect = height > 0 ? width / height : 1.5
        let next = AgentWall.read(
            board: board, hour: nil, now: Date(), aspect: aspect, gridAspect: aspect, pages: false, previous: previous)
        previous = next
        take(next)
    }

    func take(_ next: AgentWall) {
        wall = next
        stage.show(next)
        let stands = ArenaStands.seats(next)
        seats(stands.seats, more: stands.more)
        let now = Date()
        for card in shown { cards[card.id]?.configure(card, ask: board.needsYou.first { $0.id == card.id }, now: now) }
        settleChromeTop()
    }

    private func startScript() {
        scriptToken += 1
        beat(0, token: scriptToken)
    }

    private func beat(_ count: Int, token: Int) {
        guard token == scriptToken, isLive else { return }
        let now = Date()
        board = AgentDemo.arenaBoard(now: now, beat: count)
        take(AgentDemo.arenaWall(now: now, beat: count))
        Gtk.after(UInt32(AgentDemo.arenaBeat * 1000)) { [weak self] in
            Gtk.onMain { [weak self] in self?.beat(count + 1, token: token) }
        }
    }

    private func show(_ hud: ArenaHUD) {
        AgentsParts.setText(headline, hud.headline)
        AgentsParts.setVisible(headline, !hud.headline.isEmpty)
        let ordered = hud.roster.sorted { a, b in a.needsYou != b.needsYou ? a.needsYou : a.slot < b.slot }
        let reorder = ordered.map(\.id) != shown.map(\.id)
        let live = Set(ordered.map(\.id))
        for (id, card) in cards where !live.contains(id) {
            gtk_box_remove(ptr(roster), card.widget)
            cards[id] = nil
        }
        shown = ordered
        let now = Date()
        for card in ordered {
            let view = cards[card.id] ?? make(card.id)
            view.configure(card, ask: board.needsYou.first { $0.id == card.id }, now: now)
            view.isSelected = card.id == selected
        }
        if reorder { restack() }
        settleVisibility()
        settleChromeTop()
    }

    private func seats(_ chips: [WallChip], more count: Int) {
        AgentsParts.setText(more, ArenaStands.more(count) ?? "")
        AgentsParts.setVisible(more, count > 0)
        guard chips != seated else { return settleVisibility() }
        let reorder = chips.map(\.id) != seated.map(\.id)
        let live = Set(chips.map(\.id))
        for (id, card) in seatCards where !live.contains(id) {
            gtk_box_remove(ptr(roster), card.widget)
            seatCards[id] = nil
        }
        seated = chips
        for chip in chips {
            let view = seatCards[chip.id] ?? makeSeat(chip.id)
            view.configure(seat: chip)
            view.isSelected = chip.id == selected
        }
        if reorder { restack() }
        settleVisibility()
    }

    /// Puts the cards in order: fighters, then the stands, then the count of the rest.
    private func restack() {
        var previous: UnsafeMutablePointer<GtkWidget>?
        for view in cardViews.map(\.widget) + seatViews.map(\.widget) + [more] {
            gtk_box_reorder_child_after(ptr(roster), view, previous)
            previous = view
        }
    }

    private func settleVisibility() {
        AgentsParts.setVisible(scroller, !shown.isEmpty || !seated.isEmpty)
    }

    /// Keeps the ground below the roster: at least a card with a two-line ask, more while a taller
    /// ask stands on it.
    private func settleChromeTop() {
        var minimum: Int32 = 0, natural: Int32 = 0, ignoredA: Int32 = 0, ignoredB: Int32 = 0
        gtk_widget_measure(chrome, GTK_ORIENTATION_VERTICAL, -1, &minimum, &natural, &ignoredA, &ignoredB)
        stage.chromeTop = max(Self.reserve, Double(natural) + 22)
    }

    private func make(_ id: String) -> AgentsArenaCard {
        let view = AgentsArenaCard(actions: actions, select: select)
        view.onPeek = { [weak self] in self?.onSelect?(id) }
        cards[id] = view
        gtk_box_prepend(ptr(roster), view.widget)
        return view
    }

    private func makeSeat(_ id: String) -> AgentsArenaCard {
        let view = AgentsArenaCard(actions: actions, select: select)
        view.onPeek = { [weak self] in self?.onSelect?(id) }
        seatCards[id] = view
        gtk_box_insert_child_after(ptr(roster), view.widget, nil)
        return view
    }
}
