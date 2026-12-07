import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What the last walk of the chat list counted: the chats the scope holds, the ones the filter
/// kept, and the ones that need the person outside it.
struct SidebarNarrowing: Equatable {
    var candidates = 0
    var matched = 0
    var outsideNeedsYou = 0
}

extension MainWindow {
    /// The place the list is held to: a project, a machine, or every chat.
    var listScope: ChatListScope {
        if let projectScope { return .project(projectScope) }
        if let machineScope { return .machine(profileID: machineScope) }
        return .all
    }

    /// The facets the filter button set and the words typed in the search entry, as one filter.
    var effectiveFilter: ChatListFilter {
        ChatListFilter(states: listFilter.states, unreadOnly: listFilter.unreadOnly, text: filter)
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

    /// Narrows the list by the facets of `next`.
    ///
    /// - Parameter announce: whether a screen reader hears the new line once it is drawn; a filter
    ///   let go of because a chat opened says nothing over the chat.
    func setListFilter(_ next: ChatListFilter, announce: Bool = true) {
        let facets = next.facets
        guard facets != listFilter else { return }
        listFilter = facets
        announcesFilter = announce
        filterMoved()
    }

    /// Holds the list to one machine, or lets go of the machine with nil.
    func setMachineScope(_ profileID: String?) {
        guard machineScope != profileID || projectScope != nil else { return }
        projectScope = nil
        machineScope = profileID
        filterMoved()
    }

    /// The Unread facet on or off, the other facets left as they are.
    func toggleUnreadFilter() {
        var next = listFilter
        next.unreadOnly.toggle()
        setListFilter(next)
    }

    /// Takes the facets and the typed words off in one press.
    func clearListFilter() {
        if !filter.isEmpty {
            gtk_editable_set_text(op(searchEntry), "")
            filter = ""
            if searchBoard != nil || searchRunning { leaveTranscriptSearch(render: false) }
        }
        listFilter = .none
        announcesFilter = true
        filterMoved()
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

    /// The button beside the search entry: the facets, the place, the views, the rows and the way
    /// out, made again each time it opens so every mark says what the list shows now.
    func makeFilterButton() -> UnsafeMutablePointer<GtkWidget> {
        let button = Gtk.menuButton(Localized.text("Filter"), css: ["flat", "filter-button"]) { [weak self] in
            self?.filterSections() ?? []
        }
        Tip.set(button, Localized.text("Narrow the chat list, switch views, or change how much a row says"))
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        filterButton = button
        return button
    }

    /// Names the facets on the button while they narrow the list, and says Filter while none do.
    func refreshFilterButton() {
        guard let filterButton else { return }
        let narrows = listFilter.narrows || listScope != .all
        gtk_menu_button_set_label(op(filterButton), listFilter.facetTitle ?? Localized.text("Filter"))
        if narrows { Gtk.addClass(filterButton, "filter-on") } else { Gtk.removeClass(filterButton, "filter-on") }
        tailscode_set_accessible_label(
            filterButton,
            listFilter.facetTitle.map { Localized.text("Filter: %@", $0) } ?? Localized.text("Filter"))
    }

    func filterSections() -> [Gtk.MenuSection] {
        let facets = listFilter
        var show = ChatStateBucket.allCases.map { bucket in
            Gtk.MenuRow(
                title: bucket.title, detail: nil, on: facets.states.contains(bucket),
                action: { [weak self] in
                    Gtk.onMain { [weak self] in
                        guard let self else { return }
                        var next = self.listFilter
                        next.toggle(bucket)
                        self.setListFilter(next)
                    }
                })
        }
        show.append(
            Gtk.MenuRow(
                title: Localized.text("Unread"), detail: "g u", on: facets.unreadOnly,
                action: { [weak self] in Gtk.onMain { [weak self] in self?.toggleUnreadFilter() } }))

        var place = [
            Gtk.MenuRow(
                title: ChatListScope.all.title(serverName: serverName), detail: nil, on: listScope == .all,
                action: { [weak self] in Gtk.onMain { [weak self] in self?.setMachineScope(nil) } })
        ]
        for profile in knownProfiles {
            let id = profile.id
            place.append(
                Gtk.MenuRow(
                    title: profile.name, detail: nil, on: listScope == .machine(profileID: id),
                    action: { [weak self] in Gtk.onMain { [weak self] in self?.setMachineScope(id) } }))
        }
        if let projectScope {
            place.append(
                Gtk.MenuRow(
                    title: listScope.title(serverName: serverName), detail: projectScope.directory, on: true))
        }

        let settings = ChatListSettingsStore.current
        let rows = ChatRowPreset.allCases.map { preset in
            Gtk.MenuRow(
                title: preset.title, detail: preset.explanation, on: settings.preset == preset,
                action: { ChatListSettingsStore.update { $0.preset = preset } })
        }

        let profiles = Set(knownProfiles.map(\.id))
        let projects = listedProjects()
        var views: [Gtk.MenuRow] = settings.sortedViews.map { saved in
            let reason = saved.unavailable(profiles: profiles, projects: projects)
            let words = [saved.filter.facetTitle, saved.scopeTitle].compactMap { $0 }.joined(separator: " · ")
            var row = Gtk.MenuRow(title: saved.name, detail: reason ?? words, on: applies(saved))
            if reason == nil {
                row.action = { [weak self] in Gtk.onMain { [weak self] in self?.applyView(saved) } }
            }
            return row
        }
        views.append(
            Gtk.MenuRow(
                title: Localized.text("Save View…"), detail: nil,
                action: { [weak self] in Gtk.onMain { [weak self] in self?.askToSaveView() } }))
        if !settings.views.isEmpty {
            views.append(
                Gtk.MenuRow(
                    title: Localized.text("Manage Views…"), detail: nil,
                    action: { [weak self] in Gtk.onMain { [weak self] in self?.presentViewManager() } }))
        }

        let calendarShows = calendarFocus != nil
        var sections = [
            Gtk.MenuSection(
                heading: nil,
                rows: [
                    Gtk.MenuRow(
                        title: ChatCalendarWords.list, detail: nil, on: !calendarShows,
                        action: { [weak self] in Gtk.onMain { [weak self] in self?.setCalendar(false) } }),
                    Gtk.MenuRow(
                        title: ChatCalendarWords.calendar, detail: nil, on: calendarShows,
                        action: { [weak self] in Gtk.onMain { [weak self] in self?.setCalendar(true) } }),
                ]),
            Gtk.MenuSection(heading: Localized.text("Show"), rows: show),
            Gtk.MenuSection(heading: Localized.text("Where"), rows: place),
            Gtk.MenuSection(heading: ChatListSettingsWords.rowsTitle, rows: rows),
            Gtk.MenuSection(heading: ChatListSettingsWords.viewsTitle, rows: views),
        ]
        if effectiveFilter.isActive {
            sections.append(
                Gtk.MenuSection(
                    heading: nil,
                    rows: [
                        Gtk.MenuRow(
                            title: ChatListStatus.clearTitle, detail: nil,
                            action: { [weak self] in Gtk.onMain { [weak self] in self?.clearListFilter() } })
                    ]))
        }
        return sections
    }

    /// Every project the listing holds a chat in, which is what a project view needs to be applied.
    func listedProjects() -> Set<ProjectScope> {
        Set(entries.compactMap { entry in
            entry.session.directory.map { ProjectScope(profileID: entry.profileID, directory: $0) }
        })
    }

    /// Whether the list is showing exactly this view now.
    func applies(_ saved: SavedChatView) -> Bool {
        listFilter == saved.filter && (saved.scope ?? .all) == listScope
    }

    /// Applies a view: its facets and its place.
    func applyView(_ saved: SavedChatView) {
        switch saved.scope ?? .all {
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
        listFilter = saved.filter
        filterMoved()
        FileHandle.standardOutput.write(Data("VIEW \(saved.name)\n".utf8))
    }

    /// Names what the list is showing and keeps it. Saving under a kept name replaces that view.
    func askToSaveView() {
        let filter = listFilter
        let scope = listScope
        let scopeTitle = scope.title(serverName: serverName)
        Dialogs.prompt(
            title: Localized.text("Save View"),
            body: Localized.text("Keeps the filter and the place, never the words typed."),
            placeholder: Localized.text("Name"), initial: filter.facetTitle ?? "",
            confirmLabel: Localized.text("Save"), parent: window
        ) { [weak self] name in
            Gtk.onMain { [weak self] in
                guard ChatListSettingsStore.canSave(name: name) else {
                    Dialogs.confirm(
                        title: Localized.text("Save View"), body: ChatListSettingsStore.fullLine,
                        confirmLabel: Localized.text("Manage Views…"), destructive: false, parent: self?.window
                    ) { [weak self] in Gtk.onMain { [weak self] in self?.presentViewManager() } }
                    return
                }
                ChatListSettingsStore.saveView(name: name, filter: filter, scope: scope, scopeTitle: scopeTitle)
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
            candidates: sidebarNarrowing.candidates, outsideNeedsYou: sidebarNarrowing.outsideNeedsYou)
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
            let detail = [saved.filter.facetTitle, saved.scopeTitle].compactMap { $0 }.joined(separator: " · ")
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
                Localized.text("A view keeps the filter and the place, never the words typed."), css: "row-detail",
                wrap: true, selectable: false))
    }
}
