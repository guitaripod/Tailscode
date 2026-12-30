import TailscodeCore
import CodingAgentKit
import UIKit

extension ChatViewController {
    func configureDataSource() {
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) {
            [weak self] collectionView, indexPath, id in
            guard let self else { return Self.blankCell(collectionView, indexPath) }
            #if DEBUG
                self.providedItems.append(indexPath.item)
            #endif
            let plan = self.cellPlan(for: id)
            let cell = self.makeCell(collectionView, indexPath, id, plan: plan)
            self.noteCellKind(cell, for: id, planned: plan.reuseID)
            (cell as? RowGapCell)?.gapAbove = self.gapAbove(forID: id)
            return cell
        }
    }

    /// The cell plan for one id, read from the same state the provider draws from, so a reconfigure
    /// can be checked against the cell the row already has before UIKit dequeues anything.
    func cellPlan(for id: String) -> TranscriptCellPlan {
        if id.hasPrefix("queued:") || Self.isQueuedLevel(id) || id == Self.queuePausedRowID {
            let display = viewModel.queueDisplay
            if id.hasPrefix("queued:"), let message = display.row(key: id) {
                return .queued(message, display)
            }
            if Self.isQueuedLevel(id),
                let message = display.rows.first(where: { Self.queuedLevelID($0) == id }),
                let face = viewModel.queuedLevelFace(message)
            {
                return .queuedLevel(message, face)
            }
            if id == Self.queuePausedRowID, display.paused { return .queuePaused(display) }
        }
        if id == "thinking" { return .thinking }
        if let live = liveCompaction, live.id == id { return .liveCompaction(live) }
        if id.hasPrefix("pending:"), id.contains(":img"),
            let echo = viewModel.pendingSends.first(where: {
                id.hasPrefix("pending:\($0.id.uuidString):img")
            }),
            let index = Int(id.components(separatedBy: ":img").last ?? ""),
            echo.pictures.indices.contains(index)
        {
            return .pendingPicture(echo, index: index)
        }
        if Self.isPendingStatus(id),
            let send = viewModel.pendingSends.first(where: { Self.pendingStatusID($0.id) == id })
        {
            return .pendingStatus(send)
        }
        if let row = pendingRowsByID[id] { return .pending(row) }
        if id == Self.interruptedRowID, let interrupted { return .interrupted(interrupted) }
        if id == Self.masterCardRowID, let masterCard { return .master(masterCard) }
        if id == Self.retryRowID, let retryStanding { return .retry(retryStanding) }
        if id == Self.revertRowID, let revertBanner { return .revert(revertBanner) }
        if id.hasPrefix("question:"), let pendingQuestion { return .question(pendingQuestion) }
        if id.hasPrefix("permission:"), let pendingPermission { return .permission(pendingPermission) }
        if let row = rowsByID[id] { return .row(row) }
        return .blank
    }

    /// The cell for one row. The air above it is not decided here: the provider hands every cell
    /// the gap `ChatSpacing` computes for its place, so no case below names a number.
    private func makeCell(
        _ collectionView: UICollectionView, _ indexPath: IndexPath, _ id: String,
        plan: TranscriptCellPlan
    ) -> UICollectionViewCell {
        switch plan {
        case .queued(let message, let display):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: TextBubbleCell.reuseID, for: indexPath) as! TextBubbleCell
            let held = self.viewModel.queueHold != nil
                && message.holder == .device
                && display.rows.first { $0.holder == .device }?.id == message.id
            let position = (display.rows.firstIndex { $0.id == message.id } ?? 0) + 1
            var actions: [UIAccessibilityCustomAction] = []
            if message.canEdit {
                actions.append(
                    UIAccessibilityCustomAction(name: String(localized: "Edit")) {
                        [weak self] _ in
                        self?.editQueued(message)
                        return true
                    })
            }
            actions.append(
                UIAccessibilityCustomAction(name: String(localized: "Remove from queue")) {
                    [weak self] _ in
                    Theme.Haptics.warning()
                    self?.viewModel.removeQueued(message)
                    return true
                })
            cell.configureQueued(
                lead: QueueReading.rowLead(message, held: held), media: message.media,
                count: QueueReading.mediaCount(message), words: message.title,
                editing: self.editingQueued == message.id,
                spoken: QueueReading.spoken(message, position: position, of: display.count),
                hint: held
                    ? SendQueueReading.heldHint(reason: self.viewModel.queueHold)
                    : QueueReading.hint(message),
                actions: actions)
            return cell
        case .queuedLevel(let message, let face):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: QueuedLevelCell.reuseID, for: indexPath) as! QueuedLevelCell
            cell.configure(
                rowID: message.id, title: face.label, spoken: face.spoken,
                menu: self.queuedLevelMenu(message, face: face),
                dimmed: self.editingQueued == message.id)
            return cell
        case .queuePaused(let display):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: QueuePausedCell.reuseID, for: indexPath) as! QueuePausedCell
            cell.configure(count: display.count) { [weak self] in
                Theme.Haptics.tap()
                self?.viewModel.resumeQueue()
            }
            return cell
        case .thinking:
            return collectionView.dequeueReusableCell(
                withReuseIdentifier: ThinkingCell.reuseID, for: indexPath)
        case .liveCompaction(let live):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: CompactionCell.reuseID, for: indexPath) as! CompactionCell
            cell.configure(live, onTap: nil)
            return cell
        case .pendingPicture(let echo, let index):
            let attachment = echo.pictures[index]
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ImageBubbleCell.reuseID, for: indexPath) as! ImageBubbleCell
            cell.delegate = self
            cell.configure(
                file: FileReference(
                    path: nil, mime: attachment.mime,
                    url: "pending:\(echo.id.uuidString):\(index)",
                    filename: attachment.filename),
                role: .user, backend: self.viewModel.backend, localData: attachment.data)
            return cell
        case .pendingStatus(let send):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PendingSendCell.reuseID, for: indexPath)
                as! PendingSendCell
            cell.configure(
                send, plan: self.viewModel.resumePlan(for: send.id), delegate: self)
            return cell
        case .pending(let row):
            return self.pendingCell(collectionView, indexPath, row: row)
        case .interrupted(let turn):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: InterruptedTurnCell.reuseID, for: indexPath)
                as! InterruptedTurnCell
            cell.configure(
                turn,
                onResume: { [weak self] in self?.viewModel.resumeInterruptedTurn() },
                onDismiss: { [weak self] in self?.viewModel.dismissInterruptedTurn() })
            return cell
        case .master(let face):
            return masterCardCell(collectionView, indexPath, face: face)
        case .retry(let retry):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ProviderRetryCell.reuseID, for: indexPath)
                as! ProviderRetryCell
            cell.configure(retry) { [weak self] url in self?.openWebLink(url) }
            return cell
        case .revert(let banner):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: RevertBannerCell.reuseID, for: indexPath)
                as! RevertBannerCell
            cell.configure(banner, restoring: self.viewModel.isRestoringRevert) {
                [weak self] in self?.viewModel.restoreRevert()
            }
            return cell
        case .question(let request):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: QuestionCell.reuseID, for: indexPath) as! QuestionCell
            cell.configure(
                request: request,
                selection: self.questionSelection,
                submitted: self.answeredQuestionIDs.contains(request.id),
                onSelectionChanged: { [weak self] selection in
                    guard let self else { return }
                    self.questionSelection = selection
                    self.recordAnswerDrafts(selection, for: request)
                },
                onSubmit: { [weak self] answers in
                    guard let self else { return }
                    guard SteerGate.mayProceed() else {
                        self.viewModel.answerQuestion(request, answers: answers)
                        return
                    }
                    guard self.answeredQuestionIDs.insert(request.id).inserted else { return }
                    self.clearAnswerDrafts(for: request)
                    self.viewModel.answerQuestion(request, answers: answers)
                },
                onEditingBegan: { [weak self] in
                    self?.revealPendingCard()
                },
                onSkip: { [weak self] in
                    guard let self, self.answeredQuestionIDs.insert(request.id).inserted
                    else { return }
                    self.clearAnswerDrafts(for: request)
                    self.viewModel.rejectQuestion(request)
                })
            return cell
        case .permission(let request):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PermissionCell.reuseID, for: indexPath) as! PermissionCell
            cell.configure(
                title: request.toolName.map { String(localized: "Allow \($0)?") }
                    ?? String(localized: "Permission requested"),
                detail: request.title
                    ?? String(localized: "The agent needs your approval to continue.")
            ) { [weak self] decision in
                self?.viewModel.respond(to: request, decision: decision)
            }
            return cell
        case .blank:
            return Self.blankCell(collectionView, indexPath)
        case .row(let row):
            return rowCell(collectionView, indexPath, id, row: row)
        }
    }

    func rowCell(
        _ collectionView: UICollectionView, _ indexPath: IndexPath, _ id: String, row: ChatRow
    ) -> UICollectionViewCell {
        switch row.content {
        case .timestamp(let text):
            return self.bubble(collectionView, indexPath, text, .system, reasoning: false, timestamp: true)
        case .text(let text):
            let fold = row.role == .user ? self.promptFold(text, row: id) : nil
            let cell = self.bubble(
                collectionView, indexPath, fold?.shown ?? text, row.role, reasoning: false,
                cascade: self.cascadeTail(for: id, in: collectionView),
                foldLine: fold?.line, clean: row.clean)
            if let bubble = cell as? TextBubbleCell {
                self.offerCleanToggle(row.clean, on: bubble)
                if row.fromLead { bubble.wearLeadTask() }
                bubble.wearChatLinks(row.chats)
            }
            return cell
        case .code(let block):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: CodeBlockCell.reuseID, for: indexPath) as! CodeBlockCell
            cell.configure(
                block, expanded: self.expandedReasoning.contains(id),
                cascade: self.cascadeTail(for: id, in: collectionView)
            ) {
                [weak self] in self?.toggleReasoning(id)
            }
            return cell
        case .table(let table):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: TableCell.reuseID, for: indexPath) as! TableCell
            cell.configure(table, width: collectionView.bounds.width, key: row.id)
            return cell
        case .tableDraft(let draft):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: TableDraftCell.reuseID, for: indexPath) as! TableDraftCell
            cell.configure(draft)
            return cell
        case .activity(let steps):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ActivityGroupCell.reuseID, for: indexPath)
                as! ActivityGroupCell
            let streaming = self.viewModel.turnIsLive && id == self.streamingActivityID
            let toolTap: ((ToolCall) -> Void)? =
                self.viewModel.supportsSubagents
                ? { [weak self] call in self?.revealSubagent(spawnedBy: call) } : nil
            cell.configure(
                steps: steps, expanded: self.expandedReasoning.contains(id),
                pages: self.stepPages[id] ?? 1,
                streaming: streaming, compact: AppPreferences.compactActivity,
                onToggle: { [weak self] in self?.toggleReasoning(id) },
                onEarlier: { [weak self] in self?.showEarlierSteps(id) },
                onToolTap: toolTap,
                onToolOpen: { [weak self] call in self?.inspect(tool: call) ?? false },
                onLinkTap: { [weak self] url in self?.openWebLink(url) })
            return cell
        case .brain(let brainRow):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: NeuralBrainCell.reuseID, for: indexPath) as! NeuralBrainCell
            cell.configure(brainRow, store: self.brain.store, actions: self.brainActions)
            return cell
        case .workflow(let run):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: WorkflowCardCell.reuseID, for: indexPath)
                as! WorkflowCardCell
            let runID = run.id
            cell.configure(
                run, at: self.workflowNow, expanded: self.expandedReasoning.contains(id),
                onToggle: { [weak self] in self?.toggleWorkflow(id) },
                onAgentTap: { [weak self] agentID in self?.openWorkflowAgent(agentID) },
                onMoreAgents: { [weak self] in self?.presentWorkflowAgents(runID: runID) })
            return cell
        case .subagent(let card):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: SubagentCardCell.reuseID, for: indexPath)
                as! SubagentCardCell
            cell.configure(
                card, pages: self.stepPages[id] ?? 1,
                onToggle: { [weak self] in self?.toggleSubagent(card.agentID) },
                onEarlier: { [weak self] in self?.showEarlierSteps(id) },
                onLinkTap: { [weak self] url in self?.openWebLink(url) })
            return cell
        case .subagentGroup(let group):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: SubagentGroupCell.reuseID, for: indexPath)
                as! SubagentGroupCell
            cell.configure(group) { [weak self] in self?.toggleAgentGroup(group.id) }
            return cell
        case .workflowGroup(let group):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: SubagentGroupCell.reuseID, for: indexPath)
                as! SubagentGroupCell
            cell.configure(group) { [weak self] in self?.toggleWorkflowGroup(group) }
            return cell
        case .peer(let card):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PeerCardCell.reuseID, for: indexPath) as! PeerCardCell
            cell.configure(
                card, now: self.workflowNow, actions: self.peerActions(for: card),
                onLinkTap: { [weak self] url in self?.openWebLink(url) })
            return cell
        case .peerGroup(let group):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PeerGroupCell.reuseID, for: indexPath) as! PeerGroupCell
            cell.configure(group) { [weak self] in self?.togglePeerGroup(group.id) }
            return cell
        case .compaction(let compaction):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: CompactionCell.reuseID, for: indexPath) as! CompactionCell
            cell.configure(compaction) { [weak self] in
                self?.presentCompactionSummary(compaction)
            }
            return cell
        case .chapterHeading(let heading):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ChapterHeadingCell.reuseID, for: indexPath) as! ChapterHeadingCell
            let anchor = row.messageID
            cell.configure(heading) { [weak self] in self?.presentChapters(at: anchor) }
            return cell
        case .modelSeam(let seam):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ModelSeamCell.reuseID, for: indexPath) as! ModelSeamCell
            cell.configure(
                seam,
                chip: ModelBadge.chip(
                    selection: seam.selection, effort: nil, catalog: self.availableModels))
            return cell
        case .voice(let voice):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ChatVoiceCell.reuseID, for: indexPath) as! ChatVoiceCell
            cell.configure(
                voice, own: viewModel.backend.agentType, server: viewModel.contextID, chat: viewModel.session.id,
                onPress: voice.party.guest.map { guest in { [weak self] in self?.speak(to: guest) } })
            return cell
        case .asker(let task):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ChatAskerCell.reuseID, for: indexPath) as! ChatAskerCell
            cell.configure(task) { [weak self] in self?.openLinkedChat(task.session) }
            return cell
        case .carried(let reading):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: CarriedLineCell.reuseID, for: indexPath) as! CarriedLineCell
            cell.configure(reading) { [weak self] in self?.presentCarried(reading) }
            return cell
        case .pasted(let paste):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PastedTextCell.reuseID, for: indexPath) as! PastedTextCell
            cell.configure(paste) { [weak self] in
                self?.present(PastedTextViewController.sheet(paste), animated: true)
            }
            return cell
        case .taskBoard(let board):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: TaskBoardCell.reuseID, for: indexPath) as! TaskBoardCell
            cell.configure(board)
            return cell
        case .designBoard(let sighting):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: DesignBoardCell.reuseID, for: indexPath)
                as! DesignBoardCell
            cell.configure(
                DesignCardReading.make(
                    sighting: sighting, board: self.designBoard(for: sighting, row: row.id))
            ) { [weak self] in self?.openDesign(sighting.source) }
            return cell
        case .file(let file):
            if Self.showsMedia(file, of: row.role), let media = self.namedMediaCell(collectionView, indexPath, file, row: row) {
                return media
            }
            let label = "📎 \(file.filename ?? file.mime ?? String(localized: "attachment"))"
            return self.bubble(collectionView, indexPath, label, row.role, reasoning: false)
        case .image(let file):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ImageBubbleCell.reuseID, for: indexPath) as! ImageBubbleCell
            cell.delegate = self
            cell.onLoaded = { [weak self] in self?.remeasureRow(row.id) }
            cell.configure(file: file, role: row.role, backend: self.viewModel.backend)
            return cell
        case .failed(let turn):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: FailedTurnCell.reuseID, for: indexPath) as! FailedTurnCell
            cell.configure(turn) { [weak self] in self?.retryFailed(turn) }
            return cell
        case .answerless(let turn):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: AnswerlessTurnCell.reuseID, for: indexPath)
                as! AnswerlessTurnCell
            cell.configure(turn) { [weak self] in self?.askAgain(turn) }
            return cell
        case .responseStats(let stats):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ResponseStatsCell.reuseID, for: indexPath)
                as! ResponseStatsCell
            cell.configure(stats)
            return cell
        case .cleanHolding(let holding):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: CleanHoldingCell.reuseID, for: indexPath) as! CleanHoldingCell
            cell.configure(holding)
            return cell
        case .cleanAsking(let asking):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: CleanAskingCell.reuseID, for: indexPath) as! CleanAskingCell
            cell.configure(
                asking,
                onPick: { [weak self] question, answer in self?.pickClean(asking, question: question, answer: answer) },
                onSend: { [weak self] in self?.sendCleanPicks(asking) },
                onYourCall: { [weak self] in self?.sendCleanYourCall(asking) })
            return cell
        case .linkRail(let run):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: LinkRailCell.reuseID, for: indexPath) as! LinkRailCell
            cell.configure(
                run, opened: railExpansion.isOpen(row.id),
                onToggle: { [weak self] in self?.toggleRail(row.id) },
                onOpen: { [weak self] url in self?.openWebLink(url) })
            return cell
        case .pictures(let files):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PictureGalleryCell.reuseID, for: indexPath)
                as! PictureGalleryCell
            cell.delegate = self
            cell.onResized = { [weak self] in self?.remeasureRow(row.id) }
            cell.configure(files: files, backend: viewModel.backend)
            return cell
        case .videos(let files):
            return videoStripCell(collectionView, indexPath, files, row: row)
        case .pictureFeed(let line):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PictureFeedLineCell.reuseID, for: indexPath) as! PictureFeedLineCell
            cell.configure(line, backend: viewModel.backend) { [weak self] in self?.openPictureFeed(line.turn) }
            return cell
        case .note(let line):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: TranscriptNoteCell.reuseID, for: indexPath)
                as! TranscriptNoteCell
            cell.configure(line)
            return cell
        }
    }

    /// Diffable providers must return dequeued cells; a raw
    /// `UICollectionViewCell()` throws NSInternalInconsistencyException when
    /// a row's backing state vanished between snapshot applies.
    private static func blankCell(
        _ collectionView: UICollectionView, _ indexPath: IndexPath
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: TextBubbleCell.reuseID, for: indexPath) as! TextBubbleCell
        cell.configure(text: "", role: .system, reasoning: false)
        return cell
    }

    /// The wave writes the chat's own list only; any other list shows the words as they stand.
    private func cascadeTail(for id: String, in list: UICollectionView) -> CascadeTail? {
        list === collectionView ? cascade.tail(for: id, traits: traitCollection) : nil
    }

    func bubble(
        _ collectionView: UICollectionView, _ indexPath: IndexPath, _ text: String,
        _ role: MessageRole, reasoning: Bool, timestamp: Bool = false,
        cascade: CascadeTail? = nil, foldLine: (words: String, address: URL)? = nil,
        clean: CleanBar? = nil
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: TextBubbleCell.reuseID, for: indexPath) as! TextBubbleCell
        cell.configure(
            text: text, role: role, reasoning: reasoning, timestamp: timestamp, cascade: cascade,
            foldLine: foldLine, clean: clean)
        cell.accessibilityCustomActions = nil
        cell.linkDelegate = self
        return cell
    }

    /// A held send's words or paste card, drawn by the cells the server's own rows use so the
    /// echo replacing them is the same shape; only a send that did not go wears a different ink.
    func pendingCell(
        _ collectionView: UICollectionView, _ indexPath: IndexPath, row: ChatRow
    ) -> UICollectionViewCell {
        let send = viewModel.pendingSends.first { row.messageID == "pending:\($0.id.uuidString)" }
        switch row.content {
        case .timestamp(let text):
            return bubble(collectionView, indexPath, text, .system, reasoning: false, timestamp: true)
        case .pasted(let paste):
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: PastedTextCell.reuseID, for: indexPath) as! PastedTextCell
            cell.configure(paste) { [weak self] in
                self?.present(PastedTextViewController.sheet(paste), animated: true)
            }
            return cell
        case .text(let text):
            let fold = promptFold(text, row: row.id)
            let cell = bubble(
                collectionView, indexPath, fold?.shown ?? text, .user, reasoning: false,
                foldLine: fold?.line)
            if let bubble = cell as? TextBubbleCell, let send {
                bubble.paintSendInk(PendingSendReading.ink(send))
            }
            return cell
        default:
            return Self.blankCell(collectionView, indexPath)
        }
    }
}

