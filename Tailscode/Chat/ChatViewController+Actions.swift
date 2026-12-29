import TailscodeCore
import CodingAgentKit
import UIKit

extension ChatViewController {
    /// A question handed to this conversation from somewhere else — a quick ask that minted it, or
    /// one aimed at the chat this device is already looking at.
    ///
    /// It arrives as a decision rather than as words: the quick ask asked the shared grammar what
    /// the text turns out to be before it minted anything, so a command runs here through the
    /// command route instead of reaching the model as the word it was typed as.
    func deliver(_ send: QuickAskSend, attachments: [PromptAttachment]) {
        switch send.kind {
        case .prompt:
            guard isViewLoaded else {
                viewModel.send(send.text, attachments: attachments)
                return
            }
            sendDraft(send.text, attachments: attachments)
        case .command(let command, let arguments):
            SlashRecents.record(command.name)
            keepInHand(attachments)
            viewModel.run(command, arguments: arguments)
        }
    }

    /// Pictures and files that came with a question whose words turned out to be a command. The
    /// command route carries no attachments, so rather than drop them on the way in they are put
    /// where this chat's composer keeps anything else waiting: in hand, for the next message.
    private func keepInHand(_ attachments: [PromptAttachment]) {
        guard !attachments.isEmpty else { return }
        loadViewIfNeeded()
        pendingAttachments.append(contentsOf: attachments)
        updateAttachmentStrip()
    }
}

extension ChatViewController {
    func promptRename() {
        let alert = UIAlertController(
            title: String(localized: "Rename conversation"), message: nil, preferredStyle: .alert)
        alert.addTextField { [weak self] field in
            field.text = self?.viewModel.title
            field.clearButtonMode = .whileEditing
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(
            UIAlertAction(title: String(localized: "Rename"), style: .default) {
                [weak self, weak alert] _ in
            let title = alert?.textFields?.first?.text?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let self, !title.isEmpty, title != self.viewModel.title else { return }
            Task {
                do {
                    try await self.viewModel.rename(to: title)
                    self.title = self.navDisplayTitle
                    Theme.Haptics.success()
                } catch {
                    self.presentToast(String(localized: "Couldn't rename this conversation."))
                }
            }
        })
        present(alert, animated: true)
    }

    func confirmClear() {
        let alert = UIAlertController(
            title: String(localized: "Clear conversation?"),
            message: String(localized: "This starts a fresh conversation on the agent."),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(
            UIAlertAction(title: String(localized: "Clear"), style: .destructive) { [weak self] _ in
            Theme.Haptics.warning()
            self?.viewModel.clearConversation()
        })
        present(alert, animated: true)
    }
}

extension ChatViewController {
    /// What is being typed into an ask, written down as it is typed. The card is rebuilt from the
    /// transcript on every launch, so an answer half-written when the app closed has nowhere else
    /// to live.
    func recordAnswerDrafts(
        _ selection: QuestionCell.Selection, for request: QuestionRequest
    ) {
        for index in request.questions.indices {
            DraftStore.record(
                selection.custom[index] ?? "", for: answerDraftScope(for: request, questionIndex: index))
        }
    }

    func clearAnswerDrafts(for request: QuestionRequest) {
        for index in request.questions.indices {
            DraftStore.clear(answerDraftScope(for: request, questionIndex: index))
        }
    }

    /// What was typed towards a question before the app was closed on it, put back on the card the
    /// question comes back on.
    func restoredSelection(for request: QuestionRequest?) -> QuestionCell.Selection {
        var selection = QuestionCell.Selection()
        guard let request else { return selection }
        for index in request.questions.indices {
            let text = DraftStore.text(for: answerDraftScope(for: request, questionIndex: index))
            if !text.isEmpty { selection.custom[index] = text }
        }
        return selection
    }

    /// The keyboard rising for an answer typed into a card halfway up the transcript would leave
    /// the card under it, so the transcript comes with it.
    func revealPendingCard() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.userScrolledUp = false
            self.scrollToBottom(animated: true)
        }
    }

    @objc func dismissKeyboard() { view.endEditing(true) }

    func forkConversation() {
        Task { @MainActor in
            do {
                let session = try await viewModel.fork()
                let forked = ChatViewModel(
                    backend: viewModel.backend, session: session, contextID: viewModel.contextID,
                    serverName: viewModel.serverName)
                Theme.Haptics.success()
                showConversation(ChatViewController(viewModel: forked))
            } catch {
                presentToast(String(localized: "Couldn't fork this conversation."))
            }
        }
    }
}

extension ChatViewController {
    /// The conversation as a person can read it back: their prompts, the agent's answers, and each
    /// turn's work as Ironwit reads it — its in-short account and counts, or one line per run, one
    /// per workflow, one per agent. Nothing here prints a command, a thought, a tool's output or a
    /// workflow's JSON: those are what the app's brain holds, not what a transcript is for.
    ///
    /// One speaker writes one block per turn rather than one per row, and a file the turn's own
    /// words already name is not written beneath them, because a transcript read later is one
    /// message per turn and one fact once.
    private func transcriptMarkdown() -> String {
        var sheet = TranscriptMarkdown()
        var prompt: String?

        for (index, id) in orderedIDs.enumerated() {
            guard let row = rowsByID[id], !id.hasPrefix("ts:") else { continue }
            if row.role == .user, case .text(let text) = row.content { prompt = text }
            let body: String
            switch row.content {
            case .text(let text):
                body = text
            case .code(let block):
                let fence = block.language ?? ""
                body = "```\(fence)\n\(block.source)\n```"
            case .table(let table):
                body = table.markdown
            case .tableDraft(let draft):
                body = draft.reading
            case .activity(let steps):
                body = ChatTranscriptLines.activity(steps)
            case .brain(let brainRow):
                body = brain.summary(
                    for: brainRow.turnID, prompt: prompt, answer: answer(after: index))
            case .subagent(let card):
                body = ChatTranscriptLines.subagent(card)
            case .workflow(let run):
                body = ChatTranscriptLines.workflow(run, at: workflowNow)
            case .workflowGroup(let group):
                body = ChatTranscriptLines.workflows(group, at: workflowNow)
            case .subagentGroup(let group):
                body = "_" + String(localized: "\(group.total) agents") + "_"
            case .peer(let card):
                body = ChatTranscriptLines.peer(card.run, lead: card.lead)
            case .peerGroup(let group):
                body = "_" + PeerReading.group(group.runs) + "_"
            case .taskBoard(let board):
                body = board.items.map { item in
                    let mark = item.status == .completed ? "x" : " "
                    return "- [\(mark)] \(item.subject)"
                }.joined(separator: "\n")
            case .file(let file), .image(let file):
                guard !sheet.names(file) else { continue }
                body = Self.fileLine(file)
            case .compaction(let row):
                sheet.line(Self.compactionMarkdown(row))
                continue
            case .modelSeam(let seam):
                sheet.line("_\(seam.line)_")
                continue
            case .voice(let voice):
                sheet.line("**" + ([voice.name] + [voice.toWords].compactMap { $0 }).joined(separator: " ") + "**")
                continue
            case .chapterHeading(let heading):
                sheet.line("### \(heading.label): \(heading.title)")
                continue
            case .asker(let task):
                sheet.line("_\(PeerReading.asks(task))_")
                continue
            case .carried(let reading):
                sheet.line("_\(reading.line)_")
                continue
            case .pasted(let paste):
                body = "```\n\(paste.text)\n```"
            case .answerless(let turn):
                body = "_\(turn.title) — \(turn.detail)_"
            case .designBoard(let sighting):
                let reading = DesignCardReading.make(sighting: sighting, board: nil)
                body = "_\(reading.title) — \(reading.detail)_"
            case .failed(let turn):
                body = "_\(turn.title) — \(turn.reason)_"
            case .responseStats, .timestamp, .cleanHolding, .pictureFeed:
                continue
            case .cleanAsking(let asking):
                body = asking.decisions.map(\.question).joined(separator: "\n\n")
            case .linkRail:
                continue
            case .pictures(let files), .videos(let files):
                let kept = files.filter { !sheet.names($0) }
                guard !kept.isEmpty else { continue }
                body = kept.map(Self.fileLine).joined(separator: " ")
            case .note(let line):
                sheet.line("_\(line.text)_")
                continue
            }
            sheet.add(body, from: row.role)
        }
        return sheet.markdown()
    }

    /// "[file: path]": the one way a transcript names a file a turn came back with.
    private static func fileLine(_ file: FileReference) -> String {
        "[file: \(file.path ?? file.filename ?? String(localized: "attachment"))]"
    }

    /// The words a turn ends on, for the account the brain row above them is drawn from: the last
    /// words the agent wrote before the next prompt. A turn still running has none yet.
    private func answer(after index: Int) -> String? {
        guard index + 1 < orderedIDs.count else { return nil }
        var answer: String?
        for id in orderedIDs[(index + 1)...] {
            guard let row = rowsByID[id] else { continue }
            if row.role == .user { break }
            if case .text(let text) = row.content, !text.isEmpty { answer = text }
        }
        return answer
    }

    func copyTranscript() {
        UIPasteboard.general.string = transcriptMarkdown()
        Theme.Haptics.success()
        presentToast(String(localized: "Transcript copied to clipboard."))
    }

    func shareTranscript() {
        let name = navDisplayTitle.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name.isEmpty ? "transcript" : name).md")
        do {
            try transcriptMarkdown().write(to: url, atomically: true, encoding: .utf8)
        } catch {
            presentToast(String(localized: "Couldn't export the transcript."))
            return
        }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        anchorToFace(sheet.popoverPresentationController)
        present(sheet, animated: true)
    }
}
