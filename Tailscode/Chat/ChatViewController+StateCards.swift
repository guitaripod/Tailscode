import TailscodeCore
import CodingAgentKit
import UIKit

extension ChatViewController {
    @objc func bannerTapped() {
        Theme.Haptics.tap()
        if let outage = bannerOutage {
            presentProviderStatus(outage)
            return
        }
        if viewModel.isSignedOut {
            presentSignIn()
            return
        }
        let offline = viewModel.state.connection == .offline
        viewModel.acknowledgeFailure()
        banner.hide()
        viewModel.refresh()
        guard offline, let reach = offlineReach else { return }
        ReachHelpViewController.present(from: self, reading: reach) { [weak self] in
            self?.viewModel.refresh()
        }
    }

    /// What the offline banner says before anything has been asked again: this chat's machine is
    /// the one known to be silent. The ladder asks every machine when it opens and words itself
    /// from their answers.
    var offlineReach: ReachReading? {
        guard !viewModel.serverName.isEmpty else { return nil }
        return ReachReading.here(silent: [viewModel.serverName], answering: 0)
    }
}

extension ChatViewController {
    /// Told to a screen reader once per event, and only while this conversation is the one in
    /// front of the person: a turn ending in a chat nobody is looking at is a notification's job.
    func announce(_ words: String) {
        guard viewIfLoaded?.window != nil, UIApplication.shared.applicationState == .active
        else { return }
        UIAccessibility.post(notification: .announcement, argument: words)
    }

    func announceTurnEnd() {
        announce(Localized.text("Your agent finished."))
    }

    /// Distinguishes "history is still on its way" from "genuinely empty":
    /// until the transcript has actually loaded (or failed to), an empty
    /// conversation shows a spinner, not the suggestion chips — a session
    /// started on another machine must never flash the empty state while its
    /// history is in flight.
    func updatePlaceholders(hasRows: Bool, for state: ConversationState) {
        let settled =
            state.hasLoadedTranscript || state.lastFailure != nil
            || state.connection == .offline
        loadingState.isHidden = !(hasRevealed && !hasRows && !settled)
        setEmptyStateVisible(hasRevealed && !hasRows && settled)
    }

    /// The suggestion chips fade rather than hard-cut, so a first send reads
    /// as the empty state yielding to the conversation.
    private func setEmptyStateVisible(_ visible: Bool) {
        if visible {
            if emptyState.isHidden {
                emptyState.alpha = 0
                emptyState.isHidden = false
            }
            UIView.animate(withDuration: 0.2) { self.emptyState.alpha = 1 }
        } else {
            guard isEmptyStateShown else { return }
            if deferEmptyStateHide { return }
            UIView.animate(
                withDuration: 0.18,
                animations: { self.emptyState.alpha = 0 },
                completion: { _ in self.emptyState.isHidden = true })
        }
    }

    /// Lifts the suggestion chips out in the same beat the first message springs
    /// up from the composer, so the empty state yielding to the conversation
    /// reads as one motion instead of a fade racing the entrance and a scroll snap.
    func animateEmptyStateHandoff() {
        guard isEmptyStateShown else { return }
        guard !UIAccessibility.isReduceMotionEnabled else {
            emptyState.isHidden = true
            emptyState.alpha = 1
            emptyState.transform = .identity
            return
        }
        UIView.animate(
            withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.85,
            initialSpringVelocity: 0.4, options: [.curveEaseIn, .allowUserInteraction]
        ) {
            self.emptyState.alpha = 0
            self.emptyState.transform =
                CGAffineTransform(translationX: 0, y: -16).scaledBy(x: 0.98, y: 0.98)
        } completion: { _ in
            self.emptyState.isHidden = true
            self.emptyState.alpha = 1
            self.emptyState.transform = .identity
        }
    }

    /// A sent message springs up from the composer into place, then the
    /// thinking indicator rises in just behind it — the bubble should feel
    /// like it physically leaves the input field.
    /// The rows a held send is drawn as: its pictures, its words and paste cards in the shape the
    /// server's own rows will have, and — only while it has something to say — the status row
    /// under them. Wakes the transcript for the moment that row next appears on its own.
    func layOutPendingRows() -> [String] {
        var ids: [String] = []
        var rows: [String: ChatRow] = [:]
        let now = Date()
        var wake: Date?
        var dated = lastRenderedState?.messages.last?.createdAt
        for send in viewModel.pendingSends {
            let key = "pending:\(send.id.uuidString)"
            if let stamp = Self.pendingStamp(for: send, key: key, after: dated) {
                rows[stamp.id] = stamp
                ids.append(stamp.id)
            }
            dated = max(dated ?? send.startedAt, send.startedAt)
            for index in send.pictures.indices { ids.append("\(key):img\(index)") }
            if !send.text.isEmpty || send.pictures.isEmpty {
                for row in ChatRowBuilder.promptRows(
                    CarriedText.typed(send.text), id: key, messageID: key)
                {
                    rows[row.id] = row
                    ids.append(row.id)
                }
            }
            let plan = viewModel.resumePlan(for: send.id)
            if PendingSendCell.speaks(send, plan: plan, now: now) {
                ids.append(Self.pendingStatusID(send.id))
            } else if let next = PendingSendReading.nextCaptionChange(send, now: now) {
                wake = min(wake ?? next, next)
            }
        }
        pendingRowsByID = rows
        pendingWake?.cancel()
        pendingWake = wake.map { at in
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(0.05, at.timeIntervalSinceNow + 0.02)))
                guard !Task.isCancelled else { return }
                self?.viewModel.onPending?()
            }
        }
        return ids
    }

    static func pendingStatusID(_ id: UUID) -> String { "pending:\(id.uuidString):status" }

    /// The date the server's row will wear over these words, by the builder's own rule — a
    /// message written more than five minutes after the one before it is dated — so the stamp is
    /// there from the keystroke and rises with the prompt, rather than arriving with the echo above
    /// a prompt that has already risen and sitting half under the bar.
    static func pendingStamp(for send: PendingSend, key: String, after previous: Date?) -> ChatRow? {
        guard let previous, send.startedAt.timeIntervalSince(previous) > ChatRowBuilder.stampGap
        else { return nil }
        return ChatRow(
            id: "\(key):ts", messageID: key, role: .system,
            content: .timestamp(ChatRowBuilder.relativeTimestamp(send.startedAt)))
    }

    static func isPendingStatus(_ id: String) -> Bool {
        id.hasPrefix("pending:") && id.hasSuffix(":status")
    }

    /// The row under a waiting message that names its level and opens the ladder.
    static func queuedLevelID(_ row: QueueRow) -> String { "queuelevel:\(row.id)" }

    static func isQueuedLevel(_ id: String) -> Bool { id.hasPrefix("queuelevel:") }

    /// The ladder a waiting message's level chip opens: the levels its model runs, hottest first,
    /// the one it holds ticked, each pick changing that message alone.
    func queuedLevelMenu(_ row: QueueRow, face: QueueLevelFace) -> UIMenu {
        let actions = face.rungs.map { item in
            UIAction(
                title: item.rung.title, subtitle: item.rung.caption,
                state: item.held ? .on : .off
            ) { [weak self] _ in
                guard !item.held else { return }
                Theme.Haptics.notch()
                self?.viewModel.changeQueuedEffort(row, to: item.rung.level)
            }
        }
        return UIMenu(
            title: QueueReading.effortMenuTitle, image: UIImage(systemName: "slider.horizontal.3"),
            children: actions)
    }

    /// A status row arriving under a bubble — a failure, a send held for the connection, a wait
    /// that has become news — eases in under the words it is about, and then holds still.
    func easeInStatusRows(_ ids: [String]) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let snapshot = dataSource.snapshot()
        for id in ids {
            guard let index = snapshot.indexOfItem(id),
                let cell = collectionView.cellForItem(at: IndexPath(item: index, section: 0))
            else { continue }
            let content = cell.contentView
            content.alpha = 0
            content.transform = CGAffineTransform(translationX: 0, y: -6)
            UIView.animate(
                withDuration: 0.28, delay: 0.04, options: [.curveEaseOut, .allowUserInteraction]
            ) {
                content.alpha = 1
                content.transform = .identity
            }
        }
    }

    /// The words just sent are on screen from the keystroke, at full strength — they leave the
    /// box and are in the transcript in the same frame. They arrive a touch small, anchored at the
    /// corner nearest the box they came from, and settle to size on the spring the page rises on,
    /// so the send reads as the bubble leaving the composer rather than a row appearing.
    func popSentBubbles(_ ids: [String]) {
        guard !UIAccessibility.isReduceMotionEnabled, !ids.isEmpty else { return }
        let snapshot = dataSource.snapshot()
        for id in ids where !Self.isPendingStatus(id) && !id.hasSuffix(":ts") {
            guard let index = snapshot.indexOfItem(id),
                let cell = collectionView.cellForItem(at: IndexPath(item: index, section: 0))
            else { continue }
            let content = cell.contentView
            let size = content.bounds.size
            let scale = Self.sentBubbleScale
            content.transform = CGAffineTransform(
                translationX: (1 - scale) * size.width / 2, y: (1 - scale) * size.height / 2
            ).scaledBy(x: scale, y: scale)
            UIView.animate(
                withDuration: FreshCanvas.riseResponse, delay: 0,
                usingSpringWithDamping: CGFloat(FreshCanvas.riseDamping), initialSpringVelocity: 0.4,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                content.transform = .identity
            }
        }
    }

    private static let sentBubbleScale: CGFloat = 0.92

    func animateSendEntrance(bubbleIDs: [String], includeThinking: Bool) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let snapshot = dataSource.snapshot()
        var targets: [(cell: UICollectionViewCell, delay: TimeInterval, rise: CGFloat)] = []
        for id in bubbleIDs {
            guard let index = snapshot.indexOfItem(id),
                let cell = collectionView.cellForItem(at: IndexPath(item: index, section: 0))
            else { continue }
            targets.append((cell, 0, 44))
        }
        if includeThinking, let index = snapshot.indexOfItem("thinking"),
            let cell = collectionView.cellForItem(at: IndexPath(item: index, section: 0))
        {
            targets.append((cell, targets.isEmpty ? 0 : 0.12, 18))
        }
        for target in targets {
            let content = target.cell.contentView
            let finalAlpha = content.alpha
            let isBubble = target.rise > 20
            content.alpha = 0
            content.transform = isBubble
                ? CGAffineTransform(translationX: 0, y: target.rise).scaledBy(x: 0.96, y: 0.96)
                : CGAffineTransform(translationX: 0, y: target.rise)
            UIView.animate(
                withDuration: 0.55, delay: target.delay, usingSpringWithDamping: 0.8,
                initialSpringVelocity: 0.4, options: [.allowUserInteraction]
            ) {
                content.alpha = finalAlpha
                content.transform = .identity
            }
        }
    }

    /// The cut-off turn's card, docked with the other cards about the turn — above a question or
    /// an approval, because what blocks the turn belongs nearest the composer.
    ///
    /// It is the server's record wearing a press this device is still waiting on an answer to. The
    /// press is dropped the moment the server's own account says anything, which is what stops a
    /// button sitting in flight after the thing it asked for has happened.
    func interruptedCard(_ state: ConversationState) -> InterruptedTurn? {
        guard let card = InterruptedTurnReading.read(state.interruption) else { return nil }
        guard let press = viewModel.interruptionPress, card.acceptsPress else { return card }
        return InterruptedTurnReading.pressed(card, press)
    }

    /// Puts the wound-back message's words back into an empty composer once per revert this device
    /// asked for, and never twice while the same revert still stands.
    ///
    /// Words already sitting in the composer that are exactly the wound-back message count as the
    /// offer too: the draft store keeps them across a relaunch, and a Restore after one should
    /// take them back just as it would have before it.
    func fillComposerAfterRevert(_ state: ConversationState) {
        guard let revert = state.revert else {
            lastRevertMessageID = nil
            return
        }
        guard revert.messageID != lastRevertMessageID else { return }
        lastRevertMessageID = revert.messageID
        revertComposerFill = nil
        guard let prompt = RevertReading.prompt(in: state.revertedMessages).map(CarriedText.typed)
        else { return }
        if composedText == PasteFold.wrap(prompt, pastes: []) {
            revertComposerFill = composedText
            return
        }
        guard revert.messageID == requestedRevertID, !composerHoldsWords else { return }
        requestedRevertID = nil
        fillComposer(prompt, focus: false, cursorAtEnd: true)
        revertComposerFill = composedText
    }

    /// The message a transcript row stands for, read back from the server's own account rather
    /// than the row's text: Undo from here has to name a real message id, and a row's words alone
    /// cannot tell a sent message from a queued one that has none yet.
    func chatMessage(for rowID: String) -> ChatMessage? {
        guard let messageID = rowsByID[rowID]?.messageID else { return nil }
        return viewModel.state.messages.first { $0.id == messageID }
    }

    func confirmRevert(to message: ChatMessage) {
        guard !viewModel.isReverting else { return }
        let alert = UIAlertController(
            title: RevertReading.confirmTitle,
            message: RevertReading.confirmMessage(stopping: viewModel.state.status == .running),
            preferredStyle: .alert)
        alert.addAction(
            UIAlertAction(title: RevertReading.confirmAction, style: .destructive) {
                [weak self] _ in
                self?.performRevert(to: message)
            })
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        present(alert, animated: true)
    }

    func performRevert(to message: ChatMessage) {
        Theme.Haptics.warning()
        presentToast(RevertReading.undoingTitle)
        requestedRevertID = message.id
        viewModel.revert(to: message.id)
    }

    /// A question or an approval ends this turn's wait for the person, and the background wait
    /// armed for the session may have announced that same ending already; whichever witness claims
    /// it first is the one that speaks.
    func claimsNeedsYouBanner() -> Bool {
        TurnEndGate.claim(profileID: viewModel.contextID, sessionID: viewModel.session.id)
    }

    func updateBanner(for state: ConversationState) {
        bannerOutage = nil
        guard UIApplication.shared.applicationState == .active else {
            banner.hide()
            return
        }
        viewModel.noteSignedOutIfHinted(state)
        if viewModel.isSignedOut {
            banner.show(
                String(localized: "Claude is signed out on this machine — tap to sign in"),
                color: Theme.Color.warning, symbol: "person.badge.key",
                hint: String(localized: "Opens sign-in."))
            return
        }
        switch state.connection {
        case .reconnecting:
            banner.hide()
        case .offline:
            guard Date() > suppressBannerUntil else { break }
            if let reach = offlineReach {
                banner.show(
                    reach.bannerLine, color: Theme.Color.danger, symbol: reach.symbol,
                    hint: String(localized: "Tries again and shows what to try."))
            } else {
                banner.show(
                    String(localized: "Offline — tap to retry"), color: Theme.Color.danger,
                    symbol: "wifi.slash", hint: String(localized: "Dismisses this and tries again."))
            }
        case .connecting, .live:
            if applyQuotaExhaustion(for: state) { return }
            if applyProviderOutage(for: state) { return }
            if let failure = state.lastFailure, failure != viewModel.dismissedFailure,
                state.status != .running, Date() > suppressBannerUntil
            {
                banner.show(
                    failure.message, color: Theme.Color.danger,
                    symbol: "exclamationmark.triangle.fill",
                    hint: String(localized: "Dismisses this and tries again."))
                if lastHapticFailure != failure.message {
                    lastHapticFailure = failure.message
                    Theme.Haptics.error()
                }
            } else {
                banner.hide()
            }
        }
    }

    /// The chat's provider reporting trouble on its own status page. After a failed turn it takes
    /// the failed turn's place, because "Anthropic reports elevated errors" is the reason the raw
    /// words were only the symptom of; before one it is a quieter line the person can put away
    /// until the page says something new. A press opens what the company has said.
    @discardableResult
    private func applyProviderOutage(for state: ConversationState) -> Bool {
        guard Date() > suppressBannerUntil else { return false }
        let failed =
            state.lastFailure.map { $0 != viewModel.dismissedFailure } == true && state.status != .running
        let selection = viewModel.displayedModel
        guard
            let outage = ProviderStatusDesk.shared.outage(
                agent: viewModel.backend.agentType, selection: selection, model: selection?.modelID,
                includingPutAway: failed)
        else { return false }
        bannerOutage = outage
        bannerOutageFailed = failed
        let color = ProviderStatusViewController.color(outage.tone)
        banner.show(
            outage.bannerLine, color: color,
            symbol: outage.tone == .danger ? "exclamationmark.icloud.fill" : "icloud.and.arrow.up",
            hint: String(localized: "Shows what \(outage.page.company) has said."))
        if failed, lastHapticFailure != outage.key {
            lastHapticFailure = outage.key
            Theme.Haptics.warning()
        }
        return true
    }

    func presentProviderStatus(_ outage: ProviderOutage) {
        ProviderStatusViewController.present(
            from: self, outage: outage, failed: bannerOutageFailed,
            onRetry: { [weak self] in
                guard let self else { return }
                self.viewModel.acknowledgeFailure()
                self.banner.hide()
                self.viewModel.refresh()
            },
            onPutAway: { [weak self] in
                ProviderStatusDesk.shared.putAway(outage)
                self?.banner.hide()
            })
    }

    @objc func providerStatusDidChange() {
        updateBanner(for: viewModel.state)
    }

    /// A used-up quota is a state, not a generic failure: name the window, say when it resets,
    /// and leave the raw rate-limit string behind. Pre-emptive when gauges are already full, and
    /// after a turn dies of a rate limit — and only ever about a wall standing in front of the
    /// model this chat would send with, because a window scoped to a model nobody here is using is
    /// a fact for the picker, not a banner over the conversation.
    @discardableResult
    private func applyQuotaExhaustion(for state: ConversationState) -> Bool {
        guard Date() > suppressBannerUntil, state.status != .running else { return false }
        if let waiting = viewModel.soonestResume {
            banner.show(
                ResumeReading.short(waiting), color: Theme.Color.warning,
                symbol: ResumeReading.symbol, hint: String(localized: "Dismisses this and tries again."))
            return true
        }
        let quotas = QuotaSurface.relevantQuotas(
            for: viewModel.backend.agentType, among: UsageWidgetStore.cachedQuotas())
        let selection = viewModel.displayedModel
        let model = selection?.modelID
        let exhaustion: QuotaExhaustion?
        if let failure = state.lastFailure, failure != viewModel.dismissedFailure {
            switch QuotaSurface.read(
                failure: failure.message, quotas: quotas, model: model, selection: selection,
                failedOn: ActiveModel.failedTurn(in: state.messages))
            {
            case .wall(let wall): exhaustion = wall
            case .moved:
                banner.hide()
                return true
            case .words: return false
            }
        } else {
            exhaustion = QuotaSurface.resolve(
                failureMessage: nil, quotas: quotas, model: model, selection: selection)
        }
        guard let exhaustion else { return false }
        banner.show(
            QuotaSurface.bannerBody(exhaustion), color: Theme.Color.danger,
            symbol: "gauge.with.dots.needle.100percent",
            hint: String(localized: "Dismisses this and tries again."))
        let key = "\(exhaustion.provider)|\(exhaustion.window)|\(exhaustion.source)"
        if lastHapticFailure != key {
            lastHapticFailure = key
            Theme.Haptics.warning()
        }
        return true
    }
}
