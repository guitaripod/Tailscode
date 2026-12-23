import TailscodeCore
import CodingAgentKit
import UIKit

extension ChatViewController {
    func updateOverflowBadge(hasPermission: Bool) {
        guard let barItem = overflowItem else { return }
        let shown = (item: ObjectIdentifier(barItem), hasPermission: hasPermission)
        guard shownOverflowBadge?.item != shown.item
            || shownOverflowBadge?.hasPermission != shown.hasPermission
        else { return }
        shownOverflowBadge = shown
        barItem.image = UIImage(systemName: "ellipsis.circle")
        barItem.tintColor = hasPermission ? Theme.Color.warning : nil
    }

    /// Has the overflow offer what this chat's server takes now. The button stays the one it was for as
    /// long as that is the same, since a new one has the whole bar laid out again, and a level picked
    /// is no reason to.
    func refreshOverflow() {
        let offers = overflowOffers
        guard overflowItem == nil || offers != shownOverflowOffers else { return }
        shownOverflowOffers = offers
        overflowItem = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis.circle"),
            menu: UIMenu(children: overflowMenuChildren(sideBarHoldsFind: false)))
    }

    /// Whether each thing only some servers take is offered. The rest of the menu is always there or is
    /// made as it opens.
    private var overflowOffers: [Bool] {
        [
            offersTerminal, viewModel.canRename, viewModel.supportsCompaction, viewModel.supportsDelegate, viewModel.canFork,
            viewModel.canClear,
        ]
    }

    /// The first thing any menu in this conversation does: put the keyboard away. A menu opened
    /// over the keys is drawn behind them, with the bar shortened under it, and its lower rows are
    /// unreachable until the reader dismisses a keyboard the menu never needed.
    func endTypingForMenu() {
        view.endEditing(true)
        view.window?.endEditing(true)
    }

    private func typingDismissedFirst() -> UIMenuElement {
        UIDeferredMenuElement.offered { [weak self] completion in
            self?.endTypingForMenu()
            completion([])
        }
    }

    /// Chapters and the last prompts, built when the menu opens so it lists the conversation as
    /// it stands then.
    func jumpMenuElement() -> UIMenuElement {
        UIDeferredMenuElement.offered { [weak self] completion in
            guard let self else { return completion([]) }
            let prompts = self.orderedIDs.compactMap { id -> UIAction? in
                guard let row = self.rowsByID[id], row.role == .user,
                    case .text(let text) = row.content
                else { return nil }
                return UIAction(title: String(text.prefix(50))) { [weak self] _ in
                    self?.scrollTo(id: id)
                }
            }
            guard !prompts.isEmpty else { return completion([]) }
            var items: [UIMenuElement] = []
            if let fact = ChapterReading.fact(
                chapters: self.chapterSource.count, compactions: self.compactionCount)
            {
                items.append(
                    UIAction(
                        title: String(localized: "Chapters"),
                        subtitle: fact,
                        image: UIImage(systemName: "book.pages")
                    ) { [weak self] _ in self?.presentChapters(at: nil) })
            }
            completion(items + [
                UIMenu(
                    title: String(localized: "Jump to message"),
                    image: UIImage(systemName: "list.bullet"),
                    children: Array(prompts.suffix(20)))
            ])
        }
    }

    /// Everything the overflow offers. Find leaves it while the side bar carries it, and comes back
    /// in the system's own overflow if that bar runs out of room.
    func overflowMenuChildren(sideBarHoldsFind: Bool) -> [UIMenuElement] {
        var children: [UIMenuElement] = [typingDismissedFirst(), nudgeMenuElement()]
        if !sideBarHoldsFind { children.append(findAction()) }
        if offersTerminal { children.append(terminalAction()) }
        children += [
            commandsMenuElement(), jumpMenuElement(), masterMenuElement(), subagentsMenuElement(),
            regenerateMenuElement(), usageMenuElement(), saveMenuElement(), marksMenuElement(), shareAction(),
            SessionCopy.sessionID(viewModel.session.id),
        ]
        if viewModel.canRename { children.append(renameAction()) }
        if viewModel.supportsCompaction { children.append(compactAction()) }
        if viewModel.supportsDelegate { children.append(handOffAction()) }
        if viewModel.canFork { children.append(forkAction()) }
        if viewModel.canClear { children.append(clearAction()) }
        return children
    }

    /// What the last turn took, asked of the server as the menu opens.
    func usageMenuElement() -> UIMenuElement {
        UIDeferredMenuElement.offered { [weak self] completion in
            Task { @MainActor in
                guard let self, self.viewModel.supportsUsage, let usage = await self.viewModel.usage() else { return completion([]) }
                var parts: [String] = []
                if let tokens = usage.tokens {
                    parts.append(
                        String(localized: "\(tokens.formatted(.number.notation(.compactName))) tokens"))
                }
                if let cost = usage.costUSD {
                    parts.append(Money.approximate(cost))
                }
                guard !parts.isEmpty else { return completion([]) }
                let item = UIAction(
                    title: String(localized: "Last turn · \(parts.joined(separator: " · "))"),
                    image: UIImage(systemName: "gauge.with.dots.needle.bottom.50percent"),
                    attributes: .disabled
                ) { _ in }
                completion([item])
            }
        }
    }

    /// The last message sent again, while there is one and nothing runs.
    func regenerateMenuElement() -> UIMenuElement {
        UIDeferredMenuElement.offered { [weak self] completion in
            guard let self, self.viewModel.canRegenerate else { return completion([]) }
            completion([self.regenerateAction()])
        }
    }

    func regenerateAction() -> UIAction {
        UIAction(
            title: String(localized: "Regenerate"), image: UIImage(systemName: "arrow.clockwise")
        ) { [weak self] _ in
            Theme.Haptics.tap()
            self?.viewModel.regenerate()
        }
    }

    /// The agents this conversation has out, once it has had any.
    func subagentsMenuElement() -> UIMenuElement {
        UIDeferredMenuElement.offered { [weak self] completion in
            guard let self, self.viewModel.supportsSubagents else {
                return completion([])
            }
            let agents = self.viewModel.trackedSubagents
            guard !agents.isEmpty else { return completion([]) }
            let live = self.viewModel.subagentPresence.liveCount
            let title =
                live > 0
                ? String(localized: "Agents (\(agents.count) · \(live) live)")
                : String(localized: "Agents (\(agents.count))")
            completion([
                UIAction(
                    title: title,
                    image: UIImage(systemName: "point.3.connected.trianglepath.dotted")
                ) { [weak self] _ in self?.presentSubagents(agents) }
            ])
        }
    }

    /// Keeps the chat, or lets it go.
    func saveMenuElement() -> UIMenuElement {
        UIDeferredMenuElement.offered { [weak self] completion in
            guard let self else { return completion([]) }
            let isSaved = SavedChatStore.contains(
                profileID: self.viewModel.contextID, sessionID: self.viewModel.session.id)
            completion([
                UIAction(
                    title: isSaved
                        ? String(localized: "Remove from Saved") : String(localized: "Save chat"),
                    image: UIImage(systemName: isSaved ? "bookmark.fill" : "bookmark")
                ) { [weak self] _ in self?.toggleSaved() }
            ])
        }
    }

    /// How this device files the chat: pinned, muted, unread, archived.
    func marksMenuElement() -> UIMenuElement {
        UIDeferredMenuElement.offered { [weak self] completion in
            guard let self else { return completion([]) }
            let profileID = self.viewModel.contextID
            let sessionID = self.viewModel.session.id
            let pinned = SessionPinStore.contains(profileID: profileID, sessionID: sessionID)
            let archived = ArchivedChatStore.contains(profileID: profileID, sessionID: sessionID)
            completion([
                UIAction(
                    title: pinned ? String(localized: "Unpin") : String(localized: "Pin"),
                    image: UIImage(systemName: pinned ? "pin.slash" : "pin")
                ) { _ in
                    Theme.Haptics.tap()
                    SessionPinStore.toggle(profileID: profileID, sessionID: sessionID)
                },
                NoticeMute.action(sessionID: sessionID, title: self.viewModel.session.title),
                UIAction(
                    title: String(localized: "Mark as unread"),
                    image: UIImage(systemName: "envelope.badge")
                ) { [weak self] _ in self?.markUnreadFromHere() },
                UIAction(
                    title: archived
                        ? String(localized: "Unarchive") : String(localized: "Archive"),
                    image: UIImage(systemName: archived ? "tray.and.arrow.up" : "archivebox")
                ) { [weak self] _ in self?.toggleArchivedFromHere() },
            ])
        }
    }

    /// The commands the box answers to, once the server has said which.
    func commandsMenuElement() -> UIMenuElement {
        UIDeferredMenuElement.offered { [weak self] completion in
            guard let self, !self.viewModel.composerCommands.isEmpty else { return completion([]) }
            completion([
                UIAction(
                    title: String(localized: "Commands (\(self.viewModel.composerCommands.count))"),
                    image: UIImage(systemName: "square.grid.2x2")
                ) { [weak self] _ in self?.presentCommandCatalog() }
            ])
        }
    }

    /// Search inside this conversation.
    func findAction() -> UIAction {
        UIAction(
            title: String(localized: "Find in conversation"),
            image: UIImage(systemName: "magnifyingglass")
        ) { [weak self] _ in self?.openFind() }
    }

    /// The server's terminal in this chat's folder.
    func terminalAction() -> UIAction {
        UIAction(
            title: String(localized: "Terminal"),
            image: UIImage(systemName: "terminal")
        ) { [weak self] _ in self?.presentTerminal() }
    }

    /// The whole conversation as a Markdown file.
    func shareAction() -> UIAction {
        UIAction(
            title: String(localized: "Share transcript"),
            image: UIImage(systemName: "square.and.arrow.up")
        ) { [weak self] _ in self?.shareTranscript() }
    }

    /// Gives the chat a name of its own.
    func renameAction() -> UIAction {
        UIAction(
            title: String(localized: "Rename"),
            image: UIImage(systemName: "pencil")
        ) { [weak self] _ in self?.promptRename() }
    }

    /// Compaction, through its preflight.
    func compactAction() -> UIAction {
        UIAction(
            title: String(localized: "Compact conversation"),
            image: UIImage(systemName: "arrow.down.right.and.arrow.up.left")
        ) { [weak self] _ in self?.presentCompactPreflight() }
    }

    /// Hands a task from here to a cheaper model.
    func handOffAction() -> UIAction {
        UIAction(
            title: DelegateHandoff.menuTitle,
            image: UIImage(systemName: DelegateEntryPoint.symbol)
        ) { [weak self] _ in self?.handOff(goal: "") }
    }

    /// The same history, taken another way.
    func forkAction() -> UIAction {
        UIAction(
            title: String(localized: "Fork conversation"),
            image: UIImage(systemName: "arrow.triangle.branch")
        ) { [weak self] _ in self?.forkConversation() }
    }

    /// Empties the conversation, once asked again.
    func clearAction() -> UIAction {
        UIAction(
            title: String(localized: "Clear conversation"),
            image: UIImage(systemName: "eraser"),
            attributes: .destructive
        ) { [weak self] _ in self?.confirmClear() }
    }

    /// A chat set aside as unread from inside it stays unread: leaving it, or the next line
    /// arriving in it, must not read it again. Left alone, the screen the reader is looking at
    /// would undo the press the moment it drew the next frame.
    private func markUnreadFromHere() {
        setAsideUnread = true
        SessionSeenStore.markUnread(
            viewModel.session.id, updatedAt: viewModel.sessionSnapshot.updatedAt)
        Theme.Haptics.tap()
        presentToast(String(localized: "Marked as unread"))
    }

    func toggleArchivedFromHere() {
        let archived = ArchivedChatStore.toggle(
            profileID: viewModel.contextID, sessionID: viewModel.session.id)
        Theme.Haptics.tap()
        presentToast(
            archived
                ? String(localized: "Archived — hidden from the list, kept on the server")
                : String(localized: "Back in the chat list"))
    }

    /// Saving from inside a conversation is the moment it usually matters, and
    /// the only entry point where the chat's own title is what gets kept.
    func toggleSaved() {
        let entry = SessionEntry(
            profileID: viewModel.contextID,
            profileName: viewModel.serverName.isEmpty
                ? ServerLabel.server(viewModel.backend.agentType) : viewModel.serverName,
            host: viewModel.serverName,
            backendType: viewModel.backend.agentType,
            session: viewModel.sessionSnapshot)
        if SavedChatStore.toggle(entry) {
            Theme.Haptics.success()
            presentToast(String(localized: "Saved — find it under Saved in Chats."))
        } else {
            Theme.Haptics.tap()
            presentToast(String(localized: "Removed from Saved."))
        }
    }
}
