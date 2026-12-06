import AppKit
import CodingAgentKit
import TailscodeCore

/// What the last walk of the chat list counted: the chats the scope holds, the ones the filter
/// kept, and the ones that need the person outside it.
struct SidebarNarrowing: Equatable {
    var candidates = 0
    var matched = 0
    var outsideNeedsYou = 0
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
        ChatListFilter(states: listFilter.states, unreadOnly: listFilter.unreadOnly, text: filter)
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

    /// Narrows the list by the facets of `next`. The table moves to the rows that are left by
    /// diff, as for any other draw: a filter is never a reason to make every cell again.
    ///
    /// - Parameter announce: whether a screen reader hears the new line once it is drawn; a filter
    ///   let go of because a chat opened says nothing over the chat.
    func setListFilter(_ next: ChatListFilter, announce: Bool = true) {
        let facets = next.facets
        guard facets != listFilter else { return }
        listFilter = facets
        announcesFilter = announce
        cursor = 0
        render()
        onFilterChange?()
    }

    /// Holds the list to one machine, or lets go of the machine with nil.
    func setMachineScope(_ profileID: String?) {
        guard machineScope != profileID || projectScope != nil else { return }
        if projectScope != nil { setProjectScope(nil) }
        machineScope = profileID
        cursor = 0
        render()
        onFilterChange?()
    }

    /// ⌥⌘U: the Unread facet on or off, the other facets left as they are, exactly as the
    /// funnel's Unread item does.
    func toggleUnreadFilter() {
        var next = listFilter
        next.unreadOnly.toggle()
        setListFilter(next)
    }

    /// Takes the facets and the typed words off in one press.
    func clearListFilter() {
        if !filter.isEmpty {
            searchField.stringValue = ""
            filter = ""
            if searchBoard != nil || searchRunning { leaveTranscriptSearch(render: false) }
        }
        listFilter = .none
        announcesFilter = true
        render()
        onFilterChange?()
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

    /// The funnel's menu: the facets, the place, the views, the row preset and the way out.
    func filterMenu() -> NSMenu {
        let menu = NSMenu(title: Localized.text("Filter"))
        for bucket in ChatStateBucket.allCases {
            let item = ClosureMenuItem(title: bucket.title) { [weak self] in
                guard let self else { return }
                var next = self.listFilter
                next.toggle(bucket)
                self.setListFilter(next)
            }
            item.state = listFilter.states.contains(bucket) ? .on : .off
            menu.addItem(item)
        }
        let unread = ClosureMenuItem(title: Localized.text("Unread")) { [weak self] in
            self?.toggleUnreadFilter()
        }
        unread.state = listFilter.unreadOnly ? .on : .off
        unread.keyEquivalent = "u"
        unread.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(unread)

        menu.addItem(.separator())
        let place = NSMenuItem(title: Localized.text("Where"), action: nil, keyEquivalent: "")
        place.submenu = placeMenu()
        menu.addItem(place)
        let rows = NSMenuItem(title: ChatListSettingsWords.rowsTitle, action: nil, keyEquivalent: "")
        let presets = NSMenu()
        for preset in ChatRowPreset.allCases {
            let item = ClosureMenuItem(title: preset.title) {
                ChatListSettingsStore.update { $0.preset = preset }
            }
            item.state = ChatListSettingsStore.current.preset == preset ? .on : .off
            item.toolTip = preset.explanation
            presets.addItem(item)
        }
        rows.submenu = presets
        menu.addItem(rows)

        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: ChatListSettingsWords.viewsTitle))
        let profiles = Set(ServerDirectory.shared.profiles.map(\.id))
        let projects = listedProjects()
        for saved in ChatListSettingsStore.current.sortedViews {
            let reason = saved.unavailable(profiles: profiles, projects: projects)
            let item = ClosureMenuItem(title: saved.name) { [weak self] in self?.applyView(saved) }
            item.state = applies(saved) ? .on : .off
            item.isEnabled = reason == nil
            item.toolTip = reason ?? [saved.filter.facetTitle, saved.scopeTitle].compactMap { $0 }.joined(separator: " · ")
            menu.addItem(item)
        }
        menu.addItem(ClosureMenuItem(title: Localized.text("Save View…")) { [weak self] in self?.askToSaveView() })
        if !ChatListSettingsStore.current.views.isEmpty {
            menu.addItem(
                ClosureMenuItem(title: Localized.text("Manage Views…")) { [weak self] in self?.presentFilterSheet() })
        }

        menu.addItem(.separator())
        menu.addItem(
            ClosureMenuItem(title: Localized.text("Filter & View…")) { [weak self] in self?.presentFilterSheet() })
        if effectiveFilter.isActive {
            menu.addItem(ClosureMenuItem(title: ChatListStatus.clearTitle) { [weak self] in self?.clearListFilter() })
        }
        menu.autoenablesItems = false
        return menu
    }

    private func placeMenu() -> NSMenu {
        let menu = NSMenu()
        let all = ClosureMenuItem(title: ChatListScope.all.title(serverName: serverName)) { [weak self] in
            self?.setMachineScope(nil)
        }
        all.state = listScope == .all ? .on : .off
        menu.addItem(all)
        for profile in ServerDirectory.shared.profiles {
            let item = ClosureMenuItem(title: profile.name) { [weak self] in self?.setMachineScope(profile.id) }
            item.state = listScope == .machine(profileID: profile.id) ? .on : .off
            menu.addItem(item)
        }
        if let projectScope {
            let item = NSMenuItem(
                title: listScope.title(serverName: serverName), action: nil, keyEquivalent: "")
            item.state = .on
            item.toolTip = projectScope.directory
            menu.addItem(item)
        }
        return menu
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
            if projectScope != nil { setProjectScope(nil) }
            machineScope = nil
        case .machine(let profileID):
            if projectScope != nil { setProjectScope(nil) }
            machineScope = profileID
        case .project(let project):
            machineScope = nil
            setProjectScope(project)
        }
        listFilter = saved.filter
        cursor = 0
        render()
        onFilterChange?()
    }

    /// Names what the list is showing and keeps it. Saving under a kept name replaces that view.
    func askToSaveView() {
        guard let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = Localized.text("Save View")
        alert.informativeText = Localized.text("Keeps the filter and the place, never the words typed.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = listFilter.facetTitle ?? ""
        field.placeholderString = Localized.text("Name")
        alert.accessoryView = field
        alert.addButton(withTitle: Localized.text("Save"))
        alert.addButton(withTitle: Localized.text("Cancel"))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue
            guard ChatListSettingsStore.canSave(name: name) else {
                let full = NSAlert()
                full.messageText = Localized.text("Save View")
                full.informativeText = ChatListSettingsStore.fullLine
                full.beginSheetModal(for: window)
                return
            }
            ChatListSettingsStore.saveView(
                name: name, filter: self.listFilter, scope: self.listScope,
                scopeTitle: self.listScope.title(serverName: self.serverName))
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
            candidates: narrowing.candidates, outsideNeedsYou: narrowing.outsideNeedsYou)
        filterStatus.show(status)
        filterStatusHeight?.isActive = status == nil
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
                check(bucket.title, on: sidebar.listFilter.states.contains(bucket)) { [weak self] in
                    var next = sidebar.listFilter
                    next.toggle(bucket)
                    sidebar.setListFilter(next)
                    self?.rebuild()
                })
        }
        column.addArrangedSubview(
            check(Localized.text("Unread"), on: sidebar.listFilter.unreadOnly) { [weak self] in
                var next = sidebar.listFilter
                next.unreadOnly.toggle()
                sidebar.setListFilter(next)
                self?.rebuild()
            })

        column.addArrangedSubview(heading(Localized.text("Where")))
        let place = NSPopUpButton()
        let scopes: [ChatListScope] =
            [.all] + ServerDirectory.shared.profiles.map { .machine(profileID: $0.id) }
            + (sidebar.listScope.project.map { [.project($0)] } ?? [])
        for scope in scopes {
            place.addItem(withTitle: scope.title(serverName: sidebar.serverName))
        }
        place.selectItem(at: scopes.firstIndex(of: sidebar.listScope) ?? 0)
        wire(place) { [weak self] control in
            let index = (control as? NSPopUpButton)?.indexOfSelectedItem ?? 0
            guard scopes.indices.contains(index) else { return }
            switch scopes[index] {
            case .all: sidebar.setMachineScope(nil)
            case .machine(let id): sidebar.setMachineScope(id)
            case .project: break
            }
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
        for saved in ChatListSettingsStore.current.sortedViews {
            let reason = saved.unavailable(profiles: profiles, projects: projects)
            let apply = NSButton(title: saved.name, target: nil, action: nil)
            apply.bezelStyle = .push
            apply.isEnabled = reason == nil
            apply.toolTip = reason
            wire(apply) { [weak self] _ in
                sidebar.applyView(saved)
                self?.rebuild()
            }
            let rename = NSButton(title: Localized.text("Rename…"), target: nil, action: nil)
            rename.bezelStyle = .inline
            wire(rename) { [weak self] _ in self?.rename(saved) }
            let delete = NSButton(title: Localized.text("Delete"), target: nil, action: nil)
            delete.bezelStyle = .inline
            wire(delete) { _ in ChatListSettingsStore.deleteView(id: saved.id) }
            let detail = NSTextField(
                labelWithString: reason ?? [saved.filter.facetTitle, saved.scopeTitle].compactMap { $0 }
                    .joined(separator: " · "))
            detail.font = MacTheme.Ramp.font(.panelFootnote)
            detail.textColor = reason == nil ? MacTheme.Color.tertiaryLabel : MacTheme.Color.warning
            let row = NSStackView(views: [apply, detail, rename, delete])
            row.orientation = .horizontal
            row.spacing = MacTheme.Spacing.xs
            column.addArrangedSubview(row)
        }
        let save = NSButton(title: Localized.text("Save View…"), target: nil, action: nil)
        save.bezelStyle = .push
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
