import TailscodeCore
import UIKit

extension SessionListViewController {
    func configureCollectionView() {
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.dragDelegate = self
        collectionView.refreshControl = refreshControl
        refreshControl.addTarget(self, action: #selector(refresh), for: .valueChanged)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)
        configureShippedPeek()
        listTop = collectionView.topAnchor.constraint(equalTo: shippedPeek.bottomAnchor, constant: Theme.Spacing.xs)
        NSLayoutConstraint.activate([listTop, collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor)])
    }

    /// The two ways the list meets the sides of its view: flush to the edges as the phone has it,
    /// or inside the safe area when it is a column whose view runs on under the floating sidebar.
    /// `applyColumnMode` activates one set and never both.
    func configureEdges() {
        listEdges = [
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            unreachableLabel.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
            selectionBar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
        ]
        columnEdges = [
            collectionView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            unreachableLabel.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
            selectionBar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
        ]
        if calendarFocus != nil {
            listEdges.removeAll { $0.firstItem === collectionView }
            columnEdges.removeAll { $0.firstItem === collectionView }
        }
    }

    /// The phone's list is inset cards under prominent headings; a column beside a conversation
    /// is a plain run of rows under quiet ones, because at a third of a window the cards' margins
    /// are the title's missing words.
    func makeLayout() -> UICollectionViewCompositionalLayout {
        var config = UICollectionLayoutListConfiguration.themed(showsAsColumn ? .plain : .insetGrouped)
        config.headerMode = .supplementary
        config.itemSeparatorHandler = { [weak self] _, separators in
            var out = separators
            let traits = self?.traitCollection ?? UITraitCollection.current
            out.bottomSeparatorInsets = NSDirectionalEdgeInsets(
                top: 0, leading: ChatRowContentView.textInset(for: traits), bottom: 0, trailing: 0)
            return out
        }
        if showsAsColumn { config.headerTopPadding = Theme.Spacing.s }
        config.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, !self.isSelecting, let entry = self.entry(at: indexPath)
            else { return nil }
            var actions: [UIContextualAction] = []
            if self.viewModel.supportsMultipleSessions(entry) {
                let delete = UIContextualAction(
                    style: .destructive, title: String(localized: "Delete")
                ) {
                    [weak self] _, _, done in
                    self?.confirmDelete(entry, done: done)
                }
                delete.image = UIImage(systemName: "trash")
                actions.append(delete)
            }
            let isArchived = ArchivedChatStore.contains(
                profileID: entry.profileID, sessionID: entry.session.id)
            let archive = UIContextualAction(
                style: .normal,
                title: isArchived ? String(localized: "Unarchive") : String(localized: "Archive")
            ) { [weak self] _, _, done in
                self?.toggleArchived(entry)
                done(true)
            }
            archive.image = UIImage(systemName: isArchived ? "tray.and.arrow.up" : "archivebox")
            archive.backgroundColor = Theme.Color.secondaryLabel
            actions.append(archive)
            if let row = self.rowModels[ChatSelection.key(entry)], row.state.hasOpenTurn,
                self.viewModel.supportsStopTurn(entry)
            {
                let stop = UIContextualAction(
                    style: .normal, title: String(localized: "Stop")
                ) { [weak self] _, _, done in
                    self?.stopOpenTurn(entry)
                    done(true)
                }
                stop.image = UIImage(systemName: "stop.fill")
                stop.backgroundColor = Theme.Color.warning
                actions.append(stop)
            }
            if let row = self.rowModels[ChatSelection.key(entry)], row.state.carriesBackgroundWork,
                self.viewModel.supportsBackgroundStop(entry)
            {
                let stop = UIContextualAction(
                    style: .normal, title: String(localized: "Stop work")
                ) { [weak self] _, _, done in
                    self?.stopBackgroundWork(entry)
                    done(true)
                }
                stop.image = UIImage(systemName: "stop.circle")
                stop.backgroundColor = Theme.Color.warning
                actions.append(stop)
            }
            guard !actions.isEmpty else { return nil }
            let config = UISwipeActionsConfiguration(actions: actions)
            config.performsFirstActionWithFullSwipe = false
            return config
        }
        config.leadingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, !self.isSelecting, let entry = self.entry(at: indexPath)
            else { return nil }
            let isSaved = SavedChatStore.contains(entry)
            let save = UIContextualAction(
                style: .normal,
                title: isSaved ? String(localized: "Remove") : String(localized: "Save")
            ) { _, _, done in
                Theme.Haptics.tap()
                SavedChatStore.toggle(entry)
                done(true)
            }
            save.image = UIImage(systemName: isSaved ? "bookmark.slash" : "bookmark")
            save.backgroundColor = Theme.Color.warning
            return UISwipeActionsConfiguration(actions: [save])
        }
        return .readableList(using: config)
    }
}

extension SessionListViewController {
    func configureDataSource() {
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (list: SessionListViewController, _) in
            list.refreshVisibleHeaders()
        }
        let cell = UICollectionView.CellRegistration<ChatRowCell, String> {
            [weak self] cell, _, key in
            guard let self, let row = self.rowModels[key] else { return }
            self.configure(cell, with: row)
        }

        let fold = UICollectionView.CellRegistration<UICollectionViewListCell, String> {
            [weak self] cell, _, key in
            guard let self, let row = self.drawnPeerFolds[key] else { return }
            self.configure(cell, fold: row)
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) {
            collectionView, indexPath, key in
            if key.hasPrefix(ChatListWalk.PeerFoldRow.prefix) {
                return collectionView.dequeueConfiguredReusableCell(using: fold, for: indexPath, item: key)
            }
            return collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: key)
        }
        let header = UICollectionView.SupplementaryRegistration<ChatListHeadingCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            guard let self, let section = self.dataSource.sectionIdentifier(for: indexPath.section)
            else { return }
            self.dress(view, as: section)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }

    /// A heading and the one figure worth putting beside it: how many agents are waiting or
    /// working, in the section's own tone, or how many rows under it are new, in the accent.
    func dress(_ view: ChatListHeadingCell, as section: ChatListSection) {
        var content = showsAsColumn
            ? UIListContentConfiguration.header()
            : UIListContentConfiguration.prominentInsetGroupedHeader()
        let heading = headings[section] ?? SectionHeading(section: section, rows: 0, fresh: 0)
        let tint = heading.needsYou ? Theme.Color.warning : content.textProperties.color
        let text = NSMutableAttributedString(
            string: content.textProperties.transform == .uppercase
                ? heading.title.uppercased(with: .current) : heading.title,
            attributes: [.font: content.textProperties.font, .foregroundColor: tint])
        let figure = heading.total.map { ("\($0)", heading.needsYou ? tint : Theme.Color.tertiaryLabel) }
            ?? heading.freshLabel.map { ($0, Theme.Color.accent) }
        if let figure {
            text.append(
                NSAttributedString(
                    string: "  " + figure.0,
                    attributes: [
                        .font: UIFont.systemFont(
                            ofSize: Self.figureSize(beside: content.textProperties.font),
                            weight: .semibold),
                        .foregroundColor: figure.1,
                    ]))
        }
        content.attributedText = text
        view.contentConfiguration = content
        view.accessories = headingAccessories(for: section)
        view.stand(heading.icon, after: text)
        view.accessibilityLabel = heading.spoken
    }

    /// The figure beside a heading: the heading's own size where the heading is already small, and
    /// two thirds of it under the phone's prominent headings, where a figure as large as the name
    /// would read as part of it.
    private static func figureSize(beside font: UIFont) -> CGFloat {
        font.pointSize > 17 ? (font.pointSize * 0.68).rounded() : font.pointSize
    }

    /// A count beside a heading moves when a chat under it is read, which changes no row and so
    /// redraws no header on its own.
    func refreshVisibleHeaders() {
        let kind = UICollectionView.elementKindSectionHeader
        for path in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind) {
            guard let section = dataSource.sectionIdentifier(for: path.section),
                let view = collectionView.supplementaryView(forElementKind: kind, at: path)
                    as? ChatListHeadingCell
            else { continue }
            dress(view, as: section)
        }
    }

    /// One row, drawn from what `SessionRowModel` already decided and spelled by the same row
    /// Home's bands use. The state, the news and the tint all read the row's `state` rather than
    /// re-asking the listing, which is what keeps a conversation this device is streaming looking
    /// live in the list and in the section it sits in. Never re-derives liveness inside a cell.
    func configure(_ cell: ChatRowCell, with row: SessionRowModel) {
        let entry = row.entry
        cell.paintsGroupedSurface = !showsAsColumn
        cell.wantsAttention = row.state.needsYou && !showsAsColumn
        var facts = ChatRowFacts(
            row: row, vocabulary: vocabulary,
            ask: showsFixture
                ? ChatListFixture.asks[entry.session.id]
                : SessionActivity.shared.approvalAsk(for: entry.session.id),
            missed: missedReasons[entry.session.id],
            section: rowBoards[ChatSelection.key(entry)])
        facts.peerLine = peerLines[entry.session.id]
        cell.contentConfiguration = ChatRowConfiguration(facts: facts)
        cell.indentationLevel = nestedUnderLead(entry) ? 1 : 0

        let marked = isSelecting && selection.contains(entry)
        let column = showsAsColumn
        cell.surfaceTint = { state in
            if marked { return Theme.Color.accent.withAlphaComponent(0.18) }
            if column, state.isSelected { return Theme.Color.accent.withAlphaComponent(0.14) }
            return nil
        }

        var accessories: [UICellAccessory] = []
        if isSelecting {
            accessories.append(Self.markAccessory(marked: selection.contains(entry)))
        }
        if !isSelecting, !showsAsColumn { accessories.append(.disclosureIndicator()) }
        cell.accessories = accessories
        cell.accessibilityValue = marked ? String(localized: "Selected") : nil
        cell.answersPointer(cornerRadius: showsAsColumn ? 0 : Theme.Radius.control)
    }

    /// Whether a row is a peer chat drawn under its lead's fold.
    private func nestedUnderLead(_ entry: SessionEntry) -> Bool {
        guard let lead = entry.session.askedBy?.sessionID else { return false }
        return nestedPeers[lead]?.contains { $0.entry.session.id == entry.session.id } == true
    }

    /// The row under a lead that shows or hides the chats its peers worked in.
    func configure(_ cell: UICollectionViewListCell, fold: ChatListWalk.PeerFoldRow) {
        var content = UIListContentConfiguration.cell()
        content.text = PeerReading.peers(fold.count)
        content.textProperties.font = Theme.Ramp.font(.rowMeta)
        content.textProperties.color = Theme.Color.secondaryLabel
        content.image = UIImage(systemName: "person.2")
        content.imageProperties.tintColor = Theme.Color.secondaryLabel
        content.imageProperties.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
            font: Theme.Ramp.font(.rowMeta), scale: .small)
        content.directionalLayoutMargins.top = 6
        content.directionalLayoutMargins.bottom = 6
        cell.contentConfiguration = content
        cell.indentationLevel = 1
        let chevron = UIImageView(
            image: UIImage(
                systemName: fold.open ? "chevron.down" : "chevron.right",
                withConfiguration: UIImage.SymbolConfiguration(font: Theme.Ramp.font(.rowMeta), scale: .small)))
        chevron.tintColor = Theme.Color.tertiaryLabel
        cell.accessories = [.customView(configuration: .init(customView: chevron, placement: .trailing()))]
        var background = UIBackgroundConfiguration.listCell()
        background.backgroundColor = showsAsColumn ? .clear : Theme.Color.groupedSurface
        cell.backgroundConfiguration = background
        cell.accessibilityTraits = .button
        cell.accessibilityValue = fold.open ? String(localized: "Expanded") : String(localized: "Collapsed")
    }

    private static func markAccessory(marked: Bool) -> UICellAccessory {
        let mark = UIImageView(
            image: UIImage(
                systemName: marked ? "checkmark.square.fill" : "square",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)))
        mark.tintColor = marked ? Theme.Color.accent : Theme.Color.tertiaryLabel
        mark.contentMode = .scaleAspectFit
        mark.frame = CGRect(x: 0, y: 0, width: 22, height: 22)
        return .customView(
            configuration: .init(
                customView: mark, placement: .leading(displayed: .always),
                maintainsFixedSize: true))
    }
}
