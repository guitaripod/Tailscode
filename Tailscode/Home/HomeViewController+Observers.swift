import MidgarCore
import TailscodeCore
import UIKit

extension HomeViewController {
    func bind() {
        registerAgents()
        viewModel.onChange = { [weak self] in
            guard let self else { return }
            AgentsHub.shared.listingChanged()
            self.updateComposeButton()
            self.updateComposer()
            self.applySnapshot(budgeted: true)
            self.refreshHandoffChoices()
            SessionActivity.shared.wakeHeldQueues(entries: self.viewModel.entries) {
                self.viewModel.backend(forProfileID: $0)
            }
            SessionActivity.shared.wakeLiveCards(entries: self.viewModel.entries) {
                self.viewModel.backend(forProfileID: $0)
            }
            SessionActivity.shared.followRunning(entries: self.viewModel.entries) {
                self.viewModel.backend(forProfileID: $0)
            }
        }
        viewModel.onError = { [weak self] message in
            self?.refreshControl.endRefreshing()
            MidgarLog.error("home load: \(message)", category: .session)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(activityDidChange),
            name: SessionActivity.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(machineDeskChanged), name: MachineDesk.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(masterDeskChanged), name: MasterDesk.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(savedDidChange),
            name: SavedChatStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(archiveDidChange),
            name: ArchivedChatStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(pinsDidChange),
            name: SessionPinStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(seenDidSync),
            name: SessionSeenStore.didSync, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(seenDidSync),
            name: SessionSeenStore.didMark, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(activityDidChange),
            name: ActivityInbox.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(archiveDidChange),
            name: ArchivedChatStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(boardDidChange),
            name: QuotaBoardStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(boardDidChange),
            name: MoneySetting.didChange, object: nil)
        for name in [ModelCatalogStore.didChange, ModelNaming.didChange, ProjectIconDesk.didChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.boardDidChange() }
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(looksDidChange), name: MarkLookStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(chatListSettingsDidChange), name: ChatListSettingsStore.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(sceneDidActivate(_:)),
            name: UIScene.didActivateNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(sceneWillResign(_:)),
            name: UIScene.willDeactivateNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(connectionsDidChange),
            name: ConnectionController.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(updatesDidChange),
            name: UpdateMonitor.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(proInvitationDidChange),
            name: ProInvitation.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(proInvitationDidChange),
            name: ProNotice.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(proInvitationDidChange),
            name: ProAccess.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateVideoMark),
            name: ForgeRunner.didChange, object: nil)
        for name: Notification.Name in [
            ImageStudio.didChange, ImageGenStore.didChange, ForgeStore.didChange,
            StudioNotices.lightDidChange,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(updateImageMark), name: name, object: nil)
        }
        for name: Notification.Name in [
            UIApplication.didEnterBackgroundNotification,
            UIApplication.willTerminateNotification,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(flushState), name: name, object: nil)
        }
    }

    @objc private func activityDidChange() {
        AgentsHub.shared.listingChanged()
        applySnapshot(budgeted: true)
    }

    /// Read marks moved, here or in a server's listing: the marks are one of the stores the board
    /// holds, so the next pass decodes them again.
    @objc private func seenDidSync() {
        forgetStoreReadings()
        applySnapshot()
    }

    /// The person chose other icons: every face on the board, and the box's model, wears them.
    @objc private func looksDidChange() {
        forgetStoreReadings()
        updateComposer()
        readyPickers()
        applySnapshot()
    }

    @objc private func archiveDidChange() {
        forgetStoreReadings()
        applySnapshot()
    }

    @objc private func pinsDidChange() {
        forgetStoreReadings()
        applySnapshot()
    }

    @objc private func boardDidChange() {
        forgetStoreReadings()
        applySnapshot()
    }

    /// The chats took another look: their cards are drawn again in it, and the dividers between them
    /// start where its words do.
    @objc private func chatListSettingsDidChange() {
        boardDidChange()
        collectionView.collectionViewLayout.invalidateLayout()
    }

    /// Settings edited the servers. Rebuilding the backends here — rather than
    /// recreating the whole screen — keeps scroll position, the composer draft,
    /// and any in-flight chat intact through something as small as a rename.
    @objc private func connectionsDidChange() {
        viewModel.refreshSources()
        forgetStoreReadings()
        resolvedComposeTarget = nil
        updateLeftBarItems()
        updateComposeButton()
        updateComposer()
        applySnapshot()
        Task { await load(.user) }
    }

    /// This board's own window going active or inactive, not the app's. The app supports more
    /// than one window on iPad, so `UIApplication.didBecomeActive`/`willResignActive` fire once
    /// for the whole process and say nothing about *this* scene — a second Tailscode window
    /// taking focus never quiets this one's clock, and a window that regains focus without the
    /// app itself ever having left the foreground never restarts it. `SceneDelegate` already
    /// answers the equivalent per-scene callbacks for everything else; this filters the
    /// notification form of the same signal down to the scene this view actually lives in.
    private func ownsScene(_ note: Notification) -> Bool {
        guard let scene = note.object as? UIScene else { return true }
        return scene === viewIfLoaded?.window?.windowScene
    }

    @objc private func sceneDidActivate(_ note: Notification) {
        guard ownsScene(note) else { return }
        forgetStoreReadings()
        Task { await load(.user) }
        startLiveRefresh()
        presentProWeekEndIfDue()
        if isHomeAtRest { studioGlint.showWhenDue() }
    }

    @objc private func sceneWillResign(_ note: Notification) {
        guard ownsScene(note) else { return }
        studioGlint.leave()
        stopLiveRefresh()
        flushState()
    }

    /// Whether this screen's own window is the one actually in front, read at the scene's own
    /// granularity rather than the app's — the check `startClockTick`/`startLiveRefresh` gate on.
    var isSceneForeground: Bool {
        viewIfLoaded?.window?.windowScene?.activationState == .foregroundActive
    }

    /// Everything this screen writes on a trailing edge, taken now — the debounce window is not
    /// something a process about to be suspended can wait out.
    @objc private func flushState() {
        DraftStore.flush()
        SessionListCache.flushPendingSave()
    }

    @objc func openSettings() {
        view.endEditing(true)
        onOpenSettings?()
    }
    @objc func refresh() { Task { await load(.user) } }

    @objc private func savedDidChange() {
        forgetStoreReadings()
        savedChats = SavedChatStore.all()
        applySnapshot()
    }
}

extension HomeViewController {
    /// The store's prices by product, fetched once a card is due that names one.
    private static var fetchedPrices: [String: String] = [:]

    /// The price a notice names, once the store has answered; asked for on first use, and the card redrawn when it comes.
    func price(named notice: ProNotice) -> String? {
        let id = notice.pricedProductID
        if let price = Self.fetchedPrices[id] { return price }
        Task { @MainActor [weak self] in
            guard let price = await ProAccess.shared.displayPrice(of: id) else { return }
            Self.fetchedPrices[id] = price
            self?.applySnapshot()
        }
        return nil
    }

    /// The card follows the demo itself, so it goes the moment a real server is saved or the demo
    /// is left, and the screenshot pipeline's switch for the badge hides it the same way.
    var showsDemoNudge: Bool {
        DemoNudge.isShown(demoActive: ConnectionController.shared.isDemoMode) && !Self.demoBadgeHidden
    }

    func dismissDemoNudge() {
        Theme.Haptics.selection()
        DemoNudge.dismiss()
        applySnapshot()
    }

    @objc private func proInvitationDidChange() {
        if ProAccess.shared.isPro { ProInvitation.settle() }
        applySnapshot()
        presentProWeekEndIfDue()
    }

    /// The card's own button: a copy that can still start its Pro week starts it here, on the person's press, and the
    /// invitation is answered; any other copy opens the Pro sheet.
    /// - Parameter placement: where the Pro sheet counts itself opened from, when the week cannot be started.
    func acceptProInvitation(placement: MidgarSignal.Placement = .entry) {
        let servers = ConnectionController.shared.savedProfiles.filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }.count
        if ProAccess.shared.startProWeek(servers: servers) {
            Theme.Haptics.success()
            ProInvitation.settle()
            return
        }
        Theme.Haptics.tap()
        ProUpgradeViewController.present(from: self, placement: placement)
    }

    func declineProInvitation() {
        Theme.Haptics.selection()
        ProInvitation.dismiss()
    }

    /// A notice's own button, after which it has said what it had to: the Pro sheet for the early price, the store's
    /// page for the subscription when a charge is coming.
    func acceptProNotice(_ notice: ProNotice) {
        Theme.Haptics.tap()
        ProNotice.dismiss(notice)
        switch notice {
        case .earlyOffer: ProUpgradeViewController.present(from: self, placement: .moment)
        case .renewal, .owned: ProSubscriptionDoor.open(from: view.window?.windowScene)
        }
    }

    func setAsideProNotice(_ notice: ProNotice) {
        Theme.Haptics.selection()
        ProNotice.dismiss(notice)
    }
}
