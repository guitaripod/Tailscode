import TailscodeCore
import UIKit

extension SessionListViewController: UICollectionViewDelegate {
    func collectionView(
        _ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell,
        forItemAt indexPath: IndexPath
    ) {
        redrawIfStale(cell, at: indexPath)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { renderOwedAfterScroll() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        renderOwedAfterScroll()
    }

    /// The draw that landed under the finger, now that the list is still.
    private func renderOwedAfterScroll() {
        guard owesRenderAfterScroll else { return }
        owesRenderAfterScroll = false
        requestRender()
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if !showsAsColumn || isSelecting { collectionView.deselectItem(at: indexPath, animated: true) }
        if let key = dataSource.itemIdentifier(for: indexPath), let fold = drawnPeerFolds[key] {
            collectionView.deselectItem(at: indexPath, animated: true)
            togglePeerFold(fold)
            return
        }
        guard let entry = entry(at: indexPath) else { return }
        keyCursor = visibleEntries.firstIndex(of: entry)
        guard !isSelecting else {
            toggleMark(entry)
            return
        }
        openChat(for: entry)
        releaseFilterAfterOpening()
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !isSelecting, let indexPath = indexPaths.first,
            let entry = entry(at: indexPath)
        else { return nil }
        PadPresser.putKeyboardAway(in: view.window)
        return UIContextMenuConfiguration.offering(identifier: nil, previewProvider: nil) {
            [weak self] _ in
            guard let self else { return UIMenu() }
            var actions: [UIMenuElement] = self.viewModel.nudgeActions(for: entry) {
                [weak self] outcome in self?.reportNudge(outcome)
            }
            actions.insert(
                contentsOf: self.viewModel.pendingActions(
                    for: entry, in: self.rowModels[ChatSelection.key(entry)]?.state), at: 0)
            if let pull = UIAction.openPullRequest(of: entry.session, from: self) { actions.insert(pull, at: 0) }
            if let row = self.rowModels[ChatSelection.key(entry)], row.state.hasOpenTurn,
                self.viewModel.supportsStopTurn(entry)
            {
                actions.append(
                    UIAction(
                        title: String(localized: "Stop"),
                        subtitle: String(localized: "End the turn that is running"),
                        image: UIImage(systemName: "stop.fill")
                    ) { [weak self] _ in
                        self?.stopOpenTurn(entry)
                    })
            }
            if let stop = self.viewModel.backgroundStopAction(
                for: entry, in: self.rowModels[ChatSelection.key(entry)]?.state,
                stop: { [weak self] in self?.stopBackgroundWork($0) })
            {
                actions.append(stop)
            }
            if SceneRouting.supportsMultipleWindows,
                let url = SceneRouting.sessionURL(entry.session.id)
            {
                actions.append(
                    UIAction(
                        title: String(localized: "Open in New Window"),
                        image: UIImage(systemName: "rectangle.badge.plus")
                    ) { _ in
                        Theme.Haptics.tap()
                        SceneRouting.openInNewWindow(url)
                    })
            }
            if let directory = entry.session.projectFolder,
                let profile = self.viewModel.servers.first(where: { $0.id == entry.profileID })
            {
                actions.append(
                    UIAction(
                        title: String(localized: "New chat in same project"),
                        image: UIImage(systemName: "plus.bubble")
                    ) { [weak self] _ in
                        Task {
                            guard let self,
                                let new = await self.viewModel.newSession(
                                    on: profile, directory: directory)
                            else { return }
                            Theme.Haptics.success()
                            self.openChat(for: new)
                        }
                    })
            }
            actions.append(self.showInCalendarAction(for: entry))
            if let peers = self.peersAction(for: entry) { actions.append(peers) }
            if self.scope == nil {
                let rowScope = ProjectScope(of: entry)
                actions.append(
                    UIAction(
                        title: String(localized: "Only this project"),
                        subtitle: rowScope.banner(serverName: entry.profileName),
                        image: UIImage(systemName: "folder")
                    ) { [weak self] _ in
                        self?.openProjectBoard(rowScope)
                    })
            }
            let isSaved = SavedChatStore.contains(entry)
            actions.append(
                UIAction(
                    title: isSaved
                        ? String(localized: "Remove from Saved") : String(localized: "Save chat"),
                    image: UIImage(systemName: isSaved ? "bookmark.slash" : "bookmark")
                ) { _ in
                    Theme.Haptics.tap()
                    SavedChatStore.toggle(entry)
                })
            let isArchived = ArchivedChatStore.contains(
                profileID: entry.profileID, sessionID: entry.session.id)
            actions.append(
                UIAction(
                    title: isArchived
                        ? String(localized: "Unarchive") : String(localized: "Archive"),
                    subtitle: isArchived
                        ? String(localized: "Back into the chat list")
                        : String(localized: "Out of the list, kept on the server"),
                    image: UIImage(systemName: isArchived ? "tray.and.arrow.up" : "archivebox")
                ) { [weak self] _ in
                    self?.toggleArchived(entry)
                })
            let isPinned = SessionPinStore.contains(
                profileID: entry.profileID, sessionID: entry.session.id)
            actions.append(
                UIAction(
                    title: isPinned ? String(localized: "Unpin") : String(localized: "Pin"),
                    subtitle: isPinned
                        ? String(localized: "Back into the recency order")
                        : String(localized: "Always at the top of the chat list"),
                    image: UIImage(systemName: isPinned ? "pin.slash" : "pin")
                ) { [weak self] _ in
                    self?.togglePinned(entry)
                })
            actions.append(NoticeMute.action(sessionID: entry.session.id, title: entry.session.title))
            let isUnread = SessionSeenStore.unreadEvaluator()(
                entry.session.id, entry.session.updatedAt)
            actions.append(
                UIAction(
                    title: isUnread
                        ? String(localized: "Mark as read") : String(localized: "Mark as unread"),
                    image: UIImage(systemName: isUnread ? "envelope.open" : "envelope.badge")
                ) { [weak self] _ in
                    self?.toggleUnread(entry)
                })
            if self.viewModel.supportsRenaming(entry) {
                actions.append(
                    UIAction(
                        title: String(localized: "Rename"), image: UIImage(systemName: "pencil")
                    ) {
                        [weak self] _ in
                        self?.promptRename(entry)
                    })
            }
            if self.viewModel.supportsForking(entry) {
                actions.append(
                    UIAction(
                        title: String(localized: "Fork"),
                        subtitle: String(
                            localized: "A new session with this history, for a different direction"),
                        image: UIImage(systemName: "arrow.triangle.branch")
                    ) { [weak self] _ in
                        self?.forkAndOpen(entry)
                    })
            }
            actions.append(
                UIAction(
                    title: String(localized: "Copy title"),
                    image: UIImage(systemName: "doc.on.doc")
                ) { _ in
                    UIPasteboard.general.string = entry.session.title
                    Theme.Haptics.success()
                })
            actions.append(SessionCopy.sessionID(entry.session.id))
            if self.viewModel.supportsMultipleSessions(entry) {
                actions.append(
                    UIAction(
                        title: String(localized: "Delete"), image: UIImage(systemName: "trash"),
                        attributes: .destructive
                    ) { [weak self] _ in
                        self?.confirmDelete(entry) { _ in }
                    })
            }
            return UIMenu(children: actions)
        }
    }
}

extension SessionListViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        searchQuery = searchController.searchBar.text?.trimmingCharacters(in: .whitespaces) ?? ""
        applySnapshot()
        if searchController.isActive {
            followShipped(searchController.searchBar.text ?? "")
        } else {
            leaveShipped()
        }
    }
}

/// The search bar narrows the rows it already holds while it is typed in, and searches what was
/// actually said when it is submitted. The two are different questions and the second one takes a
/// network, so it gets a screen of its own rather than replacing the list under the keyboard.
extension SessionListViewController: UISearchBarDelegate {
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let query = searchBar.text?.trimmingCharacters(in: .whitespaces) ?? ""
        guard TranscriptSearch.isSearchable(query) else { return }
        Theme.Haptics.tap()
        searchBar.resignFirstResponder()
        let entries = viewModel.entries
        let sources = viewModel.servers.compactMap { profile in
            viewModel.backend(forProfileID: profile.id).map {
                TranscriptSearch.Source(
                    profileID: profile.id,
                    name: ServerLabel.display(name: profile.name, backend: profile.backend),
                    backend: $0,
                    entries: entries.filter { $0.profileID == profile.id })
            }
        }
        navigationController?.pushViewController(
            TranscriptSearchViewController(query: query, sources: sources) { [weak self] profileID, sessionID in
                self?.openSearchResult(profileID: profileID, sessionID: sessionID)
            }, animated: true)
    }
}

/// A row lifted out of the list and dropped beside the window opens that conversation in a window
/// of its own — the iPad's gesture for "both of these at once", on the same route the context
/// menu's Open in New Window takes.
extension SessionListViewController: UICollectionViewDragDelegate {
    func collectionView(
        _ collectionView: UICollectionView, itemsForBeginning session: UIDragSession,
        at indexPath: IndexPath
    ) -> [UIDragItem] {
        guard !isSelecting, SceneRouting.supportsMultipleWindows,
            let entry = entry(at: indexPath),
            let url = SceneRouting.sessionURL(entry.session.id)
        else { return [] }
        let provider = NSItemProvider()
        provider.registerObject(SceneRouting.activity(for: url, title: entry.session.title), visibility: .all)
        let item = UIDragItem(itemProvider: provider)
        item.localObject = entry
        return [item]
    }
}

extension SessionListViewController {
    /// Opens or closes the chats a lead's peers worked in, which stay however the person set them.
    func togglePeerFold(_ fold: ChatListWalk.PeerFoldRow) {
        Theme.Haptics.tap()
        peerFolds.toggle(fold.lead, peers: nestedPeers[fold.lead] ?? [])
        applySnapshot()
    }

    /// Brings back the peers of a lead that are over, which take no room in the list, or puts them away.
    private func peersAction(for entry: SessionEntry) -> UIAction? {
        let lead = entry.session.id
        guard let offer = peerFolds.offer(lead, peers: nestedPeers[lead] ?? []) else { return nil }
        return UIAction(title: offer, image: UIImage(systemName: "person.2")) { [weak self] _ in
            Theme.Haptics.tap()
            self?.peerFolds.toggleAll(lead)
            self?.applySnapshot()
        }
    }
}
