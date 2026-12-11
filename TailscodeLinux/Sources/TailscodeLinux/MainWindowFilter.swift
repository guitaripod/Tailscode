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
    let matched: Int
    let candidates: Int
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
        let shell = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(shell, "filter-panel-body")
        appendHead(to: shell, reading: reading)
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_max_content_height(op(scroller), 620)
        gtk_scrolled_window_set_propagate_natural_height(op(scroller), 1)
        gtk_scrolled_window_set_propagate_natural_width(op(scroller), 1)
        gtk_scrolled_window_set_child(op(scroller), filterPanelSections(reading))
        gtk_box_append(ptr(shell), scroller)
        gtk_popover_set_child(ptr(filterPanel), shell)
        FileHandle.standardOutput.write(Data("FILTERPANEL \(filterPanelSummary(reading))\n".utf8))
    }

    /// What the panel draws now, read from the list.
    func currentFilterPanelReading() -> FilterPanelReading {
        let settings = ChatListSettingsStore.current
        let lens = listLens
        return FilterPanelReading(
            lens: lens, counts: sidebarNarrowing.counts, places: ChatListPlaces.reading(sidebarListed, lens: lens),
            machines: knownProfiles.map(\.id), views: settings.sortedViews, preset: settings.preset,
            calendar: calendarFocus != nil, matched: sidebarNarrowing.matched,
            candidates: sidebarNarrowing.candidates)
    }

    /// The panel's frame: what the filter keeps in one line, then the facets, runs, places, views
    /// and the two settings that change how the list is read.
    func filterPanelBody(_ reading: FilterPanelReading) -> UnsafeMutablePointer<GtkWidget> {
        let body = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(body, "filter-panel-body")
        appendHead(to: body, reading: reading)
        gtk_box_append(ptr(body), filterPanelSections(reading))
        return body
    }

    private func filterPanelSections(_ reading: FilterPanelReading) -> UnsafeMutablePointer<GtkWidget> {
        let sections = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(sections, "filter-sections")
        appendFacets(to: sections, reading: reading, first: true)
        appendRuns(to: sections, reading: reading)
        appendPlaces(to: sections, reading: reading)
        appendViews(to: sections, reading: reading)
        appendFoot(to: sections, reading: reading)
        return sections
    }

    /// What the panel says about the whole list before a facet is pressed: how many chats the
    /// filter keeps out of the place's own, and the way back to all of them.
    private func appendHead(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(head, "filter-head")
        gtk_box_append(
            ptr(head), Gtk.label(Localized.text("Filter"), css: "filter-head-title", selectable: false))
        let summary = Gtk.label(
            reading.lens.filter.isActive
                ? Localized.text(
                    "%@ of %@", ChatListStatus.count(reading.matched),
                    ChatCalendarWords.chats(reading.candidates))
                : ChatCalendarWords.chats(reading.candidates),
            css: "filter-summary", selectable: false)
        gtk_label_set_ellipsize(op(summary), PANGO_ELLIPSIZE_END)
        gtk_widget_set_hexpand(summary, 1)
        gtk_box_append(ptr(head), summary)
        let clear = Gtk.button("✕", css: ["flat", "filter-head-clear"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.clearListFilter() }
        }
        gtk_widget_set_valign(clear, GTK_ALIGN_CENTER)
        Tip.set(clear, ChatListStatus.clearTitle)
        tailscode_set_accessible_label(clear, ChatListStatus.clearTitle)
        gtk_widget_set_visible(clear, reading.lens.filter.isActive ? 1 : 0)
        gtk_box_append(ptr(head), clear)
        gtk_box_append(ptr(body), head)
    }

    /// A section of the panel: a rule above all but the first, a quiet heading, and the box its
    /// rows are written into. The heading may carry one small action on its right.
    private func panelSection(
        _ title: String?, first: Bool = false, action: UnsafeMutablePointer<GtkWidget>? = nil,
        in body: UnsafeMutablePointer<GtkWidget>
    ) -> UnsafeMutablePointer<GtkWidget> {
        let section = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(section, "filter-section")
        if first { Gtk.addClass(section, "filter-section-first") }
        if let title {
            let heading = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
            Gtk.addClass(heading, "filter-section-head")
            let label = Gtk.label(title, css: "filter-heading", selectable: false)
            gtk_widget_set_hexpand(label, 1)
            gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
            gtk_box_append(ptr(heading), label)
            if let action { gtk_box_append(ptr(heading), action) }
            gtk_box_append(ptr(section), heading)
        }
        gtk_box_append(ptr(body), section)
        return section
    }

    private func panelAction(
        _ title: String, press: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = Gtk.button(title, css: ["flat", "filter-heading-action"]) { Gtk.onMain { press() } }
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        return button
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

    /// Needs you, Working and Unread as three chips, each with the state's own glyph, what it
    /// would show and the key that reaches it.
    private func appendFacets(
        to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading, first: Bool = false
    ) {
        let section = panelSection(nil, first: first, in: body)
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        Gtk.addClass(row, "filter-facets")
        gtk_box_set_homogeneous(ptr(row), 1)
        let facets = reading.lens.filter
        let buckets = [
            FacetChoice(
                bucket: .needsYou, title: ChatStateBucket.needsYou.title, glyph: "⏸",
                glyphCSS: "glyph-needs", count: reading.counts.count(.needsYou),
                on: facets.states.contains(.needsYou), key: "n",
                empty: Localized.text("No chats need you")),
            FacetChoice(
                bucket: .working, title: ChatStateBucket.working.title, glyph: "◐",
                glyphCSS: "glyph-running", count: reading.counts.count(.working),
                on: facets.states.contains(.working), key: "w",
                empty: Localized.text("No chats are working")),
            FacetChoice(
                bucket: nil, title: Localized.text("Unread"), glyph: "●",
                glyphCSS: "glyph-running", count: reading.counts.unread, on: facets.unreadOnly,
                key: "u", empty: Localized.text("Everything is read")),
        ]
        for facet in buckets {
            gtk_box_append(
                ptr(row),
                facetChip(
                    facet.title, glyph: facet.glyph, glyphCSS: facet.glyphCSS, count: facet.count,
                    on: facet.on, key: facet.key, empty: facet.empty
                ) { [weak self] in
                    guard let self else { return }
                    if let bucket = facet.bucket {
                        self.setLens(self.listLens.toggling(bucket))
                    } else {
                        self.toggleUnreadFilter()
                    }
                })
        }
        gtk_box_append(ptr(section), row)
    }

    /// The models the place's chats run on, the busiest first, and the efforts they run at, each
    /// a row with the company's own mark, its count and the way to reach it again.
    private func appendRuns(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        let facets = reading.lens.filter
        let models = reading.counts.modelChoices(keeping: facets, limit: 6)
        if !models.isEmpty {
            let section = panelSection(Localized.text("Model"), in: body)
            let chips = models.map { model in
                modelChip(
                    model, count: reading.counts.models[model] ?? 0, on: facets.models.contains(model)
                ) { [weak self] in
                    guard let self else { return }
                    self.setLens(self.listLens.toggling(model: model))
                }
            }
            appendChipRow(chips, perLine: 2, to: section)
        }
        let efforts = reading.counts.effortChoices(keeping: facets)
        if !efforts.isEmpty {
            let section = panelSection(Localized.text("Effort"), in: body)
            let chips = efforts.map { effort in
                effortChip(
                    effort, options: efforts, count: reading.counts.efforts[effort] ?? 0,
                    on: facets.efforts.contains(effort)
                ) { [weak self] in
                    guard let self else { return }
                    self.setLens(self.listLens.toggling(effort: effort))
                }
            }
            appendChipRow(chips, perLine: 3, to: section)
        }
    }

    private func appendChipRow(
        _ chips: [UnsafeMutablePointer<GtkWidget>], perLine: UInt32, to body: UnsafeMutablePointer<GtkWidget>
    ) {
        let row = Gtk.wrapRow(chips, spacing: 3)
        gtk_flow_box_set_max_children_per_line(op(row), perLine)
        gtk_flow_box_set_min_children_per_line(op(row), perLine)
        gtk_flow_box_set_homogeneous(op(row), 1)
        gtk_flow_box_set_row_spacing(op(row), 3)
        gtk_widget_set_halign(row, GTK_ALIGN_FILL)
        Gtk.addClass(row, "filter-runs")
        gtk_box_append(ptr(body), row)
    }

    private func facetChip(
        _ title: String, glyph: String, glyphCSS: String, count: Int, on: Bool, key: String, empty: String,
        press: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let chip = gtk_button_new()!
        Gtk.addClass(chip, "filter-facet")
        if on { Gtk.addClass(chip, "on") }
        if count == 0, !on { Gtk.addClass(chip, "empty") }
        let words = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_widget_set_halign(words, GTK_ALIGN_FILL)
        let mark = Gtk.label(glyph, css: glyphCSS, selectable: false)
        gtk_label_set_xalign(op(mark), 0.5)
        gtk_widget_set_size_request(mark, 14, -1)
        gtk_box_append(ptr(words), mark)
        let name = Gtk.label(title, css: "filter-facet-name", selectable: false)
        gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_END)
        gtk_widget_set_hexpand(name, 1)
        gtk_box_append(ptr(words), name)
        let figure = Gtk.label(ChatListStatus.count(count), css: "filter-facet-count", selectable: false)
        gtk_label_set_ellipsize(op(figure), PANGO_ELLIPSIZE_NONE)
        gtk_label_set_xalign(op(figure), 1)
        gtk_box_append(ptr(words), figure)
        gtk_button_set_child(ptr(chip), words)
        gtk_widget_set_hexpand(chip, 1)
        gtk_widget_set_halign(chip, GTK_ALIGN_FILL)
        Tip.set(
            chip,
            count == 0 && !on
                ? "\(empty)  ·  \(key)"
                : "\(title)  ·  \(ChatListStatus.count(count))  ·  \(key)")
        tailscode_set_accessible_label(
            chip, Self.spokenChip(title, count: count, on: on, key: key))
        Gtk.connect(UnsafeMutableRawPointer(chip), "clicked") { Gtk.onMain { press() } }
        return chip
    }

    /// What a screen reader says for a chip: its name, its count, whether it is on and the key
    /// that reaches it, in the person's language.
    private static func spokenChip(_ name: String, count: Int, on: Bool, key: String? = nil) -> String {
        [
            name, ChatListStatus.count(count), on ? Localized.text("selected") : nil,
            key.map { Localized.text("Key: %@", $0) },
        ].compactMap { $0 }.joined(separator: ", ")
    }

    /// A model's row: the company's own mark where the name is one this app can place, a dot in
    /// the family's hue where it cannot, the name and the chats that run on it.
    private func modelChip(
        _ model: String, count: Int, on: Bool, press: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let chip = gtk_button_new()!
        Gtk.addClass(chip, "filter-token")
        if on { Gtk.addClass(chip, "on") }
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        let mark = BrandMark.maker(id: model)
        if let mark {
            gtk_box_append(ptr(line), BrandMarkView.widget(mark, side: BrandMarkView.rowSide))
        } else {
            let dot = Gtk.label("●", css: "filter-model-dot", selectable: false)
            Gtk.addClass(dot, ModelTint.identityClass(family: ModelTint.family(model), name: model))
            gtk_label_set_xalign(op(dot), 0.5)
            gtk_widget_set_size_request(dot, BrandMarkView.rowSide, -1)
            gtk_box_append(ptr(line), dot)
        }
        let name = Gtk.label(model, css: "filter-token-name", selectable: false)
        gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_END)
        gtk_label_set_max_width_chars(op(name), 20)
        gtk_widget_set_hexpand(name, 1)
        gtk_box_append(ptr(line), name)
        let figure = Gtk.label(ChatListStatus.count(count), css: "filter-token-count", selectable: false)
        gtk_label_set_xalign(op(figure), 1)
        gtk_box_append(ptr(line), figure)
        gtk_button_set_child(ptr(chip), line)
        gtk_widget_set_hexpand(chip, 1)
        gtk_widget_set_halign(chip, GTK_ALIGN_FILL)
        Tip.set(chip, "\(model)  ·  \(ChatListStatus.count(count))")
        tailscode_set_accessible_label(
            chip, Self.spokenChip(model, count: count, on: on))
        Gtk.connect(UnsafeMutableRawPointer(chip), "clicked") { Gtk.onMain { press() } }
        return chip
    }

    /// An effort row: the level in its own heat, the same bars the dial draws, and its count.
    private func effortChip(
        _ effort: String, options: [String], count: Int, on: Bool,
        press: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let chip = gtk_button_new()!
        Gtk.addClass(chip, "filter-token")
        if on { Gtk.addClass(chip, "on") }
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        let power = ModelDial.isPower(effort)
        let name: UnsafeMutablePointer<GtkWidget>
        if power {
            name = Gtk.markupLabel(ModelDialPopover.rainbowMarkup(effort), css: "filter-effort-name", wrap: false)
            gtk_label_set_selectable(op(name), 0)
        } else {
            name = Gtk.label(effort, css: "filter-effort-name", selectable: false)
            gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_END)
        }
        if let tint = ModelTint.effortClass(effort) { Gtk.addClass(name, tint) }
        gtk_widget_set_hexpand(name, 1)
        gtk_box_append(ptr(line), name)
        let meter = ModelDialPopover.meter(
            heat: ModelDial.heat(effort, options: options),
            tint: ModelTint.effortClass(effort), rainbow: power, ember: ModelDial.isEmber(effort))
        gtk_box_append(ptr(line), meter)
        let figure = Gtk.label(ChatListStatus.count(count), css: "filter-token-count", selectable: false)
        gtk_label_set_xalign(op(figure), 1)
        gtk_box_append(ptr(line), figure)
        gtk_button_set_child(ptr(chip), line)
        gtk_widget_set_hexpand(chip, 1)
        Tip.set(chip, "\(effort)  ·  \(ChatListStatus.count(count))")
        tailscode_set_accessible_label(
            chip, Self.spokenChip(effort, count: count, on: on))
        Gtk.connect(UnsafeMutableRawPointer(chip), "clicked") { Gtk.onMain { press() } }
        return chip
    }

    /// One of the three state chips at the head of the panel: what it files, how it reads and
    /// what it says when nothing is there.
    private struct FacetChoice {
        let bucket: ChatStateBucket?
        let title: String
        let glyph: String
        let glyphCSS: String
        let count: Int
        let on: Bool
        let key: String
        let empty: String
    }

    /// The mark a choice's first column holds: a tick for a saved view, a radio for the place the
    /// list is in, a warning where the choice cannot be taken, and a plus for saving one.
    private enum ChoiceMark {
        case check
        case radio
        case warn
        case plus

        func glyph(on: Bool, fallback: String) -> String {
            switch self {
            case .check: return on ? "✓" : fallback
            case .radio: return on ? "●" : "○"
            case .warn: return "⚠"
            case .plus: return "+"
            }
        }

        var css: String { "filter-choice-mark" }

        var extraCSS: String? {
            switch self {
            case .warn: return "filter-choice-mark-warn"
            case .check, .radio: return "filter-choice-mark-off"
            case .plus: return nil
            }
        }
    }

    /// One choice of the panel: a mark column so every name starts on one line, the name, a dim
    /// second line, and a figure or key at the end.
    private func choice(
        _ name: String, detail: String? = nil, trailing: String? = nil, trailingKey: Bool = false,
        on: Bool, indent: Bool = false, enabled: Bool = true, glyph: String = "",
        mark: ChoiceMark = .check, reason: Bool = false,
        press: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let item = gtk_button_new()!
        Gtk.addClass(item, "filter-choice")
        if on { Gtk.addClass(item, "on") }
        if indent { Gtk.addClass(item, "filter-project") }
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let markLabel = Gtk.label(
            mark.glyph(on: on, fallback: glyph), css: mark.css, selectable: false)
        if let extra = mark.extraCSS, !on { Gtk.addClass(markLabel, extra) }
        gtk_label_set_xalign(op(markLabel), 0)
        gtk_widget_set_size_request(markLabel, 16, -1)
        gtk_box_append(ptr(line), markLabel)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(words, 1)
        let title = Gtk.label(name, css: "filter-choice-name", selectable: false)
        gtk_label_set_xalign(op(title), 0)
        gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_END)
        gtk_box_append(ptr(words), title)
        if let detail, !detail.isEmpty {
            let second = Gtk.label(
                detail, css: reason ? "filter-choice-reason" : "filter-choice-detail", selectable: false)
            gtk_label_set_xalign(op(second), 0)
            gtk_label_set_ellipsize(op(second), PANGO_ELLIPSIZE_END)
            gtk_label_set_max_width_chars(op(second), 40)
            gtk_box_append(ptr(words), second)
        }
        gtk_box_append(ptr(line), words)
        if let trailing {
            let end = Gtk.label(
                trailing, css: trailingKey ? "filter-choice-key" : "filter-choice-count", selectable: false)
            gtk_label_set_xalign(op(end), 1)
            gtk_widget_set_valign(end, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(line), end)
        }
        gtk_button_set_child(ptr(item), line)
        gtk_widget_set_sensitive(item, enabled ? 1 : 0)
        let spoken = [name, detail, trailing].compactMap { $0 }.joined(separator: ", ")
        tailscode_set_accessible_label(
            item, enabled ? spoken : spoken + ", " + Localized.text("unavailable"))
        Gtk.connect(UnsafeMutableRawPointer(item), "clicked") { Gtk.onMain { press() } }
        return item
    }

    /// The saved views, keyed 1 to 6, the one showing marked; pressing it again shows every chat.
    /// Save is offered only for a list that narrows and is not a view already.
    private func appendViews(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        let active = ChatListViews.active(reading.views, lens: reading.lens)
        let canSave = reading.lens.narrows && active == nil
        guard !reading.views.isEmpty || canSave else { return }
        let action: UnsafeMutablePointer<GtkWidget>? =
            reading.views.isEmpty
            ? nil
            : panelAction(Localized.text("Manage Views…")) { [weak self] in
                self?.closeFilterPanel()
                self?.presentViewManager()
            }
        let section = panelSection(ChatListSettingsWords.viewsTitle, action: action, in: body)
        let profiles = Set(reading.machines)
        let projects = listedProjects()
        for (index, saved) in reading.views.enumerated() {
            let reason = saved.unavailable(profiles: profiles, projects: projects)
            let detail = ChatListViews.detail(saved, profiles: profiles, projects: projects, serverName: serverName)
            let available = reason == nil
            gtk_box_append(
                ptr(section),
                choice(
                    saved.name, detail: detail, trailing: available ? "\(index + 1)" : nil,
                    trailingKey: true, on: saved.id == active?.id, enabled: available,
                    glyph: available ? "▤" : "⚠", mark: available ? .check : .warn, reason: !available
                ) { [weak self] in self?.pressView(saved) })
        }
        if canSave {
            let suggested = reading.lens.suggestedName(serverName: serverName)
            gtk_box_append(
                ptr(section),
                choice(
                    Localized.text("Save View…"), detail: suggested, on: false, glyph: "+", mark: .plus
                ) { [weak self] in
                    self?.closeFilterPanel()
                    self?.askToSaveView()
                })
        }
    }

    /// Every chat, each machine with the projects it was busiest in lately under it, each with
    /// the chats the filter would keep there.
    private func appendPlaces(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        let section = panelSection(Localized.text("Where"), in: body)
        let lens = reading.lens
        let places = reading.places
        gtk_box_append(
            ptr(section),
            choice(
                ChatListScope.all.title(serverName: serverName), trailing: ChatListStatus.count(places.all),
                on: lens.scope == .all, glyph: "≡", mark: .radio
            ) { [weak self] in self?.setLens(lens.placed(.all)) })
        var machines = reading.machines
        for project in places.projects where !machines.contains(project.scope.profileID) {
            machines.append(project.scope.profileID)
        }
        for profileID in machines {
            let scope = ChatListScope.machine(profileID: profileID)
            gtk_box_append(
                ptr(section),
                choice(
                    serverName(profileID) ?? profileID,
                    trailing: ChatListStatus.count(places.machines[profileID] ?? 0),
                    on: lens.scope == scope, glyph: "▣", mark: .radio
                ) { [weak self] in self?.setLens(lens.placed(scope)) })
            for project in places.projects where project.scope.profileID == profileID {
                let place = ChatListScope.project(project.scope)
                let on = lens.scope == place
                gtk_box_append(
                    ptr(section),
                    choice(
                        project.scope.name, trailing: ChatListStatus.count(project.count), on: on,
                        indent: true, glyph: "▸", mark: .radio
                    ) { [weak self] in self?.setLens(lens.placed(on ? scope : place)) })
            }
        }
    }

    /// The way the list is filed and how much a row says: the two settings that outlive a filter
    /// and so sit below it rather than above it.
    private func appendFoot(to body: UnsafeMutablePointer<GtkWidget>, reading: FilterPanelReading) {
        let section = panelSection(nil, in: body)
        gtk_box_append(
            ptr(section),
            panelSetting(
                Localized.text("View"),
                options: [
                    (ChatCalendarWords.list, !reading.calendar, nil),
                    (ChatCalendarWords.calendar, reading.calendar, nil),
                ]
            ) { [weak self] index in
                self?.closeFilterPanel()
                self?.setCalendar(index == 1)
            })
        gtk_box_append(
            ptr(section),
            panelSetting(
                Localized.text("Rows"),
                options: ChatRowPreset.allCases.map { ($0.title, $0 == reading.preset, $0.explanation) }
            ) { index in
                ChatListSettingsStore.update { $0.preset = ChatRowPreset.allCases[index] }
            })
    }

    /// One labelled pair or triple of segmented buttons, held to a column so the two settings in
    /// the foot line up with each other.
    private func panelSetting(
        _ title: String, options: [(String, Bool, String?)],
        press: @escaping @Sendable (Int) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(row, "filter-setting")
        let label = Gtk.label(title, css: "filter-setting-label", selectable: false)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
        gtk_box_append(ptr(row), label)
        let control = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(control, "linked")
        Gtk.addClass(control, "range-switch")
        Gtk.addClass(control, "filter-setting-control")
        gtk_widget_set_hexpand(control, 1)
        for (index, option) in options.enumerated() {
            let button = Gtk.button(option.0) { Gtk.onMain { press(index) } }
            if option.1 { Gtk.addClass(button, "on") }
            if let tip = option.2 { Tip.set(button, tip) }
            gtk_widget_set_hexpand(button, 1)
            gtk_box_append(ptr(control), button)
        }
        gtk_box_append(ptr(row), control)
        return row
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
