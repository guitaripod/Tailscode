import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

extension SidebarViewController {
    /// One chat's delete is the bulk delete with a set of one, so the tombstone, the optimistic
    /// removal and the way a refusal is reported have exactly one implementation.
    func deleteOptimistically(_ entry: SessionEntry, backend: any CodingAgentBackend) {
        delete([DeleteTarget(entry: entry, backend: backend)])
    }

    /// Optimistic on confirm, concurrent behind it: the rows leave before the round trip, every
    /// server is asked at once rather than in turn, and what came back is reported in one sentence
    /// from `BulkChatCopy` — a partial failure that said nothing would read as a delete that
    /// silently skipped. Tombstones are keyed on the `(profile, session)` pair and lifted only
    /// once the refresh behind the request has reconciled.
    private func delete(_ targets: [DeleteTarget]) {
        guard !targets.isEmpty else { return }
        let keys = Set(targets.map { ChatSelection.key($0.entry) })
        pendingDeletes.formUnion(keys)
        entries.removeAll { keys.contains(ChatSelection.key($0)) }
        if let fresh = freshlyCreated, keys.contains(ChatSelection.key(fresh)) {
            freshlyCreated = nil
        }
        for target in targets { onDeleted?(target.entry) }
        if let openID = selectedID, targets.contains(where: { $0.entry.session.id == openID }) {
            selectedID = nil
            if let next = entries.first { open(next) }
        }
        listNeedsRebuild = true
        listingVersion += 1
        observationDirty = true
        render()
        Task { [weak self] in
            let outcome = await Self.fanOutDelete(targets)
            guard let self else { return }
            if outcome.deleted > 0 { await self.refresh() }
            self.pendingDeletes.subtract(keys)
            guard !outcome.isClean else { return }
            if let sentence = BulkChatCopy.outcome(outcome) { self.onNotice?(sentence) }
            self.listNeedsRebuild = true
            self.render()
            await self.refresh()
        }
    }

    private nonisolated static func fanOutDelete(_ targets: [DeleteTarget]) async
        -> BulkChatOutcome
    {
        await withTaskGroup(of: String?.self) { group in
            for target in targets {
                group.addTask {
                    do {
                        try await target.backend.deleteSession(target.entry.session.id)
                        return nil
                    } catch {
                        return "\(error)"
                    }
                }
            }
            var deleted = 0
            var reasons: [String] = []
            for await failure in group {
                if let failure { reasons.append(failure) } else { deleted += 1 }
            }
            return BulkChatOutcome(
                deleted: deleted, failed: reasons.count, reason: reasons.first)
        }
    }

    /// The marked chats in the order the list is drawing them, so a confirm dialog names them the
    /// way the eye just read them — taken from everything the list knows rather than from what the
    /// filter is showing, because a mark made before a keystroke in the filter field is still a
    /// mark the person made.
    var markedModels: [SessionRowModel] {
        known.filter { selection.contains($0.entry) }
    }

    func renderBulkBar() {
        let marked = markedModels
        bulkBar.isHidden = marked.isEmpty
        guard !marked.isEmpty else { return }
        bulkBar.render(count: marked.count, actions: Self.bulkActions(for: marked))
    }

    /// What the marked chats can be told to do as they stand, which is what their bar, the menu bar and
    /// their keys do.
    var markedVerbs: [BulkChatAction] {
        let marked = markedModels
        return marked.isEmpty ? [] : Self.bulkActions(for: marked)
    }

    /// The same, or with none marked what this one chat can be told to do.
    func offeredVerbs(or chat: SessionEntry?) -> [BulkChatAction] {
        let marked = markedVerbs
        guard marked.isEmpty else { return marked }
        guard let chat else { return BulkChatAction.offered(archived: false, saved: false, unread: false) }
        let verbs = BulkChatAction.offered(
            archived: ArchivedChatStore.contains(profileID: chat.profileID, sessionID: chat.session.id),
            saved: SavedChatStore.contains(chat),
            unread: SessionSeenStore.unreadEvaluator()(chat.session.id, chat.session.updatedAt))
        return Self.within(reach: [chat], verbs)
    }

    /// Nothing is deleted from a machine whose chats can only be read.
    private static func within(reach chats: [SessionEntry], _ verbs: [BulkChatAction]) -> [BulkChatAction] {
        guard chats.contains(where: { ServerDirectory.shared.watchesOnly($0.profileID) }) else { return verbs }
        return verbs.filter { $0 != .delete }
    }

    private static func bulkActions(for models: [SessionRowModel]) -> [BulkChatAction] {
        let verbs = BulkChatAction.offered(
            archived: models.allSatisfy {
                ArchivedChatStore.contains(profileID: $0.entry.profileID, sessionID: $0.entry.session.id)
            }, saved: models.allSatisfy(\.saved), unread: models.contains(where: \.unread))
        return within(reach: models.map(\.entry), verbs)
    }

    func applyBulk(_ action: BulkChatAction) {
        let marked = markedModels
        guard !marked.isEmpty else { return }
        switch action {
        case .delete:
            presentBulkDelete(marked)
        case .archive, .unarchive:
            let wanted = action == .archive
            for model in marked {
                let archived = ArchivedChatStore.contains(
                    profileID: model.entry.profileID, sessionID: model.entry.session.id)
                guard archived != wanted else { continue }
                ArchivedChatStore.toggle(
                    profileID: model.entry.profileID, sessionID: model.entry.session.id)
            }
            finishBulk()
        case .save:
            for model in marked where !model.saved { SavedChatStore.save(model.entry) }
            finishBulk()
        case .unsave:
            for model in marked {
                SavedChatStore.remove(
                    profileID: model.entry.profileID, sessionID: model.entry.session.id)
            }
            finishBulk()
        case .markRead:
            for model in marked { SessionSeenStore.markSeen(model.entry.session.id) }
            finishBulk()
        case .markUnread:
            for model in marked {
                SessionSeenStore.markUnread(
                    model.entry.session.id, updatedAt: model.entry.session.updatedAt)
            }
            finishBulk()
        case .resume, .status:
            guard let nudge = action.nudge else { return }
            finishBulk()
            onNudge?(nudge, marked.map(\.entry))
        }
    }

    /// A verb that acted on the whole set ends the set: the marks are a gesture in progress, and
    /// leaving them held invites the next verb to act on rows that already changed.
    private func finishBulk() {
        selection.clear()
        listNeedsRebuild = true
        render()
    }

    /// The selection spent on the window itself: the hub opens every marked chat at once as one
    /// even tiling, in the order the list was drawing the rows, and the gesture spends the marks
    /// like every other bulk verb.
    func applyMarkedSplit(_ arrangement: SplitArrangement) {
        let entries = markedModels.map(\.entry)
        guard !SplitEven.offers(count: entries.count).isEmpty else { return }
        finishBulk()
        onOpenSplit?(entries, arrangement)
    }

    func presentBulkDelete(_ models: [SessionRowModel]) {
        guard !models.isEmpty else { return }
        guard !models.contains(where: { ServerDirectory.shared.watchesOnly($0.entry.profileID) }) else {
            onToast?(MacLocalChats.reading.deleteThere)
            return
        }
        let count = models.count
        MacDialogs.confirm(
            on: view.window,
            title: BulkChatCopy.title(.delete, count: count),
            body: BulkChatCopy.message(count: count, titles: models.map(\.title)),
            confirmLabel: BulkChatCopy.confirm(.delete, count: count)
        ) { [weak self] in
            guard let self else { return }
            let targets = models.compactMap { model in
                self.backend(for: model.entry).map {
                    DeleteTarget(entry: model.entry, backend: $0)
                }
            }
            self.selection.clear()
            guard !targets.isEmpty else {
                self.onNotice?(Localized.text("That server is not configured."))
                self.listNeedsRebuild = true
                self.render()
                return
            }
            self.delete(targets)
        }
    }

    func backend(for entry: SessionEntry) -> (any CodingAgentBackend)? {
        guard
            let profile = ServerDirectory.shared.profiles.first(where: {
                $0.id == entry.profileID
            })
        else { return nil }
        return ServerDirectory.shared.backend(for: profile)
    }

    func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        onToast?(Localized.text("Copied"))
    }
}
