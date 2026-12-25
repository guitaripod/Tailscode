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
    nonisolated(unsafe) static var open: ModelChooserWindow?

    var chooser: ModelChooser
    /// What this opening is for and what its presses do. A room kept between openings is handed
    /// the next one's.
    var order: ModelChooserOrder
    /// What the list on show was made from, when, and in which colours it was drawn.
    var worn: ModelChooserAsk
    var wornAt = Date()
    var wornPalette = MatrixTheme.palette
    /// Whether anything about the list changed since it was laid out for its ask: a search, a
    /// fold, a tab, a level, the row in focus. A room nobody touched is still ready.
    var isTouched = false
    /// Whether the first screen of the list stands. A room being laid out ahead of a press is not
    /// ready until it does.
    var isStocked = false
    var onAddToParty: (@Sendable (ModelPick, UnsafeMutablePointer<GtkWidget>) -> Void)? {
        order.onAddToParty
    }
    var context: ChooserContext { order.context }
    var quotas: [UsageQuota] { order.quotas }
    /// The chooser's own window when it opens from a window without sheets; nil in the main
    /// window, where it rises in the sheet the Studio rises in.
    let window: UnsafeMutablePointer<GtkWidget>?
    let layer: SheetLayer?
    /// The week's column beside the pane, on a surface wide enough to hold it.
    var rail: ModelWeekRail?
    private let railSlot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    /// How wide the room is, which decides whether the week has a column.
    var roomWidth: Double = 0
    private var weekButton: UnsafeMutablePointer<GtkWidget>?
    let entry: UnsafeMutablePointer<GtkWidget>
    let list: UnsafeMutablePointer<GtkWidget>
    let scroller: UnsafeMutablePointer<GtkWidget>
    let count: UnsafeMutablePointer<GtkWidget>
    private let band: UnsafeMutablePointer<GtkWidget>
    let fold: UnsafeMutablePointer<GtkWidget>
    private let hint: UnsafeMutablePointer<GtkWidget>
    private let refreshButton: UnsafeMutablePointer<GtkWidget>
    /// The Masters above the models, while the order offers any.
    var masterSection: UnsafeMutablePointer<GtkWidget>?
    /// Set the moment a press fires, so a reader who taps twice sends one ask, not two — and
    /// cleared only by the catalog that answers it, `updateOpen`'s own rebuild.
    private var refreshInFlight = false
    var rowWidgets: [Gtk.WeakWidget] = []
    /// The lines of the current answer not yet drawn, and which answer they belong to.
    private var unfilled: ArraySlice<ListSlot> = []
    private var fillQueued = false
    private var queryQueued = false
    /// Where the list must land once GTK knows how tall the rebuilt box is. A scroller whose
    /// children were replaced this frame reports the old height — often one screenful — so a
    /// position set before that is clamped to the top and then stays there. Held until the
    /// adjustment's own `upper` says the real size, and cleared the moment it is honoured.
    var pendingScroll: Double?
    /// Which hold is current, so a rebuild that arrives during another's settle window does not
    /// have its own position let go by the older one's timer.
    var scrollGeneration = 0
    private var machineChips: [(profileID: String, widget: UInt)] = []
    private var doorChips: [(providerID: String?, widget: UInt)] = []
    let strip: UnsafeMutablePointer<GtkWidget>
    private let doorStrip: UnsafeMutablePointer<GtkWidget>
    private let consequence: UnsafeMutablePointer<GtkWidget>
    let inspector = ModelInspectorPane()
    var contextTokens: Int? { order.contextTokens }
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
        reached: Set<ModelSelection>? = nil,
        onRefresh: (@Sendable () -> Void)? = nil,
        onAddToParty: (@Sendable (ModelPick, UnsafeMutablePointer<GtkWidget>) -> Void)? = nil,
        onPick: @escaping @Sendable (ModelPick) -> Void
    ) {
        present(
            ModelChooserOrder(
                sources: sources, selected: selected, quotas: quotas, recents: recents,
                context: context, aim: aim, contextTokens: contextTokens, reached: reached,
                onRefresh: onRefresh,
                onAddToParty: onAddToParty, onPick: onPick),
            over: parent)
    }

    static func present(_ order: ModelChooserOrder, over parent: UnsafeMutablePointer<GtkWidget>?) {
        open?.close(animated: false)
        ModelIntelDesk.shared.refreshIfStale()
        let root = parent.flatMap { gtk_widget_get_root($0) }.map { UnsafeMutableRawPointer($0) }
        if let stack = SheetStack.shared, !stack.isUp, root == UnsafeMutableRawPointer(stack.window) {
            open = stack.chooserRoom.rise(for: order)
        } else {
            let ask = order.ask()
            let made = ModelChooserWindow(
                order: order, ask: ask, chooser: ModelChooserShelf.shared.take(ask), layer: nil, over: root)
            open = made
            made.showWindow()
        }
    }

    /// - Parameters:
    ///   - layer: the main window's sheet when the room stands in it, nil for a window of its own.
    ///   - root: the window that window stands over.
    init(
        order: ModelChooserOrder, ask: ModelChooserAsk, chooser: ModelChooser, layer: SheetLayer?,
        over root: UnsafeMutableRawPointer? = nil
    ) {
        self.order = order
        worn = ask
        self.chooser = chooser
        self.layer = layer
        if layer != nil {
            window = nil
        } else {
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

        count = Gtk.label("", css: "model-summary", wrap: true, selectable: false)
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
        band = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.margins(band, top: 2, bottom: 2, leading: 2, trailing: 2)
        gtk_box_append(ptr(column), band)

        scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_vexpand(scroller, 1)
        list = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        gtk_scrolled_window_set_child(op(scroller), list)
        gtk_box_append(ptr(column), scroller)

        hint = Gtk.label("", css: "chooser-hint", wrap: true, selectable: false)
        gtk_label_set_xalign(op(hint), 0)
        gtk_box_append(ptr(column), hint)
        watchPointer()

        Gtk.connect(UnsafeMutableRawPointer(entry), "changed") { [weak self] in
            self?.queryChangedSoon()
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
            Gtk.connect(UnsafeMutableRawPointer(adjustment), "value-changed") { [weak self] in
                Gtk.onMain { [weak self] in
                    self?.fillLater()
                }
            }
        }
        buildBand()
        if let layer { host(in: layer, bar: bar.bar, body: room) }
    }

    /// Puts the room up as a window of its own, over a window that has no sheets.
    private func showWindow() {
        guard let window else { return }
        let opened = ContinuousClock.now
        layHead()
        fill(rows: firstRows)
        isStocked = true
        settle(at: nil, revealingCursor: true)
        fillLater()
        Trace.mark("chooser built \(AskTimer.microseconds(since: opened))us rows=\(rowWidgets.count)")
        Trace.markAfterFrames(of: entry, 2) { "chooser shown \(AskTimer.microseconds(since: opened))us" }
        gtk_window_present(ptr(window))
        gtk_widget_grab_focus(entry)
    }

    /// Hands the room to the sheet the main window raises it in: its keys, its focus and its
    /// leaving. The room stays there from its first opening on.
    private func host(
        in layer: SheetLayer, bar: UnsafeMutablePointer<GtkWidget>, body: UnsafeMutablePointer<GtkWidget>
    ) {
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
        layer.onClosed = { [weak self] in
            guard let self else { return }
            if ModelChooserWindow.open === self { ModelChooserWindow.open = nil }
            SheetStack.shared?.chooserRoom.closed()
        }
        layer.onStood = { [weak self, weak layer] in
            guard let self, let layer else { return }
            self.fitRail(width: layer.frame.width)
        }
        layer.keys = { [weak self] keyval, state in
            self?.key(keyval: keyval, state: state) ?? false
        }
        layer.install(toolbar: bar, body: body)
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
        done.answers(to: "escape", .always)
        let trailing = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_append(ptr(trailing), FeatureGuideView.button { .models })
        gtk_box_append(ptr(trailing), done)
        gtk_center_box_set_end_widget(op(bar), trailing)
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
            detail: Localized.text("Every provider in this list"), kind: ModelDoorKind?.none,
            mark: MarkLook?.none)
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
        gtk_box_append(ptr(band), makeWeekButton())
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

    /// The way onto the week from the band above the list, shown while the week has no column.
    private func makeWeekButton() -> UnsafeMutablePointer<GtkWidget> {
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
        gtk_widget_set_visible(week, 0)
        weekButton = week
        return week
    }

    /// One ask in flight at a time: the button goes inert and spins the glyph, and whichever catalog
    /// answers next — this ask, or a watch still retrying on its own — is what turns it back on,
    /// since `updateOpen` calling `render` does not touch this row.
    private func pressRefresh() {
        guard let onRefresh = order.onRefresh, !refreshInFlight else { return }
        refreshInFlight = true
        gtk_widget_set_sensitive(refreshButton, 0)
        gtk_button_set_child(
            ptr(refreshButton), Gtk.label("…", css: "model-refresh-glyph", selectable: false))
        onRefresh()
    }

    private func rearmRefresh() {
        guard refreshInFlight else { return }
        refreshInFlight = false
        gtk_widget_set_sensitive(refreshButton, 1)
        gtk_button_set_child(
            ptr(refreshButton), Gtk.label("⟳", css: "model-refresh-glyph", selectable: false))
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
        isTouched = true
        syncCount()
        syncMachines()
        syncFold()
        render(keepingScroll: keepingScroll, revealingCursor: revealingCursor)
        rail?.syncSuggestion()
    }

    private func syncCount() {
        gtk_label_set_text(op(count), chooser.summary)
        Gtk.fitWrap(count, to: chooser.summary, ceiling: Self.lineCeiling)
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
        roomWidth = width
        guard wantsRail != (rail != nil) else { return }
        let touched = isTouched
        placeRail()
        refresh(keepingScroll: layer?.isStanding != true, revealingCursor: false)
        isTouched = touched
    }

    private var wantsRail: Bool { chooser.knowsTheWeek && roomWidth >= Self.railFrom }

    private func placeRail() {
        let wants = wantsRail
        if let shown = rail {
            gtk_box_remove(ptr(railSlot), shown.root)
            rail = nil
        }
        if wants {
            let made = ModelWeekRail(owner: self)
            rail = made
            gtk_box_append(ptr(railSlot), made.root)
        }
        gtk_widget_set_visible(railSlot, wants ? 1 : 0)
        if wants { closeWeek() }
        syncWeek()
    }

    /// The ways onto the week that a room without its column offers, and the list told whether
    /// the suggestion stands in that column or at its own head.
    private func syncWeek() {
        let stands = rail != nil
        if let weekButton {
            gtk_widget_set_visible(weekButton, chooser.knowsTheWeek && !stands ? 1 : 0)
        }
        wireWeek(fromPane: !stands)
        chooser.setLookInRail(stands)
    }

    /// The open list in the icons chosen now, where it stands: a row's own menu changes them over it.
    func wearIcons() {
        if rail != nil { placeRail() }
        buildMachines()
        refresh(keepingScroll: true, revealingCursor: false)
    }

    /// A catalog that arrived while the window is open — a server that came back from a restart —
    /// re-answers the list in place. What the reader was doing survives: the query, the filter and
    /// the fold are re-applied rather than reset.
    static func updateOpen(sources: [ModelSource]) {
        Gtk.onMain { open?.refreshSources(sources) }
    }

    /// The same catalogs again change nothing: the list a person is reading is not drawn again
    /// under their hand to say what it already says.
    private func refreshSources(_ sources: [ModelSource]) {
        order.sources = sources
        rearmRefresh()
        guard sources != worn.sources else { return }
        let query = chooser.query
        let machine = chooser.machine
        let door = chooser.door
        order.aim = chooser.aim
        let ask = order.ask()
        let was = worn
        worn = ask
        chooser = ask.chooser()
        chooser.setMachine(machine)
        chooser.setDoor(door)
        chooser.search(query)
        if wantsRail != (rail != nil) || (rail != nil && !was.readsTheWeek(as: ask)) {
            placeRail()
        } else {
            syncWeek()
        }
        buildMachines()
        refresh(keepingScroll: false)
    }

    /// Everything around the list said again for an order and the list made for it, with the list
    /// itself still to be filled: the field, the Masters, the tabs, the count, the pane and the
    /// week. What `fill` draws next is this answer's rows.
    func layHead(replacing was: ModelChooserAsk? = nil) {
        setsLevel = false
        if let raw = gtk_editable_get_text(op(entry)), raw.pointee != 0 {
            gtk_editable_set_text(op(entry), "")
        }
        gtk_entry_set_icon_from_icon_name(ptr(entry), GTK_ENTRY_ICON_SECONDARY, nil)
        rearmRefresh()
        gtk_widget_set_visible(refreshButton, order.onRefresh == nil ? 0 : 1)
        wireAsks()
        if wantsRail != (rail != nil) || (rail != nil && was?.readsTheWeek(as: worn) != true) {
            placeRail()
        } else {
            syncWeek()
        }
        layMasters()
        buildMachines()
        syncCount()
        syncFold()
        let keys = chooser.hint + " · " + chooser.inspectorHint(offersParty: onAddToParty != nil)
        gtk_label_set_text(op(hint), keys)
        Gtk.fitWrap(hint, to: keys, ceiling: Self.lineCeiling)
        rail?.syncSuggestion()
        syncInspector()
        queueRows()
        isTouched = false
    }

    /// How many rows are drawn before a list is shown: a screenful, and always the row in focus.
    var firstRows: Int { max(Self.firstScreen, chooser.cursor + 1) }

    var rowsStanding: Int { rowWidgets.count }

    var hasRowsWaiting: Bool { !unfilled.isEmpty }

    func close(animated: Bool = true) {
        closeWeek()
        if Self.open === self { Self.open = nil }
        if let window {
            gtk_window_destroy(ptr(window))
        } else if let layer {
            if animated { layer.dismiss() } else { layer.closeNow() }
        }
    }

    /// Keys typed faster than one answer is drawn ask one question: the field is read when the
    /// answer is made, so the keys queued behind the first fold into it.
    private func queryChangedSoon() {
        guard !queryQueued else { return }
        queryQueued = true
        Gtk.onMain { [weak self] in
            guard let self else { return }
            self.queryQueued = false
            self.queryChanged()
        }
    }

    private func queryChanged() {
        guard let raw = gtk_editable_get_text(op(entry)) else { return }
        let typed = String(cString: raw)
        guard typed.trimmingCharacters(in: .whitespaces) != chooser.query else { return }
        gtk_entry_set_icon_from_icon_name(
            ptr(entry), GTK_ENTRY_ICON_SECONDARY, typed.isEmpty ? nil : "edit-clear-symbolic")
        let start = ContinuousClock.now
        chooser.search(typed)
        let searched = AskTimer.microseconds(since: start)
        refresh(keepingScroll: false)
        Trace.mark(
            "chooser query search \(searched)us total \(AskTimer.microseconds(since: start))us rows=\(rowWidgets.count)")
        Trace.markAfterFrames(of: entry, 2) { "chooser query drawn \(AskTimer.microseconds(since: start))us" }
    }

    func key(keyval: UInt32, state: UInt32) -> Bool {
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
        let before = chooser.cursor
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
        let start = ContinuousClock.now
        if Self.walks(command) {
            walked(from: before)
        } else {
            refresh(keepingScroll: true)
        }
        Trace.mark("chooser key \(AskTimer.microseconds(since: start))us rows=\(rowWidgets.count)")
        return true
    }

    /// The keys that only move the cursor: nothing in the list changes but which row is read.
    private static func walks(_ command: ModelChooserCommand) -> Bool {
        switch command {
        case .up, .down, .top, .bottom: return true
        default: return false
        }
    }

    /// A walk moves the mark, re-reads the inspector and brings the row into view, leaving every
    /// row on screen standing: rebuilding three hundred rows to move one highlight cost a frame.
    private func walked(from before: Int) {
        isTouched = true
        fill(rows: chooser.cursor + 1)
        hoverToken += 1
        hoverRow = nil
        moveFocusMark(from: before)
        syncInspector()
        settle(at: nil, revealingCursor: true)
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
        let handler = order.onPick
        let taken = levelled(chosen)
        close()
        handler(taken)
    }

    /// The width of the column the chevron sits in, kept under every row that has no chevron so the
    /// list has one right edge rather than two.
    static let chevronWidth: Int32 = 24

    /// A row's name and its line under it wrap rather than cut, and a wrapping label with no
    /// ceiling asks for a guess at a pleasing shape instead of its whole width, so a sentence
    /// with room to spare broke under its last word. The ceiling is wider than any row.
    static let lineCeiling = 120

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
    func render(keepingScroll: Bool, revealingCursor: Bool) {
        let held = keepingScroll ? scrollOffset() : nil
        hoverToken += 1
        hoverRow = nil
        syncInspector()
        Gtk.removeChildren(of: list)
        queueRows()
        guard chooser.emptyResult == nil else { return }
        if held == nil {
            fill(rows: firstRows)
            fillLater()
        } else {
            fill(rows: Int.max)
        }
        gtk_widget_queue_draw(list)
        gtk_widget_queue_draw(scroller)
        settle(at: held, revealingCursor: revealingCursor)
    }

    /// Lines up the rows of the current answer for a list that has just been emptied, or says in
    /// their place that there are none.
    private func queueRows() {
        rowWidgets = []
        unfilled = []
        if let empty = chooser.emptyResult {
            let notice = Gtk.label(empty, css: "row-detail", wrap: true, selectable: false)
            gtk_label_set_xalign(op(notice), 0.5)
            Gtk.margins(notice, top: 28, bottom: 10, leading: 6, trailing: 6)
            gtk_box_append(ptr(list), notice)
            return
        }
        var slots: [ListSlot] = []
        var index = 0
        for section in chooser.sections {
            if !section.title.isEmpty { slots.append(.heading(section)) }
            for row in section.rows {
                slots.append(.row(row, index))
                index += 1
            }
        }
        unfilled = slots[...]
    }

    /// One line of the list waiting to be drawn: a family's heading, or a row and its place.
    enum ListSlot {
        case heading(ModelChooserSection)
        case row(ModelChooserRow, Int)
    }

    /// How many rows a new answer draws before its first frame: more than the tallest window
    /// shows, so the reader never sees the list arrive. The rest follow a chunk a frame.
    private static let firstScreen = 30
    private static let fillStep = 4
    private static let fillBudget = Duration.microseconds(1500)

    /// Appends waiting lines until `count` rows stand, or none are left.
    func fill(rows count: Int) {
        while rowWidgets.count < count, let slot = unfilled.popFirst() {
            switch slot {
            case .heading(let section):
                gtk_box_append(ptr(list), header(section))
            case .row(let row, let index):
                let widget = make(row, index: index)
                rowWidgets.append(Gtk.WeakWidget(widget))
                gtk_box_append(ptr(list), widget)
            }
        }
        if unfilled.allSatisfy({ if case .heading = $0 { true } else { false } }) {
            for case .heading(let section) in unfilled { gtk_box_append(ptr(list), header(section)) }
            unfilled = []
        }
    }

    /// Draws the rest of an answer between painted frames, so a query that matches three hundred
    /// rows shows its top at once instead of laying out all three hundred first. A newer answer
    /// stops an older one's fill. Nothing is added while the sheet is rising or leaving: every row
    /// added is laid out in the next frame, and forty of them in a frame of the motion was a frame
    /// the display had already shown again.
    func fillLater() {
        guard !unfilled.isEmpty, !fillQueued, layer?.state != .closed else { return }
        fillQueued = true
        Gtk.betweenFrames(of: list) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.fillQueued = false
                guard self.layer?.state != .closed, self.wantsRowsBelow else { return }
                if self.layer?.isMoving != true { self.fillWithinBudget() }
                self.fillLater()
            }
        }
    }

    /// Whether the rows drawn end less than two screens below what the reader sees. Rows past that
    /// are drawn as the list is scrolled toward them, so a reader who picks from the top never pays
    /// for six hundred rows built, laid out and torn down again.
    private var wantsRowsBelow: Bool {
        guard let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller)) else { return true }
        let page = gtk_adjustment_get_page_size(adjustment)
        guard page > 0 else { return true }
        let below = gtk_adjustment_get_upper(adjustment) - gtk_adjustment_get_value(adjustment) - page
        return below < page * 2
    }

    /// Adds rows until a slice of one frame at the fastest refresh is spent, at least a few, so the
    /// layout the next frame pays for them stays inside that frame too.
    private func fillWithinBudget() {
        let began = ContinuousClock.now
        repeat {
            fill(rows: rowWidgets.count + Self.fillStep)
        } while !unfilled.isEmpty && ContinuousClock.now - began < Self.fillBudget
    }

    func scrollOffset() -> Double? {
        guard let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller)) else { return nil }
        return gtk_adjustment_get_value(adjustment)
    }

    /// Picking a row means picking its model — except on a folded row someone clicked while it was
    /// closed and whose other providers they may want to see first. Clicking still picks: the
    /// chevron is what opens it, and ⌃→ does the same from the keyboard.
    func activate(_ index: Int) {
        chooser.focus(index)
        guard let row = chooser.focused else { return }
        pick(row.pick)
    }
}
