import CodingAgentKit
import TailscodeCore
import CodingAgentKitApple
import UIKit

extension SessionListViewController {
    /// Relative timestamps ("Just now", "5m ago") are computed at cell
    /// configure time; this keeps them honest while the screen stays visible.
    func startClockRefresh() {
        clockRefreshTask?.cancel()
        clockRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if Task.isCancelled { return }
                self?.reconfigureActivity()
            }
        }
    }

    func configureSearch() {
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchBar.delegate = self
        searchController.searchBar.placeholder = String(
            localized: "Filter chats — return to search inside")
        searchController.searchBar.returnKeyType = .search
        searchController.searchBar.enablesReturnKeyAutomatically = false
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
    }

    /// Keeps the last row clear of whatever floats at the foot of this screen: the search field
    /// the system places over a column's last rows, and the verbs bar that takes its place while
    /// rows are marked. The field floats above the safe area rather than growing it, so the list's
    /// own inset has to make up the difference.
    func refreshFootInsets() {
        guard isViewLoaded else { return }
        let search = footed ? searchFieldOverlap() : 0
        let selection = isSelecting ? selectionBar.bounds.height : 0
        let inset = max(search, selection)
        guard abs(collectionView.contentInset.bottom - inset) > 0.5 else { return }
        collectionView.contentInset.bottom = inset
        collectionView.verticalScrollIndicatorInsets.bottom = inset
    }

    /// How far the foot of the screen reaches into the list, less the safe area the list already
    /// keeps clear, plus one gap so the last row's marks never touch the glass. The search field
    /// is hosted by the bar rather than by the controller, so it is found where the bar draws it.
    private func searchFieldOverlap() -> CGFloat {
        guard footed, let frame = searchFieldFrame() else { return 0 }
        let covered = collectionView.bounds.maxY - frame.minY + Theme.Spacing.m
        return max(0, covered - view.safeAreaInsets.bottom) + Theme.Spacing.s
    }

    private func searchFieldFrame() -> CGRect? {
        if searchController.searchBar.window != nil {
            return searchController.searchBar.convert(
                searchController.searchBar.bounds, to: collectionView)
        }
        guard let window = view.window else { return nil }
        return Self.searchField(in: window, over: collectionView)
    }

    private static func searchField(in view: UIView, over target: UIView) -> CGRect? {
        if view is UISearchTextField || view is UISearchBar {
            let frame = view.convert(view.bounds, to: target)
            if frame.height > 0, frame.width > 0, frame.intersects(target.bounds) { return frame }
        }
        for child in view.subviews {
            if let found = searchField(in: child, over: target) { return found }
        }
        return nil
    }

    /// Rebuilds both bars wholesale on every change, which is why the Select button and the
    /// selecting-mode bars live here: anything hung on `navigationItem` from somewhere else is
    /// wiped the next time the listing moves. Never add a bar item outside this method.
    /// What the bar buttons are made from. A listing push changes none of it nearly every time,
    /// and every new set of buttons is a glass bar laid out again; on a phone held sideways the
    /// column's foot toolbar went with it.
    struct ChromeSpec: Equatable {
        let servers: [String]
        let scope: ChatListScope
        let filter: ChatListFilter
        let column: Bool
        let foot: Bool
        let archived: Bool
        let empty: Bool
        let readAll: Bool
    }

    func updateComposeButton() {
        let spec = isSelecting
            ? nil
            : ChromeSpec(
                servers: viewModel.servers.map { "\($0.id)\u{1}\($0.name)\u{1}\($0.backend.rawValue)" },
                scope: listScope, filter: listFilter, column: showsAsColumn, foot: wantsFoot,
                archived: !showsAsColumn && archivedCount() > 0, empty: viewModel.entries.isEmpty,
                readAll: offersReadAll)
        guard spec == nil || spec != drawnChrome else { return }
        drawnChrome = spec
        guard !isSelecting else {
            navigationItem.leftBarButtonItem = selectAllItem()
            navigationItem.rightBarButtonItems = [
                UIBarButtonItem(
                    systemItem: .done,
                    primaryAction: UIAction { [weak self] _ in self?.setSelecting(false) })
            ]
            placeFoot(compose: nil, funnel: nil)
            return
        }
        navigationItem.leftBarButtonItem = nil
        guard !showsCalendar else {
            let funnel = funnelItem()
            placeFoot(compose: nil, funnel: funnel)
            let footed = toolbarItems?.contains { $0 === funnel } == true
            navigationItem.rightBarButtonItems = footed ? [selectItem()] : [funnel, selectItem()]
            return
        }
        let servers = viewModel.servers
        let compose = UIImage(systemName: "square.and.pencil")
        let composeItem: UIBarButtonItem
        if scope != nil {
            composeItem = UIBarButtonItem(
                image: compose,
                primaryAction: UIAction { [weak self] _ in self?.startChatInScope() })
        } else {
            let actions = servers.map { profile in
                UIAction(title: profile.name, subtitle: ServerLabel.kind(profile), image: MachineMark.icon(profile)) {
                    [weak self] _ in self?.startChat(on: profile)
                }
            }
            let menu = actions.count > 1 ? UIMenu(title: String(localized: "New chat on…"), children: actions) : nil
            composeItem = viewModel.realServers.count > 1
                ? UIBarButtonItem(image: compose, menu: menu)
                : UIBarButtonItem(
                    image: compose,
                    primaryAction: UIAction { [weak self] _ in
                        guard let self, let profile = self.viewModel.servers.first else { return }
                        self.startChat(on: profile)
                    }, menu: menu)
        }
        composeItem.accessibilityLabel =
            scope.map { String(localized: "New chat in \($0.name)") }
            ?? String(localized: "New chat")
        let funnel = funnelItem()
        var items = placeFoot(compose: composeItem, funnel: funnel) ? [] : [composeItem, funnel]
        if !showsAsColumn {
            let saved = UIBarButtonItem(
                image: UIImage(systemName: "bookmark"),
                primaryAction: UIAction { [weak self] _ in self?.pushSaved() })
            saved.accessibilityLabel = String(localized: "Saved chats")
            items.append(saved)
        }
        if !showsAsColumn, archivedCount() > 0 {
            let archived = UIBarButtonItem(
                image: UIImage(systemName: "archivebox"),
                primaryAction: UIAction { [weak self] _ in self?.pushArchived() })
            archived.accessibilityLabel = String(localized: "Archived chats")
            items.append(archived)
        }
        if offersReadAll {
            let read = UIBarButtonItem(
                image: UIImage(systemName: "envelope.open"),
                primaryAction: UIAction { [weak self] _ in self?.markEverythingRead() })
            read.accessibilityLabel = String(localized: "Mark all as read")
            items.append(read)
        }
        if !viewModel.entries.isEmpty { items.append(selectItem()) }
        navigationItem.rightBarButtonItems = items
    }

    private func selectItem() -> UIBarButtonItem {
        let select = UIBarButtonItem(
            image: UIImage(systemName: "checklist"),
            primaryAction: UIAction { [weak self] _ in self?.setSelecting(true) })
        select.accessibilityLabel = String(localized: "Select chats")
        return select
    }

    /// Home's tools and its RECENT heading are where the phone reads everything, and beside a
    /// conversation Home has neither, so the column carries the press while there is anything
    /// for it to read. It reads what Home's press reads, whatever the column is filtered to.
    func refreshReadAll() {
        refreshReadAll(
            offers: showsAsColumn && scope == nil
                && !EverythingRead.sweep(entries: viewModel.entries, unreachable: viewModel.unreachable)
                    .isEmpty)
    }

    /// Offers Mark read or takes it back, for a draw whose walk already decided it.
    func refreshReadAll(offers: Bool) {
        guard offers != offersReadAll else { return }
        offersReadAll = offers
        updateComposeButton()
    }

    func markEverythingRead() {
        EverythingRead.perform(
            EverythingRead.sweep(entries: viewModel.entries, unreachable: viewModel.unreachable))
        applySnapshot()
    }

    /// Whether this list is a column whose foot is under a thumb: in a window whose bars run down a
    /// side, or at the leading edge of a tablet's window, where the left thumb rests while the right
    /// one works in the conversation beside it — held sideways in both hands, or upright, where an
    /// iPad mini is held like a large phone. The foot stays through a turn of the tablet, so its
    /// buttons never jump between the top and the bottom. The column keeps horizontal bars of its
    /// own either way.
    var wantsFoot: Bool {
        if !showsAsColumn { return VerticalBar.isPresent(in: traitCollection) }
        return VerticalBar.isPresent(in: splitViewController?.traitCollection) || liesUnderLeadingThumb
    }

    /// Whether this column is the first thing in a tablet's window whose leading edge is on the
    /// glass: no sidebar tiled beside it, and no screen of another app between it and the thumb. A
    /// sidebar brought out over the column for a moment leaves the foot where it is.
    private var liesUnderLeadingThumb: Bool {
        guard let split = splitViewController, view.window != nil else { return false }
        let reach = view.handReach
        guard reach.isTablet, reach.reachesLeading else { return false }
        return split.displayMode != .twoBesideSecondary
    }

    /// Puts search and New chat side by side at the foot of the column when it wants a foot, and
    /// takes the foot away otherwise. Says whether New chat went there. Held in both hands the foot
    /// also brings out the sidebar, whose own button is at the top of the column, out of reach.
    @discardableResult
    func placeFoot(compose: UIBarButtonItem?, funnel: UIBarButtonItem?) -> Bool {
        let foot = wantsFoot && !isSelecting
        footed = foot
        var items: [UIBarButtonItem]?
        let tools = [funnel, compose].compactMap { $0 }
        if foot, liesUnderLeadingThumb {
            items = [sidebarFootItem(), searchFootItem()] + tools
        } else if foot, #available(iOS 26.0, *) {
            items = [navigationItem.searchBarPlacementBarButtonItem] + tools
        }
        if toolbarItems != items { toolbarItems = items }
        syncFootToolbar(animated: false)
        DispatchQueue.main.async { [weak self] in self?.refreshFootInsets() }
        return items != nil && compose != nil
    }

    /// An iPad keeps the search field at the top of the column, where the system draws it; the foot
    /// carries a press that puts the cursor in it, so the keyboard comes up under the thumbs.
    private func searchFootItem() -> UIBarButtonItem {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "magnifyingglass"),
            primaryAction: UIAction { [weak self] _ in
                Theme.Haptics.tap()
                self?.beginSearch()
            })
        item.accessibilityLabel = String(localized: "Search chats")
        return item
    }

    private func sidebarFootItem() -> UIBarButtonItem {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "sidebar.leading"),
            primaryAction: UIAction { [weak self] _ in
                guard let split = self?.splitViewController else { return }
                Theme.Haptics.tap()
                let out = [.twoOverSecondary, .twoDisplaceSecondary, .twoBesideSecondary].contains(split.displayMode)
                if out { split.hide(.primary) } else { split.show(.primary) }
            })
        item.accessibilityLabel = String(localized: "Sidebar")
        return item
    }

    func syncFootToolbar(animated: Bool) {
        guard let navigationController, navigationController.topViewController === self else { return }
        let hidden = toolbarItems == nil
        guard navigationController.isToolbarHidden != hidden else { return }
        navigationController.setToolbarHidden(hidden, animated: animated)
    }

    /// A column runs on under the sidebar beside it, and gives that room up when the sidebar is put
    /// away. Its bar is made narrower then without being laid out again, and the search field went on
    /// past the column's edge. The bar has its new width only after this screen was laid out, so it
    /// is asked a turn later.
    func fitSearchField() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let bar = self.navigationController?.navigationBar else { return }
            let field = self.searchController.searchBar
            guard field.superview === bar, field.frame.width > bar.bounds.width + 0.5 else { return }
            bar.setNeedsLayout()
        }
    }

    /// The long placeholder says what return does and is only worth showing whole: a field too
    /// narrow for it, a column beside a conversation or a language that runs long, shows the short
    /// one rather than a sentence cut off mid-word.
    func fitSearchPlaceholder() {
        let field = searchController.searchBar.searchTextField
        guard field.bounds.width > 0 else { return }
        let long = String(localized: "Filter chats — return to search inside")
        let font = field.font ?? UIFont.preferredFont(forTextStyle: .body)
        let needed = (long as NSString).size(withAttributes: [.font: font]).width
        let room = field.placeholderRect(forBounds: field.bounds).width
        let wanted = needed <= room ? long : String(localized: "Search chats")
        guard searchController.searchBar.placeholder != wanted else { return }
        searchController.searchBar.placeholder = wanted
    }

    func selectAllItem() -> UIBarButtonItem {
        let everything = !visibleEntries.isEmpty
            && visibleEntries.allSatisfy { selection.contains($0) }
        let item = UIBarButtonItem(
            title: everything
                ? String(localized: "Deselect All") : String(localized: "Select All"),
            primaryAction: UIAction { [weak self] _ in self?.toggleMarkAll() })
        item.isEnabled = !visibleEntries.isEmpty
        return item
    }

    /// Counts archived rows in the current listing rather than the raw store, mirroring the
    /// desktop footer: keys whose session no longer lists anywhere should not keep a door open.
    private func archivedCount() -> Int {
        let archived = ArchivedChatStore.all()
        return viewModel.entries.count {
            archived.contains(ArchivedChatStore.key($0.profileID, $0.session.id))
        }
    }

    private func pushSaved() {
        Theme.Haptics.tap()
        if let workspace { return workspace.showSaved() }
        navigationController?.pushViewController(SavedChatsViewController(), animated: true)
    }

    func pushArchived() {
        Theme.Haptics.tap()
        if let workspace { return workspace.showArchived() }
        navigationController?.pushViewController(ArchivedChatsViewController(), animated: true)
    }

    /// A column names the place the sidebar gave it; the phone's list says Chats until its title
    /// menu holds it to a machine or a project, and then says which.
    func updateTitle() {
        if showsCalendar {
            title = ChatCalendarWords.calendar
            return updateTitleMenu()
        }
        switch listScope {
        case .project(let project):
            title = project.name
        case .machine(let id):
            title = serverName(id) ?? String(localized: "Chats")
        case .all:
            if showsAsColumn {
                title = listFilter == .live ? String(localized: "Live Now") : String(localized: "All Chats")
            } else {
                title = String(localized: "Chats")
            }
        }
        updateTitleMenu()
    }

    /// A column's view runs on under the floating sidebar, and a list whose cells did too laid
    /// their trailing marks out against a width the sidebar was covering — a state pill came out
    /// centred in a slot a third its size, over the row's age and past the column's edge. So a
    /// column's rows start where the column can be seen, and only its background runs beneath.
    func applyColumnMode() {
        view.backgroundColor = showsAsColumn ? Theme.Color.background : Theme.Color.groupedBackground
        NSLayoutConstraint.deactivate(showsAsColumn ? listEdges : columnEdges)
        NSLayoutConstraint.activate(showsAsColumn ? columnEdges : listEdges)
        collectionView.setCollectionViewLayout(makeLayout(), animated: false)
        updateTitle()
        updateComposeButton()
        refreshVisibleRows()
        clearSelectedRows()
        syncOpenMark(revealing: true)
    }

    /// Marks the row whose conversation is open beside the list, and nothing when none is.
    func markOpen(_ key: String?) {
        guard key != openKey else { return }
        openKey = key
        syncOpenMark(revealing: true)
    }

    /// A chat opened from somewhere other than this list — a Home card, a notification, the
    /// sidebar's pins — is scrolled into view once, when it opens; a listing that moves while it
    /// is open never drags the list back to it.
    ///
    /// The mark is the list's selection, which the keyboard cursor moves too, so it is only put
    /// back when it moved or was lost — a listing refresh must neither drag the cursor back to the
    /// open row nor, on a phone, clear the row the cursor is on.
    func syncOpenMark(revealing: Bool = false) {
        guard isViewLoaded, dataSource != nil, showsAsColumn, !isSelecting else { return }
        let selected = collectionView.indexPathsForSelectedItems ?? []
        guard revealing || selected.isEmpty else { return }
        let wanted = openKey.flatMap { dataSource.indexPath(for: $0) }
        for indexPath in selected where indexPath != wanted {
            collectionView.deselectItem(at: indexPath, animated: false)
        }
        guard let wanted else { return }
        if !selected.contains(wanted) {
            collectionView.selectItem(at: wanted, animated: false, scrollPosition: [])
        }
        if revealing, !collectionView.indexPathsForVisibleItems.contains(wanted) {
            collectionView.scrollToItem(at: wanted, at: .centeredVertically, animated: true)
        }
    }

    /// Clears every row's selection — leaving the column, where it marked the open chat, or
    /// starting to mark rows for a bulk verb, where it would read as one of the marks.
    func clearSelectedRows() {
        for indexPath in collectionView.indexPathsForSelectedItems ?? [] {
            collectionView.deselectItem(at: indexPath, animated: false)
        }
    }

    func beginSearch() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.searchController.isActive = true
            self.searchController.searchBar.searchTextField.becomeFirstResponder()
        }
    }

    /// Opens a chat the listing holds by its pin key — the sidebar's pinned rows.
    func open(key: String) {
        guard let entry = viewModel.entries.first(where: { ChatSelection.key($0) == key }) else {
            return
        }
        SessionSeenStore.markSeen(entry.session.id)
        openChat(for: entry)
    }
}
