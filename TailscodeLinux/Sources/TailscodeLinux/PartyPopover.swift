import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import Synchronization
import TailscodeCore

/// What the party's popover asks of the surface it is opened from.
final class PartyHooks: @unchecked Sendable {
    var inputs: () -> PartyInputs = { PartyInputs(sources: [], model: nil, effort: nil, agentOptions: []) }
    var take: (PartyCard) -> Void = { _ in }
    var pick: (ModelPick) -> Void = { _ in }
    /// A new chat on the pick's server, running it, with nothing carried.
    var fresh: (ModelPick) -> Void = { _ in }
    /// The level of the chat in hand, set from the bar's ladder. Nil is the server deciding.
    var setEffort: (String?) -> Void = { _ in }
    /// The full list, aimed at one slot.
    var fill: (Int) -> Void = { _ in }
    var catalog: () -> Void = {}
    /// Whether there is a conversation to bring along when a pick lands on another server.
    var carriesChat = true
}

/// What the model pill opens, and the whole of choosing a model for most days.
///
/// One field over everything: typing finds any model on any server, listed once, on the route
/// this person actually uses. Under it, what the chat runs now with its levels as a ladder; the
/// six they carry; and what they reached for lately. A card is taken with a press and changed
/// with a right-click, with no mode between the two. Everything it says is Core's reading
/// (`PartyReading`, `PartySwitcher`); this draws it, and a change to the party anywhere redraws it.
final class PartyPopover: @unchecked Sendable {
    static let width: Int32 = 700

    /// What the six cards are for at this moment.
    enum Mode: Equatable {
        case browse
        /// A model is being chosen for one slot, from the list.
        case fill(Int)
        /// Six are held and one more was offered: a press on a card says which makes room.
        case room(ModelPreset, home: String?, title: String)
    }

    let popover: UnsafeMutablePointer<GtkWidget>
    let hooks: PartyHooks
    let actions = PartyActions()
    private var grid: PartyGridView?
    private var search: UnsafeMutablePointer<GtkWidget>?
    private var banner: UnsafeMutablePointer<GtkWidget>?
    private var head: UnsafeMutablePointer<GtkWidget>?
    private var stack: UnsafeMutablePointer<GtkWidget>?
    private var nowBar: UnsafeMutablePointer<GtkWidget>?
    private var recentBox: UnsafeMutablePointer<GtkWidget>?
    private var resultList: UnsafeMutablePointer<GtkWidget>?
    private var resultScroll: UnsafeMutablePointer<GtkWidget>?
    private var hint: UnsafeMutablePointer<GtkWidget>?
    private var rowWidgets: [UnsafeMutablePointer<GtkWidget>] = []
    private var observer: ObserverToken?
    private var newsObserver: ObserverToken?
    var newsBox: UnsafeMutablePointer<GtkWidget>?
    private(set) var mode: Mode = .browse
    private(set) var switcher: PartySwitcher?
    private var settingSearch = false
    /// What the field holds, kept here because the search over every model is built only when it
    /// is needed.
    private var query = ""
    /// The last reading of the party, which the search over every model is built from.
    private var latest: PartyInputs?
    /// Counts readings, so a search built in the background for one that has since been replaced
    /// is dropped rather than shown.
    private var reading = 0
    private let reloadQueued = Mutex(false)
    /// How the pill that owns this popover closes it, so the pill's own toggle lets go in step: a
    /// popover put away behind its menu button's back leaves the button believing it is open, and
    /// the next press on it only closes what is already closed.
    var owner: (() -> Void)?
    var fit: (() -> PartyFit)?
    private var cards: [PartyCard] = []
    private var note: String?
    private var noteGeneration = 0

    init(hooks: PartyHooks) {
        self.hooks = hooks
        popover = gtk_popover_new()!
        Gtk.addClass(popover, "party-pop")
        gtk_popover_set_has_arrow(ptr(popover), 1)
        wire()
        Gtk.connect(UnsafeMutableRawPointer(popover), "map") { [weak self] in
            Gtk.onMain { [weak self] in self?.focusStart() }
        }
        Gtk.connect(UnsafeMutableRawPointer(popover), "closed") { [weak self] in
            Gtk.onMain { [weak self] in self?.tearDown() }
        }
        Gtk.onKey(popover) { [weak self] keyval, state in
            guard let self else { return false }
            return self.key(keyval: keyval, state: state)
        }
    }

    private func wire() {
        actions.activate = { [weak self] slot in self?.pressed(slot) }
        actions.menu = { [weak self] slot, naming in self?.openMenu(slot, naming: naming) }
        actions.stepLevel = { [weak self] slot in self?.stepLevel(slot) }
        actions.release = { slot in PartyEdits.release(slot) }
        actions.rename = { slot, name in PartyEdits.rename(slot, name) }
        actions.swap = { first, second in PartyEdits.swap(first, second) }
        actions.replace = { [weak self] slot in self?.beginFill(slot) }
    }

    /// A press on one of the six: it answers the question when one is being asked, opens the
    /// list for a hollow slot, and otherwise takes the card.
    private func pressed(_ slot: Int) {
        guard let card = cards.first(where: { $0.slot == slot }) else { return }
        if case .room(let preset, let home, _) = mode {
            PartyEdits.replace(slot, with: preset, home: home)
            mode = .browse
            announce(Localized.text("Added to slot %d", slot + 1))
            return
        }
        if card.isHollow {
            beginFill(slot)
            return
        }
        let start = ContinuousClock.now
        let anchor = gtk_widget_get_parent(popover)
        close()
        hooks.take(card)
        Trace.mark("party take \(AskTimer.microseconds(since: start))us")
        if let anchor {
            Trace.markAfterFrames(of: anchor, 2) {
                "party taken drawn \(AskTimer.microseconds(since: start))us"
            }
        }
    }

    func close() {
        if let owner { owner() } else { gtk_popover_popdown(ptr(popover)) }
    }

    /// Builds the content the popover is about to show. GTK sizes a popover's surface from what it
    /// holds at the moment it is presented, and pops it down again if content that arrives later
    /// needs more room than that surface has, so this runs before the popup and never after, and
    /// the list a search fills lives in a stack the size of the six cards, so typing never asks
    /// the surface for another point.
    func fillForPopup() {
        let start = ContinuousClock.now
        retire()
        gtk_popover_set_child(ptr(popover), fitted(prepare()))
        Task {
            var servers: [(profileID: String, backend: any CodingAgentBackend)] = []
            for profile in await ServerDirectory.shared.profiles() {
                if let backend = await ServerDirectory.shared.backend(for: profile) {
                    servers.append((profile.id, backend))
                }
            }
            await ModelCatalogFollow.catchUp(servers)
        }
        Trace.mark("party fill \(AskTimer.microseconds(since: start))us")
        Trace.markAfterFrames(of: popover, 2) {
            "party shown \(AskTimer.microseconds(since: start))us"
        }
    }

    /// Says what just happened where the hint is, for a couple of seconds. The words belong here
    /// and not in a toast when the party opens straight after the change: the popover sits over
    /// the toast's corner of the window.
    func announce(_ words: String) {
        note = words
        noteGeneration += 1
        let generation = noteGeneration
        fillHint()
        Gtk.after(2400) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.noteGeneration == generation else { return }
                self.note = nil
                self.fillHint()
            }
        }
    }

    /// Opens the popover on its own parent, content first.
    func popup() {
        fillForPopup()
        gtk_popover_popup(ptr(popover))
    }

    /// The field has the keyboard when the party opens: a letter searches, Down walks into the
    /// six, and nothing has to be clicked first.
    private func focusStart() {
        if let search { gtk_widget_grab_focus(search) }
    }

    /// The popover's content, built and reading the party, for the popover to hold or for a
    /// harness to lay out in a window of its own: a popover that never maps proves nothing about
    /// the width it would have had.
    func prepare() -> UnsafeMutablePointer<GtkWidget> {
        mode = .browse
        let shell = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)

        let search = gtk_entry_new()!
        Gtk.addClass(search, "party-search")
        gtk_entry_set_placeholder_text(
            ptr(search), Localized.text("Search every model on every server"))
        gtk_entry_set_icon_from_icon_name(
            ptr(search), GTK_ENTRY_ICON_PRIMARY, "system-search-symbolic")
        Gtk.margins(search, top: 12, leading: 12, trailing: 12)
        tailscode_set_accessible_label(search, Localized.text("Search models"))
        Gtk.connect(UnsafeMutableRawPointer(search), "changed") { [weak self] in
            Gtk.onMain { [weak self] in self?.searchChanged() }
        }
        gtk_box_append(ptr(shell), search)
        self.search = search

        gtk_box_append(ptr(shell), headStack())
        gtk_box_append(ptr(shell), newsStrip())

        let stack = gtk_stack_new()!
        gtk_stack_set_hhomogeneous(op(stack), 1)
        gtk_stack_set_vhomogeneous(op(stack), 1)
        gtk_stack_set_transition_type(op(stack), GTK_STACK_TRANSITION_TYPE_NONE)
        gtk_stack_add_named(op(stack), partyPage(), "party")
        gtk_stack_add_named(op(stack), resultsPage(), "results")
        gtk_box_append(ptr(shell), stack)
        self.stack = stack

        let rule = Gtk.hairline()
        Gtk.margins(rule, top: 8, leading: 12, trailing: 12)
        gtk_box_append(ptr(shell), rule)
        let footer = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        Gtk.margins(footer, top: 7, bottom: 10, leading: 14, trailing: 10)
        let hint = Gtk.label("", css: "party-hint", wrap: true, selectable: false)
        gtk_label_set_xalign(op(hint), 0)
        gtk_label_set_max_width_chars(op(hint), 58)
        gtk_widget_set_hexpand(hint, 1)
        gtk_widget_set_valign(hint, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(footer), hint)
        self.hint = hint
        gtk_box_append(ptr(footer), allButton())
        gtk_box_append(ptr(shell), footer)

        ModelNews.markSeen()
        observe()
        reload()
        return held(shell)
    }

    /// One width for the whole surface. A row of wrapping labels asks for the width of its words
    /// laid on one line, so six cards with long places asked for more than six with short ones
    /// and the party opened a different size each time; held to its width, the words wrap inside
    /// it and the surface is the same every time it opens.
    private func held(_ shell: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget> {
        let clamp = adw_clamp_new()!
        adw_clamp_set_maximum_size(op(UnsafeMutableRawPointer(clamp)), Self.width)
        adw_clamp_set_tightening_threshold(op(UnsafeMutableRawPointer(clamp)), Self.width)
        adw_clamp_set_child(op(UnsafeMutableRawPointer(clamp)), shell)
        gtk_widget_set_size_request(clamp, Self.width, -1)
        return clamp
    }

    /// The line under the field: what the chat runs now, or the question being asked of the
    /// party. The two share one place of one height, so asking never makes the surface taller,
    /// and what the chat runs stays in view while a search fills the space under it.
    private func headStack() -> UnsafeMutablePointer<GtkWidget> {
        let head = gtk_stack_new()!
        gtk_stack_set_hhomogeneous(op(head), 1)
        gtk_stack_set_vhomogeneous(op(head), 1)
        gtk_stack_set_transition_type(op(head), GTK_STACK_TRANSITION_TYPE_NONE)
        Gtk.margins(head, top: 10, leading: 12, trailing: 12)
        let now = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(now, "party-now")
        gtk_stack_add_named(op(head), now, "now")
        nowBar = now
        let banner = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(banner, "party-banner")
        gtk_stack_add_named(op(head), banner, "ask")
        self.banner = banner
        self.head = head
        return head
    }

    private func partyPage() -> UnsafeMutablePointer<GtkWidget> {
        let page = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        let grid = PartyGridView(actions: actions)
        gtk_widget_set_margin_start(grid.widget, 4)
        gtk_widget_set_margin_end(grid.widget, 12)
        gtk_widget_set_margin_top(grid.widget, 2)
        gtk_box_append(ptr(page), grid.widget)
        self.grid = grid
        let recents = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        Gtk.margins(recents, top: 10, leading: 12, trailing: 12)
        gtk_box_append(ptr(page), recents)
        recentBox = recents
        return page
    }

    private func resultsPage() -> UnsafeMutablePointer<GtkWidget> {
        let scroll = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroll), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        Gtk.margins(scroll, top: 8, leading: 12, trailing: 12)
        let list = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        gtk_scrolled_window_set_child(op(scroll), list)
        resultList = list
        resultScroll = scroll
        return scroll
    }

    private func allButton() -> UnsafeMutablePointer<GtkWidget> {
        let all = gtk_button_new()!
        Gtk.addClass(all, "flat")
        Gtk.addClass(all, "party-all")
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(
            ptr(line),
            Gtk.word(Localized.text("Browse all models"), css: "party-all-word"))
        gtk_box_append(ptr(line), Gtk.word("Ctrl+K", css: "party-key"))
        gtk_button_set_child(ptr(all), line)
        gtk_widget_set_valign(all, GTK_ALIGN_CENTER)
        Gtk.connect(UnsafeMutableRawPointer(all), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.browseAll() }
        }
        return all
    }

    /// The full list: aimed at the slot being filled when one is, at the chat otherwise.
    private func browseAll() {
        let filling: Int?
        if case .fill(let slot) = mode { filling = slot } else { filling = nil }
        close()
        if let filling { hooks.fill(filling) } else { hooks.catalog() }
    }

    private func observe() {
        observer = ObserverToken(
            NotificationCenter.default.addObserver(
                forName: ModelParty.didChange, object: nil, queue: nil
            ) { [weak self] _ in self?.reloadSoon() })
        newsObserver = ObserverToken(
            NotificationCenter.default.addObserver(
                forName: ModelNews.didChange, object: nil, queue: nil
            ) { [weak self] _ in self?.reloadSoon() })
    }

    /// One reading for a burst of changes: a party edit, a catalog and the news it brings arrive
    /// together, and each used to read the whole party again.
    private func reloadSoon() {
        let first = reloadQueued.withLock { queued in
            defer { queued = true }
            return !queued
        }
        guard first else { return }
        Gtk.onMain { [weak self] in
            guard let self else { return }
            self.reloadQueued.withLock { $0 = false }
            self.reload()
        }
    }

    private func tearDown() {
        retire()
        gtk_popover_set_child(ptr(popover), nil)
    }

    /// Lets go of everything the content held: the grid, the lists, the watch on the party.
    func retire() {
        if let observer { NotificationCenter.default.removeObserver(observer.observer) }
        observer = nil
        if let newsObserver { NotificationCenter.default.removeObserver(newsObserver.observer) }
        newsObserver = nil
        newsBox = nil
        grid = nil
        search = nil
        banner = nil
        head = nil
        stack = nil
        nowBar = nil
        recentBox = nil
        resultList = nil
        resultScroll = nil
        hint = nil
        rowWidgets = []
        switcher = nil
        latest = nil
        query = ""
        cards = []
        mode = .browse
    }

    /// Reads the party again and says it to everything on screen, in place.
    func reload() {
        let start = ContinuousClock.now
        defer { Trace.mark("party reload \(AskTimer.microseconds(since: start))us") }
        guard let grid else { return }
        let inputs = hooks.inputs()
        latest = inputs
        reading += 1
        cards = inputs.cards
        var asking = false
        if case .room = mode { asking = true }
        grid.apply(cards, asking: asking)
        fillNow(inputs)
        fillNews(inputs)
        fillRecents(inputs)
        if let recentBox { gtk_widget_set_sensitive(recentBox, asking ? 0 : 1) }
        let cursor = switcher?.cursor
        switcher = nil
        if showsResults {
            buildSwitcher()
            if let cursor { switcher?.focus(cursor) }
        } else {
            warmSwitcher()
        }
        fillBanner()
        fillResults()
        showPage()
        fillHint()
    }

    private var purpose: PartySwitcher.Purpose {
        if case .fill(let slot) = mode { return .fill(slot) }
        return .take
    }

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var showsResults: Bool {
        if case .fill = mode { return true }
        return searching
    }

    /// The search over every model on every server, built now from the last reading because the
    /// list is about to be shown.
    private func buildSwitcher() {
        guard switcher == nil, let latest else { return }
        let start = ContinuousClock.now
        var made = latest.switcher(purpose, carriesChat: hooks.carriesChat)
        made.search(query)
        switcher = made
        Trace.mark("party search built \(AskTimer.microseconds(since: start))us")
    }

    /// Builds the search over every model off the main loop while the six are on screen, so the
    /// first letter typed finds it ready and the cards never wait for it: indexing a few thousand
    /// models is most of what a reading of the party costs.
    private func warmSwitcher() {
        guard let latest else { return }
        let purpose = purpose
        let carriesChat = hooks.carriesChat
        let slots = ModelParty.slots()
        let recents = latest.recent ?? RecentModelsStore.all()
        let uses = ModelRouteLedger.all()
        let reading = reading
        Task.detached(priority: .userInitiated) { [weak self] in
            let made = PartySwitcher(
                sources: latest.sources, running: latest.model, effort: latest.effort,
                agentOptions: latest.agentOptions, purpose: purpose, slots: slots,
                recents: recents, uses: uses, carriesChat: carriesChat)
            Gtk.onMain { [weak self] in
                guard let self, self.reading == reading, self.switcher == nil, self.grid != nil
                else { return }
                var ready = made
                ready.aim(at: self.purpose)
                ready.search(self.query)
                self.switcher = ready
                if self.showsResults {
                    self.fillResults()
                    self.fillHint()
                }
            }
        }
    }

    private func showPage() {
        guard let stack else { return }
        gtk_stack_set_visible_child_name(op(stack), showsResults ? "results" : "party")
    }

    private func searchChanged() {
        guard !settingSearch, let search else { return }
        query = gtk_editable_get_text(op(search)).map { String(cString: $0) } ?? ""
        syncSwitcher()
        fillResults()
        showPage()
        fillHint()
    }

    /// Sets the field without the field asking for a search of its own.
    func setQuery(_ text: String) {
        guard let search else { return }
        settingSearch = true
        gtk_editable_set_text(op(search), text)
        settingSearch = false
        query = text
        syncSwitcher()
        fillResults()
        showPage()
        fillHint()
    }

    /// Brings the search in line with the field and the purpose, building it first when the list
    /// is about to show and the background has not finished it yet.
    private func syncSwitcher() {
        if switcher == nil, showsResults { buildSwitcher() }
        switcher?.aim(at: purpose)
        switcher?.search(query)
    }

    /// Opens the list for one slot: whatever is picked from it goes there.
    func beginFill(_ slot: Int) {
        mode = .fill(slot)
        switcher?.aim(at: .fill(slot))
        setQuery("")
        fillBanner()
        if let search { gtk_widget_grab_focus(search) }
    }

    private func leaveMode() {
        mode = .browse
        switcher?.aim(at: .take)
        setQuery("")
        reload()
    }

    /// Offers a model to the party: the first hollow slot takes it, and with six held the six
    /// become the question of which one makes room.
    func add(_ preset: ModelPreset, home: String?, title: String) {
        switch PartyEdits.place(preset, home: home) {
        case .placed(let slot):
            announce(Localized.text("Added to slot %d", slot + 1))
        case .full:
            mode = .room(preset, home: home, title: title)
            setQuery("")
            reload()
        }
    }

    private func fillBanner() {
        guard let banner else { return }
        Gtk.removeChildren(of: banner)
        let words: String?
        switch mode {
        case .browse: words = nil
        case .fill(let slot): words = Localized.text("Pick a model for slot %d", slot + 1)
        case .room(_, _, let title): words = Localized.text("Which slot makes room for %@?", title)
        }
        if let head {
            gtk_stack_set_visible_child_name(op(head), words == nil ? "now" : "ask")
        }
        guard let words else { return }
        let label = Gtk.label(words, css: "party-banner-word", wrap: true, selectable: false)
        gtk_label_set_xalign(op(label), 0)
        gtk_label_set_max_width_chars(op(label), 60)
        gtk_widget_set_hexpand(label, 1)
        gtk_widget_set_valign(label, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(banner), label)
        let cancel = gtk_button_new()!
        Gtk.addClass(cancel, "party-banner-cancel")
        gtk_widget_set_valign(cancel, GTK_ALIGN_CENTER)
        gtk_button_set_child(
            ptr(cancel), Gtk.word(Localized.text("Cancel"), css: "party-banner-cancel-word"))
        Gtk.connect(UnsafeMutableRawPointer(cancel), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.leaveMode() }
        }
        gtk_box_append(ptr(banner), cancel)
    }

    /// The bar the party leads with: what this chat runs, where, and its levels as a ladder a
    /// press climbs.
    private func fillNow(_ inputs: PartyInputs) {
        guard let nowBar else { return }
        Gtk.removeChildren(of: nowBar)
        gtk_widget_set_opacity(nowBar, inputs.now == nil ? 0 : 1)
        guard let now = inputs.now else { return }
        tailscode_set_accessible_label(nowBar, now.spoken)
        let word = Gtk.word(Localized.text("Now").uppercased(), css: "party-now-head")
        gtk_widget_set_valign(word, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(nowBar), word)
        let dot = Gtk.word("●", css: "dial-row-dot")
        gtk_widget_set_valign(dot, GTK_ALIGN_CENTER)
        if let chip = now.chip {
            Gtk.addClass(dot, ModelTint.identityClass(family: chip.family, name: chip.name))
        }
        gtk_box_append(ptr(nowBar), dot)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(words, 1)
        gtk_widget_set_valign(words, GTK_ALIGN_CENTER)
        let title = Gtk.label(now.title, css: "party-now-title", wrap: true, selectable: false)
        gtk_label_set_xalign(op(title), 0)
        gtk_label_set_max_width_chars(op(title), 30)
        gtk_box_append(ptr(words), title)
        let place = Gtk.label(now.place, css: "party-place", wrap: true, selectable: false)
        gtk_label_set_xalign(op(place), 0)
        gtk_label_set_max_width_chars(op(place), 34)
        gtk_box_append(ptr(words), place)
        gtk_box_append(ptr(nowBar), words)
        guard now.takesLevels else { return }
        let ladder = PartyLadder.make(now.rungs, on: now.rung) { [weak self] level in
            guard let self else { return }
            self.hooks.setEffort(level)
            self.reload()
        }
        gtk_widget_set_valign(ladder, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(nowBar), ladder)
    }

    /// The models used lately that the party does not hold, each a row: what, where, how hard.
    private func fillRecents(_ inputs: PartyInputs) {
        guard let recentBox else { return }
        Gtk.removeChildren(of: recentBox)
        let recents = inputs.recents
        gtk_widget_set_visible(recentBox, recents.isEmpty ? 0 : 1)
        guard !recents.isEmpty else { return }
        let head = Gtk.word(Localized.text("Recent").uppercased(), css: "party-section")
        gtk_label_set_xalign(op(head), 0)
        Gtk.margins(head, bottom: 3, leading: 2)
        gtk_box_append(ptr(recentBox), head)
        for recent in recents {
            let row = line(
                badge: nil, chip: recent.chip, title: recent.title, place: recent.place,
                trailing: nil, level: recent.level,
                spoken: recent.title + ", " + Localized.text("on %@", recent.server))
            let pick = recent.pick
            Gtk.connect(UnsafeMutableRawPointer(row), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    self?.close()
                    self?.hooks.pick(pick)
                }
            }
            let bits = UInt(bitPattern: row)
            Gtk.onRightClick(row) { [weak self] x, y in
                Gtk.onMain { [weak self] in
                    guard let self, let box = self.recentBox,
                        let source = UnsafeMutablePointer<GtkWidget>(bitPattern: bits)
                    else { return }
                    let point = Gtk.bounds(of: source, in: box)
                    let inputs = self.hooks.inputs()
                    Gtk.contextMenu(
                        on: box, x: (point?.x ?? 0) + x, y: (point?.y ?? 0) + y,
                        rows: [
                            (
                                Localized.text("Add to party"), nil,
                                {
                                    Gtk.onMain { [weak self] in
                                        self?.add(
                                            PartyEdits.preset(
                                                for: recent.selection, profileID: recent.profileID,
                                                inputs: inputs),
                                            home: recent.profileID, title: recent.title)
                                    }
                                }
                            ),
                            (
                                Localized.text("New chat with it"), nil,
                                {
                                    Gtk.onMain { [weak self] in
                                        self?.close()
                                        self?.hooks.fresh(pick)
                                    }
                                }
                            ),
                        ])
                }
            }
            gtk_box_append(ptr(recentBox), row)
        }
    }

    /// One model on one line: a slot's key or the house's dot, the name, where it runs, and the
    /// level a pick would run at. The place wraps between its parts rather than being cut.
    private func line(
        badge: Int?, chip: ModelChip?, title: String, place: String, trailing: String?,
        level: String?, spoken: String
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "party-row")
        let box = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        if let badge {
            let key = Gtk.word("\(badge + 1)", css: "party-key")
            gtk_widget_set_valign(key, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(box), key)
        } else {
            let dot = Gtk.word("●", css: "dial-row-dot")
            gtk_widget_set_valign(dot, GTK_ALIGN_CENTER)
            if let chip {
                Gtk.addClass(dot, ModelTint.identityClass(family: chip.family, name: chip.name))
            }
            gtk_box_append(ptr(box), dot)
        }
        let name = Gtk.label(title, css: "party-row-title", wrap: true, selectable: false)
        gtk_label_set_xalign(op(name), 0)
        gtk_label_set_max_width_chars(op(name), 26)
        gtk_widget_set_valign(name, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(box), name)
        let where_ = Gtk.label(place, css: "party-place", wrap: true, selectable: false)
        gtk_label_set_xalign(op(where_), 0)
        gtk_label_set_max_width_chars(op(where_), 34)
        gtk_widget_set_hexpand(where_, 1)
        gtk_widget_set_valign(where_, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(box), where_)
        if let trailing {
            let more = Gtk.word(trailing, css: "party-row-more")
            gtk_widget_set_valign(more, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(box), more)
            let key = Gtk.word("Tab", css: "party-key")
            gtk_widget_set_valign(key, GTK_ALIGN_CENTER)
            Tip.set(key, Localized.text("Tab turns it to its next route"))
            gtk_box_append(ptr(box), key)
        }
        if let level {
            let word = Gtk.word(level, css: "party-level")
            gtk_widget_set_valign(word, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(box), word)
        }
        gtk_button_set_child(ptr(button), box)
        tailscode_set_accessible_label(button, spoken)
        return button
    }

    /// The answers to the search, drawn again when they change; a move of the cursor only moves
    /// its mark.
    private func fillResults() {
        guard let resultList else { return }
        Gtk.removeChildren(of: resultList)
        rowWidgets = []
        guard showsResults, let switcher else { return }
        if let empty = switcher.emptyLine {
            let label = Gtk.label(empty, css: "party-empty", wrap: true, selectable: false)
            gtk_label_set_xalign(op(label), 0)
            Gtk.margins(label, top: 18, leading: 4)
            gtk_box_append(ptr(resultList), label)
            return
        }
        var index = 0
        for section in switcher.sections {
            if !section.title.isEmpty {
                let head = Gtk.word(section.title.uppercased(), css: "party-section")
                gtk_label_set_xalign(op(head), 0)
                Gtk.margins(head, top: index == 0 ? 0 : 8, bottom: 3, leading: 2)
                gtk_box_append(ptr(resultList), head)
            }
            for row in section.rows {
                let at = index
                let widget = line(
                    badge: row.slot, chip: row.chip, title: row.title, place: row.place,
                    trailing: row.others, level: row.level, spoken: row.spoken)
                if row.isRunning { Gtk.addClass(widget, "party-row-running") }
                gtk_widget_set_focusable(widget, 0)
                Gtk.connect(UnsafeMutableRawPointer(widget), "clicked") { [weak self] in
                    Gtk.onMain { [weak self] in
                        guard let self else { return }
                        self.switcher?.focus(at)
                        self.activateRow()
                    }
                }
                gtk_box_append(ptr(resultList), widget)
                rowWidgets.append(widget)
                index += 1
            }
        }
        markCursor()
    }

    private func markCursor() {
        guard let switcher else { return }
        for (index, widget) in rowWidgets.enumerated() {
            if index == switcher.cursor {
                gtk_widget_add_css_class(widget, "party-row-on")
            } else {
                gtk_widget_remove_css_class(widget, "party-row-on")
            }
        }
        guard rowWidgets.indices.contains(switcher.cursor), let resultList, let resultScroll,
            let box = Gtk.bounds(of: rowWidgets[switcher.cursor], in: resultList),
            let adjustment = gtk_scrolled_window_get_vadjustment(op(resultScroll))
        else { return }
        let top = gtk_adjustment_get_value(adjustment)
        let page = gtk_adjustment_get_page_size(adjustment)
        guard page > 0 else { return }
        if box.y < top {
            gtk_adjustment_set_value(adjustment, box.y)
        } else if box.y + box.height > top + page {
            gtk_adjustment_set_value(adjustment, box.y + box.height - page)
        }
    }

    /// What the foot of the popover says: what just happened, what Enter would do to the row in
    /// focus, or how the six are used.
    private func fillHint() {
        guard let hint else { return }
        let words: String
        if let note {
            words = note
        } else if showsResults {
            words = listHint()
        } else if case .room = mode {
            words = Localized.text("Press the card to replace. Escape keeps your six.")
        } else {
            words = Localized.text(
                "Type to search. Right-click a card for its level, server and name. Drag to reorder.")
        }
        gtk_label_set_text(op(hint), words)
        if note == nil {
            gtk_widget_remove_css_class(hint, "party-note")
        } else {
            gtk_widget_add_css_class(hint, "party-note")
        }
    }

    /// What the keys do to the row in focus, said before they are pressed: Enter's consequence
    /// first, then the keys that exist for this row and no others.
    private func listHint() -> String {
        guard let switcher, let row = switcher.focused, let consequence = switcher.consequence
        else { return "" }
        var parts = [Localized.text("Enter: %@", consequence)]
        if row.routes.count > 1 { parts.append(Localized.text("Tab: its next route")) }
        if mode == .browse, row.slot == nil {
            parts.append(Localized.text("Shift+Enter: add to party"))
        }
        return parts.joined(separator: " · ")
    }

    /// Enter on the row in focus: files it in the slot being filled, or takes it. A row the party
    /// holds is taken as its card is, level and all, unless it was turned to another route.
    func activateRow() {
        guard let row = switcher?.focused else { return }
        if case .fill(let slot) = mode {
            PartyEdits.replace(slot, with: row.preset, home: row.route.profileID)
            mode = .browse
            switcher?.aim(at: .take)
            setQuery("")
            announce(Localized.text("Added to slot %d", slot + 1))
            return
        }
        close()
        if let slot = row.slot, let card = cards.first(where: { $0.slot == slot }),
            card.profileID == row.route.profileID, card.resolved?.selection == row.route.selection
        {
            hooks.take(card)
        } else {
            hooks.pick(row.pick)
        }
    }

    private func openMenu(_ slot: Int, naming: Bool) {
        guard let view = grid?.views.first(where: { $0.slot == slot }), !view.card.isHollow
        else { return }
        let card = view.card
        var asks = PartyCardMenu.Asks()
        asks.take = { [weak self] in Gtk.onMain { [weak self] in self?.pressed(slot) } }
        asks.replace = { [weak self] in Gtk.onMain { [weak self] in self?.beginFill(slot) } }
        asks.fresh = { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, let resolved = card.resolved, let profileID = card.profileID
                else { return }
                self.close()
                self.hooks.fresh(
                    ModelPick(
                        profileID: profileID, selection: resolved.selection, isElsewhere: true,
                        serverName: card.server ?? "", modelName: card.modelWord, preset: resolved))
            }
        }
        PartyCardMenu.open(
            for: card, on: view.cell, inputs: hooks.inputs(), focusName: naming, asks: asks)
    }

    private func stepLevel(_ slot: Int) {
        guard let card = cards.first(where: { $0.slot == slot }), let preset = card.preset,
            let resolved = card.resolved, card.takesLevels,
            let source = hooks.inputs().sources.first(where: { $0.profileID == card.profileID })
        else { return }
        let options = ModelEffort.ladder(
            models: source.models, selection: resolved.selection, agent: source.backend,
            agentOptions: hooks.inputs().agentOptions)
        guard let next = PartyEdits.nextLevel(after: preset.effort, options: options) else { return }
        PartyEdits.setEffort(slot, next)
    }

    private var focusIsInSearch: Bool {
        guard let search, let focused = tailscode_focused_widget(popover) else { return false }
        return focused == search || gtk_widget_is_ancestor(focused, search) != 0
    }

    /// The keys. In the list: the arrows move, Tab turns the row to its next route, Enter takes.
    /// Among the six: Down leaves the field for the cards, F2 names the card in focus, Delete
    /// puts it back in the box, Control with an arrow moves it, and a letter goes to the field
    /// wherever the focus is. Alt with a digit takes that slot, Control+K opens every model, and
    /// Escape backs out one step at a time.
    private func key(keyval: UInt32, state: UInt32) -> Bool {
        guard grid != nil else { return false }
        let control = state & KeyChord.controlMask != 0
        let alt = state & KeyChord.altMask != 0
        let shift = state & KeyChord.shiftMask != 0
        if keyval == Keymap.escape {
            if mode != .browse {
                leaveMode()
                return true
            }
            if searching {
                setQuery("")
                return true
            }
            return false
        }
        if control, Keymap.scalar(keyval) == "k" {
            browseAll()
            return true
        }
        if alt, !control, let digit = Keymap.digit(keyval), (1...ModelParty.size).contains(digit) {
            pressed(digit - 1)
            return true
        }
        if showsResults { return listKey(keyval: keyval, control: control, shift: shift) }
        if focusIsInSearch {
            guard keyval == Keymap.down else { return false }
            let start =
                grid?.views.first { $0.card.isInUse } ?? grid?.views.first { !$0.card.isHollow }
                ?? grid?.views.first
            if let body = start?.anchor { gtk_widget_grab_focus(body) }
            return true
        }
        if let view = grid?.focused, !view.card.isHollow {
            switch keyval {
            case Self.f2:
                openMenu(view.slot, naming: true)
                return true
            case Self.menu:
                openMenu(view.slot, naming: false)
                return true
            case Keymap.delete:
                PartyEdits.release(view.slot)
                return true
            case Self.left where control:
                if view.slot > 0 { PartyEdits.move(view.slot, to: view.slot - 1) }
                return true
            case Self.right where control:
                if view.slot < ModelParty.size - 1 { PartyEdits.move(view.slot, to: view.slot + 1) }
                return true
            default:
                break
            }
        }
        guard !control, !alt, let typed = Keymap.scalar(keyval),
            typed.isLetter || typed.isNumber, let search
        else { return false }
        let text = gtk_editable_get_text(op(search)).map { String(cString: $0) } ?? ""
        gtk_widget_grab_focus(search)
        gtk_editable_set_text(op(search), text + String(typed))
        gtk_editable_set_position(op(search), -1)
        return true
    }

    private func listKey(keyval: UInt32, control: Bool, shift: Bool) -> Bool {
        let letter = control ? Keymap.scalar(keyval) : nil
        switch keyval {
        case Keymap.down:
            switcher?.move(by: 1)
        case Keymap.up:
            switcher?.move(by: -1)
        case Keymap.enter, Keymap.keypadEnter:
            if shift, let row = switcher?.focused, mode == .browse {
                add(row.preset, home: row.route.profileID, title: row.title)
            } else {
                activateRow()
            }
            return true
        case Keymap.tab, Keymap.shiftTab:
            guard switcher?.turn(by: keyval == Keymap.shiftTab || shift ? -1 : 1) == true else {
                return true
            }
            fillResults()
            fillHint()
            return true
        default:
            if letter == "n" {
                switcher?.move(by: 1)
            } else if letter == "p" {
                switcher?.move(by: -1)
            } else {
                return false
            }
        }
        markCursor()
        fillHint()
        return true
    }

    static let f2: UInt32 = 0xFFBF
    static let menu: UInt32 = 0xFF67
    static let left: UInt32 = 0xFF51
    static let right: UInt32 = 0xFF53

    var gridView: PartyGridView? { grid }

    var currentCards: [PartyCard] { cards }

    /// What the foot says right now, for a harness.
    var hintWords: String {
        hint.flatMap { gtk_label_get_text(op($0)) }.map { String(cString: $0) } ?? ""
    }

    /// Whether the list is showing in place of the six, for a harness.
    var showsList: Bool { showsResults }

    /// Whether the recent models take a press right now, for a harness: they stand back while
    /// the six are asked which of them makes room.
    var recentsTakePresses: Bool {
        recentBox.map { gtk_widget_get_sensitive($0) != 0 } ?? false
    }
}
