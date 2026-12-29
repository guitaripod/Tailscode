import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

extension SidebarViewController {
    /// What a person decided about a chat reaches this list from more than its own presses — a
    /// server's listing adopting a pin made on the phone, a chat read on another desk, a notice
    /// answered from a banner — and none of those is a listing this table would otherwise redraw
    /// for. A write that changed nothing is not posted and a redraw that changes nothing touches no
    /// row, so listening to every store the rows are drawn from costs nothing at rest.
    func observeDecisions() {
        let names = [
            SessionPinStore.didChange, SessionSeenStore.didSync, SessionSeenStore.didMark,
            SavedChatStore.didChange, ArchivedChatStore.didChange, ActivityInbox.didChange,
            ModelCatalogStore.didChange, ModelNaming.didChange, ChatListSettingsStore.didChange,
            ProjectIconDesk.didChange,
        ]
        for name in names {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] _ in
                MainThread.call {
                    guard let self else { return }
                    self.storeReadings = nil
                    if name == SessionSeenStore.didSync { self.readMarksMoved = true }
                    if name == SavedChatStore.didChange { self.observationDirty = true }
                    self.scheduleDecisionRender()
                }
            }
        }
    }

    /// One redraw per runloop turn for every store that spoke, and none at all for a store that
    /// spoke while a draw that already carries its news was running: opening a chat marks it seen
    /// and then draws, and the mark's own notification drew the whole list a second time.
    private func scheduleDecisionRender() {
        guard !decisionRenderArmed else { return }
        decisionRenderArmed = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.decisionRenderArmed = false
            guard CACurrentMediaTime() - self.lastRenderAt >= 0.04 else { return }
            self.render()
        }
    }

    @objc func orbSettingChanged() {
        orb.setEnabled(PresenceOrbSetting.isEnabled)
        refreshOrb()
    }

    /// One cheap re-read of the last aggregate, for the fact that changes without a listing —
    /// the ultracode aura lighting or dying under a draft. The full render feeds `known`; this
    /// keeps the rainbow honest between renders.
    func refreshOrb() {
        orb.update(
            signal: PresenceSignal.aggregate(
                known.map { $0.state.activity }, ultracode: ultracodeSource?() ?? false))
    }

    /// A touch on the orb goes to the conversation that most needs the person: a turn stopped to
    /// ask first, then whatever is running.
    func openOrbTarget() {
        guard
            let target = known.first(where: { $0.state == .awaitingApproval })
                ?? known.first(where: { $0.state == .live })
        else { return }
        open(target.entry)
    }

    @objc func rowClicked() {
        let index = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
        press(row: index, modifiers: NSApp.currentEvent?.modifierFlags ?? [])
    }

    /// The row read before anything is drawn again: a press that ends the marks redraws the list,
    /// and a list that re-sorted under the pointer would otherwise open whatever moved into the
    /// pressed row's place.
    func press(row index: Int, modifiers: NSEvent.ModifierFlags) {
        guard index >= 0, index < rows.count else { return }
        let pressed = rows[index]
        if markClick(onRow: index, modifiers: modifiers) { return }
        switch pressed {
        case .session(let model, _, _):
            open(model.entry)
        case .tab(let model, _):
            onOpenSplitTab?(model.tab)
        case .more:
            sidebarLimit += 200
            listNeedsRebuild = true
            render()
        case .archived:
            setArchiveShown(true)
        case .peerFold(let lead, _, _):
            peerFolds.toggle(lead, peers: nestedPeers[lead] ?? [])
            render()
        case .backLink:
            setArchiveShown(false)
        case .scopeLink:
            setProjectScope(nil)
        case .scopeNew:
            guard let scope = projectScope else { break }
            onNewChatInScope?(scope)
        case .addMachine:
            onAddMachine?()
        case .localChats:
            onShowLocalChats?()
        case .missed(let item):
            openMissed(sessionID: item.sessionID)
        case .searchResult(let result):
            openSearchResult(profileID: result.profileID, sessionID: result.sessionID)
        case .shipped(let result, _):
            openSearchResult(profileID: result.profileID, sessionID: result.sessionID)
        case .searchHeader:
            leaveTranscriptSearch()
        case .banner, .awaited, .header, .empty, .missedHeader, .shippedHeader, .shippedOffer, .shippedInvite, .shippedNote:
            break
        }
    }

    /// A missed notice is a place to go back to. The chat may have been deleted or its server
    /// removed since, in which case the notice is stale and goes rather than sitting there
    /// failing to open.
    private func openMissed(sessionID: String) {
        guard let entry = entries.first(where: { $0.session.id == sessionID }) else {
            ActivityInbox.clear(sessionID: sessionID)
            listNeedsRebuild = true
            render()
            return
        }
        open(entry)
        listNeedsRebuild = true
        render()
    }

    func clearMissed() {
        ActivityInbox.clear(listedMissed)
        listNeedsRebuild = true
        render()
    }
}
