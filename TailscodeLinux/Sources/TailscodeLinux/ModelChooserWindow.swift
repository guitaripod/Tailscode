import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The whole catalog, drawn. A pill's popover can hold the handful of models a person actually
/// works with; it cannot hold two hundred, and the flat list it degenerated into — every row
/// repeating the same provider key underneath a name — was a list nobody could read.
///
/// This is the other half: one window, one search field, and the shared `ModelChooser`'s sections.
/// Nothing here decides anything — folding, ranking, the cursor and the keys all come from the Kit,
/// so what the phone shows and what this shows are the same list rendered twice.
///
/// Beside the list sits the inspector: the row the arrows or the pointer rest on, read out. It is
/// where a model that three servers offer says which of them it is on and how much each has been
/// used, and where the level a pick will run at is chosen before the pick rather than after.
final class ModelChooserWindow: @unchecked Sendable {
    nonisolated(unsafe) private static var open: ModelChooserWindow?

    var chooser: ModelChooser
    private let onPick: @Sendable (ModelPick) -> Void
    private let onRefresh: (@Sendable () -> Void)?
    let onAddToParty: (@Sendable (ModelPick, UnsafeMutablePointer<GtkWidget>) -> Void)?
    private let selected: ModelSelection?
    let context: ChooserContext
    let quotas: [UsageQuota]
    private let recents: [ModelSelection]
    /// The chooser's own window when it opens from a window without sheets; nil in the main
    /// window, where it rises in the sheet the Studio rises in.
    private let window: UnsafeMutablePointer<GtkWidget>?
    private let layer: SheetLayer?
    /// The week's column beside the pane, on a surface wide enough to hold it.
    var rail: ModelWeekRail?
    private let railSlot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    private var weekButton: UnsafeMutablePointer<GtkWidget>?
    let entry: UnsafeMutablePointer<GtkWidget>
    let list: UnsafeMutablePointer<GtkWidget>
    let scroller: UnsafeMutablePointer<GtkWidget>
    private let count: UnsafeMutablePointer<GtkWidget>
    private let band: UnsafeMutablePointer<GtkWidget>
    private let fold: UnsafeMutablePointer<GtkWidget>
    private let refreshButton: UnsafeMutablePointer<GtkWidget>
    /// Set the moment a press fires, so a reader who taps twice sends one ask, not two — and
    /// cleared only by the catalog that answers it, `updateOpen`'s own rebuild.
    private var refreshInFlight = false
    /// One width for every row's capability marks, so what a model reads forms a column rather than
    /// a ragged edge that moves with the length of the name beside it.
    var markColumns: [UnsafeMutableRawPointer] = []
    var rowWidgets: [Gtk.WeakWidget] = []
    /// Where the list must land once GTK knows how tall the rebuilt box is. A scroller whose
    /// children were replaced this frame reports the old height — often one screenful — so a
    /// position set before that is clamped to the top and then stays there. Held until the
    /// adjustment's own `upper` says the real size, and cleared the moment it is honoured.
    private var pendingScroll: Double?
    /// Which hold is current, so a rebuild that arrives during another's settle window does not
    /// have its own position let go by the older one's timer.
    private var scrollGeneration = 0
    private var machineChips: [(profileID: String, widget: UInt)] = []
    private var doorChips: [(providerID: String?, widget: UInt)] = []
    private let strip: UnsafeMutablePointer<GtkWidget>
    private let doorStrip: UnsafeMutablePointer<GtkWidget>
    private let consequence: UnsafeMutablePointer<GtkWidget>
    let inspector = ModelInspectorPane()
    let contextTokens: Int?
    /// Whether the person chose a level on the inspector's ladder. Until they do, a pick carries
    /// no level of its own and the caller keeps the one it holds; after, every pick says the level
    /// the ladder showed for it.
    var setsLevel = false
    /// The row the pointer rests on and where in the window it was last seen, so a list that
    /// scrolls under a still pointer is not read as the pointer moving.
    var hoverRow: Int?
    var hoverToken = 0
    var hoverAt: (x: Double, y: Double)?
    /// The week's board while it is open.
    var week: ModelIntelBoardPopover?

    static func present(
        sources: [ModelSource], selected: ModelSelection?,
        parent: UnsafeMutablePointer<GtkWidget>?, quotas: [UsageQuota] = [],
        recents: [ModelSelection] = RecentModelsStore.all(),
        context: ChooserContext = .chat, aim: ChooserAim? = nil, contextTokens: Int? = nil,
        onRefresh: (@Sendable () -> Void)? = nil,
        onAddToParty: (@Sendable (ModelPick, UnsafeMutablePointer<GtkWidget>) -> Void)? = nil,
        masters: [MasterRow] = [],
        expertNote: String? = nil,
        onMaster: (@Sendable (MasterRow) -> Void)? = nil,
        onPick: @escaping @Sendable (ModelPick) -> Void
    ) {
        open?.close(animated: false)
        ModelIntelDesk.shared.refreshIfStale()
        open = ModelChooserWindow(
            sources: sources, selected: selected, parent: parent, quotas: quotas,
            recents: recents, context: context, aim: aim, contextTokens: contextTokens,
            onRefresh: onRefresh, onAddToParty: onAddToParty, onPick: onPick)
        if let onMaster, !masters.isEmpty { open?.addMasters(masters, note: expertNote, onMaster: onMaster) }
    }

    /// Masters above the models: picking one starts a new task with it rather than changing the
    /// model this chat answers with. From a chat with words in it, the note under the strip says
    /// that the conversation goes along as a brief and the chat stays as it is.
    private func addMasters(_ masters: [MasterRow], note: String?, onMaster: @escaping @Sendable (MasterRow) -> Void) {
        guard let column = gtk_widget_get_parent(strip) else { return }
        let section = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        let heading = Gtk.label(MasterWords.mastersSection, css: "menu-heading", selectable: false)
        gtk_label_set_xalign(op(heading), 0)
        Gtk.margins(heading, leading: 4)
        gtk_box_append(ptr(section), heading)
        let flow = Self.chipStrip()
        for row in masters {
            let button = gtk_button_new()!
            Gtk.addClass(button, "flat")
            Gtk.addClass(button, "model-scope")
            let content = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            gtk_box_append(ptr(content), MasterMarks.mark(row.master))
            let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            let name = Gtk.label(row.master.name, css: "row-title", selectable: false)
            gtk_label_set_xalign(op(name), 0)
            gtk_box_append(ptr(words), name)
            let detail = Gtk.label(MasterWords.chooserDetail(row.machine), css: "row-detail", selectable: false)
            gtk_label_set_xalign(op(detail), 0)
            gtk_box_append(ptr(words), detail)
            gtk_box_append(ptr(content), words)
            gtk_button_set_child(ptr(button), content)
            Tip.set(button, row.master.purpose)
            tailscode_set_accessible_label(
                button, [row.master.name, MasterWords.chooserDetail(row.machine)].joined(separator: ", "))
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    self?.close()
                    onMaster(row)
                }
            }
            Self.appendChip(button, to: flow)
        }
        gtk_box_append(ptr(section), flow)
        if let note {
            let line = Gtk.label(note, css: "master-handover", wrap: true, selectable: false)
            gtk_label_set_xalign(op(line), 0)
            gtk_box_append(ptr(section), line)
        }
        Gtk.margins(section, bottom: 4)
        gtk_box_insert_child_after(ptr(column), section, entry)
    }

    private init(
        sources: [ModelSource], selected: ModelSelection?,
        parent: UnsafeMutablePointer<GtkWidget>?, quotas: [UsageQuota],
        recents: [ModelSelection], context: ChooserContext, aim: ChooserAim?,
        contextTokens: Int?, onRefresh: (@Sendable () -> Void)?,
        onAddToParty: (@Sendable (ModelPick, UnsafeMutablePointer<GtkWidget>) -> Void)?,
        onPick: @escaping @Sendable (ModelPick) -> Void
    ) {
        self.context = context
        self.contextTokens = contextTokens
        self.onAddToParty = onAddToParty
        chooser = ModelChooser(
            sources: sources, selected: selected, recents: recents, quotas: quotas, aim: aim)
        self.onPick = onPick
        self.onRefresh = onRefresh
        self.selected = selected
        self.quotas = quotas
        self.recents = recents

        let root = parent.flatMap { gtk_widget_get_root($0) }.map { UnsafeMutableRawPointer($0) }
        if let stack = SheetStack.shared, !stack.isUp,
            root == UnsafeMutableRawPointer(stack.window)
        {
            layer = stack.chooserLayer
            window = nil
        } else {
            layer = nil
            let made = gtk_window_new()!
            gtk_window_set_title(ptr(made), Localized.text("Model"))
            gtk_window_set_modal(ptr(made), 1)
            gtk_window_set_default_size(ptr(made), Self.windowSize.width, Self.windowSize.height)
            if let root { gtk_window_set_transient_for(ptr(made), ptr(root)) }
            window = made
        }

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.margins(column, top: 10, bottom: 12, leading: 14, trailing: 14)
        gtk_widget_set_hexpand(column, 1)
        gtk_widget_set_size_request(column, Self.listMinimum, -1)
        let frame = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(frame, "model-room")
        gtk_box_append(ptr(frame), column)
        gtk_box_append(ptr(frame), inspector.root)
        gtk_box_append(ptr(frame), railSlot)
        gtk_widget_set_visible(railSlot, 0)
        let room = gtk_overlay_new()!
        let sizer = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(sizer), GTK_POLICY_EXTERNAL, GTK_POLICY_NEVER)
        gtk_scrolled_window_set_child(op(sizer), frame)
        gtk_overlay_set_child(op(room), sizer)
        let probe = gtk_drawing_area_new()!
        gtk_widget_set_can_target(probe, 0)
        gtk_widget_set_can_focus(probe, 0)
        gtk_widget_set_hexpand(probe, 1)
        gtk_widget_set_vexpand(probe, 1)
        gtk_overlay_add_overlay(op(room), probe)
        gtk_overlay_set_measure_overlay(op(room), probe, 0)
        gtk_widget_set_hexpand(room, 1)
        gtk_widget_set_vexpand(room, 1)

        entry = gtk_entry_new()!
        gtk_entry_set_placeholder_text(
            ptr(entry), Localized.text("Search models, providers, ids"))
        Gtk.addClass(entry, "model-search")
        gtk_widget_set_hexpand(entry, 1)
        gtk_widget_set_halign(entry, GTK_ALIGN_FILL)
        let bar = Self.makeBar(entry: entry)
        if let window {
            let whole = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            gtk_box_append(ptr(whole), bar.bar)
            gtk_box_append(ptr(whole), room)
            gtk_window_set_child(ptr(window), whole)
        }

        strip = Self.chipStrip()
        Gtk.margins(strip, top: 2, leading: 2, trailing: 2)
        gtk_box_append(ptr(column), strip)
        doorStrip = Self.chipStrip()
        Gtk.margins(doorStrip, top: 2, leading: 2, trailing: 2)
        gtk_box_append(ptr(column), doorStrip)
        consequence = Gtk.label("", css: "model-consequence", wrap: true, selectable: false)
        gtk_label_set_xalign(op(consequence), 0)
        Gtk.margins(consequence, leading: 4, trailing: 4)
        gtk_box_append(ptr(column), consequence)

        count = Gtk.label(chooser.summary, css: "model-summary", wrap: true, selectable: false)
        Gtk.fitWrap(count, to: chooser.summary, ceiling: Self.lineCeiling)
        gtk_label_set_xalign(op(count), 0)
        fold = gtk_button_new_with_label("")!
        Gtk.addClass(fold, "flat")
        Gtk.addClass(fold, "model-scope")
        refreshButton = gtk_button_new()!
        Gtk.addClass(refreshButton, "flat")
        Gtk.addClass(refreshButton, "model-scope")
        gtk_button_set_child(
            ptr(refreshButton), Gtk.label("⟳", css: "model-refresh-glyph", selectable: false))
        Tip.set(
            refreshButton, Localized.text("Ask the server for its models again"))
        gtk_widget_set_visible(refreshButton, onRefresh == nil ? 0 : 1)
        band = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.margins(band, top: 2, bottom: 2, leading: 2, trailing: 2)
        gtk_box_append(ptr(column), band)

        scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_vexpand(scroller, 1)
        list = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        gtk_scrolled_window_set_child(op(scroller), list)
        gtk_box_append(ptr(column), scroller)

        let keys =
            chooser.hint + " · " + chooser.inspectorHint(offersParty: onAddToParty != nil)
        let hint = Gtk.label(keys, css: "chooser-hint", wrap: true, selectable: false)
        gtk_label_set_xalign(op(hint), 0)
        Gtk.fitWrap(hint, to: keys, ceiling: Self.lineCeiling)
        gtk_box_append(ptr(column), hint)
        wireInspector()

        Gtk.connect(UnsafeMutableRawPointer(entry), "changed") { [weak self] in
            Gtk.onMain { [weak self] in self?.queryChanged() }
        }
        Gtk.connect(UnsafeMutableRawPointer(entry), "icon-release") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                gtk_editable_set_text(op(self.entry), "")
                gtk_widget_grab_focus(self.entry)
            }
        }
        Gtk.connect(UnsafeMutableRawPointer(bar.done), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.close() }
        }
        let probeHold = Gtk.WeakWidget(probe)
        Gtk.onResize(probe) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, let probe = probeHold.widget else { return }
                self.fitRail(width: Double(gtk_widget_get_width(probe)))
            }
        }
        if let window {
            Gtk.onKey(window) { [weak self] keyval, state in
                guard let self else { return false }
                return self.key(keyval: keyval, state: state)
            }
            Gtk.connect(UnsafeMutableRawPointer(window), "destroy") { [weak self] in
                if let self, ModelChooserWindow.open === self { ModelChooserWindow.open = nil }
            }
        }

        if let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller)) {
            Gtk.onNotify(UnsafeMutableRawPointer(adjustment), property: "upper") { [weak self] in
                Gtk.onMain { [weak self] in self?.applyPendingScroll() }
            }
        }
        buildMachines()
        buildBand()
        syncFold()
        render(keepingScroll: false, revealingCursor: true)
        if let window {
            gtk_window_present(ptr(window))
            gtk_widget_grab_focus(entry)
        } else if let layer {
            host(in: layer, bar: bar.bar, body: room)
        }
    }

    /// Hands the chooser to the sheet the Studio rises in: its keys, its focus and its leaving.
    private func host(
        in layer: SheetLayer, bar: UnsafeMutablePointer<GtkWidget>, body: UnsafeMutablePointer<GtkWidget>
    ) {
        layer.arrival = .rise
        layer.name = "models"
        layer.setDialogName(Localized.text("Model"))
        layer.detail = { [weak self] in self?.chooser.machine ?? "" }
        layer.prepare = nil
        layer.retarget = nil
        layer.onRise = nil
        layer.focusInitial = { [weak self] in
            guard let self else { return }
            gtk_widget_grab_focus(self.entry)
        }
        layer.willLeave = { [weak self] in
            guard let self else { return }
            self.closeWeek()
            if ModelChooserWindow.open === self { ModelChooserWindow.open = nil }
        }
        layer.onClosed = { [weak self, weak layer] in
            layer?.uninstall()
            if let self, ModelChooserWindow.open === self { ModelChooserWindow.open = nil }
        }
        layer.keys = { [weak self] keyval, state in
            self?.key(keyval: keyval, state: state) ?? false
        }
        layer.install(toolbar: bar, body: body)
        layer.present()
    }

    /// The bar above the room: what the room is, the search across it, and Done.
    private static func makeBar(entry: UnsafeMutablePointer<GtkWidget>)
        -> (bar: UnsafeMutablePointer<GtkWidget>, done: UnsafeMutablePointer<GtkWidget>)
    {
        let bar = gtk_center_box_new()!
        Gtk.addClass(bar, "studio-sheet-bar")
        Gtk.addClass(bar, "model-room-bar")
        gtk_widget_set_size_request(bar, -1, Int32(StudioSheetMetrics.toolbarHeight))
        let title = Gtk.label(Localized.text("Model"), css: "model-room-title", selectable: false)
        gtk_widget_set_valign(title, GTK_ALIGN_CENTER)
        gtk_center_box_set_start_widget(op(bar), title)
        let search = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_size_request(search, searchWidth, -1)
        gtk_widget_set_hexpand(search, 0)
        gtk_widget_set_halign(search, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(search, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(search), entry)
        gtk_center_box_set_center_widget(op(bar), search)
        let done = Gtk.button(Localized.text("Done"), css: ["studio-done"], onClick: {})
        gtk_widget_set_valign(done, GTK_ALIGN_CENTER)
        gtk_center_box_set_end_widget(op(bar), done)
        return (bar, done)
    }

    /// The machines, as tabs above the list — the first question, because which machine runs a
    /// model is a different kind of question from which model. Each carries its own key, because
    /// a tab nobody can see the shortcut for is a tab reached with the mouse forever.
    private func buildMachines() {
        machineChips = []
        gtk_flow_box_remove_all(op(strip))
        gtk_widget_set_visible(strip, chooser.showsMachines ? 1 : 0)
        guard chooser.showsMachines else {
            syncMachines()
            return
        }
        for (index, machine) in chooser.machines.enumerated() {
            let button = gtk_button_new()!
            Gtk.addClass(button, "flat")
            Gtk.addClass(button, "model-scope")
            let content = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
            if let dotTone = Self.stateTone(machine.state) {
                let dot = Gtk.label("●", css: "model-machine-dot", selectable: false)
                Gtk.addClass(dot, dotTone)
                gtk_widget_set_valign(dot, GTK_ALIGN_CENTER)
                gtk_box_append(ptr(content), dot)
            }
            let name = Gtk.label(machine.title, wrap: true, selectable: false)
            Gtk.fitWrap(name, to: machine.title, ceiling: 30)
            gtk_box_append(ptr(content), name)
            let tail = gtk_label_new(nil)!
            gtk_label_set_markup(
                op(tail),
                "<span alpha=\"60%\">\(machine.count)</span>"
                    + "  <span alpha=\"40%\">⌃\(index + 1)</span>")
            gtk_box_append(ptr(content), tail)
            gtk_button_set_child(ptr(button), content)
            Tip.set(button, machine.detail)
            let profileID = machine.profileID
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self, self.chooser.setMachine(profileID) else { return }
                    self.refresh(keepingScroll: false)
                }
            }
            Gtk.onRightClick(button) { [weak self] x, y in
                Gtk.onMain { [weak self] in
                    guard let self, let card = self.chooser.briefing(machine: profileID) else { return }
                    Self.showBriefing(card, on: self.strip, x: x, y: y)
                }
            }
            machineChips.append((profileID, UInt(bitPattern: button)))
            Self.appendChip(button, to: strip)
        }
        syncMachines()
    }

    /// The doors under the machine's tab — every door first, then each provider the machine
    /// reaches its models through, biggest first, each with its own key. A door is a fact about
    /// the shown machine, so the strip is rebuilt with the tabs and drawn only past one door.
    private func buildDoors() {
        doorChips = []
        gtk_flow_box_remove_all(op(doorStrip))
        gtk_widget_set_visible(doorStrip, chooser.showsDoors ? 1 : 0)
        guard chooser.showsDoors else { return }
        let every = (
            id: String?.none, title: Localized.text("All"),
            count: chooser.allDoorsCount,
            detail: Localized.text("Every provider this server reaches"), kind: ModelDoorKind?.none,
            mark: BrandMark?.none)
        let doors =
            [every]
            + chooser.doors.map {
                (
                    id: $0.providerID as String?, title: $0.title, count: $0.count,
                    detail: $0.detail, kind: $0.kind as ModelDoorKind?, mark: $0.mark
                )
            }
        for (index, door) in doors.enumerated() {
            let button = gtk_button_new()!
            Gtk.addClass(button, "flat")
            Gtk.addClass(button, "model-scope")
            let label = gtk_label_new(nil)!
            let key = index <= 9 ? "  <span alpha=\"40%\">⌥\(index)</span>" : ""
            let mark = door.kind == .local ? "<span alpha=\"60%\">⌂</span> " : ""
            gtk_label_set_markup(
                op(label),
                mark + PangoMarkdown.escape(door.title) + "  <span alpha=\"60%\">\(door.count)</span>"
                    + key)
            let face = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
            if let mark = door.mark {
                gtk_box_append(ptr(face), BrandMarkView.widget(mark, side: BrandMarkView.wordSide, chip: button))
            }
            gtk_box_append(ptr(face), label)
            gtk_button_set_child(ptr(button), face)
            Tip.set(button, door.detail)
            let providerID = door.id
            if let providerID {
                Gtk.onRightClick(button) { [weak self] x, y in
                    Gtk.onMain { [weak self] in
                        guard let self, let card = self.chooser.briefing(door: providerID) else {
                            return
                        }
                        Self.showBriefing(card, on: self.doorStrip, x: x, y: y)
                    }
                }
            }
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self, self.chooser.setDoor(providerID) else { return }
                    self.refresh(keepingScroll: false)
                }
            }
            doorChips.append((providerID, UInt(bitPattern: button)))
            Self.appendChip(button, to: doorStrip)
        }
    }

    /// A row of chips that wraps onto a second line rather than holding the window open: a fleet
    /// whose doors carry their brands' full names is wider than any window the chooser asks for,
    /// and a strip that cannot wrap made that width the window's minimum.
    private static func chipStrip() -> UnsafeMutablePointer<GtkWidget> {
        let flow = gtk_flow_box_new()!
        gtk_flow_box_set_selection_mode(op(flow), GTK_SELECTION_NONE)
        gtk_flow_box_set_homogeneous(op(flow), 0)
        gtk_flow_box_set_max_children_per_line(op(flow), 64)
        gtk_flow_box_set_column_spacing(op(flow), 0)
        gtk_flow_box_set_row_spacing(op(flow), 0)
        gtk_widget_set_halign(flow, GTK_ALIGN_START)
        Gtk.addClass(flow, "model-chip-strip")
        return flow
    }

    /// The chip, not the cell the flow wraps it in, is what takes a press and the keyboard.
    private static func appendChip(
        _ chip: UnsafeMutablePointer<GtkWidget>, to strip: UnsafeMutablePointer<GtkWidget>
    ) {
        gtk_flow_box_append(op(strip), chip)
        if let cell = gtk_widget_get_parent(chip) { gtk_widget_set_focusable(cell, 0) }
    }

    /// A server that is not answering wears the danger dot, one that has not answered yet the
    /// quiet one, and one that is answering needs no dot at all.
    private static func stateTone(_ state: ModelMachineState) -> String? {
        guard state.wearsDot else { return nil }
        return toneClass(state.tone)
    }

    static func toneClass(_ tone: ModelMachineState.Tone) -> String {
        switch tone {
        case .live: return "glyph-ok"
        case .quiet: return "glyph-pending"
        case .danger: return "glyph-error"
        case .attention: return "glyph-warn"
        }
    }

    private func buildBand() {
        gtk_widget_set_hexpand(count, 1)
        gtk_widget_set_valign(count, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(band), count)
        if chooser.knowsTheWeek {
            let week = gtk_button_new()!
            Gtk.addClass(week, "flat")
            Gtk.addClass(week, "model-scope")
            Gtk.addClass(week, "model-week")
            gtk_button_set_child(ptr(week), Gtk.word("↗ " + Localized.text("This week"), css: "model-week-word"))
            Tip.set(week, Localized.text("This week on OpenRouter"))
            tailscode_set_accessible_label(week, Localized.text("This week on OpenRouter"))
            let hold = Gtk.WeakWidget(week)
            Gtk.connect(UnsafeMutableRawPointer(week), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self, let week = hold.widget else { return }
                    self.openWeek(on: week, x: nil, y: nil)
                }
            }
            gtk_box_append(ptr(band), week)
            weekButton = week
        }
        gtk_box_append(ptr(band), refreshButton)
        gtk_box_append(ptr(band), fold)
        Gtk.connect(UnsafeMutableRawPointer(refreshButton), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressRefresh() }
        }
        Gtk.connect(UnsafeMutableRawPointer(fold), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, let action = self.chooser.foldAction,
                    self.chooser.setAllCollapsed(action.collapses)
                else { return }
                self.refresh(keepingScroll: true)
            }
        }
    }

    /// One ask in flight at a time: the button goes inert and spins the glyph, and whichever catalog
    /// answers next — this ask, or a watch still retrying on its own — is what turns it back on,
    /// since `updateOpen` calling `render` does not touch this row.
    private func pressRefresh() {
        guard let onRefresh, !refreshInFlight else { return }
        refreshInFlight = true
        gtk_widget_set_sensitive(refreshButton, 0)
        gtk_button_set_child(
            ptr(refreshButton), Gtk.label("…", css: "model-refresh-glyph", selectable: false))
        onRefresh()
    }

    /// The one press over the whole list: open everything a fold is holding, or shut it all again.
    private func syncFold() {
        guard let action = chooser.foldAction else {
            gtk_widget_set_visible(fold, 0)
            return
        }
        gtk_widget_set_visible(fold, 1)
        gtk_button_set_label(ptr(fold), action.title)
    }

    /// The selected tab in accent, and under the strip the one thing a pick on it means that a
    /// pick on this chat's own machine does not.
    private func syncMachines() {
        for chip in machineChips {
            guard let raw = UnsafeMutableRawPointer(bitPattern: chip.widget) else { continue }
            let widget: UnsafeMutablePointer<GtkWidget> = ptr(raw)
            Gtk.setTone(
                widget, chip.profileID == chooser.machine ? "model-scope-on" : nil,
                from: ["model-scope-on"])
        }
        if doorChips.count != (chooser.showsDoors ? chooser.doors.count + 1 : 0)
            || zip(doorChips.dropFirst(), chooser.doors).contains(where: { $0.providerID != $1.providerID })
        {
            buildDoors()
        }
        for chip in doorChips {
            guard let raw = UnsafeMutableRawPointer(bitPattern: chip.widget) else { continue }
            let widget: UnsafeMutablePointer<GtkWidget> = ptr(raw)
            Gtk.setTone(
                widget, chip.providerID == chooser.door ? "model-scope-on" : nil,
                from: ["model-scope-on"])
        }
        let words =
            chooser.showsMachines || context == .branch || context == .party
            ? chooser.shownMachine?.consequence(for: context) : nil
        gtk_label_set_text(op(consequence), words ?? "")
        gtk_widget_set_visible(consequence, words == nil ? 0 : 1)
    }

    /// Everything the list's own state feeds: the count, the chips, the rows, the suggestion.
    func refresh(keepingScroll: Bool = false, revealingCursor: Bool = true) {
        gtk_label_set_text(op(count), chooser.summary)
        Gtk.fitWrap(count, to: chooser.summary, ceiling: Self.lineCeiling)
        syncMachines()
        syncFold()
        render(keepingScroll: keepingScroll, revealingCursor: revealingCursor)
        rail?.syncSuggestion()
    }

    /// The room's sizes: the window it opens in away from the main window, the narrowest the list
    /// gets, the search field's width, and the width from which the week stands in its own column.
    static let windowSize: (width: Int32, height: Int32) = (1240, 780)
    static let listMinimum: Int32 = 440
    static let searchWidth: Int32 = 460
    static let railFrom = Double(listMinimum + ModelInspectorPane.width + ModelWeekRail.width) + 16

    /// Puts the week in a column of its own when the room is wide enough, the suggestion moving
    /// out of the list's head into it, and takes it away again when the room narrows.
    func fitRail(width: Double) {
        let wants = chooser.knowsTheWeek && width >= Self.railFrom
        guard wants != (rail != nil) else { return }
        if wants {
            let made = ModelWeekRail(owner: self)
            rail = made
            gtk_box_append(ptr(railSlot), made.root)
        } else if let shown = rail {
            gtk_box_remove(ptr(railSlot), shown.root)
            rail = nil
        }
        gtk_widget_set_visible(railSlot, wants ? 1 : 0)
        if let weekButton { gtk_widget_set_visible(weekButton, wants ? 0 : 1) }
        if wants { closeWeek() }
        wireWeek(fromPane: !wants)
        chooser.setLookInRail(wants)
        refresh(keepingScroll: true, revealingCursor: false)
    }

    /// A catalog that arrived while the window is open — a server that came back from a restart —
    /// re-answers the list in place. What the reader was doing survives: the query, the filter and
    /// the fold are re-applied rather than reset.
    static func updateOpen(sources: [ModelSource]) {
        Gtk.onMain { open?.refreshSources(sources) }
    }

    private func refreshSources(_ sources: [ModelSource]) {
        let query = chooser.query
        let machine = chooser.machine
        let door = chooser.door
        chooser = ModelChooser(
            sources: sources, selected: selected, recents: recents, quotas: quotas,
            aim: chooser.aim)
        chooser.setMachine(machine)
        chooser.setDoor(door)
        chooser.search(query)
        buildMachines()
        refresh(keepingScroll: false)
        refreshInFlight = false
        gtk_widget_set_sensitive(refreshButton, 1)
        gtk_button_set_child(
            ptr(refreshButton), Gtk.label("⟳", css: "model-refresh-glyph", selectable: false))
    }

    func close(animated: Bool = true) {
        closeWeek()
        if Self.open === self { Self.open = nil }
        if let window {
            gtk_window_destroy(ptr(window))
        } else if let layer {
            if animated { layer.dismiss() } else { layer.closeNow() }
        }
    }

    private func queryChanged() {
        guard let raw = gtk_editable_get_text(op(entry)) else { return }
        let typed = String(cString: raw)
        gtk_entry_set_icon_from_icon_name(
            ptr(entry), GTK_ENTRY_ICON_SECONDARY, typed.isEmpty ? nil : "edit-clear-symbolic")
        chooser.search(typed)
        refresh(keepingScroll: false)
    }

    private func key(keyval: UInt32, state: UInt32) -> Bool {
        guard let chord = KeyChord.canonical(keyval: keyval, state: state) else { return false }
        if chord.control, Keymap.scalar(chord.keyval) == "s" {
            toggleFocusedPin()
            return true
        }
        if chord.control, chord.keyval == Keymap.enter {
            return addFocusedToParty()
        }
        if chord.control, !chord.shift, chord.keyval == Keymap.up || chord.keyval == Keymap.down {
            return stepLevel(by: chord.keyval == Keymap.up ? 1 : -1)
        }
        if chord.control, Keymap.scalar(chord.keyval) == "r" {
            return turnRoute()
        }
        guard let command = ModelChooser.command(for: chord) else { return false }
        let outcome = chooser.handle(command)
        guard outcome.handled else { return false }
        if outcome.dismissed {
            close()
            return true
        }
        if let chosen = outcome.pick {
            pick(chosen)
            return true
        }
        refresh(keepingScroll: true)
        return true
    }

    /// Offers a row's model to the party: from the keyboard the focused row, from the pointer the
    /// row under the right button. Nothing where there is no party to offer to — a chooser that
    /// is filling a slot — or no model on the row, as on the server's own choice.
    @discardableResult
    func addFocusedToParty() -> Bool {
        guard let onAddToParty, let row = chooser.focused, row.selection != nil else { return false }
        onAddToParty(levelled(row.pick), scroller)
        return true
    }

    private func toggleFocusedPin() {
        guard let row = chooser.focused, let selection = row.selection else { return }
        chooser.togglePin(selection)
        refresh(keepingScroll: true)
    }

    func pick(_ chosen: ModelPick) {
        let handler = onPick
        let taken = levelled(chosen)
        close()
        handler(taken)
    }

    /// The width of the column the chevron sits in, kept under every row that has no chevron so the
    /// list has one right edge rather than two.
    private static let chevronWidth: Int32 = 24

    /// A row's name and its line under it wrap rather than cut, and a wrapping label with no
    /// ceiling asks for a guess at a pleasing shape instead of its whole width, so a sentence
    /// with room to spare broke under its last word. The ceiling is wider than any row.
    private static let lineCeiling = 120

    /// A fact as short as a machine's usual name is never broken; only a long one (a server named
    /// for where it sits) may wrap, so it cannot hold the window wider than the person made it.
    static let unbrokenTag = 14

    /// - Parameter keepingScroll: whether the list is still answering the same question and must
    ///   therefore stay exactly where the reader left it. Opening a family, or a row's other
    ///   providers, adds lines *below* the line that was pressed, so every pixel above it is
    ///   unchanged and the honest answer is to move nothing — but the whole box is rebuilt to draw
    ///   them, and a box emptied of its children takes the scroller's position to zero with it.
    ///   Left there, the cursor is then brought into view from the top of a list it never left,
    ///   and a press that asked to see one more row throws the catalog across itself. A new
    ///   question — a query, a filter, a fresh catalog — is a different list, and that one starts
    ///   at the top on purpose.
    /// - Parameter revealingCursor: whether the focused row is worth pulling into view. It is when
    ///   the cursor just moved — a keypress asked for that row — and it is not when a fold opened
    ///   somewhere the cursor does not live: the cursor sits on the model this chat already runs,
    ///   usually the first row of the list, so chasing it after opening a family at the bottom
    ///   throws the reader back to the top of a catalog they were reading the end of.
    private func render(keepingScroll: Bool, revealingCursor: Bool) {
        let held = keepingScroll ? scrollOffset() : nil
        hoverToken += 1
        hoverRow = nil
        syncInspector()
        Gtk.removeChildren(of: list)
        rowWidgets = []
        for group in markColumns { g_object_unref(group) }
        markColumns = chooser.policy.capabilitySlots.map { _ in
            UnsafeMutableRawPointer(gtk_size_group_new(GTK_SIZE_GROUP_HORIZONTAL))
        }
        if let empty = chooser.emptyResult {
            let notice = Gtk.label(empty, css: "row-detail", wrap: true, selectable: false)
            gtk_label_set_xalign(op(notice), 0.5)
            Gtk.margins(notice, top: 28, bottom: 10, leading: 6, trailing: 6)
            gtk_box_append(ptr(list), notice)
            return
        }
        var index = 0
        for section in chooser.sections {
            if !section.title.isEmpty {
                gtk_box_append(ptr(list), header(section))
            }
            for row in section.rows {
                let widget = make(row, index: index)
                rowWidgets.append(Gtk.WeakWidget(widget))
                gtk_box_append(ptr(list), widget)
                index += 1
            }
        }
        gtk_widget_queue_draw(list)
        gtk_widget_queue_draw(scroller)
        settle(at: held, revealingCursor: revealingCursor)
    }

    func scrollOffset() -> Double? {
        guard let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller)) else { return nil }
        return gtk_adjustment_get_value(adjustment)
    }

    /// A heading a long catalog can be aimed with: the family, what is under it, and — where it
    /// folds — the whole line as one press, because a disclosure triangle you have to hit is a
    /// smaller target than the heading nobody was using for anything else.
    private func header(_ section: ModelChooserSection) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.margins(row, top: 12, bottom: 2, leading: 6, trailing: 6)
        if section.canCollapse {
            let glyph = Gtk.label(
                section.isCollapsed ? "›" : "⌄", css: "model-section-fold", selectable: false)
            gtk_widget_set_size_request(glyph, 12, -1)
            gtk_box_append(ptr(row), glyph)
        }
        let title = Gtk.label(
            section.title.uppercased(), css: "section-header", wrap: true, selectable: false)
        if let mark = section.mark {
            gtk_box_append(ptr(row), BrandMarkView.heading(mark))
            Gtk.addClass(title, "section-led")
        }
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(row), title)
        let detail = Gtk.label(
            section.detail, css: "model-section-count", wrap: true, selectable: false)
        gtk_label_set_xalign(op(detail), 1)
        gtk_label_set_justify(op(detail), GTK_JUSTIFY_RIGHT)
        Gtk.fitWrap(title, to: section.title, ceiling: Self.lineCeiling)
        Gtk.fitWrap(detail, to: section.detail, ceiling: Self.lineCeiling)
        gtk_box_append(ptr(row), detail)
        guard section.canCollapse else { return row }
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "model-section-button")
        gtk_button_set_child(ptr(button), row)
        gtk_widget_set_hexpand(button, 1)
        let id = section.id
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.chooser.toggleSection(id) else { return }
                self.refresh(keepingScroll: true, revealingCursor: false)
            }
        }
        return button
    }

    /// One row in three columns that hold their places down the whole list: the tick, the name over
    /// what it is, and everything the row wears flush to the right edge. The facts used to sit
    /// immediately after the name, so their left edge moved with every name's length and the eye had
    /// to find them again on each line; against the right edge they read as a column.
    private func make(
        _ row: ModelChooserRow, index: Int
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "model-row")
        gtk_widget_set_hexpand(button, 1)

        let tick = Gtk.label(row.isSelected ? "✓" : " ", css: "model-check", selectable: false)
        gtk_label_set_ellipsize(op(tick), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_size_request(tick, 14, -1)
        gtk_widget_set_valign(tick, GTK_ALIGN_CENTER)

        let title = Gtk.markupLabel(Self.markup(row), css: "row-title")
        gtk_label_set_selectable(op(title), 0)
        Gtk.fitWrap(title, to: row.title, ceiling: Self.lineCeiling)
        gtk_widget_set_hexpand(title, 1)
        if row.wall != nil { Gtk.addClass(title, "model-row-spent") }

        let lines = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        gtk_box_append(ptr(lines), title)
        if !row.detail.isEmpty {
            let detail = Gtk.label(row.detail, css: "row-detail", wrap: true, selectable: false)
            Gtk.fitWrap(detail, to: row.detail, ceiling: Self.lineCeiling)
            gtk_box_append(ptr(lines), detail)
        }
        gtk_widget_set_hexpand(lines, 1)
        gtk_widget_set_valign(lines, GTK_ALIGN_CENTER)

        let trailing = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 5)
        gtk_widget_set_halign(trailing, GTK_ALIGN_END)
        gtk_widget_set_valign(trailing, GTK_ALIGN_CENTER)
        if row.isNew {
            let new = Gtk.word(Localized.text("New").uppercased(), css: "model-new")
            gtk_widget_set_valign(new, GTK_ALIGN_CENTER)
            Tip.set(new, Localized.text("Newer than models you use"))
            gtk_box_append(ptr(trailing), new)
        } else if let pulse = row.pulse {
            let word = Gtk.word(pulse.word.uppercased(), css: "model-pulse")
            gtk_widget_set_valign(word, GTK_ALIGN_CENTER)
            Tip.set(word, pulse.spoken)
            tailscode_set_accessible_label(word, pulse.spoken)
            gtk_box_append(ptr(trailing), word)
        }
        if let wall = row.wall {
            let note = Gtk.label(QuotaSurface.rowNote(wall), css: "model-wall", selectable: false)
            gtk_label_set_ellipsize(op(note), PANGO_ELLIPSIZE_NONE)
            gtk_widget_set_valign(note, GTK_ALIGN_CENTER)
            Tip.set(note, QuotaSurface.bannerBody(wall))
            gtk_box_append(ptr(trailing), note)
        } else {
            gtk_box_append(ptr(trailing), capabilityMarks(row))
        }
        for fact in row.facts where !fact.isCapability {
            gtk_box_append(ptr(trailing), Self.factPill(fact))
        }
        if !row.isAuto {
            gtk_box_append(ptr(trailing), star(row))
        }

        let content = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.margins(content, top: 4, bottom: 4, leading: 4, trailing: 6)
        gtk_box_append(ptr(content), tick)
        gtk_box_append(ptr(content), BrandMarkView.slot(row.mark, side: BrandMarkView.rowSide))
        gtk_box_append(ptr(content), lines)
        gtk_box_append(ptr(content), trailing)
        gtk_button_set_child(ptr(button), content)

        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.activate(index) }
        }
        if (onAddToParty != nil && row.selection != nil) || row.sectionID == ModelChooser.lookID
            || chooser.knowsTheWeek
        {
            let buttonBits = UInt(bitPattern: button)
            Gtk.onRightClick(button) { [weak self] x, y in
                Gtk.onMain { [weak self] in
                    self?.openRowMenu(index, fromBits: buttonBits, x: x, y: y)
                }
            }
        }

        let wrapper = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        if row.isNested { Gtk.addClass(wrapper, "model-row-nested") }
        if row.isSelected { Gtk.addClass(wrapper, "model-row-current") }
        if index == chooser.cursor { Gtk.addClass(wrapper, "row-focused") }
        gtk_box_append(ptr(wrapper), button)
        guard row.canExpand else {
            let gutter = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
            gtk_widget_set_size_request(gutter, Self.chevronWidth, -1)
            gtk_box_append(ptr(wrapper), gutter)
            return wrapper
        }
        if row.canExpand {
            let expanded = row.isExpanded
            let chevron = gtk_button_new()!
            Gtk.addClass(chevron, "flat")
            Gtk.addClass(chevron, "model-chevron")
            gtk_button_set_child(
                ptr(chevron),
                Gtk.label(expanded ? "⌄" : "›", css: "model-chevron-glyph", selectable: false))
            gtk_widget_set_valign(chevron, GTK_ALIGN_CENTER)
            gtk_widget_set_size_request(chevron, Self.chevronWidth, -1)
            Tip.set(chevron, Localized.text("The other providers that run it"))
            Gtk.connect(UnsafeMutableRawPointer(chevron), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    self.chooser.focus(index)
                    _ = self.chooser.setExpanded(!expanded, at: index)
                    self.render(keepingScroll: true, revealingCursor: false)
                }
            }
            gtk_box_append(ptr(wrapper), chevron)
        }
        return wrapper
    }

    /// What a right press on a row offers: the party, turning the suggestion down, and the week.
    private func openRowMenu(
        _ index: Int, fromBits: UInt, x: Double, y: Double
    ) {
        chooser.focus(index)
        guard let row = chooser.focused else { return }
        let anchor = scroller
        let anchorBits = UInt(bitPattern: anchor)
        let point = UnsafeMutablePointer<GtkWidget>(bitPattern: fromBits).flatMap {
            Gtk.bounds(of: $0, in: anchor)
        }
        let at = (x: (point?.x ?? 0) + x, y: (point?.y ?? 0) + y)
        var rows: [(title: String, detail: String?, action: @Sendable () -> Void)] = []
        if let onAddToParty, row.selection != nil {
            let pick = row.pick
            rows.append(
                (
                    Localized.text("Add to party"), nil,
                    {
                        guard let held = UnsafeMutablePointer<GtkWidget>(bitPattern: anchorBits)
                        else { return }
                        onAddToParty(pick, held)
                    }
                ))
        }
        if row.sectionID == ModelChooser.lookID {
            rows.append(
                (
                    Localized.text("Don't suggest it"), nil,
                    { [weak self] in Gtk.onMain { [weak self] in self?.skipSuggestion() } }
                ))
        }
        if chooser.knowsTheWeek {
            rows.append(
                (
                    Localized.text("This week on OpenRouter"), nil,
                    { [weak self] in
                        Gtk.onMain { [weak self] in
                            guard let self else { return }
                            self.openWeek(on: self.scroller, x: at.x, y: at.y)
                        }
                    }
                ))
        }
        guard !rows.isEmpty else { return }
        Gtk.contextMenu(on: anchor, x: at.x, y: at.y, rows: rows)
    }

    /// Picking a row means picking its model — except on a folded row someone clicked while it was
    /// closed and whose other providers they may want to see first. Clicking still picks: the
    /// chevron is what opens it, and ⌃→ does the same from the keyboard.
    private func activate(_ index: Int) {
        chooser.focus(index)
        guard let row = chooser.focused else { return }
        pick(row.pick)
    }

    /// Puts the list back where the reader left it, then brings the focused row into view if the
    /// cursor is what moved — never stealing focus from the search field, because a chooser you
    /// type into cannot hand the caret to the list every time the cursor moves.
    private func settle(at held: Double?, revealingCursor: Bool) {
        holdScroll(at: held)
        guard revealingCursor, chooser.cursor < rowWidgets.count else { return }
        holdScroll(at: nil)
        reveal(rowWidgets[chooser.cursor], attempts: Self.revealAttempts)
    }

    /// How many frames a row just built is waited for before it is given up on: a family opened by
    /// the press that asked for the row has not been measured on the first.
    private static let revealAttempts = 6

    private func reveal(_ rowHold: Gtk.WeakWidget, attempts: Int) {
        let listHold = Gtk.WeakWidget(list)
        let scrollerHold = Gtk.WeakWidget(scroller)
        Gtk.after(attempts == Self.revealAttempts ? 1 : 16) { [weak self] in
            guard let widget = rowHold.widget,
                let listWidget = listHold.widget,
                let scrollerWidget = scrollerHold.widget,
                let adjustment = gtk_scrolled_window_get_vadjustment(op(scrollerWidget))
            else { return }
            let offset = tailscode_widget_offset_y(widget, ptr(listWidget))
            guard offset >= 0, gtk_widget_get_height(widget) > 0,
                gtk_adjustment_get_upper(adjustment) >= offset + Double(gtk_widget_get_height(widget))
            else {
                if attempts > 1 { Gtk.onMain { [weak self] in self?.reveal(rowHold, attempts: attempts - 1) } }
                return
            }
            let page = gtk_adjustment_get_page_size(adjustment)
            let height = Double(gtk_widget_get_height(widget))
            let value = gtk_adjustment_get_value(adjustment)
            if offset < value {
                gtk_adjustment_set_value(adjustment, max(0, offset - 8))
            } else if offset + height > value + page {
                gtk_adjustment_set_value(
                    adjustment,
                    min(
                        max(0, offset + height - page + 8),
                        max(0, gtk_adjustment_get_upper(adjustment) - page)))
            }
        }
    }

    /// A held position, re-asserted for as long as the rebuild is still settling.
    ///
    /// One attempt is not enough, in both directions. `gtk_adjustment_set_value` clamps against
    /// the adjustment's *current* upper, so a position set before the rebuilt box has been
    /// measured is clamped to the top; and a box emptied and refilled passes through a state where
    /// it is one row tall, which clamps a position that had already been set correctly. Either way
    /// the list ends at zero. So the wanted value is held and re-applied on every height the
    /// scroller reports (`notify::upper`) until the rebuild has stopped changing size, and then
    /// let go — a reader who scrolls after that owns the position again.
    private func applyPendingScroll() {
        guard let wanted = pendingScroll,
            let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller))
        else { return }
        let page = gtk_adjustment_get_page_size(adjustment)
        let ceiling = max(0, gtk_adjustment_get_upper(adjustment) - page)
        gtk_adjustment_set_value(adjustment, min(max(0, wanted), ceiling))
    }

    /// How long a rebuild is given to stop changing height. Long enough to outlast the frame the
    /// box is refilled on, short enough that it can never be mistaken for the app resisting a
    /// scroll the reader made.
    private static let settleWindow: UInt32 = 250

    private func holdScroll(at value: Double?) {
        pendingScroll = value
        applyPendingScroll()
        guard value != nil else { return }
        let token = scrollGeneration + 1
        scrollGeneration = token
        Gtk.after(Self.settleWindow) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.scrollGeneration == token else { return }
                self.pendingScroll = nil
            }
        }
    }
}

extension ModelChooserWindow {
    static var openContext: ChooserContext? { open?.context }

    static var openOffersParty: Bool { open?.onAddToParty != nil }

    static func choose(_ chosen: ModelPick) { open?.pick(chosen) }

    static func dismissOpen() { open?.close() }

    /// The chooser's own window, for a surface that has to step aside while it is up. Nil when
    /// it stands in the main window's sheet.
    static var openWindow: UnsafeMutablePointer<GtkWidget>? { open?.window }

    /// Whether the open chooser stands in the main window's sheet rather than a window.
    static var openInSheet: Bool { open?.layer != nil }

    /// The week's column of the open chooser, nil while the room is too narrow for it.
    static var openRail: ModelWeekRail? { open?.rail }

    /// The suggestion the open chooser makes on the shown machine, wherever it shows it.
    static var openSuggestion: ModelChooserRow? { open?.chooser.suggestion }

    /// The open chooser's list of rows, for a check that measures it.
    static var openList: UnsafeMutablePointer<GtkWidget>? { open?.list }

    /// The suggestion's card pressed, as its head would be, for a check.
    static func inspectSuggestionForCheck() { open?.inspectSuggestion() }

    /// The suggestion turned down from its card, for a check.
    static func skipSuggestionForCheck() { open?.skipSuggestion() }

    /// What the pane beside the list is showing, for a check that reads it.
    static var openInspector: ModelInspector? { open?.inspector.shownInspector }

    /// The server whose models the open list shows.
    static var openMachine: String? { open?.chooser.machine }

    /// The rows the open list shows, for a check.
    static var openRows: [ModelChooserRow] { open?.chooser.rows ?? [] }

    /// The open week's board, for a check.
    static var openWeekBoard: ModelIntelBoardPopover? { open?.week }

    /// Opens the week from the inspector, as its press would, for a check.
    static func openWeekForCheck() {
        guard let window = open else { return }
        window.openWeek(on: window.inspector.root, x: nil, y: nil)
    }

    /// A press on a row of the open board, for a check.
    static func reachForCheck(_ route: ModelRoute) -> Bool {
        guard let window = open, window.week?.board.reachable.contains(where: { $0.route == route }) == true
        else { return false }
        window.reach(route)
        return true
    }

    /// Puts the cursor on a row and reads it into the pane, for a check.
    static func focusForCheck(_ row: ModelChooserRow) -> Bool {
        guard let window = open, let index = window.chooser.rows.firstIndex(where: { $0.id == row.id }) else {
            return false
        }
        window.chooser.focus(index)
        window.syncInspector()
        return true
    }

    /// A key, as the window would hear it.
    @discardableResult
    static func pressOpen(keyval: UInt32, state: UInt32 = 0) -> Bool {
        open?.key(keyval: keyval, state: state) ?? false
    }
}
