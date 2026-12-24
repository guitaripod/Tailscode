import TailscodeCore
import UIKit

extension ModelPickerViewController {
    private func contextMenu(for row: ModelChooserRow) -> UIContextMenuConfiguration? {
        guard let reading = peekReading(for: row) else { return nil }
        let hue = ModelBadge.chip(
            selection: row.selection, effort: nil, catalog: chooser.sources.flatMap(\.models))
            .map { Theme.Color.modelIdentity($0) } ?? Theme.Color.tertiaryLabel
        return UIContextMenuConfiguration.offering(
            identifier: row.id as NSString,
            previewProvider: { ModelPeekViewController(reading: reading, hue: hue) },
            actionProvider: { [weak self] _ in
                guard let self else { return nil }
                var actions: [UIMenuElement] = [
                    UIAction(
                        title: self.pickTitle(for: row),
                        image: UIImage(systemName: "checkmark.circle")
                    ) { [weak self] _ in
                        self?.commit(row.pick)
                    }
                ]
                if row.pinning.preset != nil {
                    let pinned = row.pinning.isPinned
                    actions.append(
                        UIAction(
                            title: pinned
                                ? String(localized: "Unpin") : String(localized: "Pin this pair"),
                            image: UIImage(systemName: pinned ? "star.slash" : "star")
                        ) { [weak self] _ in self?.togglePin(row) })
                }
                if self.context != .party, row.pinning.preset != nil {
                    actions.append(
                        UIAction(
                            title: String(localized: "Add to party"),
                            image: UIImage(systemName: "plus.circle")
                        ) { [weak self] _ in self?.addToParty(row) })
                }
                var world: [UIMenuElement] = []
                if let subject = row.markSubject {
                    world.append(
                        UIAction(title: MarkLookWords.change, image: UIImage(systemName: "face.dashed")) {
                            [weak self] _ in self.map { IconPickerViewController.present(subject, from: $0) }
                        })
                }
                if row.sectionID == ModelChooser.lookID {
                    world.append(
                        UIAction(
                            title: String(localized: "Don't suggest it"),
                            image: UIImage(systemName: "hand.thumbsdown")
                        ) { [weak self] _ in self?.skipSuggestion() })
                }
                if self.chooser.knowsTheWeek {
                    world.append(
                        UIAction(
                            title: String(localized: "This week on OpenRouter"),
                            image: UIImage(systemName: "chart.line.uptrend.xyaxis")
                        ) { [weak self] _ in self?.openWeek() })
                }
                guard !world.isEmpty else { return UIMenu(children: actions) }
                return UIMenu(children: actions + [UIMenu(options: .displayInline, children: world)])
            })
    }

    /// What the press on a row's menu says it does, by where the picker was opened from.
    private func pickTitle(for row: ModelChooserRow) -> String {
        switch context {
        case .serverDefault: return String(localized: "Use as the default")
        case .composer:
            return row.isElsewhere
                ? String(localized: "Start a new chat there") : String(localized: "Use for this message")
        case .chat:
            return row.isElsewhere
                ? String(localized: "Start a new chat there") : String(localized: "Use for this chat")
        case .branch:
            return String(localized: "Try with this model")
        case .party:
            return String(localized: "Put in this slot")
        }
    }

    /// Whether a row draws the level a pick of it would run at. On a phone the bars of every row that
    /// runs at the chat's own level are the card above the list said again down the whole catalog, in
    /// room the names need, so there only a row that would run at another level draws them, and a
    /// pinned pair, whose level is half of what it is. Where the bars stand on a phone they stand
    /// without what the model can read, so the line under the name keeps its width.
    func saysLevel(_ row: ModelChooserRow) -> Bool {
        guard traitCollection.horizontalSizeClass != .regular, let dial, let reading = row.reading else { return true }
        return row.sectionID == ModelChooser.pinnedID || reading.moved || reading.level != dial.effort
    }

    /// Everything the row wears, in one accessory.
    ///
    /// Two custom accessories on one row are two views UIKit sizes from their own frames and never
    /// compresses, so a row with a wall, a machine, its levels, its doors, a chevron and a tick put
    /// six of them into space for two and drew them on top of each other. One view is one frame:
    /// the tick and the chevron take their places first because they are what a press is aimed at,
    /// and the marks fill what is left, dropped from the least decisive end — what ran out, then
    /// where it runs, then what it can do.
    func marks(_ row: ModelChooserRow, room: CGFloat) -> UICellAccessory {
        let showsLevel = saysLevel(row)
        let levelStandsAlone = showsLevel && row.reading != nil && traitCollection.horizontalSizeClass != .regular
        let strip = RowMarksView(
            row: row, slots: levelStandsAlone ? [] : chooser.policy.capabilitySlots, room: max(60, room),
            showsLevel: showsLevel, star: star(row)
        ) { [weak self] in
            guard let self, let index = self.chooser.rows.firstIndex(where: { $0.id == row.id })
            else { return }
            self.chooser.focus(index)
            _ = self.chooser.setExpanded(!row.isExpanded, at: index)
            Theme.Haptics.selection()
            self.applySnapshot(keepingScroll: true)
        }
        return .customView(
            configuration: .init(
                customView: strip, placement: .trailing(), isHidden: false,
                reservedLayoutWidth: .actual, maintainsFixedSize: true))
    }

    /// Opening a family, or a row's other providers, adds rows *below* the row that was pressed, so
    /// the honest answer is to move nothing — but the sections' layout is rebuilt to hold them and
    /// the list can land somewhere else entirely, which for a press that asked to see one more row
    /// reads as the catalog throwing itself. A fold keeps the reader where they were; a new
    /// question — a query, a filter, a fresh catalog — is a different list and starts at the top.
    func applySnapshot(keepingScroll: Bool = false) {
        let held = keepingScroll ? collectionView.contentOffset : nil
        applyRows()
        syncRail()
        guard let held else { return }
        collectionView.layoutIfNeeded()
        let inset = collectionView.adjustedContentInset
        let ceiling = max(
            -inset.top,
            collectionView.contentSize.height + inset.bottom - collectionView.bounds.height)
        collectionView.setContentOffset(
            CGPoint(x: held.x, y: min(held.y, ceiling)), animated: false)
    }

    /// A row's identity is its place in the list, not its face: opening a row's other doors, or
    /// picking one of them, changes what the row wears without changing which row it is, and a
    /// snapshot that finds the same ids draws nothing new. Every row whose reading changed is
    /// reloaded by name rather than reconfigured — a reconfigured cell keeps the height it was
    /// measured at, so a longer subtitle was cut off at the old row's one line — and the headings
    /// on screen are rewritten, so a chevron always points the way the list is actually folded. Every
    /// row is reloaded when the icons chosen have changed: a row reads the same whatever it wears.
    private func applyRows() {
        var snapshot = NSDiffableDataSourceSnapshot<String, String>()
        let before = rowsByID
        rowsByID.removeAll(keepingCapacity: true)
        let offered = offeredMasters
        let sections = offeredSections
        sectionIDs = sections.map(\.id)
        if !offered.isEmpty { sectionIDs.insert(Self.mastersSectionID, at: mastersPlace(among: sectionIDs)) }
        snapshot.appendSections(sectionIDs)
        if !offered.isEmpty {
            var items = offered.map { "master:\($0.id)" }
            if expertNote != nil { items.append(Self.masterNoteID) }
            snapshot.appendItems(items, toSection: Self.mastersSectionID)
        }
        for section in sections {
            snapshot.appendItems(section.rows.map(\.id), toSection: section.id)
            for row in section.rows { rowsByID[row.id] = row }
        }
        let looks = MarkLooks.current, isRedressed = drawnLooks != looks
        drawnLooks = looks
        let changed = rowsByID.compactMap { id, row -> String? in
            guard let old = before[id], isRedressed || old != row else { return nil }
            return id
        }
        if !changed.isEmpty { snapshot.reloadItems(changed) }
        dataSource.apply(snapshot, animatingDifferences: false)
        refreshVisibleHeaders()
        syncFoldItem()
        guard let empty = chooser.emptyResult else {
            contentUnavailableConfiguration = nil
            return
        }
        var config = UIContentUnavailableConfiguration.search()
        config.text = empty
        contentUnavailableConfiguration = config
    }

    /// Where the masters stand: after the models that are the person's own and before the catalog, so
    /// the list opens on models; a master found by its name leads what was found.
    private func mastersPlace(among ids: [String]) -> Int {
        guard !isSearching else { return 0 }
        let own: Set = [ModelChooser.lookID, ModelChooser.pinnedID, ModelChooser.yoursID]
        return ids.lastIndex(where: own.contains).map { $0 + 1 } ?? 0
    }

    /// The sections a pick can come from: a slot holds a model, never the server's own choice.
    private var offeredSections: [(id: String, rows: [ModelChooserRow])] {
        chooser.sections.compactMap { section in
            let rows = filling == nil ? section.rows : section.rows.filter { !$0.isAuto }
            return rows.isEmpty && !section.rows.isEmpty ? nil : (section.id, rows)
        }
    }

    /// The one press over the whole list: open everything the folding is holding back, or shut it
    /// all again. It is drawn and not spelled, because the words with their number took the bar from
    /// the title; every folded heading says how many it holds, and a screen reader still hears the
    /// number.
    private func syncFoldItem() {
        guard let action = chooser.foldAction else {
            navigationItem.leftBarButtonItem = nil
            return
        }
        let fold = UIBarButtonItem(
            image: UIImage(
                systemName: action.collapses ? "rectangle.compress.vertical" : "rectangle.expand.vertical"),
            primaryAction: UIAction { [weak self] _ in
                guard let self, self.chooser.setAllCollapsed(action.collapses) else { return }
                Theme.Haptics.selection()
                self.applySnapshot(keepingScroll: true)
            })
        fold.accessibilityLabel = action.title
        fold.title = action.title
        navigationItem.leftBarButtonItem = fold
    }

    @objc func close() { dismiss(animated: true) }

    /// A catalog that arrived while the picker is up — a server that came back from a restart —
    /// re-answers the list in place. The query and the tab survive the answer, and a server that
    /// is still down reads as down rather than as a machine with no models. The same catalogs again
    /// change nothing, so the list is not drawn a second time under a finger already in it.
    func update(sources: [ModelSource]) {
        guard sources != worn.sources else { return }
        let query = chooser.query
        let machine = chooser.machine
        let door = chooser.door
        remake(from: sources)
        chooser.search(query)
        chooser.setMachine(machine)
        chooser.setDoor(door)
        guard isViewLoaded else { return }
        syncParty()
        syncMachines()
        applySnapshot()
    }
}

extension ModelPickerViewController: UICollectionViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) { scrollBand() }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { settleBand() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settleBand() }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let id = dataSource.itemIdentifier(for: indexPath), let row = row(for: id) else {
            return nil
        }
        return contextMenu(for: row)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let id = dataSource.itemIdentifier(for: indexPath) else { return }
        if let master = master(for: id) {
            Theme.Haptics.selection()
            let pick = onMaster
            dismiss(animated: true) { pick?(master) }
            return
        }
        guard let row = row(for: id) else { return }
        commit(row.pick)
    }

    /// The masters shown: every one while nothing is typed, the ones whose name matches once
    /// something is, and none for a slot, which holds a model.
    var offeredMasters: [MasterRow] {
        guard onMaster != nil, filling == nil else { return [] }
        let query = chooser.query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return masters }
        return masters.filter { $0.master.name.localizedCaseInsensitiveContains(query) }
    }

    func master(for id: String) -> MasterRow? {
        guard id.hasPrefix("master:") else { return nil }
        let key = String(id.dropFirst("master:".count))
        return masters.first { $0.id == key }
    }

    /// A pick that only changes this chat is told first and the sheet goes after it. A pick that
    /// leaves the chat waits for the sheet to be gone, so what it asks and the screen it leaves for
    /// are not being presented over while it moves. A pick for a slot leaves the list where it is.
    func commit(_ pick: ModelPick) {
        if let filling { return place(pick, in: filling) }
        guard context == .branch || (pick.isElsewhere && context != .serverDefault) else {
            onSelect(pick)
            dismiss(animated: true)
            return
        }
        let report = onSelect
        dismiss(animated: true) { report(pick) }
    }
}

extension ModelPickerViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        chooser.search(searchController.searchBar.text ?? "")
        syncEffort()
        syncParty()
        applySnapshot()
    }
}
