import AppKit
import CodingAgentKit
import TailscodeCore

/// What the last walk of the chat list counted: the chats the scope holds, the ones the filter
/// kept, the ones that need the person outside it, and what each facet would show.
struct SidebarNarrowing: Equatable {
    var candidates = 0
    var matched = 0
    var outsideNeedsYou = 0
    var counts = ChatListFacetCounts()
}

extension SidebarViewController {
    /// The place the list is held to: a project, a machine, or every chat.
    var listScope: ChatListScope {
        if let projectScope { return .project(projectScope) }
        if let machineScope { return .machine(profileID: machineScope) }
        return .all
    }

    /// The facets the funnel set and the words typed in the search field, as one filter.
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
        guard ChatListSettingsStore.current.keepFilterWhileReading, let selectedID,
            let entry = entries.first(where: { $0.session.id == selectedID })
        else { return [] }
        return [ChatSelection.key(entry)]
    }

    func serverName(_ profileID: String) -> String? {
        ServerDirectory.shared.profiles.first { $0.id == profileID }?.name
    }

    /// Moves the list to `next`: its place, its facets and its words, in one draw. The table moves
    /// to the rows that are left by diff, as for any other draw; only a project, whose list is a
    /// board of its own, makes every row again.
    ///
    /// - Parameter announce: whether a screen reader hears the new line once it is drawn; a filter
    ///   let go of because a chat opened says nothing over the chat.
    func setLens(_ next: ChatListLens, announce: Bool = true) {
        guard next != listLens else { return }
        let typed = next.filter.text
        if typed != filter {
            if searchBoard != nil || searchRunning { leaveTranscriptSearch(render: false) }
            filter = typed
            searchField.stringValue = typed
        }
        switch next.scope {
        case .all:
            placeProject(nil)
            machineScope = nil
        case .machine(let profileID):
            placeProject(nil)
            machineScope = profileID
        case .project(let project):
            machineScope = nil
            placeProject(project)
        }
        listFilter = next.filter.facets
        announcesFilter = announce
        cursor = 0
        render()
        if tableView.numberOfRows > 0 { tableView.scrollRowToVisible(0) }
        onFilterChange?()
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

    /// ⌥⌘U: the Unread facet on or off, the other facets left as they are, exactly as the
    /// panel's Unread chip does.
    func toggleUnreadFilter() {
        setLens(listLens.togglingUnread())
    }

    /// Takes the facets and the typed words off in one press; the place has its own way out.
    func clearListFilter() {
        setLens(listLens.cleared)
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

    /// The filter button's title: the view showing, else the facets on, else Filter.
    var filterControlTitle: String {
        ChatListViews.controlTitle(ChatListSettingsStore.current.sortedViews, lens: listLens)
    }

    /// What the filter panel draws now, read from the list.
    func filterPanelReading() -> FilterPanelReading {
        let settings = ChatListSettingsStore.current
        let lens = listLens
        return FilterPanelReading(
            lens: lens, counts: narrowing.counts, places: ChatListPlaces.reading(listedRows, lens: lens),
            machines: ServerDirectory.shared.profiles.map(\.id), views: settings.sortedViews,
            preset: settings.preset, calendar: calendarFocus != nil)
    }

    /// Opens the filter panel under its button, or closes it when it is open.
    func toggleFilterPanel() {
        if let filterPopover, filterPopover.isShown {
            filterPopover.performClose(nil)
            return
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.appearance = filterButton.window?.effectiveAppearance
        popover.contentViewController = filterPanel
        filterPanel.reload(force: true)
        popover.contentSize = filterPanel.preferredContentSize
        filterPopover = popover
        popover.show(relativeTo: filterButton.bounds, of: filterButton, preferredEdge: .maxY)
    }

    /// The panel in a window of its own, for a picture taken offscreen, where a popover is never
    /// drawn: it moves with the list exactly as the popover does.
    func presentFilterPanelWindow() {
        let window = NSWindow(contentViewController: filterPanel)
        window.title = Localized.text("Filter")
        window.appearance = view.window?.effectiveAppearance
        window.backgroundColor = MacTheme.Color.windowGround
        filterPanel.reload(force: true)
        window.setContentSize(filterPanel.preferredContentSize)
        filterWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    func closeFilterPanel() {
        filterPopover?.performClose(nil)
    }

    /// The button named after what the list shows, and the panel, when it is open, redrawn.
    func refreshFilterControls() {
        filterButton.show(title: filterControlTitle, narrows: listLens.narrows)
        if let filterWindow, filterWindow.isVisible {
            filterPanel.reload()
            filterWindow.setContentSize(filterPanel.preferredContentSize)
        }
        guard let filterPopover, filterPopover.isShown else { return }
        filterPanel.reload()
        filterPopover.contentSize = filterPanel.preferredContentSize
    }

    /// Every project the listing holds a chat in, which is what a project view needs to be applied.
    func listedProjects() -> Set<ProjectScope> {
        Set(entries.compactMap { entry in
            entry.session.directory.map { ProjectScope(profileID: entry.profileID, directory: $0) }
        })
    }

    /// A view pressed: the list goes into it, or back to every chat when it already shows it.
    func pressView(_ saved: SavedChatView) {
        setLens(ChatListViews.pressing(saved, from: listLens))
    }

    /// Names what the list is showing and keeps it, words and place included. Saving a list a
    /// view already shows renames that view.
    func askToSaveView() {
        guard let window = view.window else { return }
        let lens = listLens
        guard lens.narrows else { return }
        let alert = NSAlert()
        alert.messageText = Localized.text("Save View")
        alert.informativeText = lens.summary(serverName: serverName) ?? ""
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = lens.suggestedName(serverName: serverName)
        field.placeholderString = Localized.text("Name")
        alert.accessoryView = field
        alert.addButton(withTitle: Localized.text("Save"))
        alert.addButton(withTitle: Localized.text("Cancel"))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue
            guard ChatListSettingsStore.canSave(name: name, lens: lens) else {
                let full = NSAlert()
                full.messageText = Localized.text("Save View")
                full.informativeText = ChatListSettingsStore.fullLine
                full.beginSheetModal(for: window)
                return
            }
            ChatListSettingsStore.saveView(
                name: name, lens: lens, scopeTitle: lens.scope.title(serverName: self.serverName))
            self.onFilterChange?()
        }
    }

    /// The deep path: every facet, the place, the rows and the views in one sheet over the window,
    /// each change drawn in the list behind it as it is made.
    func presentFilterSheet() {
        guard let window = view.window else { return }
        SidebarFilterSheet.present(on: window, sidebar: self)
    }

    /// What the status line says after a draw.
    func refreshFilterStatus() {
        let scopeTitle: String? = listScope == .all ? nil : listScope.title(serverName: serverName)
        let status = ChatListStatus.reading(
            filter: effectiveFilter, scopeTitle: scopeTitle, matched: narrowing.matched,
            candidates: narrowing.candidates, outsideNeedsYou: narrowing.outsideNeedsYou, view: activeView?.name)
        filterStatus.show(status)
        filterStatusHeight?.isActive = status == nil
        refreshFilterControls()
        if announcesFilter {
            announcesFilter = false
            NSAccessibility.post(
                element: view, notification: .announcementRequested,
                userInfo: [
                    .announcement: ChatListStatus.announcement(status),
                    .priority: NSAccessibilityPriorityLevel.high.rawValue,
                ])
        }
    }

    /// What an empty list says while a filter narrows it: the filter by name.
    func filteredEmptyReading() -> String? {
        guard listFilter.narrows else { return nil }
        let scopeTitle: String? = listScope == .all ? nil : listScope.title(serverName: serverName)
        return ChatListStatus.reading(
            filter: effectiveFilter, scopeTitle: scopeTitle, matched: 0, candidates: narrowing.candidates,
            outsideNeedsYou: narrowing.outsideNeedsYou)?.emptyLine
    }
}

/// The line a filtered list wears between the search field and the rows: what narrows it, where,
/// and how many of the chats there it kept, with the way out beside it, and the waiting chats the
/// filter hides on a second line with the press that brings them in.
@MainActor
final class SidebarFilterStatusView: NSView {
    var onClear: (() -> Void)?
    var onInclude: (() -> Void)?
    var onOpen: (() -> Void)?

    private let line = NSTextField(labelWithString: "")
    private let clear = NSButton()
    private let outside = NSTextField(labelWithString: "")
    private let include = NSButton()
    private let outsideRow = NSStackView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        line.font = MacTheme.Ramp.font(.panelFootnote)
        line.textColor = MacTheme.Color.secondaryLabel
        line.lineBreakMode = .byTruncatingTail
        line.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        line.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(open)))

        clear.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: ChatListStatus.clearTitle)
        clear.isBordered = false
        clear.imagePosition = .imageOnly
        clear.contentTintColor = MacTheme.Color.tertiaryLabel
        clear.toolTip = ChatListStatus.clearTitle
        clear.target = self
        clear.action = #selector(clearPressed)
        clear.refusesFirstResponder = true
        clear.setContentHuggingPriority(.required, for: .horizontal)

        outside.font = MacTheme.Ramp.font(.panelFootnote)
        outside.textColor = MacTheme.Color.warning
        outside.lineBreakMode = .byTruncatingTail
        outside.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        include.title = ChatListStatus.includeTitle
        include.bezelStyle = .inline
        include.controlSize = .small
        include.target = self
        include.action = #selector(includePressed)
        include.setContentHuggingPriority(.required, for: .horizontal)

        let top = NSStackView(views: [line, clear])
        top.orientation = .horizontal
        top.spacing = MacTheme.Spacing.xs
        outsideRow.setViews([outside, include], in: .leading)
        outsideRow.orientation = .horizontal
        outsideRow.spacing = MacTheme.Spacing.xs
        let column = NSStackView(views: [top, outsideRow])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        column.detachesHiddenViews = true
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            top.widthAnchor.constraint(equalTo: column.widthAnchor),
            top.heightAnchor.constraint(greaterThanOrEqualToConstant: 24),
        ])
        setAccessibilityElement(false)
        isHidden = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ status: ChatListStatus?) {
        isHidden = status == nil
        guard let status else { return }
        line.stringValue = status.line
        line.toolTip = status.spoken
        line.setAccessibilityLabel(status.spoken)
        outside.stringValue = status.outsideLine ?? ""
        outsideRow.isHidden = status.outsideLine == nil
    }

    /// The line as a harness reads it.
    var reading: String? { isHidden ? nil : line.stringValue }

    @objc private func open() { onOpen?() }
    @objc private func clearPressed() { onClear?() }
    @objc private func includePressed() { onInclude?() }
}

/// The filter's deep path on the Mac: the facets as checkboxes, the place and the rows as menus,
/// the views with their rename and delete, and the way out, on one sheet whose every change is
/// drawn in the list behind it.
@MainActor
final class SidebarFilterSheet: NSObject {
    private static var active: [SidebarFilterSheet] = []
    let sheet: NSWindow
    private weak var sidebar: SidebarViewController?
    private let column = NSStackView()
    private var observer: NSObjectProtocol?
    /// The closures the controls run, held here because a control holds its target weakly.
    private var actions: [ControlAction] = []

    static func present(on host: NSWindow, sidebar: SidebarViewController) {
        let made = SidebarFilterSheet(sidebar: sidebar)
        active.append(made)
        host.beginSheet(made.sheet) { _ in
            if let observer = made.observer { NotificationCenter.default.removeObserver(observer) }
            active.removeAll { $0 === made }
        }
    }

    private init(sidebar: SidebarViewController) {
        self.sidebar = sidebar
        sheet = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 420), styleMask: [.titled],
            backing: .buffered, defer: false)
        super.init()
        sheet.title = Localized.text("Filter & View")
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = MacTheme.Spacing.s
        column.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        sheet.contentView = column
        observer = NotificationCenter.default.addObserver(
            forName: ChatListSettingsStore.didChange, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.rebuild() } }
        rebuild()
    }

    private func heading(_ words: String) -> NSTextField {
        let label = NSTextField(labelWithString: words)
        label.font = MacTheme.Ramp.font(.panelLabel)
        label.textColor = MacTheme.Color.secondaryLabel
        return label
    }

    private func rebuild() {
        guard let sidebar else { return }
        column.subviews.forEach { $0.removeFromSuperview() }
        actions.removeAll()
        column.addArrangedSubview(heading(Localized.text("Show")))
        for bucket in ChatStateBucket.allCases {
            column.addArrangedSubview(
                check(
                    "\(bucket.title)  \(ChatListStatus.count(sidebar.narrowing.counts.count(bucket)))",
                    on: sidebar.listFilter.states.contains(bucket)
                ) { [weak self] in
                    sidebar.setLens(sidebar.listLens.toggling(bucket))
                    self?.rebuild()
                })
        }
        column.addArrangedSubview(
            check(
                "\(Localized.text("Unread"))  \(ChatListStatus.count(sidebar.narrowing.counts.unread))",
                on: sidebar.listFilter.unreadOnly
            ) { [weak self] in
                sidebar.toggleUnreadFilter()
                self?.rebuild()
            })

        column.addArrangedSubview(heading(Localized.text("Where")))
        let place = NSPopUpButton()
        let places = ChatListPlaces.reading(sidebar.listedRows, lens: sidebar.listLens)
        var scopes: [ChatListScope] = [.all]
        for profile in ServerDirectory.shared.profiles {
            scopes.append(.machine(profileID: profile.id))
            scopes += places.projects.filter { $0.scope.profileID == profile.id }.map { .project($0.scope) }
        }
        for scope in scopes {
            place.addItem(withTitle: scope.title(serverName: sidebar.serverName))
            if case .project = scope { place.lastItem?.indentationLevel = 1 }
        }
        place.selectItem(at: scopes.firstIndex(of: sidebar.listScope) ?? 0)
        wire(place) { [weak self] control in
            let index = (control as? NSPopUpButton)?.indexOfSelectedItem ?? 0
            guard scopes.indices.contains(index) else { return }
            sidebar.setLens(sidebar.listLens.placed(scopes[index]))
            self?.rebuild()
        }
        column.addArrangedSubview(place)

        column.addArrangedSubview(heading(ChatListSettingsWords.rowsTitle))
        let rows = NSPopUpButton()
        for preset in ChatRowPreset.allCases { rows.addItem(withTitle: preset.title) }
        rows.selectItem(at: ChatRowPreset.allCases.firstIndex(of: ChatListSettingsStore.current.preset) ?? 0)
        wire(rows) { control in
            let index = (control as? NSPopUpButton)?.indexOfSelectedItem ?? 0
            guard ChatRowPreset.allCases.indices.contains(index) else { return }
            ChatListSettingsStore.update { $0.preset = ChatRowPreset.allCases[index] }
        }
        column.addArrangedSubview(rows)

        column.addArrangedSubview(heading(ChatListSettingsWords.viewsTitle))
        let profiles = Set(ServerDirectory.shared.profiles.map(\.id))
        let projects = sidebar.listedProjects()
        let views = ChatListSettingsStore.current.sortedViews
        let active = ChatListViews.active(views, lens: sidebar.listLens)
        for saved in views {
            let reason = saved.unavailable(profiles: profiles, projects: projects)
            let apply = NSButton(title: saved.name, target: nil, action: nil)
            apply.bezelStyle = .push
            apply.isEnabled = reason == nil
            if saved.id == active?.id { apply.contentTintColor = MacTheme.Color.accent }
            apply.toolTip = reason
            wire(apply) { [weak self] _ in
                sidebar.pressView(saved)
                self?.rebuild()
            }
            let rename = NSButton(title: Localized.text("Rename…"), target: nil, action: nil)
            rename.bezelStyle = .inline
            wire(rename) { [weak self] _ in self?.rename(saved) }
            let delete = NSButton(title: Localized.text("Delete"), target: nil, action: nil)
            delete.bezelStyle = .inline
            wire(delete) { _ in ChatListSettingsStore.deleteView(id: saved.id) }
            let detail = NSTextField(
                labelWithString: ChatListViews.detail(
                    saved, profiles: profiles, projects: projects, serverName: sidebar.serverName) ?? "")
            detail.font = MacTheme.Ramp.font(.panelFootnote)
            detail.textColor = reason == nil ? MacTheme.Color.tertiaryLabel : MacTheme.Color.warning
            let row = NSStackView(views: [apply, detail, rename, delete])
            row.orientation = .horizontal
            row.spacing = MacTheme.Spacing.xs
            column.addArrangedSubview(row)
        }
        let save = NSButton(title: Localized.text("Save View…"), target: nil, action: nil)
        save.bezelStyle = .push
        save.isEnabled = sidebar.listLens.narrows && active == nil
        wire(save) { [weak self] _ in
            guard let self else { return }
            self.close()
            sidebar.askToSaveView()
        }
        column.addArrangedSubview(save)

        let clear = NSButton(title: ChatListStatus.clearTitle, target: nil, action: nil)
        clear.bezelStyle = .push
        clear.isEnabled = sidebar.effectiveFilter.isActive
        wire(clear) { [weak self] _ in
            sidebar.clearListFilter()
            self?.rebuild()
        }
        let done = NSButton(title: Localized.text("Done"), target: nil, action: nil)
        done.bezelStyle = .push
        done.keyEquivalent = "\r"
        wire(done) { [weak self] _ in self?.close() }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let foot = NSStackView(views: [clear, spacer, done])
        foot.orientation = .horizontal
        column.addArrangedSubview(foot)
        foot.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -40).isActive = true
        sheet.setContentSize(column.fittingSize)
    }

    private func check(_ title: String, on: Bool, toggled: @escaping () -> Void) -> NSButton {
        let box = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        box.state = on ? .on : .off
        wire(box) { _ in toggled() }
        return box
    }

    private func wire(_ control: NSControl, _ run: @escaping @MainActor (NSControl) -> Void) {
        let action = ControlAction(run)
        actions.append(action)
        control.target = action
        control.action = #selector(ControlAction.fire(_:))
    }

    private func rename(_ saved: SavedChatView) {
        let alert = NSAlert()
        alert.messageText = Localized.text("Rename View")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = saved.name
        alert.accessoryView = field
        alert.addButton(withTitle: Localized.text("Rename"))
        alert.addButton(withTitle: Localized.text("Cancel"))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: sheet) { response in
            guard response == .alertFirstButtonReturn else { return }
            ChatListSettingsStore.renameView(id: saved.id, to: field.stringValue)
        }
    }

    private func close() {
        sheet.sheetParent?.endSheet(sheet)
    }
}

/// A target-action shim for a control built from data, so the sheet hands AppKit a closure.
@MainActor
private final class ControlAction: NSObject {
    private let run: @MainActor (NSControl) -> Void

    init(_ run: @escaping @MainActor (NSControl) -> Void) {
        self.run = run
    }

    @objc func fire(_ sender: NSControl) {
        run(sender)
    }
}
