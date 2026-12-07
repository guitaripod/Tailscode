import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What the last walk of the chat list counted: the chats the scope holds, the ones the filter
/// kept, the ones that need the person outside it, and what each facet would show.
struct SidebarNarrowing: Equatable {
    var candidates = 0
    var matched = 0
    var outsideNeedsYou = 0
    var counts = ChatListFacetCounts()
}

/// Everything the filter panel draws, so it is built again only when one of these moves.
struct FilterPanelReading: Equatable {
    let lens: ChatListLens
    let counts: ChatListFacetCounts
    let places: ChatListPlaces
    let machines: [String]
    let views: [SavedChatView]
    let preset: ChatRowPreset
    let calendar: Bool
}

extension MainWindow {
    /// The place the list is held to: a project, a machine, or every chat.
    var listScope: ChatListScope {
        if let projectScope { return .project(projectScope) }
        if let machineScope { return .machine(profileID: machineScope) }
        return .all
    }

    /// The facets the filter panel set and the words typed in the search entry, as one filter.
    var effectiveFilter: ChatListFilter {
        listFilter.with(text: filter)
    }

    /// Where the list is and what narrows it, as one value.
    var listLens: ChatListLens { ChatListLens(scope: listScope, filter: effectiveFilter) }

    /// The saved view the list is showing now, if it shows one.
    var activeView: SavedChatView? {
        ChatListViews.active(ChatListSettingsStore.current.sortedViews, lens: listLens)
    }

    /// The chat open in the window, which the facets never take out of the list while it is read,
    /// while the person keeps the filter on through reading.
    func heldChats() -> Set<String> {
        guard ChatListSettingsStore.current.keepFilterWhileReading, let entry = activePane.entry else { return [] }
        return [SessionPinStore.key(entry.profileID, entry.session.id)]
    }

    func serverName(_ profileID: String) -> String? {
        knownProfiles.first { $0.id == profileID }?.name
            ?? entries.first { $0.profileID == profileID }?.profileName
    }

    /// Moves the list to `next`: its place, its facets and its words, in one draw.
    ///
    /// - Parameter announce: whether a screen reader hears the new line once it is drawn; a filter
    ///   let go of because a chat opened says nothing over the chat.
    func setLens(_ next: ChatListLens, announce: Bool = true) {
        guard next != listLens else { return }
        let typed = next.filter.text
        if typed != filter {
            if searchBoard != nil || searchRunning { leaveTranscriptSearch(render: false) }
            filter = typed
            gtk_editable_set_text(op(searchEntry), typed)
        }
        switch next.scope {
        case .all:
            projectScope = nil
            machineScope = nil
        case .machine(let profileID):
            projectScope = nil
            machineScope = profileID
        case .project(let project):
            machineScope = nil
            projectScope = project
        }
        listFilter = next.filter.facets
        announcesFilter = announce
        filterMoved()
    }

    /// Narrows the list by the facets of `next`, the place and the words kept.
    func setListFilter(_ next: ChatListFilter, announce: Bool = true) {
        var lens = listLens
        lens.filter = next.with(text: filter)
        setLens(lens, announce: announce)
    }

    /// Holds the list to one machine, or lets go of the machine with nil.
    func setMachineScope(_ profileID: String?) {
        setLens(listLens.placed(profileID.map { .machine(profileID: $0) } ?? .all))
    }

    /// The Unread facet on or off, the other facets left as they are.
    func toggleUnreadFilter() {
        setLens(listLens.togglingUnread())
    }

    /// Takes the facets and the typed words off in one press; the place has its own way out.
    func clearListFilter() {
        setLens(listLens.cleared)
        FileHandle.standardOutput.write(Data("FILTER off\n".utf8))
    }

    /// Brings in the chats that need the person but sit outside the facets.
    func includeOutside() {
        var next = listFilter
        next.states.insert(.needsYou)
        setListFilter(next)
    }

    /// Opening a chat from a filtered list lets go of the filter, when the person asked for that.
    func releaseFilterAfterOpening() {
        guard !ChatListSettingsStore.current.keepFilterWhileReading, listFilter.narrows else { return }
        setListFilter(.none, announce: false)
    }

    private func filterMoved() {
        cursor = 0
        lastSidebar = nil
        sidebarScrollTarget = 0
        renderSidebar()
        refreshFilterButton()
    }

    /// The button beside the search entry. Its panel stays open while facets and places are
    /// pressed, so a list is narrowed in a few presses with the counts and the list moving under
    /// them; a view, Save and Manage close it.
    func makeFilterButton() -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_menu_button_new()!
        gtk_menu_button_set_label(op(button), Localized.text("Filter"))
        gtk_menu_button_set_can_shrink(op(button), 1)
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "filter-button")
        let popover = gtk_popover_new()!
        Gtk.addClass(popover, "filter-panel")
        gtk_menu_button_set_popover(op(button), popover)
        Gtk.connect(UnsafeMutableRawPointer(popover), "show") { [weak self] in
            guard let self else { return }
            self.drawnFilterPanel = nil
            self.refreshFilterPanel(opening: true)
        }
        Gtk.onKey(popover) { [weak self] keyval, state in
            self?.filterPanelKey(keyval, state: state) ?? false
        }
        Tip.set(button, Localized.text("Narrow the chat list, switch views, or change how much a row says"))
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        filterButton = button
        filterPanel = popover
        return button
    }

    /// Names the view the list shows, or the facets on, and says Filter while nothing narrows.
    func refreshFilterButton() {
        guard let filterButton else { return }
        let title = ChatListViews.controlTitle(ChatListSettingsStore.current.sortedViews, lens: listLens)
        gtk_menu_button_set_label(op(filterButton), title)
        if listLens.narrows { Gtk.addClass(filterButton, "filter-on") } else { Gtk.removeClass(filterButton, "filter-on") }
        tailscode_set_accessible_label(
            filterButton, listLens.narrows ? Localized.text("Filter: %@", title) : Localized.text("Filter"))
    }

    private var filterPanelOpen: Bool {
        guard let filterPanel else { return false }
        return gtk_widget_get_mapped(filterPanel) != 0
    }

    /// Draws the panel again when what it says moved, and only while it is open. Opening draws it
    /// before the popover is sized, since a popover sized empty opens as a point.
    func refreshFilterPanel(opening: Bool = false) {
        guard opening || filterPanelOpen, let filterPanel else { return }
        let reading = currentFilterPanelReading()
        guard reading != drawnFilterPanel else { return }
        drawnFilterPanel = reading
        let body = filterPanelBody(reading)
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_max_content_height(op(scroller), 620)
        gtk_scrolled_window_set_propagate_natural_height(op(scroller), 1)
        gtk_scrolled_window_set_propagate_natural_width(op(scroller), 1)
        gtk_scrolled_window_set_child(op(scroller), body)
        gtk_popover_set_child(ptr(filterPanel), scroller)
        FileHandle.standardOutput.write(Data("FILTERPANEL \(filterPanelSummary(reading))\n".utf8))
    }

    /// What the panel draws now, read from the list.
    func currentFilterPanelReading() -> FilterPanelReading {
        let settings = ChatListSettingsStore.current
        let lens = listLens
        return FilterPanelReading(
            lens: lens, counts: sidebarNarrowing.counts, places: ChatListPlaces.reading(sidebarListed, lens: lens),
            machines: knownProfiles.map(\.id), views: settings.sortedViews, preset: settings.preset,
            calendar: calendarFocus != nil)
    }

    /// The panel's column: the facets, the views, the places and the rows.
    func filterPanelBody(_ reading: FilterPanelReading) -> UnsafeMutablePointer<GtkWidget> {
        let body = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(body, "filter-panel-body")
        appendArrangement(to: body, reading: reading)
        appendFacets(to: body, reading: reading)
        appendRuns(to: body, reading: reading)
        appendViews(to: body, reading: reading)
        appendPlaces(to: body, reading: reading)
        appendFoot(to: body, reading: reading)
        return body
    }

    /// The panel in one line, for the harness: what is on, the counts and the views.
    private func filterPanelSummary(_ reading: FilterPanelReading) -> String {
        let counts = reading.counts
        let views = reading.views.map { ChatListViews.active(reading.views, lens: reading.lens)?.id == $0.id ? "[\($0.name)]" : $0.name }
        let runs = counts.modelChoices(keeping: reading.lens.filter).map { "\($0):\(counts.models[$0] ?? 0)" }
            + counts.effortChoices(keeping: reading.lens.filter).map { "\($0):\(counts.efforts[$0] ?? 0)" }
        return "needs=\(counts.needsYou) working=\(counts.working) unread=\(counts.unread) runs=\(runs.joined(separator: ",")) all=\(reading.places.all) projects=\(reading.places.projects.map(\.scope.name).joined(separator: ",")) views=\(views.joined(separator: ","))"
    }

    func closeFilterPanelForDrive() { closeFilterPanel() }

    func filterPanelKeyForDrive(_ keyval: UInt32) -> Bool { filterPanelKey(keyval, state: 0) }

    private func closeFilterPanel() {
        guard let filterPanel else { return }
        gtk_popover_popdown(ptr(filterPanel))
    }

    private func panelHeading(_ words: String, in body: UnsafeMutablePointer<GtkWidget>) {
        let heading = Gtk.label(words, css: "filter-heading", selectable: false)
        gtk_label_set_xalign(op(heading), 0)
        gtk_box_append(ptr(body), heading)
    }

    /// Needs you, Working and Unread as three chips, each with what it would show.
    private func appendFacets(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.addClass(row, "filter-facets")
        gtk_box_set_homogeneous(ptr(row), 1)
        let facets = reading.lens.filter
        for bucket in ChatStateBucket.allCases {
            let key = bucket == .needsYou ? "n" : "w"
            gtk_box_append(
                ptr(row),
                facetChip(
                    bucket.title, count: reading.counts.count(bucket), on: facets.states.contains(bucket), key: key
                ) { [weak self] in
                    guard let self else { return }
                    self.setLens(self.listLens.toggling(bucket))
                })
        }
        gtk_box_append(
            ptr(row),
            facetChip(
                Localized.text("Unread"), count: reading.counts.unread, on: facets.unreadOnly, key: "u"
            ) { [weak self] in self?.toggleUnreadFilter() })
        gtk_box_append(ptr(body), row)
    }

    /// The models the place's chats run on, the busiest first, and the efforts they run at, each
    /// a chip with its count; nothing when no chat in the place says which.
    private func appendRuns(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        let facets = reading.lens.filter
        let models = reading.counts.modelChoices(keeping: facets, limit: 6)
        if !models.isEmpty {
            panelHeading(Localized.text("Model"), in: body)
            let chips = models.map { model in
                facetChip(
                    model, count: reading.counts.models[model] ?? 0, on: facets.models.contains(model), squeezes: true
                ) {
                    [weak self] in
                    guard let self else { return }
                    self.setLens(self.listLens.toggling(model: model))
                }
            }
            appendChipRow(chips, perLine: 2, to: body)
        }
        let efforts = reading.counts.effortChoices(keeping: facets)
        if !efforts.isEmpty {
            panelHeading(Localized.text("Effort"), in: body)
            let chips = efforts.map { effort in
                facetChip(effort, count: reading.counts.efforts[effort] ?? 0, on: facets.efforts.contains(effort)) {
                    [weak self] in
                    guard let self else { return }
                    self.setLens(self.listLens.toggling(effort: effort))
                }
            }
            appendChipRow(chips, perLine: 3, to: body)
        }
    }

    private func appendChipRow(
        _ chips: [UnsafeMutablePointer<GtkWidget>], perLine: UInt32, to body: UnsafeMutablePointer<GtkWidget>
    ) {
        let row = Gtk.wrapRow(chips, spacing: 4)
        gtk_flow_box_set_max_children_per_line(op(row), perLine)
        gtk_flow_box_set_min_children_per_line(op(row), perLine)
        gtk_flow_box_set_homogeneous(op(row), 1)
        gtk_widget_set_halign(row, GTK_ALIGN_FILL)
        Gtk.addClass(row, "filter-runs")
        gtk_box_append(ptr(body), row)
    }

    private func facetChip(
        _ title: String, count: Int, on: Bool, key: String? = nil, squeezes: Bool = false,
        press: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let chip = gtk_button_new()!
        Gtk.addClass(chip, "filter-facet")
        if on { Gtk.addClass(chip, "on") }
        if count == 0, !on { Gtk.addClass(chip, "empty") }
        let words = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_halign(words, GTK_ALIGN_CENTER)
        let name = Gtk.label(title, selectable: false)
        gtk_label_set_ellipsize(op(name), squeezes ? PANGO_ELLIPSIZE_MIDDLE : PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(words), name)
        let figure = Gtk.label(ChatListStatus.count(count), css: "filter-facet-count", selectable: false)
        gtk_label_set_ellipsize(op(figure), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(words), figure)
        gtk_button_set_child(ptr(chip), words)
        Tip.set(chip, key.map { "\(title)  ·  \($0)" } ?? title)
        tailscode_set_accessible_label(chip, "\(title), \(ChatListStatus.count(count))")
        Gtk.connect(UnsafeMutableRawPointer(chip), "clicked") { Gtk.onMain { press() } }
        return chip
    }

    /// One choice of the panel: a mark column so every name starts on one line, the name, a dim
    /// second line, and a figure or key at the end.
    private func choice(
        _ name: String, detail: String? = nil, trailing: String? = nil, trailingKey: Bool = false, on: Bool,
        indent: Bool = false, enabled: Bool = true, press: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let item = gtk_button_new()!
        Gtk.addClass(item, "filter-choice")
        if on { Gtk.addClass(item, "on") }
        if indent { Gtk.addClass(item, "filter-project") }
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let mark = Gtk.label(on ? "✓" : "", css: "filter-choice-mark", selectable: false)
        gtk_label_set_xalign(op(mark), 0)
        gtk_box_append(ptr(line), mark)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(words, 1)
        let title = Gtk.label(name, css: "filter-choice-name", selectable: false)
        gtk_label_set_xalign(op(title), 0)
        gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_END)
        gtk_box_append(ptr(words), title)
        if let detail, !detail.isEmpty {
            let second = Gtk.label(detail, css: "filter-choice-detail", selectable: false)
            gtk_label_set_xalign(op(second), 0)
            gtk_label_set_ellipsize(op(second), PANGO_ELLIPSIZE_END)
            gtk_label_set_max_width_chars(op(second), 40)
            gtk_box_append(ptr(words), second)
        }
        gtk_box_append(ptr(line), words)
        if let trailing {
            let end = Gtk.label(trailing, css: trailingKey ? "filter-choice-key" : "filter-choice-count", selectable: false)
            gtk_widget_set_valign(end, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(line), end)
        }
        gtk_button_set_child(ptr(item), line)
        gtk_widget_set_sensitive(item, enabled ? 1 : 0)
        Gtk.connect(UnsafeMutableRawPointer(item), "clicked") { Gtk.onMain { press() } }
        return item
    }

    /// The saved views, keyed 1 to 6, the one showing marked; pressing it again shows every chat.
    /// Save is offered only for a list that narrows and is not a view already.
    private func appendViews(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        let active = ChatListViews.active(reading.views, lens: reading.lens)
        let canSave = reading.lens.narrows && active == nil
        guard !reading.views.isEmpty || canSave else { return }
        panelHeading(ChatListSettingsWords.viewsTitle, in: body)
        let profiles = Set(reading.machines)
        let projects = listedProjects()
        for (index, saved) in reading.views.enumerated() {
            let reason = saved.unavailable(profiles: profiles, projects: projects)
            let detail = ChatListViews.detail(saved, profiles: profiles, projects: projects, serverName: serverName)
            gtk_box_append(
                ptr(body),
                choice(
                    saved.name, detail: detail, trailing: "\(index + 1)", trailingKey: true,
                    on: saved.id == active?.id, enabled: reason == nil
                ) { [weak self] in self?.pressView(saved) })
        }
        if canSave {
            let suggested = reading.lens.suggestedName(serverName: serverName)
            gtk_box_append(
                ptr(body),
                choice(Localized.text("Save View…"), detail: suggested, on: false) { [weak self] in
                    self?.closeFilterPanel()
                    self?.askToSaveView()
                })
        }
        if !reading.views.isEmpty {
            gtk_box_append(
                ptr(body),
                choice(Localized.text("Manage Views…"), on: false) { [weak self] in
                    self?.closeFilterPanel()
                    self?.presentViewManager()
                })
        }
    }

    /// Every chat, each machine with the projects it was busiest in lately under it, each with
    /// the chats the filter would keep there.
    private func appendPlaces(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        panelHeading(Localized.text("Where"), in: body)
        let lens = reading.lens
        let places = reading.places
        gtk_box_append(
            ptr(body),
            choice(
                ChatListScope.all.title(serverName: serverName), trailing: ChatListStatus.count(places.all),
                on: lens.scope == .all
            ) { [weak self] in self?.setLens(lens.placed(.all)) })
        var machines = reading.machines
        for project in places.projects where !machines.contains(project.scope.profileID) {
            machines.append(project.scope.profileID)
        }
        for profileID in machines {
            let scope = ChatListScope.machine(profileID: profileID)
            gtk_box_append(
                ptr(body),
                choice(
                    serverName(profileID) ?? profileID, trailing: ChatListStatus.count(places.machines[profileID] ?? 0),
                    on: lens.scope == scope
                ) { [weak self] in self?.setLens(lens.placed(scope)) })
            for project in places.projects where project.scope.profileID == profileID {
                let place = ChatListScope.project(project.scope)
                let on = lens.scope == place
                gtk_box_append(
                    ptr(body),
                    choice(
                        project.scope.name, trailing: ChatListStatus.count(project.count), on: on, indent: true
                    ) { [weak self] in self?.setLens(lens.placed(on ? scope : place)) })
            }
        }
    }

    /// How much a row says, and the way back to every chat.
    /// The list filed by when or as a calendar, which closes the panel since the calendar takes
    /// the place the panel narrows.
    private func appendArrangement(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        let arrangement = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(arrangement, "linked")
        Gtk.addClass(arrangement, "range-switch")
        Gtk.addClass(arrangement, "filter-arrangement")
        for (title, shows) in [(ChatCalendarWords.list, false), (ChatCalendarWords.calendar, true)] {
            let button = Gtk.button(title) { [weak self] in
                Gtk.onMain { [weak self] in
                    self?.closeFilterPanel()
                    self?.setCalendar(shows)
                }
            }
            gtk_widget_set_hexpand(button, 1)
            if shows == reading.calendar { Gtk.addClass(button, "on") }
            gtk_box_append(ptr(arrangement), button)
        }
        gtk_box_append(ptr(body), arrangement)
    }

    private func appendFoot(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        panelHeading(ChatListSettingsWords.rowsTitle, in: body)
        let foot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(foot, "filter-foot")
        let presets = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(presets, "linked")
        Gtk.addClass(presets, "range-switch")
        for preset in ChatRowPreset.allCases {
            let button = Gtk.button(preset.title) {
                Gtk.onMain { ChatListSettingsStore.update { $0.preset = preset } }
            }
            if preset == reading.preset { Gtk.addClass(button, "on") }
            Tip.set(button, preset.explanation)
            gtk_box_append(ptr(presets), button)
        }
        gtk_widget_set_hexpand(presets, 1)
        gtk_widget_set_halign(presets, GTK_ALIGN_START)
        gtk_box_append(ptr(foot), presets)
        if reading.lens.narrows {
            let clear = Gtk.button(ChatListScope.all.title(serverName: serverName), css: ["flat"]) { [weak self] in
                Gtk.onMain { [weak self] in self?.setLens(.everything) }
            }
            Tip.set(clear, Localized.text("Show the chats of every machine"))
            gtk_box_append(ptr(foot), clear)
        }
        gtk_box_append(ptr(body), foot)
    }

    /// n, w and u turn the facets on and off, 1 to 6 press a view, 0 shows every chat.
    private func filterPanelKey(_ keyval: UInt32, state: UInt32) -> Bool {
        guard state & UInt32(GDK_CONTROL_MASK.rawValue | GDK_ALT_MASK.rawValue) == 0 else { return false }
        switch keyval {
        case UInt32(GDK_KEY_n): setLens(listLens.toggling(.needsYou))
        case UInt32(GDK_KEY_w): setLens(listLens.toggling(.working))
        case UInt32(GDK_KEY_u): toggleUnreadFilter()
        case UInt32(GDK_KEY_0): setLens(.everything)
        case UInt32(GDK_KEY_1)...UInt32(GDK_KEY_6):
            let views = ChatListSettingsStore.current.sortedViews
            let index = Int(keyval - UInt32(GDK_KEY_1))
            guard index < views.count else { return true }
            pressView(views[index])
        default: return false
        }
        return true
    }

    /// Every project the listing holds a chat in, which is what a project view needs to be applied.
    func listedProjects() -> Set<ProjectScope> {
        Set(entries.compactMap { entry in
            entry.session.directory.map { ProjectScope(profileID: entry.profileID, directory: $0) }
        })
    }

    /// A view pressed: the list goes into it, or back to every chat when it already shows it.
    func pressView(_ saved: SavedChatView) {
        guard saved.unavailable(profiles: Set(knownProfiles.map(\.id)), projects: listedProjects()) == nil else { return }
        closeFilterPanel()
        let next = ChatListViews.pressing(saved, from: listLens)
        setLens(next)
        FileHandle.standardOutput.write(Data("VIEW \(next == .everything ? "off" : saved.name)\n".utf8))
    }

    /// Names what the list is showing and keeps it, words and place included. Saving a list a
    /// view already shows renames that view.
    func askToSaveView() {
        let lens = listLens
        guard lens.narrows else { return }
        let scopeTitle = lens.scope.title(serverName: serverName)
        Dialogs.prompt(
            title: Localized.text("Save View"),
            body: lens.summary(serverName: serverName),
            placeholder: Localized.text("Name"), initial: lens.suggestedName(serverName: serverName),
            confirmLabel: Localized.text("Save"), parent: window
        ) { [weak self] name in
            Gtk.onMain { [weak self] in
                guard ChatListSettingsStore.canSave(name: name, lens: lens) else {
                    Dialogs.confirm(
                        title: Localized.text("Save View"), body: ChatListSettingsStore.fullLine,
                        confirmLabel: Localized.text("Manage Views…"), destructive: false, parent: self?.window
                    ) { [weak self] in Gtk.onMain { [weak self] in self?.presentViewManager() } }
                    return
                }
                ChatListSettingsStore.saveView(name: name, lens: lens, scopeTitle: scopeTitle)
                self?.refreshFilterButton()
            }
        }
    }

    /// The views in a window of their own, over this window.
    func presentViewManager() {
        ChatViewManager.present(parent: window)
    }

    /// The line a filtered list wears under the search entry, rebuilt only when what it says moves.
    func refreshFilterStatus() {
        let scopeTitle: String? = listScope == .all ? nil : listScope.title(serverName: serverName)
        let status = ChatListStatus.reading(
            filter: effectiveFilter, scopeTitle: scopeTitle, matched: sidebarNarrowing.matched,
            candidates: sidebarNarrowing.candidates, outsideNeedsYou: sidebarNarrowing.outsideNeedsYou,
            view: activeView?.name)
        refreshFilterPanel()
        refreshFilterButton()
        if announcesFilter {
            announcesFilter = false
            if let window, tailscode_can_announce() != 0 {
                tailscode_accessible_announce(window, ChatListStatus.announcement(status), 0)
            }
        }
        guard status != drawnFilterStatus || (status == nil) != (gtk_widget_get_visible(sidebarStatus) == 0)
        else { return }
        drawnFilterStatus = status
        Gtk.removeChildren(of: sidebarStatus)
        gtk_widget_set_visible(sidebarStatus, status == nil ? 0 : 1)
        guard let status else { return }
        let top = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        let line = Gtk.label(status.line, css: "row-detail", selectable: false)
        gtk_widget_set_name(line, "filter-status-line")
        gtk_label_set_ellipsize(op(line), PANGO_ELLIPSIZE_END)
        gtk_label_set_xalign(op(line), 0)
        gtk_widget_set_hexpand(line, 1)
        Tip.set(line, status.spoken)
        gtk_box_append(ptr(top), line)
        let clear = Gtk.button("✕", css: ["flat", "dim"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.clearListFilter() }
        }
        Tip.set(clear, ChatListStatus.clearTitle)
        tailscode_set_accessible_label(clear, ChatListStatus.clearTitle)
        gtk_box_append(ptr(top), clear)
        gtk_box_append(ptr(sidebarStatus), top)
        if let outside = status.outsideLine {
            let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
            let words = Gtk.label(outside, css: "news-ask", selectable: false)
            gtk_widget_set_name(words, "filter-status-outside")
            gtk_label_set_ellipsize(op(words), PANGO_ELLIPSIZE_END)
            gtk_label_set_xalign(op(words), 0)
            gtk_widget_set_hexpand(words, 1)
            gtk_box_append(ptr(row), words)
            gtk_box_append(
                ptr(row),
                Gtk.button(ChatListStatus.includeTitle, css: ["flat"]) { [weak self] in
                    Gtk.onMain { [weak self] in self?.includeOutside() }
                })
            gtk_box_append(ptr(sidebarStatus), row)
        }
    }

    /// What an empty list says while a filter narrows it: the filter by name.
    func filteredEmptyReading() -> String? {
        guard effectiveFilter.isActive else { return nil }
        let scopeTitle: String? = listScope == .all ? nil : listScope.title(serverName: serverName)
        return ChatListStatus.reading(
            filter: effectiveFilter, scopeTitle: scopeTitle, matched: 0,
            candidates: sidebarNarrowing.candidates, outsideNeedsYou: sidebarNarrowing.outsideNeedsYou)?.emptyLine
    }

    /// The line the harness reads: what the status says, or nothing.
    var filterStatusReading: String? {
        drawnFilterStatus.map { status in [status.line, status.outsideLine].compactMap { $0 }.joined(separator: " | ") }
    }
}

/// The saved views, managed: shared by the filter button's Manage Views and Settings.
enum ChatViewManager {
    /// The views in a window of their own: each one's facets and place, with Rename and Delete,
    /// redrawn whenever the store moves, so a view saved from the list meanwhile is there.
    static func present(parent: UnsafeMutablePointer<GtkWidget>?) {
        let (dialog, content, actions) = Dialogs.windowWithActions(
            title: Localized.text("Manage Views"), parent: parent)
        let list = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_box_append(ptr(content), list)
        let held = Gtk.WeakWidget(list)
        let owner = parent.map(Gtk.WeakWidget.init)
        let fill: @Sendable () -> Void = {
            Gtk.onMain {
                guard let list = held.widget else { return }
                fill(list, parent: owner)
            }
        }
        fill()
        let watch = NotificationCenter.default.addObserver(
            forName: ChatListSettingsStore.didChange, object: nil, queue: nil
        ) { _ in fill() }
        let done = Gtk.button(Localized.text("Done"), css: ["suggested-action"]) {
            Gtk.onMain {
                guard let list = held.widget else { return }
                Dialogs.close(list)
            }
        }
        gtk_box_append(ptr(actions), done)
        let token = ObserverToken(watch)
        Gtk.connect(UnsafeMutableRawPointer(dialog), "destroy") {
            NotificationCenter.default.removeObserver(token.observer)
        }
        gtk_window_present(ptr(dialog))
    }

    private static func fill(_ list: UnsafeMutablePointer<GtkWidget>, parent: Gtk.WeakWidget?) {
        Gtk.removeChildren(of: list)
        let views = ChatListSettingsStore.current.sortedViews
        guard !views.isEmpty else {
            gtk_box_append(
                ptr(list),
                Gtk.label(
                    Localized.text("No views yet. Narrow the list, then choose Save View."), css: "row-detail",
                    wrap: true, selectable: false))
            return
        }
        for saved in views {
            let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            gtk_widget_set_hexpand(words, 1)
            gtk_box_append(ptr(words), Gtk.label(saved.name, css: "row-title", selectable: false))
            let detail = saved.lens.summary(serverName: { _ in nil }, scopeTitle: saved.scopeTitle) ?? ""
            if !detail.isEmpty {
                gtk_box_append(ptr(words), Gtk.label(detail, css: "row-detail", selectable: false))
            }
            gtk_box_append(ptr(row), words)
            let id = saved.id
            let name = saved.name
            gtk_box_append(
                ptr(row),
                Gtk.button(Localized.text("Rename…"), css: ["flat"]) {
                    Gtk.onMain {
                        Dialogs.prompt(
                            title: Localized.text("Rename View"), body: nil, placeholder: Localized.text("Name"),
                            initial: name, confirmLabel: Localized.text("Rename"), parent: parent?.widget
                        ) { next in
                            Gtk.onMain { ChatListSettingsStore.renameView(id: id, to: next) }
                        }
                    }
                })
            gtk_box_append(
                ptr(row),
                Gtk.button(Localized.text("Delete"), css: ["flat", "destructive-action"]) {
                    Gtk.onMain { ChatListSettingsStore.deleteView(id: id) }
                })
            gtk_box_append(ptr(list), row)
        }
        gtk_box_append(
            ptr(list),
            Gtk.label(
                Localized.text("A view keeps the filter, the words and the place."), css: "row-detail",
                wrap: true, selectable: false))
    }
}

extension MainWindow {
    /// The `lens` drive verb: `panel` opens the filter panel, `close` shuts it, `n`, `w`, `u`, `0`
    /// and `1` to `6` are the panel's own keys, `words:…` types into the search entry,
    /// `machine:…` and `project:…` hold the list to a place, and `save:…` keeps the list as a view.
    func driveLens(_ argument: String) {
        let (verb, rest) = argument.split(separator: ":", maxSplits: 1).map(String.init).splitFirst()
        switch verb {
        case "panel":
            if let filterButton { gtk_menu_button_popup(op(filterButton)) }
        case "close":
            closeFilterPanelForDrive()
        case "window":
            let (dialog, content) = Dialogs.window(title: Localized.text("Filter"), parent: window, width: 360)
            gtk_box_append(ptr(content), filterPanelBody(currentFilterPanelReading()))
            gtk_window_present(ptr(dialog))
        case "words":
            gtk_editable_set_text(op(searchEntry), rest)
            applyFilterFromEntry()
        case "model":
            setLens(listLens.toggling(model: rest))
        case "effort":
            setLens(listLens.toggling(effort: rest))
        case "machine":
            setLens(listLens.placed(.machine(profileID: rest)))
        case "project":
            guard let entry = entries.first(where: { $0.session.directory.map { URL(fileURLWithPath: $0).lastPathComponent } == rest })
            else { break }
            setLens(listLens.placed(.project(ProjectScope(of: entry))))
        case "save":
            ChatListSettingsStore.saveView(name: rest, lens: listLens, scopeTitle: listScope.title(serverName: serverName))
            refreshFilterButton()
        default:
            for scalar in verb.unicodeScalars {
                _ = filterPanelKeyForDrive(scalar.value)
            }
        }
        let label = filterButton.flatMap { gtk_menu_button_get_label(op($0)) }.map { String(cString: $0) } ?? ""
        FileHandle.standardOutput.write(
            Data("LENS \(argument) button=\(label) status=\(filterStatusReading ?? "-") visible=\(visible.count)\n".utf8))
    }
}

private extension Array where Element == String {
    func splitFirst() -> (String, String) { (first ?? "", count > 1 ? self[1] : "") }
}
