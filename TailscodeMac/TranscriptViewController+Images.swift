import AppKit
import os
import CodingAgentKit
import TailscodeCore

extension TranscriptViewController {
    /// Whether a row draws the pixels cached under `key`: the picture's own row, or the gallery a
    /// group of agent pictures rests in.
    private func rowHolds(_ row: TranscriptRow, _ key: String) -> Bool {
        if row.key == key { return true }
        guard case .pictures(let pictures) = row.kind else { return false }
        return pictures.contains { $0.key == key }
    }

    /// A row with no picture yet says so as it is built; whether those bytes are worth crossing the
    /// tailnet for right now is the transcript's call rather than the row's.
    ///
    /// A picture just sent is never fetched: its bytes are in this device's hand, and the server
    /// has not written them anywhere yet.
    func noteImageWanted(_ reference: FileReference, key: String) {
        guard ImageStore.shared.entry(forKey: key) == nil, !key.hasPrefix("echo:") else { return }
        wantedImages[key] = reference
        scheduleImageSweep()
    }

    /// Rows leaving the stack take their unmet picture requests with them, wherever they leave from
    /// — a plan's removals, a window sliding, the tail being handed back to be redrawn.
    ///
    /// A want the transcript declined because its row was off screen must not become a fetch the
    /// moment that row falls out of the window: there is nothing left to paint it into, and the
    /// bytes would cross the tailnet for a picture nobody can see. Pruning is also what lets an
    /// absent key keep its one honest meaning in the sweep — a row the flow never rendered at all,
    /// which is a picture inside a card somebody has just opened. A row that comes back asks again
    /// as it is built, so nothing is lost by forgetting.
    func forgetWantedImages(_ rows: some Sequence<TranscriptRow>) {
        guard !wantedImages.isEmpty else { return }
        for row in rows {
            wantedImages.removeValue(forKey: row.key)
            guard case .pictures(let pictures) = row.kind else { continue }
            for picture in pictures { wantedImages.removeValue(forKey: picture.key) }
        }
    }

    /// Coalesced to once a runloop hop: a sweep costs a layout pass and a scroll delivers its
    /// notification many times a frame.
    func scheduleImageSweep() {
        guard !imageSweepScheduled, !wantedImages.isEmpty else { return }
        imageSweepScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.imageSweepScheduled = false
            self.sweepWantedImages()
        }
    }

    /// Pictures fetch themselves when a reader is within a screen of them, and not before. A
    /// placeholder is a fixed frame and the thumbnail that replaces it is the picture's own shape,
    /// so every image in a four-hundred-row transcript decoding on the first fill is four hundred
    /// height changes, most of them above whoever has scrolled back. A key the flow does not render
    /// is inside a card somebody has just opened — opening it *was* the request — so those are
    /// fetched at once rather than waited on, which holds only because a row that leaves takes its
    /// want with it (`forgetWantedImages`) and so cannot arrive here wearing a card's meaning.
    private func sweepWantedImages() {
        guard !wantedImages.isEmpty, !placeholderShown else { return }
        let clip = scrollView.contentView
        let margin = ImageStore.reach(of: clip)
        let top = clip.bounds.origin.y - margin
        let bottom = clip.bounds.origin.y + clip.bounds.height + margin
        var reach: [String: Bool] = [:]
        for (index, row) in renderedRows.enumerated()
        where index < rowViews.count && wantedImages.keys.contains(where: { rowHolds(row, $0) }) {
            let frame = rowViews[index].convert(rowViews[index].bounds, to: canvas)
            let onScreen = frame.maxY >= top && frame.minY <= bottom
            for key in wantedImages.keys where rowHolds(row, key) {
                reach[key] = onScreen
            }
        }
        let ready = wantedImages.filter { reach[$0.key] ?? true }
        for (key, reference) in ready {
            wantedImages.removeValue(forKey: key)
            fetchImage(reference, key: key)
        }
    }

    /// The way back to the foot says when something waits for the person, and stops saying it when
    /// nothing does, whether or not its card has come up on the page. Read again only when that changes.
    private func noteWhetherSomethingWaits(_ state: ConversationState) {
        let waits = !state.pendingPermissions.isEmpty || !state.pendingQuestions.isEmpty
        guard waits != somethingWaits else { return }
        somethingWaits = waits
        syncJumpPill()
    }

    /// What the turn is waiting on, docked where the CLI's prompt would sit: approvals first,
    /// then questions. Rebuilt only when what is pending actually changes — this runs on every
    /// streamed token, and cards that flicker under a click swallow the click.
    func renderPendingCards(_ state: ConversationState) {
        let held = holdAsks(state)
        noteWhetherSomethingWaits(state)
        let permissions = state.pendingPermissions.filter { !held.contains("permission:\($0.id)") }
        let questions = state.pendingQuestions.filter { !held.contains("question:\($0.id)") }
        let compactionKey = state.compaction.map {
            $0.failure ?? "compacting:\($0.startedAt.timeIntervalSince1970):\(pending.hasInFlight)"
        } ?? ""
        let signature =
            (permissions.map(\.id) + questions.map(\.id))
            .joined(separator: "|") + "|" + compactionKey
        guard signature != pendingSignature else { return }
        pendingSignature = signature
        compactingElapsed = nil
        pendingStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        var cards: [String: NSView] = [:]
        for permission in permissions {
            let card = PendingCards.permission(
                permission,
                keys: { [weak self] id in
                    (self?.view.window?.windowController as? MainWindowController)?
                        .shortcuts.effective[id]?.first
                }
            ) { [weak self] decision in
                self?.respond(to: permission, decision: decision)
            }
            cards["permission:\(permission.id)"] = card
            pendingStack.addArrangedSubview(card)
        }
        for question in questions {
            let card = PendingCards.question(question, in: entry) { [weak self] answers in
                self?.answer(question, answers: answers)
            }
            cards["question:\(question.id)"] = card
            pendingStack.addArrangedSubview(card)
        }
        if let compaction = state.compaction {
            if let failure = compaction.failure {
                pendingStack.addArrangedSubview(PendingCards.compactionFailure(failure))
            } else {
                pendingStack.addArrangedSubview(
                    PendingCards.compacting(
                        startedAt: compaction.startedAt, waiting: pending.hasInFlight
                    ) { [weak self] label in
                        self?.compactingElapsed = label
                    })
            }
        }
        let arriving = cards.filter { !shownAsks.contains($0.key) }.map(\.value)
        shownAsks = Set(cards.keys)
        syncJumpPill()
        let cues = askCues(permissions: permissions, questions: questions)
        dropInAsks(arriving, cues: cues)
    }

    #if DEBUG
        /// A question docked at the end of the transcript without a backend asking it, so the card
        /// can be looked at headlessly; `several` offers a pick-many with descriptions.
        func stageQuestionFixture(several: Bool) {
            let request = QuestionRequest(
                id: "fixture-question", sessionID: "fixture",
                questions: [
                    QuestionRequest.Item(
                        question: several
                            ? "Which surfaces should the experiment run on? Pick every one that applies."
                            : "Which database should the notes live in?",
                        header: several ? "Target surfaces" : "Storage",
                        options: [
                            QuestionRequest.Option(
                                label: several ? "Web checkout" : "SQLite",
                                description: several
                                    ? "Highest traffic, fastest read on significance" : "One file, nothing to run"),
                            QuestionRequest.Option(
                                label: several ? "In-app paywall" : "Postgres",
                                description: several
                                    ? "Native sheet; needs an app release to change copy"
                                    : "A server to look after, and room to grow"),
                            QuestionRequest.Option(label: several ? "Renewal reminder" : "Neither", description: ""),
                        ], multiple: several, custom: true)
                ])
            let card = PendingCards.question(request, in: nil) { _ in }
            let holder = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 560))
            holder.addSubview(card)
            card.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                card.topAnchor.constraint(equalTo: holder.topAnchor, constant: 24),
                card.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 24),
                card.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -24),
            ])
            let window = NSWindow(
                contentRect: holder.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Question"
            window.contentView = holder
            window.isReleasedWhenClosed = false
            window.center()
            window.makeKeyAndOrderFront(nil)
            Self.fixtureWindows.append(window)
        }

        private static var fixtureWindows: [NSWindow] = []
    #endif

    /// The running card's own clock line, moved by the transcript's one-second ticker rather than
    /// a rebuild — the card must hold still while its wait counts up.
    func updateCompactingElapsed() {
        guard let label = compactingElapsed,
            let compaction = lastState?.compaction, compaction.isRunning
        else { return }
        label.stringValue = CompactionStory.elapsedLine(startedAt: compaction.startedAt)
    }

    /// Disk first, tailnet second: a picture this machine has ever shown comes back in one frame,
    /// and only a genuinely new one crosses the network — then joins the cache. The decode
    /// happens off the main actor, because a large PNG decoded on the UI loop is a visible freeze.
    ///
    /// A picture stays asked-for only while it is on its way. Once it lands the memory cache owns
    /// it, and that cache is shared by every pane and bounded — a picture it lets go is asked for
    /// again from disk when its row next wants it, rather than sitting on an empty frame until the
    /// chat is reopened.
    ///
    /// One whose pixels landed is held (`MediaMisses.hold`): its file going away afterwards is no
    /// reason to take it out of the chat, so opening a picture its agent has cleaned up since never
    /// removes the tile that was pressed. One the server no longer has is drawn from the copy an
    /// earlier build filed, when there is one.
    func fetchImage(_ reference: FileReference, key: String) {
        guard !inFlightImages.contains(key), !refusedImages.contains(key) else { return }
        inFlightImages.insert(key)
        let backend = backend
        Task { [weak self] in
            var data = await Task.detached { ImageDisk.load(reference) }.value
            var isGone = false
            if data == nil {
                do {
                    data = try await PictureBytes.load(reference, from: backend)
                } catch {
                    isGone = MediaMisses.isMissing(error)
                }
                if let fetched = data {
                    await Task.detached { ImageDisk.save(fetched, for: reference) }.value
                }
            }
            if data == nil { data = await Task.detached { ImageDisk.loadOlder(reference) }.value }
            var decoded: DecodedImage?
            if let bytes = data {
                decoded = await Task.detached { ImageStore.decode(bytes) }.value
            }
            guard let self else { return }
            self.inFlightImages.remove(key)
            if isGone { ImageStore.shared.markGone(key) }
            guard let decoded else {
                if isGone, data == nil { MediaMisses.note(reference) }
                guard data != nil else { return }
                WebPicture.refuse(reference)
                self.refusedImages.insert(key)
                self.replaceRows { self.rowHolds($0, key) }
                return
            }
            MediaMisses.hold(reference)
            ImageStore.shared.store(decoded, forKey: key)
            self.replaceRows { self.rowHolds($0, key) }
        }
    }

    func fetchSubagent(_ call: ToolCall) {
        guard let backend, let entry, !inFlightSubagents.contains(call.id) else { return }
        inFlightSubagents.insert(call.id)
        let sessionID = entry.session.id
        Task { [weak self] in
            let agents = (try? await backend.subagents(for: sessionID)) ?? []
            let match = agents.first { $0.toolUseID == call.id }
            let messages: [ChatMessage]
            if let match {
                messages =
                    (try? await backend.subagentMessages(
                        sessionID: sessionID, agentID: match.id)) ?? []
            } else {
                messages = []
            }
            guard let self else { return }
            let rows = TranscriptRow.rows(for: messages, web: self.asksTheWeb)
            let callID = call.id
            self.context.subagentRows[callID] = rows
            self.context.agentFeeds.merge(TurnPictures.feeds(in: messages)) { _, new in new }
            self.replaceRows { $0.kind.spawnedCalls.contains { $0.id == callID } }
        }
    }
}
