import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension ChatPane {
    /// How often the chat in front of the reader is marked read as it grows.
    static let readMarkInterval: TimeInterval = 6

    /// A chat being watched is a chat being read, and the servers keep that mark for every other
    /// device: one left unmarked until the reader walks away shows as unread on the phone while its
    /// answer is streaming onto this screen. So whatever arrives in the active pane of the window
    /// the reader is working in is marked as it arrives — at most every few seconds, each mark a
    /// rewrite of the whole seen ledger and a read mark to deliver, and once more when the turn
    /// ends.
    func keepRead(_ state: ConversationState) {
        let running = state.status == .running
        defer { wasRunningWhenMarked = running }
        guard let host, host.showsChats, host.activePane === self,
            let sessionID = entry?.session.id
        else { return }
        let now = Date()
        let ended = wasRunningWhenMarked && !running
        guard ended || now.timeIntervalSince(lastReadMark) >= Self.readMarkInterval else { return }
        lastReadMark = now
        SessionSeenStore.markSeen(sessionID)
    }

    /// Whether a state that has no transcript yet should leave the page as it is. A chat opened
    /// again is drawn at once from the rows the window kept of it, and the conversation behind it
    /// opens with an empty state before it has read anything; taking that for the truth wiped the
    /// page to "Loading…" and built every row a second time a moment later. An empty chat is not
    /// this: it says so with a transcript that has loaded.
    func holdsPaintedRows(whenTold rows: [TranscriptRow], by state: ConversationState)
        -> Bool
    {
        rows.isEmpty && !state.hasLoadedTranscript && !placeholderShown && !renderedRows.isEmpty
    }

    func apply(state: ConversationState, rows: [TranscriptRow]) {
        Trace.mark(
            "apply state loaded=\(state.hasLoadedTranscript) rows=\(rows.count) status=\(state.status)")
        if lastState?.status == .running, state.status != .running { runningEffort.turnEnded() }
        lastState = state
        context.agentType = backend?.agentType ?? .claudeCode
        context.peerHome = entry?.profileID ?? ""
        if rowBuilder.setOwnModel(ActiveModel.recorded(entry?.session, catalog: models)) { feed.rebuild(state) }
        if !agents.isEmpty { refreshPeerSeating(redraw: false) }
        followNewestTurn()
        if expertDebrief?.state == .failed { renderDebriefCard() }
        keepRead(state)
        defer { scheduleHoverRefresh() }
        if let entry, spendReading.note(messages: state.messages, for: entry.session.id) {
            updateStatus()
        }
        if ultracodeInFlight, state.status != .running, state.hasLoadedTranscript {
            ultracodeInFlight = false
        }
        if Ultracode.turnInvoked(state), !ultracodeInFlight {
            ultracodeInFlight = true
        }
        refreshUltracodeAura()
        let rows = fullRows(from: rows, state: state)
        lastFullRows = rows
        models3D.transcriptMoved(rows)
        noteDoubledRows(rows)
        let turnOpen = pending.turnIsOpen(running: state.status == .running)
        let turnEnded = context.turnOpen && !turnOpen
        let sameChat = turnSession == sessionID
        turnSession = sessionID
        context.turnOpen = turnOpen
        refreshWorkflowRuns()
        refreshFeed()
        if let liveKey, !rows.isEmpty { host?.rememberRows(rows, for: liveKey) }
        let appended = max(0, rows.count - lastFullCount)
        lastFullCount = rows.count
        present(rows, appended: appended, turnOpen: turnOpen, state: state)
        if let jump = pendingChapterJump,
            let index = Self.chapterRow(jump, in: renderedRows, of: state.messages)
        {
            pendingChapterJump = nil
            Gtk.after(60) { [weak self] in
                Gtk.onMain { [weak self] in self?.scrollToRow(at: index) }
            }
        }
        if state.chapters != heldChapters
            || (ChaptersPanel.isOpen && state.messages.count != heldMessageCount)
        {
            heldChapters = state.chapters
            heldMessageCount = state.messages.count
            ChaptersPanel.chaptersChanged()
        }
        if turnEnded {
            replaceRows(where: \.hasOpenWork)
            if sameChat, state.pendingPermissions.isEmpty, state.pendingQuestions.isEmpty {
                announce(LiveActivityReading.settled(from: state).line)
            }
        }
        renderPendingCards(state)
        syncJumpPill()
        refreshPills()
        updateStatus()
        updateTicker(running: state.status == .running || state.compaction?.isRunning == true)
        scheduleRetryWake()
        handoff.observe(state, sendsInFlight: pending.hasInFlight)
        restateDrainPriority()
        call.stateChanged(state)
        refreshPrediction()
    }

    /// A reply opened or tidied, its questions picked: the state did not move, only its rows, so
    /// the transcript row list is swapped in without re-reading the ledger, marking it seen,
    /// refreshing the band or redrawing anything outside the pane.
    func applyClean(state: ConversationState, rows: [TranscriptRow]) {
        Trace.mark("applyClean rows=\(rows.count)")
        defer { scheduleHoverRefresh() }
        lastState = state
        let full = fullRows(from: rows, state: state)
        lastFullRows = full
        let turnOpen = pending.turnIsOpen(running: state.status == .running)
        context.turnOpen = turnOpen
        if let liveKey, !full.isEmpty { host?.rememberRows(full, for: liveKey) }
        let appended = max(0, full.count - lastFullCount)
        lastFullCount = full.count
        present(full, appended: appended, turnOpen: turnOpen, state: state)
        syncJumpPill()
    }

    /// Everything this device docks at the end — the echo, the cut-off card, the queue — as the
    /// applied rows carry it.
    private func fullRows(from rows: [TranscriptRow], state: ConversationState) -> [TranscriptRow] {
        let held = holdsPaintedRows(whenTold: rows, by: state)
        var rows = Self.withoutDocked(held ? lastFullRows : rows)
        seatUnnamedPeers(&rows)
        dockRevert(&rows, state: state)
        settleSends(with: state)
        armResumeForWalledTurn(state)
        dockPending(&rows)
        if let cutOff = interruptedCard(state) {
            if !rows.isEmpty {
                rows.append(TranscriptRow(key: "interrupted:break", kind: .turnBreak))
            }
            rows.append(
                TranscriptRow(
                    key: "interrupted:\(Self.cardKey(cutOff.state))",
                    kind: .interruptedTurn(cutOff)))
        }
        dockRetry(&rows, state: state)
        dockBackground(&rows, state: state)
        let waiting = queueDisplay
        for (index, row) in waiting.rows.enumerated() {
            rows.append(
                TranscriptRow(
                    key: row.key,
                    kind: .queuedSend(
                        row, position: index + 1, of: waiting.count, level: queuedLevelFace(row))))
        }
        if waiting.paused {
            rows.append(TranscriptRow(key: "queue-paused", kind: .queuePaused(count: waiting.count)))
        }
        return rows
    }

    /// Presents a row list in the pane's transcript, drawing only what changed and keeping the
    /// earlier-rows button and reveal in step.
    private func present(
        _ rows: [TranscriptRow], appended: Int, turnOpen: Bool, state: ConversationState
    ) {
        if let jump = pendingChapterJump,
            let index = Self.chapterRow(jump, in: rows, of: state.messages)
        {
            windowLimit = max(windowLimit, rows.count - index + 8)
            windowWidened = true
        }
        let limit = rowLimit
        let windowed = rows.count > limit ? Array(rows.suffix(limit)) : rows
        let hiddenCount = rows.count - windowed.count
        gtk_widget_set_visible(earlierButton, hiddenCount > 0 ? 1 : 0)
        if hiddenCount > 0 {
            gtk_button_set_label(
                ptr(earlierButton),
                Localized.text("… %@ earlier rows — show more", "\(hiddenCount)"))
        }
        if rows.isEmpty {
            cascade.release()
            if state.hasLoadedTranscript || sessionID == freshlyCreatedID {
                showStarters()
            } else {
                showPlaceholder(Localized.text("Loading…"))
            }
        } else {
            noteStandingRows(windowed, in: state)
            applyRows(pacedByCascade(windowed, running: turnOpen), appended: appended)
            settleStreamedTail(in: windowed)
            paintCascade()
        }
    }

    /// A standing revert, docked right where the set-aside messages used to be. It is an account of
    /// what just happened to the transcript above it, so it reads before anything this device is
    /// separately holding or waiting to send. With no revert standing, a Restore press this device
    /// was still wearing is over.
    func dockRevert(_ rows: inout [TranscriptRow], state: ConversationState) {
        guard let revert = state.revert,
            let banner = RevertReading.read(revert, setAside: state.revertedMessages)
        else {
            revertRestoring = false
            return
        }
        if !rows.isEmpty {
            rows.append(TranscriptRow(key: "revert:break", kind: .turnBreak))
        }
        rows.append(
            TranscriptRow(
                key: "revert:\(revert.messageID)" + (revertRestoring ? ":restoring" : ""),
                kind: .revertBanner(banner, restoring: revertRestoring)))
    }

    /// Work the agent left running when its turn closed, docked at the end of the transcript as
    /// long as the server carries it. Nothing here depends on the model having narrated the job:
    /// the words come from the carried work itself.
    func dockBackground(_ rows: inout [TranscriptRow], state: ConversationState) {
        guard state.status != .running,
            let card = BackgroundTurnReading.read(state.backgroundWork)
        else { return }
        if !rows.isEmpty {
            rows.append(TranscriptRow(key: "background:break", kind: .turnBreak))
        }
        let key =
            "background:\(card.tasks):\(card.stalledWork ? "s" : "r"):\(card.title):\(card.detail)"
        rows.append(TranscriptRow(key: key, kind: .backgroundTurn(card)))
    }

    /// The turn waiting on its provider, docked in the cut-off card's family. The two never stand
    /// together: one is the machine gone, the other is the machine still trying.
    func dockRetry(_ rows: inout [TranscriptRow], state: ConversationState) {
        guard let card = ProviderRetryReading.read(state.retry) else { return }
        if !rows.isEmpty {
            rows.append(TranscriptRow(key: "retry:break", kind: .turnBreak))
        }
        rows.append(TranscriptRow(key: "retry:card", kind: .providerRetry(card)))
    }

    /// The retry card's countdown never ticks blindly: it wakes once, at the exact moment
    /// `ProviderRetryReading` says the words next change, redraws from what this device is already
    /// holding, and re-arms for the moment after that. A retry that has gone (answered, or the
    /// turn over) simply has nothing to arm for, which is how the clock lets go of the card.
    func scheduleRetryWake() {
        guard let retry = lastState?.retry,
            let next = ProviderRetryReading.nextChange(retry, now: Date())
        else { return }
        retryWakeGeneration += 1
        let token = retryWakeGeneration
        let wait = UInt32(max(0, next.timeIntervalSince(Date())) * 1000) + 20
        Gtk.after(wait) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.retryWakeGeneration == token else { return }
                self.redrawPending()
            }
        }
    }

    /// An answer that is on the page twice, named in the log the moment it is built.
    ///
    /// The doubling is intermittent and heals itself a few seconds later, which is exactly the
    /// shape of bug that cannot be read off a screenshot: by the time anyone looks, the evidence
    /// has been swept. Both candidate causes leave the same mark here and are told apart by the two
    /// keys alone — one message id under two segment names is the row naming re-identifying settled
    /// prose, two message ids carrying one answer is the transcript holding the same reply twice.
    /// Only lengths, hashes and keys are written: a log a person is invited to paste into a bug
    /// report never carries what was said.
    func noteDoubledRows(_ rows: [TranscriptRow]) {
        let doubled = doubledRows.read(rows)
        for found in doubled where reportedDoubles.insert(found.hash).inserted {
            AppLog.write(
                .ui,
                "doubled row: chars=\(found.chars) hash=\(String(found.hash, radix: 16)) "
                    + "first=\(found.first) second=\(found.second) rows=\(rows.count)")
        }
    }

    /// A cache arrival (a decoded picture, a fetched subagent transcript) redraws exactly the rows
    /// it belongs to, in place. It is not new content — the unseen counter never moves.
    func replaceRows(where predicate: (TranscriptRow) -> Bool) {
        guard !placeholderShown else { return }
        if pointerHeld {
            heldReplacements.formUnion(renderedRows.filter(predicate).map(\.key))
            return
        }
        stampLiveClock()
        for index in renderedRows.indices where predicate(renderedRows[index]) {
            rebuildRow(at: index)
        }
        applyGaps()
    }

    /// What the turn is waiting on, docked where the CLI's prompt would sit: approvals first,
    /// then questions. Rebuilt only when what is pending actually changes.
    func renderPendingCards(_ state: ConversationState) {
        let held = holdAsks(state)
        let permissions = state.pendingPermissions.filter { !held.contains("permission:\($0.id)") }
        let questions = state.pendingQuestions.filter { !held.contains("question:\($0.id)") }
        let compactionKey = state.compaction.map {
            $0.failure ?? "compacting:\($0.startedAt.timeIntervalSince1970):\(pending.hasInFlight)"
        } ?? ""
        let signature = (permissions.map(\.id) + questions.map(\.id))
            .joined(separator: "|") + "|" + compactionKey
        guard signature != pendingSignature else { return }
        pendingSignature = signature
        compactingElapsed = nil
        compactingStartedAt = nil
        Gtk.removeChildren(of: pendingBox)
        let falls = asksOpened && RepeatingMotion.deskAllows
        var arriving = false
        let place: (UnsafeMutablePointer<GtkWidget>, String) -> Void = { [self] card, id in
            if falls, !shownAsks.contains(id) {
                Gtk.addClass(card, "ask-fall")
                arriving = true
            }
            gtk_box_append(ptr(pendingBox), card)
        }
        for permission in permissions {
            place(
                PendingCards.permission(
                    permission, hints: host.map { PendingCards.Hints($0.shortcuts) } ?? .init()
                ) { [weak self] decision in
                    self?.respond(to: permission, decision: decision)
                }, "permission:\(permission.id)")
        }
        for question in questions {
            place(
                PendingCards.question(question, in: entry) { [weak self] answers in
                    self?.answer(question, answers: answers)
                }, "question:\(question.id)")
        }
        shownAsks = Set(AskCurtain.ids(
            permissions: permissions.map(\.id), questions: questions.map(\.id)))
        if let compaction = state.compaction {
            if let failure = compaction.failure {
                gtk_box_append(ptr(pendingBox), PendingCards.compactionFailure(failure))
            } else {
                compactingStartedAt = compaction.startedAt
                gtk_box_append(
                    ptr(pendingBox),
                    PendingCards.compacting(
                        startedAt: compaction.startedAt, waiting: pending.hasInFlight
                    ) { [weak self] label in
                        self?.compactingElapsed = label
                    })
            }
        }
        landAsks(permissions: permissions, questions: questions, falling: arriving)
    }

    /// An approval or a question is said once, the moment it first stands at the end of the
    /// conversation, and again only for the next one.
    func announceArrivals(permissions: [String], questions: [String]) {
        let known = announcedPending
        announcedPending = Set(permissions).union(questions)
        for id in permissions where !known.contains(id) {
            announce(ActivityKind.needsApproval.spoken)
        }
        for id in questions where !known.contains(id) {
            announce(ActivityKind.needsAnswer.spoken)
        }
    }

    /// The running card's own clock line, moved by the pane's one-second ticker rather than a
    /// rebuild — the card must hold still while its wait counts up.
    func updateCompactingElapsed() {
        guard let label = compactingElapsed, let startedAt = compactingStartedAt else { return }
        gtk_label_set_text(op(label), CompactionStory.elapsedLine(startedAt: startedAt))
    }

    func respond(to permission: PermissionRequest, decision: PermissionDecision) {
        guard let conversation else { return }
        Task { try? await conversation.respond(to: permission, decision: decision) }
    }

    func respondToFirstPermission(_ decision: PermissionDecision) {
        guard let permission = lastState?.pendingPermissions.first else { return }
        respond(to: permission, decision: decision)
    }

    /// Claude answers by message, so the answer goes out through the ordinary send path — a
    /// bridge busy with a live turn refuses a side-channel call but queues a message. What was typed
    /// into the card is let go of here and not on the press, which may have a server to wait for.
    func answer(_ question: QuestionRequest, answers: [[String]]) {
        guard let conversation,
            maySteer(
                saying: LocalAnswerWait.line(of: answers), message: question.answerMessage(answers),
                { [weak self] in self?.answer(question, answers: answers) })
        else { return }
        PendingCards.forgetDrafts(of: question, in: entry)
        let byMessage = backend?.capabilities.answersQuestionsByMessage == true
        Task {
            if byMessage {
                await conversation.markAnswered(question)
                try? await conversation.send(question.answerMessage(answers))
            } else {
                try? await conversation.answer(question, answers: answers)
            }
        }
    }

    /// The band takes its room by sliding open over the length of a glance, so the transcript above
    /// it gives up a strip of height as a motion rather than a jump; a desk that asked for less
    /// movement has it at once. A revealer that is mid-motion when the window is dragged larger just
    /// finishes inside the new allocation, which is why no resize needs asking about here.
    func revealBand(_ shown: Bool) {
        guard let bandReveal else { return }
        gtk_revealer_set_transition_duration(op(bandReveal), RepeatingMotion.allowed ? 180 : 0)
        gtk_revealer_set_reveal_child(op(bandReveal), shown ? 1 : 0)
    }

    /// The band above the prompt box: what the turn is doing, which agents are out, how much of
    /// the context is spent, what the goal is — every fact clickable. Segment text is the gate —
    /// streaming fires many applies a second and the band already paints in place, so an identical
    /// reading is not walked again.
    func updateStatus() {
        guard let state = lastState else { return }
        let running = state.status == .running || state.compaction?.isRunning == true
        let quotas = host?.quotasForStatus() ?? []
        var facts = StatusFacts.from(
            state: state, agents: agents, usage: usage,
            attachments: attachments.count,
            context: contextFill?.rewindowed(
                model: activeModelID, providerID: activeSelection?.providerID, catalog: models),
            quotas: quotas,
            queued: queueDisplay.count, spend: spend, git: git, model: activeModelID,
            selection: activeSelection, trail: RangeStore.trail)
        facts.compactions = compactionTally.marks(in: state.messages).count
        host?.wearHeaderFace(self, facts: facts)
        RangePanel.transcriptChanged()
        if identityActivity != facts.activity {
            identityActivity = facts.activity
            refreshIdentity()
        }
        brains.update(context: brainContext(activity: facts.activity, fill: facts.context))
        let bandNotice = quotaNotice(state: state, quotas: quotas) ?? notice
        let peersSpend = PeerReading.peersSpend(peerRuns)
        let signature =
            facts.segments.map { "\($0.id):\($0.text):\($0.css)" }.joined(separator: "|")
            + "|\(peersSpend ?? "")"
            + "|\(bandNotice ?? "")|\(running)|\(facts.activity.map { String(describing: $0) } ?? "")"
        if signature != lastStatusSignature {
            lastStatusSignature = signature
            StatusBand.render(
                into: statusBand, state: bandState, facts: facts, notice: bandNotice, peersSpend: peersSpend
            ) {
                [weak self] action in
                Gtk.onMain { [weak self] in self?.perform(bandAction: action) }
            }
            let silent = facts.segments.isEmpty && (bandNotice?.isEmpty ?? true)
            revealBand(!silent)
            StatusBand.fit(
                statusBand, state: bandState, width: bandFrame.map { gtk_widget_get_width($0) } ?? 0)
        }
        let runsHere = running && !watchesOnly
        let sendName = runsHere ? Localized.text("Queue") : Localized.text("Send")
        if let sendWord { gtk_label_set_text(op(sendWord), sendName.lowercased()) }
        tailscode_set_accessible_label(sendButton, sendName)
        Tip.set(sendButton, sendName)
        if (gtk_widget_get_visible(stopButton) != 0) != runsHere {
            gtk_widget_set_visible(stopButton, runsHere ? 1 : 0)
            queueLaneFit()
        }
        notePresenceChange()
    }

    /// Tells the window when what this pane is watching has actually changed, which is what puts
    /// the conversation being talked in into LIVE NOW without waiting for the server's sweep. Only
    /// a change is reported: a running turn applies state many times a second, and rebuilding two
    /// hundred sidebar rows per lump is the stutter the list spent a rewrite removing.
    func notePresenceChange() {
        let now = presence.sidebarReading
        guard now != lastPresence else { return }
        lastPresence = now
        Gtk.onMain { [weak self] in self?.host?.scheduleSidebarRender() }
    }

    /// Pre-emptive used-up quota on the band while idle — a failed turn already carries the
    /// rewritten phase, so this only speaks when the wall is up before the next send. Only the
    /// chat's own provider family speaks here, and only the wall standing in front of the model
    /// this chat would send with; every other wall is worn where a model is picked.
    func quotaNotice(state: ConversationState, quotas: [UsageQuota]) -> String? {
        if let waiting = resume.plans.values.filter({ !$0.isStale() })
            .min(by: { $0.resumesAt < $1.resumesAt })
        {
            return ResumeReading.short(waiting)
        }
        guard state.status != .running else { return nil }
        let relevant = QuotaSurface.relevantQuotas(for: backend?.agentType, among: quotas)
        let effectiveSelection = activeSelection
        let effectiveModel = activeModelID ?? effectiveSelection?.modelID
        if let failure = state.lastFailure,
            QuotaSurface.read(
                failure: failure.message, quotas: relevant, model: effectiveModel,
                selection: effectiveSelection, failedOn: ActiveModel.failedTurn(in: state.messages)
            ) != .moved
        {
            return nil
        }
        return QuotaSurface.hottestExhausted(
            in: QuotaSurface.billingQuotas(
                in: relevant, selection: effectiveSelection, model: effectiveModel),
            model: effectiveModel
        )
        .map(QuotaSurface.short)
    }

    /// The used-up windows on this server's account, for marking a model spent where it is picked.
    func modelQuotas() -> [UsageQuota] {
        QuotaSurface.relevantQuotas(
            for: backend?.agentType, among: host?.quotasForStatus() ?? [])
    }

    func perform(bandAction action: StatusFacts.Action) {
        switch action {
        case .stop: stopTurn()
        case .compact: host?.presentCompactPreflight(for: self)
        case .goal: insertIntoComposer("/goal ")
        case .scrollToPending: scroll(toEnd: true)
        case .scrollToAgents: scrollToNewestAgent()
        case .agent(let id): scrollToAgent(id)
        case .git:
            guard let git, let backend, let entry else { return }
            let directory = entry.session.directory
            let sessionID = entry.session.id
            let window = host
            GitPanel.present(
                parent: host?.windowWidget, state: git,
                title: entry.session.title,
                here: GitStrata.Here(profileID: entry.profileID, sessionID: entry.session.id),
                herePlace: entry.profileName,
                makers: {
                    GitStrata.makers(
                        in: await ShippedDesk.shared.index(sources: await MainWindow.shippedSources()))
                },
                openChat: { maker in
                    Gtk.onMain {
                        window?.openSearchResult(profileID: maker.profileID, sessionID: maker.sessionID)
                    }
                },
                patch: { row in
                    guard let observer = backend as? any GitObservingBackend else { return nil }
                    return try? await observer.gitPatch(
                        directory: directory, sessionID: sessionID, path: row.path,
                        staged: row.staged)?.patch
                },
                commit: { commit in
                    guard let observer = backend as? any GitObservingBackend else { return nil }
                    return try? await observer.gitCommit(
                        directory: directory, sessionID: sessionID, hash: commit.hash)?.patch
                })
        case .spend:
            guard let spend else { return }
            SpendPanel.present(
                parent: host?.windowWidget, spend: spend,
                title: entry.map { $0.session.title } ?? Localized.text("This conversation"))
        case .range:
            var compact: (@Sendable () -> Void)?
            if backend?.capabilities.supportsCompaction != false {
                compact = { [weak self] in
                    Gtk.onMain { [weak self] in
                        guard let self else { return }
                        self.host?.presentCompactPreflight(for: self)
                    }
                }
            }
            RangePanel.present(
                parent: host?.windowWidget,
                title: entry.map { $0.session.title } ?? Localized.text("This conversation"),
                compact: compact,
                goTo: { [weak self] messageID in
                    Gtk.onMain { [weak self] in self?.scrollToMessage(messageID) }
                },
                read: { [weak self] in self?.rangeReading() })
        case .reconnect:
            guard let conversation else { return }
            Task { await conversation.reconnect() }
        case .chapters:
            openChapters(at: nil)
        }
    }

    /// Everything the Range sheet reads from this conversation, as it stands now: the transcript,
    /// the window rewindowed for the model on the next send, the account's quotas and this device's
    /// history of them.
    func rangeReading() -> RangePanel.Reading? {
        guard let state = lastState else { return nil }
        let fill = contextFill?.rewindowed(
            model: activeModelID, providerID: activeSelection?.providerID, catalog: models)
        if let backend, let sessionID {
            Task {
                let before = MeasuredContextShelf.shared.value(for: sessionID)
                await MeasuredContextShelf.shared.refresh(backend, sessionID: sessionID)
                guard MeasuredContextShelf.shared.value(for: sessionID) != before else { return }
                Gtk.onMain { RangePanel.transcriptChanged() }
            }
        }
        let board = RangeBoard.read(
            messages: state.messages, fill: fill, quotas: host?.quotasForStatus() ?? [],
            model: activeModelID, selection: activeSelection,
            isRunning: state.status == .running, trail: RangeStore.trail,
            measured: sessionID.flatMap { MeasuredContextShelf.shared.value(for: $0) })
        return RangePanel.Reading(board: board, fill: fill)
    }
}
