import CodingAgentKit
import TailscodeCore
import UIKit

extension ChatListFilter {
    /// What the iPad sidebar's Live row narrows the list to: everything in flight or waiting.
    static let live = ChatListFilter(states: [.needsYou, .working])
}

extension SessionListViewController {
    /// The facets the funnel set and the words typed in the search field, as one filter.
    var effectiveFilter: ChatListFilter {
        ChatListFilter(states: listFilter.states, unreadOnly: listFilter.unreadOnly, text: searchQuery)
    }

    /// The chat open beside the list, which the facets never take out from under its reader while
    /// the person keeps the filter on through reading.
    func heldChats() -> Set<String> {
        guard ChatListSettingsStore.current.keepFilterWhileReading, let openKey else { return [] }
        return [openKey]
    }

    func serverName(_ profileID: String) -> String? {
        viewModel.servers.first { $0.id == profileID }?.name
    }

    /// Holds the list to one place. A column's place is the sidebar's to choose, so a column is
    /// handed its scope and never offers its own.
    func show(scope next: ChatListScope) {
        guard next != listScope else { return }
        listScope = next
        guard isViewLoaded else { return }
        drawnChrome = nil
        updateTitle()
        updateComposeButton()
        applySnapshot()
        onListingChange?()
    }

    /// Narrows the list by the facets of `next`; the words stay the search field's.
    ///
    /// - Parameter announce: whether a screen reader hears the new line once it is drawn; a filter
    ///   let go of because a chat opened says nothing over the chat.
    func show(filter next: ChatListFilter, announce: Bool = true) {
        let facets = next.facets
        guard facets != listFilter else { return }
        listFilter = facets
        announcesFilter = announce
        guard isViewLoaded else { return }
        drawnChrome = nil
        updateTitle()
        updateComposeButton()
        applySnapshot()
        onListingChange?()
    }

    /// Takes the facets and the typed words off in one press, the way the status line's ✕ reads.
    func clearFilter() {
        if !searchQuery.isEmpty {
            searchQuery = ""
            searchController.searchBar.text = nil
            if searchController.isActive { searchController.isActive = false }
        }
        announcesFilter = true
        if listFilter.narrows {
            show(filter: .none)
        } else {
            applySnapshot()
        }
    }

    /// The funnel pressed rather than held: Unread on a list nothing narrows, off again on one
    /// that something does, which is the one filter a person reaches for without thinking.
    func funnelPressed() {
        Theme.Haptics.selection()
        show(filter: listFilter.narrows ? .none : ChatListFilter(unreadOnly: true))
    }

    /// Brings in the chats that need the person but sit outside the facets.
    func includeOutside() {
        var next = listFilter
        next.states.insert(.needsYou)
        show(filter: next)
    }

    /// Opening a chat from a filtered list lets go of the filter, when the person asked for that.
    func releaseFilterAfterOpening() {
        guard !ChatListSettingsStore.current.keepFilterWhileReading, listFilter.narrows else { return }
        show(filter: .none, announce: false)
    }

    /// The filter's own button: a tap toggles Unread, a hold opens the menu of facets, views and
    /// the row preset. Filled while a facet narrows the list.
    func funnelItem() -> UIBarButtonItem {
        let active = listFilter.narrows
        let item = UIBarButtonItem(
            title: Localized.text("Filter"),
            image: UIImage(
                systemName: active
                    ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"),
            primaryAction: UIAction { [weak self] _ in self?.funnelPressed() },
            menu: UIMenu(children: [
                UIDeferredMenuElement.uncached { [weak self] done in done(self?.funnelMenu() ?? []) }
            ]))
        item.accessibilityLabel = Localized.text("Filter")
        item.accessibilityValue = listFilter.facetTitle
        item.accessibilityHint = Localized.text("Shows only unread chats. Hold for every filter and view.")
        return item
    }

    private func funnelMenu() -> [UIMenuElement] {
        var show: [UIMenuElement] = ChatStateBucket.allCases.map { bucket in
            UIAction(
                title: bucket.title, image: UIImage(systemName: Self.symbol(for: bucket)),
                state: listFilter.states.contains(bucket) ? .on : .off
            ) { [weak self] _ in
                guard let self else { return }
                var next = self.listFilter
                next.toggle(bucket)
                self.show(filter: next)
            }
        }
        show.append(
            UIAction(
                title: Localized.text("Unread"), image: UIImage(systemName: "circle.fill"),
                state: listFilter.unreadOnly ? .on : .off
            ) { [weak self] _ in
                guard let self else { return }
                var next = self.listFilter
                next.unreadOnly.toggle()
                self.show(filter: next)
            })
        var menu: [UIMenuElement] = [arrangementMenu(), UIMenu(options: .displayInline, children: show)]
        menu.append(UIMenu(options: .displayInline, children: viewMenu()))
        let preset = ChatListSettingsStore.current.preset
        menu.append(
            UIMenu(
                title: Localized.text("Rows"), subtitle: preset.title,
                image: UIImage(systemName: "list.bullet.rectangle"), options: .singleSelection,
                children: ChatRowPreset.allCases.map { choice in
                    UIAction(title: choice.title, state: choice == preset ? .on : .off) { _ in
                        ChatListSettingsStore.update { $0.preset = choice }
                    }
                }))
        var last: [UIMenuElement] = [
            UIAction(
                title: Localized.text("Filter & View…"), image: UIImage(systemName: "slider.horizontal.3")
            ) { [weak self] _ in self?.presentFilterSheet() }
        ]
        if effectiveFilter.isActive {
            last.append(
                UIAction(
                    title: ChatListStatus.clearTitle, image: UIImage(systemName: "xmark.circle"),
                    attributes: .destructive
                ) { [weak self] _ in self?.clearFilter() })
        }
        menu.append(UIMenu(options: .displayInline, children: last))
        return menu
    }

    /// The saved views as menu entries, each applied on purpose, then the way to keep another.
    func viewMenu() -> [UIMenuElement] {
        let settings = ChatListSettingsStore.current
        let profiles = Set(viewModel.servers.map(\.id))
        let projects = listedProjects()
        var items: [UIMenuElement] = settings.sortedViews.map { view in
            let reason = view.unavailable(profiles: profiles, projects: projects)
            return UIAction(
                title: view.name, subtitle: reason ?? viewSubtitle(view),
                image: UIImage(systemName: "line.3.horizontal.decrease"),
                attributes: reason == nil ? [] : .disabled,
                state: applies(view) ? .on : .off
            ) { [weak self] _ in self?.apply(view) }
        }
        items.append(
            UIAction(title: Localized.text("Save View…"), image: UIImage(systemName: "plus")) {
                [weak self] _ in self?.askToSaveView()
            })
        if !settings.views.isEmpty {
            items.append(
                UIAction(title: Localized.text("Manage Views…"), image: UIImage(systemName: "pencil")) {
                    [weak self] _ in self?.presentViewManager()
                })
        }
        return items
    }

    private func viewSubtitle(_ view: SavedChatView) -> String? {
        [view.filter.facetTitle, view.scopeTitle].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
    }

    /// Whether the list is showing exactly this view now.
    func applies(_ view: SavedChatView) -> Bool {
        listFilter == view.filter && (view.scope ?? .all) == listScope
    }

    /// Every project the listing holds a chat in, which is what a project view needs to be applied.
    func listedProjects() -> Set<ProjectScope> {
        Set(viewModel.entries.compactMap { entry in
            entry.session.directory.map { ProjectScope(profileID: entry.profileID, directory: $0) }
        })
    }

    /// Applies a view: its facets, and its place unless a column's place is the sidebar's.
    func apply(_ view: SavedChatView) {
        Theme.Haptics.selection()
        if let workspace, showsAsColumn {
            workspace.showChats(view.scope ?? .all, filter: view.filter)
            return
        }
        show(scope: view.scope ?? .all)
        show(filter: view.filter)
    }

    /// Names what the list is showing and keeps it. Six are kept at most; saving under a kept name
    /// replaces that view.
    func askToSaveView() {
        let alert = UIAlertController(
            title: Localized.text("Save View"),
            message: Localized.text("Keeps the filter and the place, never the words typed."),
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = Localized.text("Name")
            field.autocapitalizationType = .sentences
            field.text = self.listFilter.facetTitle
        }
        alert.addAction(UIAlertAction(title: Localized.text("Cancel"), style: .cancel))
        alert.addAction(
            UIAlertAction(title: Localized.text("Save"), style: .default) { [weak self, weak alert] _ in
                guard let self, let name = alert?.textFields?.first?.text else { return }
                guard ChatListSettingsStore.canSave(name: name) else {
                    self.presentViewsFull()
                    return
                }
                let scopeTitle = self.listScope.title(serverName: self.serverName)
                ChatListSettingsStore.saveView(
                    name: name, filter: self.listFilter, scope: self.listScope, scopeTitle: scopeTitle)
                Theme.Haptics.success()
            })
        present(alert, animated: true)
    }

    private func presentViewsFull() {
        let alert = UIAlertController(
            title: Localized.text("Save View"), message: ChatListSettingsStore.fullLine, preferredStyle: .alert)
        alert.addAction(
            UIAlertAction(title: Localized.text("Manage Views…"), style: .default) { [weak self] _ in
                self?.presentViewManager()
            })
        alert.addAction(UIAlertAction(title: Localized.text("OK"), style: .cancel))
        present(alert, animated: true)
    }

    func presentViewManager() {
        let manager = ChatViewsViewController(
            profiles: Set(viewModel.servers.map(\.id)), projects: listedProjects())
        let nav = UINavigationController(rootViewController: manager)
        nav.sheetPresentationController?.detents = [.medium(), .large()]
        present(nav, animated: true)
    }

    /// The deep path: every facet, the place, the row preset and the views on one sheet that
    /// changes the list behind it as it is touched.
    func presentFilterSheet() {
        let sheet = ChatListFilterSheet(list: self)
        let nav = UINavigationController(rootViewController: sheet)
        if let presentation = nav.sheetPresentationController {
            presentation.detents = [.medium(), .large()]
            presentation.prefersGrabberVisible = true
            presentation.prefersScrollingExpandsWhenScrolledToEdge = false
        }
        present(nav, animated: true)
    }

    /// The title is the scope's own control on a list that is a screen of its own: a menu of every
    /// chat, each machine and the project the list was opened on. A column has none, because the
    /// sidebar beside it already holds the scope and a screen has one scope at a time.
    func updateTitleMenu() {
        guard !showsAsColumn else {
            navigationItem.titleMenuProvider = nil
            return
        }
        navigationItem.titleMenuProvider = { [weak self] _ in self?.scopeMenu() }
    }

    private func scopeMenu() -> UIMenu {
        var places: [UIMenuElement] = [
            UIAction(
                title: ChatListScope.all.title(serverName: serverName),
                image: UIImage(systemName: "tray.full"), state: listScope == .all ? .on : .off
            ) { [weak self] _ in self?.show(scope: .all) }
        ]
        for profile in viewModel.servers {
            let scope = ChatListScope.machine(profileID: profile.id)
            places.append(
                UIAction(
                    title: profile.name, subtitle: profile.backend.displayName,
                    image: Self.serverIcon(for: profile.backend), state: listScope == scope ? .on : .off
                ) { [weak self] _ in self?.show(scope: scope) })
        }
        if listScope.project != nil {
            places.append(
                UIAction(
                    title: listScope.title(serverName: serverName), image: UIImage(systemName: "folder"),
                    state: .on
                ) { _ in })
        }
        return UIMenu(options: .singleSelection, children: places)
    }

    /// What the status line says after a draw, and the empty list's words when nothing matched.
    func refreshStatus(matched: Int, candidates: Int, outsideNeedsYou: Int) {
        let scopeTitle: String? = listScope == .all ? nil : listScope.title(serverName: serverName)
        let status = ChatListStatus.reading(
            filter: effectiveFilter, scopeTitle: scopeTitle, matched: matched, candidates: candidates,
            outsideNeedsYou: outsideNeedsYou)
        listStatus = status
        statusView.show(status)
        statusHeight.isActive = status == nil
        if announcesFilter {
            announcesFilter = false
            UIAccessibility.post(notification: .announcement, argument: ChatListStatus.announcement(status))
        }
    }

    static func symbol(for bucket: ChatStateBucket) -> String {
        switch bucket {
        case .needsYou: return "hand.raised.fill"
        case .working: return "bolt.fill"
        }
    }

    /// The status line, laid under the search field where the chip rail stood.
    func configureStatusView() {
        statusView.translatesAutoresizingMaskIntoConstraints = false
        statusView.onClear = { [weak self] in self?.clearFilter() }
        statusView.onInclude = { [weak self] in self?.includeOutside() }
        statusView.onOpen = { [weak self] in self?.presentFilterSheet() }
        view.addSubview(statusView)

        unreachableLabel.font = Theme.Ramp.font(.panelFootnote)
        unreachableLabel.textColor = Theme.Color.danger
        unreachableLabel.numberOfLines = 1
        unreachableLabel.isHidden = true
        unreachableLabel.translatesAutoresizingMaskIntoConstraints = false
        unreachableLabel.isUserInteractionEnabled = true
        unreachableLabel.accessibilityTraits = .button
        unreachableLabel.accessibilityHint = String(localized: "Shows every fix, in the order to try them.")
        unreachableLabel.addGestureRecognizer(
            UITapGestureRecognizer(target: self, action: #selector(unreachableTapped)))
        view.addSubview(unreachableLabel)

        statusHeight = statusView.heightAnchor.constraint(equalToConstant: 0)
        statusHeight.isActive = true
        statusView.isHidden = true
        NSLayoutConstraint.activate([
            statusView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            statusView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            statusView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            unreachableLabel.topAnchor.constraint(equalTo: statusView.bottomAnchor, constant: Theme.Spacing.xs),
            unreachableLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.l),
        ])
    }

    /// What an empty list says while a filter narrows it: the filter by name, the way out, and the
    /// waiting chats it hides.
    func filteredEmptyState(_ status: ChatListStatus) -> UIContentUnavailableConfiguration {
        var config = UIContentUnavailableConfiguration.empty()
        config.image = UIImage(systemName: "line.3.horizontal.decrease.circle")
        config.text = status.emptyLine
        config.secondaryText = status.outsideLine
        var clear = UIButton.Configuration.borderedTinted()
        clear.title = ChatListStatus.clearTitle
        config.button = clear
        config.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.clearFilter() }
        if status.outsideNeedsYou > 0 {
            var include = UIButton.Configuration.plain()
            include.title = ChatListStatus.includeTitle
            config.secondaryButton = include
            config.secondaryButtonProperties.primaryAction = UIAction { [weak self] _ in self?.includeOutside() }
        }
        return config
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// The line a filtered list wears under its search field: what narrows it, where, and how many of
/// the chats there it kept, with the way out beside it. A second line names the waiting chats the
/// filter hides and brings them in. It is never a setting: a filter nobody can see is a list that
/// looks like it lost its chats.
@MainActor
final class ChatListStatusView: UIView {
    var onClear: (() -> Void)?
    var onInclude: (() -> Void)?
    var onOpen: (() -> Void)?

    private let line = UILabel()
    private let clear = UIButton(type: .system)
    private let outside = UILabel()
    private let include = UIButton(type: .system)
    private let outsideRow = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        line.font = Theme.Ramp.font(.panelDetail)
        line.textColor = Theme.Color.secondaryLabel
        line.adjustsFontForContentSizeCategory = true
        line.numberOfLines = 2
        line.isUserInteractionEnabled = true
        line.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(open)))

        clear.setImage(
            UIImage(
                systemName: "xmark.circle.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)),
            for: .normal)
        clear.tintColor = Theme.Color.tertiaryLabel
        clear.accessibilityLabel = ChatListStatus.clearTitle
        clear.setContentHuggingPriority(.required, for: .horizontal)
        clear.addAction(UIAction { [weak self] _ in self?.onClear?() }, for: .touchUpInside)
        NSLayoutConstraint.activate([
            clear.widthAnchor.constraint(greaterThanOrEqualToConstant: 44),
            clear.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])

        outside.font = Theme.Ramp.font(.panelFootnote)
        outside.textColor = Theme.Color.warning
        outside.adjustsFontForContentSizeCategory = true
        outside.numberOfLines = 0
        var includeLook = UIButton.Configuration.plain()
        includeLook.title = ChatListStatus.includeTitle
        includeLook.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 0)
        include.configuration = includeLook
        include.tintColor = Theme.Color.warning
        include.setContentHuggingPriority(.required, for: .horizontal)
        include.addAction(UIAction { [weak self] _ in self?.onInclude?() }, for: .touchUpInside)

        let top = UIStackView(arrangedSubviews: [line, clear])
        top.alignment = .center
        top.spacing = Theme.Spacing.s
        outsideRow.addArrangedSubview(outside)
        outsideRow.addArrangedSubview(include)
        outsideRow.alignment = .firstBaseline
        outsideRow.spacing = Theme.Spacing.s
        let column = UIStackView(arrangedSubviews: [top, outsideRow])
        column.axis = .vertical
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.xs),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.s),
            top.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        clipsToBounds = true
        line.accessibilityTraits = .button
        line.accessibilityHint = Localized.text("Opens every filter and view.")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ status: ChatListStatus?) {
        isHidden = status == nil
        guard let status else { return }
        line.text = status.line
        line.isAccessibilityElement = true
        line.accessibilityLabel = status.spoken
        outside.text = status.outsideLine
        outsideRow.isHidden = status.outsideLine == nil
    }

    @objc private func open() { onOpen?() }
}
