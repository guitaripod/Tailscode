import CodingAgentKit
import Foundation
import TailscodeCore
import UIKit

/// Which chat a transcript is, and the screen it is read on, for Clean: `off` draws every word
/// as written, which is what a bench and a check build.
struct CleanContext {
    let chat: String?
    let surface: CleanSurface
    let isOn: Bool
    /// Whether the chat was promised to stay on this device: no model elsewhere tidies it and
    /// nothing it names is fetched from the web.
    var staysHere = false

    static let off = CleanContext(chat: nil, surface: .regular, isOn: false)
}

/// Builds transcript rows from messages — pure mapping, no view ownership.
enum ChatRowBuilder {
    /// - Parameter turnOpen: whether the conversation is mid-turn — needed because a backend that
    ///   stamps nothing on the record itself (the Claude bridge) leaves every message reading
    ///   `isStreaming == false`, whether the turn that wrote it is still open or not. Only the
    ///   conversation knows that (`MessageSegment.isSealed`).
    /// - Parameter seams: where the answering model changed, keyed by the answer that follows
    ///   the change (`ModelSeamTracker`), so a settled answer costs a lookup here and nothing more.
    /// - Parameter modelName: the display name the client already shows for a model, for a note
    ///   that names one; nil when the catalog does not know it, which reads as the model's id.
    static func makeRows(
        from messages: [ChatMessage], agents: ChatViewController.SubagentPlacement,
        runs: [String: WorkflowRun] = [:], turnOpen: Bool = false, memo: SegmentRowMemo? = nil,
        brains: BrainLayout = .none, seams: [String: ModelSwitch] = [:],
        headings: [String: ChapterHeading] = [:],
        modelName: (ModelSelection) -> String? = { _ in nil },
        clean: CleanContext = .off
    ) -> [ChatRow] {
        defer { memo?.sweep() }
        let scans = memo?.scans ?? TranscriptScans()
        let (board, boardCallID) = scans.board(in: messages)
        let messages =
            clean.staysHere ? messages : MediaMentions.expanded(messages, turnOpen: turnOpen, scans: scans)
        let reading =
            clean.isOn
            ? CleanReading.of(
                messages, chat: clean.chat, surface: clean.surface, turnOpen: turnOpen, staysHere: clean.staysHere,
                scans: scans)
            : .off
        let eligible = reading.eligible
        let updates = reading.updates
        var rows: [ChatRow] = []
        var lastDate: Date?
        var seenMessageIDs = Set<String>()
        var pendingUnattached = agents.unattached
        let openedUnattached = agents.unattached.filter(\.expanded)
        let folded =
            runs.count >= WorkflowGroup.fewest
            ? TurnWorkflowGathering.groups(in: messages, scans: scans) : [:]
        var placedGroups = Set<String>()
        memo?.claim(Set(agents.byToolUse.keys).union(runs.keys).union(agents.peers.byCall.keys))
        let statsEnabled = ResponseStatsSetting.isEnabled
        let writing = messages.last?.id
        var lastPrompt: ChatMessage?
        var brain: BrainLayout.Turn?
        var workReportedBack = false
        let pictures = TurnPictures.read(in: messages, turnOpen: turnOpen, scans: scans)
        let unshown = pictures.unshown
        var sighting = TurnPictureGathering.Sighting()
        for message in messages {
            guard seenMessageIDs.insert(message.id).inserted else { continue }
            defer {
                if message.role == .user { lastPrompt = message }
                if let line = pictures.lines[message.id] {
                    rows.append(
                        ChatRow(
                            id: line.key, messageID: message.id, role: .assistant, content: .pictureFeed(line)))
                }
            }
            switch message.role {
            case .user:
                brain = nil
                workReportedBack = false
            case .assistant:
                if workReportedBack { brain = nil }
                workReportedBack = false
                if brain == nil, !brains.isEmpty { brain = brains.turn(startingAt: message.id) }
            case .system:
                if message.opensHarnessTurn { workReportedBack = true }
            }
            if updates.hidden.contains(message.id) { continue }
            if message.role == .user, let heading = headings[message.id] {
                rows.append(ChatRow(
                    id: "chapter:\(message.id)", messageID: message.id, role: .system,
                    content: .chapterHeading(heading)))
            }
            let leading = rows.count
            /// The time this message wears if it is the one that opens a gap, made when it turns
            /// out to be: writing a date for every message on every arrival, to throw almost all
            /// of them away, was most of what composing a long transcript cost a token.
            let stamp: () -> ChatRow? = {
                guard let previous = lastDate,
                    message.createdAt.timeIntervalSince(previous) > Self.stampGap
                else { return nil }
                return ChatRow(
                    id: "ts:\(message.id)", messageID: message.id, role: .system,
                    content: .timestamp(
                        memo?.stamps.words(for: message.createdAt) ?? Self.relativeTimestamp(message.createdAt)))
            }
            if let seam = seams[message.id] {
                rows.append(ChatRow(
                    id: "\(message.id):seam", messageID: message.id, role: .system,
                    content: .modelSeam(seam)))
            }
            let contentStart = rows.count
            if let bar = updates.bars[message.id] {
                rows.append(
                    ChatRow(id: "\(message.id):updates", messageID: message.id, role: message.role, content: .cleanBar(bar)))
            }
            /// A time is put above what a message draws where it stays, and a message the brain took
            /// whole draws nothing, as does one whose pictures were only looked at or gather up
            /// under the turn's card: a stamp left standing there is a date over an empty gap, and
            /// the next stamp is measured from what the reader can see, not from the hidden message.
            func datedBySightedRows() {
                let marks = rows[contentStart...].lazy
                    .filter { !Self.isUnshown($0, among: unshown) }.map(Self.pictureMark)
                guard sighting.stays(marks) else { return }
                if let made = stamp() { rows.insert(made, at: leading) }
                lastDate = max(message.createdAt, lastDate ?? .distantPast)
            }
            let context = SegmentRowMemo.MessageContext(
                promptID: lastPrompt?.id, promptAt: lastPrompt?.createdAt,
                stats: statsEnabled,
                brainAnchor: brain.flatMap { $0.anchorMessageID == message.id ? $0.anchor : nil },
                brainKept: brain?.outline.keptStamp,
                brainShowsRows: brain?.row.showsRows ?? false,
                clean: reading.stamp(of: message))
            let settled = !message.isStreaming && message.id != writing
            if settled,
                let cached = memo?.rows(
                    forMessage: message, context: context, cards: agents.byToolUse, brain: brain?.row)
            {
                rows.append(contentsOf: cached)
                datedBySightedRows()
                continue
            }
            let answers = clean.isOn ? Set(CleanTranscript.answerKeys(of: message)) : []
            let firstRow = rows.count
            var plain = settled
            var toolIDs: [String] = []
            var cards: [String: SubagentCard] = [:]
            var steps: [ActivityStep] = []
            var activityRuns = 0

            /// A run of work is named by its place in the message, not by the part that happens to
            /// open it. Which part opens a run is decided by what gets pulled out of it — a
            /// subagent card, the folded board, a workflow — and every one of those arrives from a
            /// poll seconds after the content settled. Named by its first part, the run therefore
            /// re-identifies the moment a card lands: a delete and an insert rather than a repaint,
            /// which blinks the group out and silently collapses it if the reader had it open. Its
            /// ordinal only changes when the message actually grows another run.
            ///
            /// Which is only true while every boundary that exists stays where it is, and the
            /// board's used to move: the card hangs off the newest board call, so a fresh one
            /// handed the previous call back to the steps, dissolved the boundary it had made and
            /// merged the run after it into the run before — the reader's open run deleted mid-turn
            /// by a plan update. So the boundary belongs to the *position before a board call*
            /// rather than to the call that currently wears the card: every board call ends the run
            /// it interrupted, and a call that has stopped being the anchor simply opens the run
            /// that follows as the one-line tool row it always was. An empty part is not a part:
            /// text with nothing in it yet ends no run, the way empty reasoning already ended
            /// none, so the only runs that ever come to sit side by side are the ones a board
            /// call parted.
            func flushActivity() {
                guard !steps.isEmpty else { return }
                rows.append(
                    ChatRow(
                        id: "\(message.id):activity:\(activityRuns)", messageID: message.id,
                        role: message.role, content: .activity(steps)))
                activityRuns += 1
                steps = []
            }

            for part in message.parts {
                let id = "\(message.id):\(part.id)"
                if let turn = brain {
                    if turn.anchor == id {
                        flushActivity()
                        rows.append(
                            ChatRow(
                                id: NeuralOpenPolicy.rowID(turnID: turn.id), messageID: message.id,
                                role: .assistant, content: .brain(turn.row)))
                    }
                    if brains.hides(id, in: turn) { continue }
                }
                switch part.kind {
                case .reasoning(let text):
                    if text.isEmpty { continue }
                    steps.append(.reasoning(text))
                case .tool(let call):
                    toolIDs.append(call.id)
                    if ToolKinds.kind(of: call) == .workflow { plain = false }
                    if PeerSeat.folds(call) { continue }
                    if let seated = agents.peers.byCall[call.id] {
                        plain = false
                        flushActivity()
                        rows.append(
                            contentsOf: Self.peerRows(
                                seated, groupID: call.id, agents: agents, messageID: message.id, role: message.role))
                        continue
                    }
                    if var card = agents.byToolUse[call.id] {
                        cards[call.id] = card
                        flushActivity()
                        card.spawnSummary = memo.map { $0.answer(of: call) } ?? call.agentAnswer
                        rows.append(
                            ChatRow(
                                id: "agent:\(card.agentID)", messageID: message.id,
                                role: message.role, content: .subagent(card)))
                        continue
                    }
                    if !board.isEmpty, TaskBoard.isBoardCall(call.name) {
                        plain = false
                        flushActivity()
                        if call.id == boardCallID {
                            rows.append(
                                ChatRow(
                                    id: Self.boardKey, messageID: message.id,
                                    role: message.role, content: .taskBoard(board)))
                        }
                        continue
                    }
                    if let sighting = DesignReading.sighting(of: call, in: message) {
                        plain = false
                        flushActivity()
                        rows.append(
                            ChatRow(
                                id: "design:\(call.id)", messageID: message.id,
                                role: message.role, content: .designBoard(sighting)))
                        continue
                    }
                    if let run = runs[call.id] {
                        plain = false
                        flushActivity()
                        if let group = folded[call.id] {
                            if placedGroups.insert(group.id).inserted {
                                rows.append(
                                    contentsOf: Self.workflowRows(
                                        group, runs: runs, openedAgents: openedUnattached,
                                        messageID: message.id, role: message.role, agents: agents))
                            }
                        } else {
                            rows.append(
                                contentsOf: Self.workflowRows(
                                    run, openedAgents: openedUnattached, messageID: message.id,
                                    role: message.role))
                        }
                        pendingUnattached = []
                        continue
                    }
                    steps.append(.tool(call))
                    if ToolKinds.kind(of: call) == .workflow, !pendingUnattached.isEmpty {
                        flushActivity()
                        rows.append(
                            contentsOf: Self.agentRows(
                                pendingUnattached, groupID: call.id, messageID: message.id,
                                role: message.role, expandedGroups: agents.expandedGroups))
                        pendingUnattached = []
                    }
                case .text(let written):
                    if written.isEmpty { continue }
                    let sealed = MessageSegment.isSealed(
                        streaming: message.isStreaming, isNewest: message.id == writing,
                        turnOpen: turnOpen)
                    let cleaned = message.role == .user || !clean.isOn
                        ? nil
                        : CleanTranscript.shown(
                            written, key: id, chat: clean.chat, surface: clean.surface,
                            isAnswer: answers.contains(id), sealed: sealed, eligible: eligible.contains(id),
                            staysHere: clean.staysHere)
                    if let holding = cleaned?.holding {
                        flushActivity()
                        rows.append(
                            ChatRow(
                                id: "\(id):holding", messageID: message.id, role: message.role,
                                content: .cleanHolding(holding)))
                        continue
                    }
                    if let cleaned, cleaned.text.isEmpty, cleaned.decisions.isEmpty { continue }
                    let text = cleaned?.text ?? written
                    flushActivity()
                    if message.role == .user {
                        var shown = text
                        if lastPrompt == nil, let carried = CarryMark.split(text) {
                            rows.append(
                                ChatRow(
                                    id: "\(id):carried", messageID: message.id, role: .system,
                                    content: .carried(carried.reading)))
                            shown = carried.rest
                        }
                        let (interrupted, remainder) = Self.strippedInterruption(shown)
                        if interrupted {
                            rows.append(
                                ChatRow(
                                    id: "\(id):interrupted", messageID: message.id,
                                    role: .system,
                                    content: .timestamp(String(localized: "interrupted"))))
                        }
                        if !remainder.isEmpty {
                            rows.append(
                                contentsOf: Self.promptRows(
                                    remainder, id: id, messageID: message.id))
                        }
                    } else {
                        if !text.isEmpty {
                            let split = {
                                Self.segmentRows(
                                    text, id: id, messageID: message.id, role: message.role,
                                    sealed: sealed, pictures: LinkEmbedsSetting.isEnabled(staysHere: clean.staysHere))
                            }
                            let start = rows.count
                            rows.append(
                                contentsOf: memo?.rows(
                                    for: id, text: text, role: message.role, sealed: sealed,
                                    split: split) ?? split())
                            if cleaned?.write == true {
                                for index in start..<rows.count where rows[index].streamedText != nil {
                                    rows[index].writesCleaned = true
                                }
                            }
                        }
                        if let bar = cleaned?.bar, !Self.markLastWords(&rows, with: bar, of: id) {
                            rows.append(
                                ChatRow(
                                    id: "\(id):clean", messageID: message.id, role: message.role,
                                    content: .cleanBar(bar)))
                        }
                        if let cleaned, let asking = reading.asking(cleaned, key: id) {
                            rows.append(
                                ChatRow(
                                    id: "\(id):asking", messageID: message.id, role: message.role,
                                    content: .cleanAsking(asking)))
                        }
                    }
                case .file(let file):
                    flushActivity()
                    rows.append(
                        ChatRow(
                            id: id, messageID: message.id, role: message.role,
                            content: file.isImage ? .image(file) : .file(file)))
                case .compaction(let compaction):
                    flushActivity()
                    rows.append(
                        ChatRow(
                            id: id, messageID: message.id, role: .system,
                            content: .compaction(
                                CompactionRow(id: id, state: .done(compaction)))))
                case .note(let note):
                    plain = false
                    flushActivity()
                    rows.append(
                        ChatRow(
                            id: id, messageID: message.id, role: .system,
                            content: .note(TranscriptNoteReading.read(note, modelName: modelName))))
                case .unknown:
                    continue
                }
            }
            flushActivity()
            if let failed = FailedTurnReading.read(message, prompt: lastPrompt) {
                rows.append(ChatRow(
                    id: "\(message.id):error", messageID: message.id, role: message.role,
                    content: .failed(failed)))
            }
            if let answerless = AnswerlessTurnReading.read(message, prompt: lastPrompt) {
                rows.append(ChatRow(
                    id: "\(message.id):answerless", messageID: message.id, role: message.role,
                    content: .answerless(answerless)))
            }
            EffortCostLedger.shared.note(message)
            if statsEnabled,
                let stats = ResponseStats(turn: message, promptedAt: lastPrompt?.createdAt)
            {
                rows.append(ChatRow(
                    id: "\(message.id):stats", messageID: message.id, role: message.role,
                    content: .responseStats(stats)))
            }
            if plain {
                memo?.keep(
                    message: message, context: context, toolIDs: toolIDs, cards: cards,
                    rows: Array(rows[firstRow...]))
            }
            datedBySightedRows()
        }
        rows.append(
            contentsOf: Self.agentRows(
                Self.dockable(pendingUnattached), groupID: "session", messageID: "agents",
                role: .assistant,
                expandedGroups: agents.expandedGroups))
        rows.append(
            contentsOf: Self.peerRows(
                agents.peers.unseated, groupID: "session", agents: agents, messageID: "peers", role: .assistant))
        #if DEBUG
            rows.append(contentsOf: Self.stagedRuleRows())
            if let staged = CleanHolding.staged {
                rows.append(
                    ChatRow(
                        id: staged.key, messageID: staged.key, role: .assistant, content: .cleanHolding(staged)))
            }
        #endif
        #if DEBUG
            let t0 = ContinuousClock.now
        #endif
        let fused = fuseActivity(
            unshown.isEmpty ? rows : rows.filter { !Self.isUnshown($0, among: unshown) })
        #if DEBUG
            let t1 = ContinuousClock.now
        #endif
        let railed =
            LinkEmbedsSetting.isEnabled(staysHere: clean.staysHere)
            ? dockRails(fused, turnOpen: turnOpen, memo: memo) : fused
        #if DEBUG
            let t2 = ContinuousClock.now
        #endif
        let docked = dockVideos(dockPictures(TurnPictureGathering.gathered(railed, mark: Self.pictureMark)))
        #if DEBUG
            let t3 = ContinuousClock.now
            BuilderTimings.fuse += Self.ms(t1 - t0)
            BuilderTimings.rails += Self.ms(t2 - t1)
            BuilderTimings.pictures += Self.ms(t3 - t2)
        #endif
        return docked
    }

    #if DEBUG
        enum BuilderTimings {
            nonisolated(unsafe) static var fuse = 0.0
            nonisolated(unsafe) static var rails = 0.0
            nonisolated(unsafe) static var pictures = 0.0
        }

        static func ms(_ duration: Duration) -> Double {
            Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
        }
    #endif

    #if DEBUG
        /// `TAILSCODE_DEBUG_RULE=1` ends the transcript with a paragraph, a markdown rule and
        /// another paragraph, so the rule can be photographed at any width and type size without
        /// putting one in the demo world.
        static func stagedRuleRows() -> [ChatRow] {
            guard ProcessInfo.processInfo.environment["TAILSCODE_DEBUG_RULE"] != nil else {
                return []
            }
            let words =
                "Above the rule.\n\n---\n\nBelow the rule, a sentence long enough to wrap at any "
                + "width, so the line can be judged against the words it divides."
            return [
                ChatRow(
                    id: "debug:rule", messageID: "debug:rule", role: .assistant, content: .text(words))
            ]
        }
    #endif

    /// Whether a row is part of the flow of an answer, which is what a link rail's run is made
    /// of: prose and the blocks set in it, the pictures it shows by their web addresses among them.
    /// A tool, a picture of the agent's own, a seam or another speaker ends the run, and the rail
    /// arrives where it ends.
    private static func isRunRow(_ row: ChatRow) -> Bool {
        guard row.role == .assistant else { return false }
        switch row.content {
        case .text, .code, .table, .tableDraft: return true
        case .image(let file): return WebPicture.address(of: file) != nil
        default: return false
        }
    }

    /// Docks one rail after each settled run of prose that mentioned an address. A run is
    /// settled once something follows it or the turn has ended (`LinkRailPolicy.isSettled`), so a
    /// streaming answer never carries a rail that its own growth would keep pushing down. The rail's
    /// identity is its run's last row, which does not change while the answer goes on growing
    /// elsewhere, and the addresses are read through the memo so a rebuild per token does not scan
    /// the whole conversation for them.
    private static func dockRails(
        _ rows: [ChatRow], turnOpen: Bool, memo: SegmentRowMemo?
    ) -> [ChatRow] {
        var docked: [ChatRow] = []
        docked.reserveCapacity(rows.count)
        var run: [ChatRow] = []
        let finalID = rows.last?.id

        func close(followed: Bool) {
            defer { run = [] }
            guard let last = run.last else { return }
            let live = turnOpen && last.id == finalID
            let settled = LinkRailPolicy.isSettled(
                lastRowIsLive: live, followedByFurniture: followed, turnIsOpen: turnOpen)
            guard settled else { return }
            let found = run.compactMap { row -> [String]? in
                guard case .text(let text) = row.content else { return nil }
                return memo?.addresses(forRow: row.id, text: text, growing: false)
                    ?? LinkEmbedPolicy.candidates(in: text)
            }
            let urls = LinkRailPolicy.addresses(gathering: found, enabled: true, settled: true)
            guard !urls.isEmpty else { return }
            docked.append(
                ChatRow(
                    id: "\(last.id):rail", messageID: last.messageID, role: last.role,
                    content: .linkRail(LinkRailRun(addresses: urls))))
        }

        for row in rows {
            if isRunRow(row) {
                run.append(row)
            } else {
                close(followed: true)
            }
            docked.append(row)
        }
        close(followed: false)
        return docked
    }

    /// Whether a row is a picture the agent only looked at (`PictureShowing`): drawn nowhere, so a
    /// turn's strip holds what the agent showed and not every screenshot it checked its work on.
    private static func isUnshown(_ row: ChatRow, among unshown: Set<String>) -> Bool {
        guard row.role != .user, case .image = row.content else { return false }
        return unshown.contains(row.id)
    }

    /// What a row is to the gathering of a turn's pictures: the turn's card, a picture the agent
    /// made, the person's own words or files that end a turn, or anything else. A picture from the
    /// web belongs to the words around it and stays among them.
    private static func pictureMark(_ row: ChatRow) -> TurnPictureGathering.Mark {
        if row.role == .user { return .boundary }
        switch row.content {
        case .brain: return .card
        case .image(let file): return WebPicture.address(of: file) == nil ? .picture : .other
        case .file: return agentVideo(row) == nil ? .other : .video
        case .pictureFeed: return .rest
        default: return .other
        }
    }

    /// The video a row of the agent's draws, or nil for any other row and for one whose file is known
    /// to be gone, which stays the line that says so.
    private static func agentVideo(_ row: ChatRow) -> FileReference? {
        guard row.role == .assistant, case .file(let file) = row.content, MediaKind.of(file) == .video else {
            return nil
        }
        return file
    }

    /// Gathers consecutive videos the agent made into one strip, named after the first.
    private static func dockVideos(_ rows: [ChatRow]) -> [ChatRow] {
        VideoStrip.folded(rows, video: agentVideo) { first, files in
            ChatRow(id: first.id, messageID: first.messageID, role: first.role, content: .videos(files))
        }
    }

    /// Gathers consecutive pictures the agent made into one row, named after the first, so a
    /// second picture arriving changes a row rather than adding one. What a person sent keeps its
    /// own small bubble.
    private static func dockPictures(_ rows: [ChatRow]) -> [ChatRow] {
        var docked: [ChatRow] = []
        docked.reserveCapacity(rows.count)
        var strip: [(row: ChatRow, file: FileReference)] = []

        func flush() {
            defer { strip = [] }
            guard let first = strip.first else { return }
            docked.append(
                ChatRow(
                    id: first.row.id, messageID: first.row.messageID, role: first.row.role,
                    content: .pictures(strip.map(\.file))))
        }

        for row in rows {
            if case .image(let file) = row.content, row.role != .user {
                strip.append((row, file))
                continue
            }
            flush()
            docked.append(row)
        }
        flush()
        return docked
    }

    /// One row per block of an answer, named by the block's *place* in it — always, even while the
    /// message is still a single paragraph of prose.
    ///
    /// Naming a lone segment after the part it came from looks tidier and is a bug. `split` answers
    /// one prose segment until the first fence or table line lands and two the moment it does, so
    /// the same paragraph re-identifies from `msg:part` to `msg:part:seg0` inside one arrival. The
    /// snapshot reads that as a delete and two inserts: the cell holding the answer is destroyed
    /// and re-measured mid-sentence, and the wave loses the row it was writing into and hands its
    /// replacement the whole text at once — the reveal snaps to the end and starts again on an
    /// empty code block. The index is the one name a paragraph keeps while everything after it
    /// grows. Both desktops have always built it unconditionally; this client was the outlier.
    /// Hangs a tidied reply's Clean mark on its last run of prose, even when code or a table follows
    /// it, so the mark costs no line of its own. A reply with no prose, and a bar offering a fuller
    /// stop, keep the line, since a glyph cannot carry the offer.
    private static func markLastWords(_ rows: inout [ChatRow], with bar: CleanBar, of id: String) -> Bool {
        guard CleanMark.fits(bar),
            let last = rows.indices.reversed().prefix(while: { rows[$0].id.hasPrefix("\(id):seg") }).first(where: {
                if case .text = rows[$0].content { return true } else { return false }
            })
        else { return false }
        rows[last].clean = bar
        return true
    }

    private static func segmentRows(
        _ text: String, id: String, messageID: String, role: MessageRole, sealed: Bool, pictures: Bool
    ) -> [ChatRow] {
        var rows: [ChatRow] = []
        let segments = MessageSegment.blocks(text, sealed: sealed, pictures: pictures)
        for (index, segment) in segments.enumerated() {
            let tableID = "\(id):seg\(index)"
            var content = segment.chatContent
            var rowID = tableID
            if case .table(let table) = content,
                TableDraft.isGrowing(segment: index, of: segments.count, sealed: sealed)
            {
                content = .tableDraft(TableDraft(table, key: tableID))
                rowID = tableID + Self.growingTableSuffix
            }
            if case .picture(let file) = segment {
                rowID = WebPicture.rowKey(file, under: "\(id):seg")
            }
            rows.append(
                ChatRow(
                    id: rowID, messageID: messageID, role: role, content: content))
        }
        return rows
    }

    /// The row id a table being written carries, so the card standing in for it and the finished
    /// table are two items rather than one.
    ///
    /// A diffable snapshot updates an item by reconfiguring it in place, and UIKit refuses a
    /// reconfigure that would hand an item a cell of another kind than the one already standing for
    /// it — which is exactly what the moment a table lands is: the row that wore the draft card now
    /// wants the table cell. Two identities make that arrival the delete and insert it always
    /// really was: the card was never the table, it was standing where the table would be.
    private static let growingTableSuffix = ":growing"

    /// There is only ever one board in a conversation, so it can simply say so.
    static let boardKey = "board"

    /// A person's message as rows: their words as the bubble, and each long paste folded to a card
    /// under them. The roster, task header and results the bridge wrote around the words for peers
    /// are not the person's and are left out, a chat they named is its title, and a question from
    /// another of their chats stands under who asks it. The first row of words keeps the message's
    /// own id, so a message that never held a paste keeps the identity it always had.
    static func promptRows(_ written: String, id: String, messageID: String) -> [ChatRow] {
        let peers = PeerMark.mayHold(written) ? PeerMark.split(written) : nil
        let text = peers?.words ?? written
        if let task = peers?.task {
            var row = ChatRow(id: id, messageID: messageID, role: .user, content: .text(text))
            row.fromLead = true
            guard task.isAsk else { return [row] }
            return [ChatRow(id: id + ":asks", messageID: messageID, role: .assistant, content: .asker(task)), row]
        }
        let roster = peers?.roster ?? []
        func words(_ said: String, id: String) -> ChatRow {
            let linked = PeerMark.linked(said, roster: roster)
            var row = ChatRow(id: id, messageID: messageID, role: .user, content: .text(linked.words))
            row.chats = linked.chats
            return row
        }
        guard PasteFold.mayHold(text) else { return [words(text, id: id)] }
        let reading = PasteFold.split(text, id: id)
        guard reading.isFolded else { return [words(text, id: id)] }
        return reading.pieces.enumerated().map { index, piece in
            let pieceID = index == 0 ? id : "\(id):f\(index)"
            switch piece {
            case .words(let said):
                return words(said, id: pieceID)
            case .paste(let paste):
                return ChatRow(
                    id: pieceID, messageID: messageID, role: .user, content: .pasted(paste))
            }
        }
    }

    static func strippedInterruption(_ text: String) -> (interrupted: Bool, remainder: String) {
        guard text.hasPrefix("[Request interrupted") else { return (false, text) }
        guard let close = text.firstIndex(of: "]") else { return (true, "") }
        let remainder = String(text[text.index(after: close)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (true, remainder)
    }

    static let inlineAgentLimit = 3

    /// The cards that may ask for room under the last message: only an agent that is out now. A
    /// card's `isActive` is already read against the work that holds it, so a finished agent with
    /// no spawning call in the loaded transcript waits behind the list instead of docking.
    static func dockable(_ cards: [SubagentCard]) -> [SubagentCard] {
        cards.filter(\.isActive)
    }



    /// The row one run's card is, which is also the name its card is opened under.
    static func workflowRowID(_ callID: String) -> String { "workflow:\(callID)" }

    /// One run as its card, with the agents someone opened from it right under it.
    private static func workflowRows(
        _ run: WorkflowRun, openedAgents: [SubagentCard], messageID: String, role: MessageRole
    ) -> [ChatRow] {
        [
            ChatRow(
                id: workflowRowID(run.id), messageID: messageID, role: role, content: .workflow(run))
        ] + openedAgentRows(of: run, among: openedAgents, messageID: messageID, role: role)
    }

    /// A turn's finished runs as the one line they rest in, and their cards under it while it is
    /// open. A run whose card, or one of whose agents, is open holds the line open, so a card being
    /// read is not folded out of sight because its run ended.
    private static func workflowRows(
        _ group: WorkflowGroup, runs: [String: WorkflowRun], openedAgents: [SubagentCard],
        messageID: String, role: MessageRole, agents: ChatViewController.SubagentPlacement
    ) -> [ChatRow] {
        let members = group.callIDs.compactMap { runs[$0] }
        let cards = members.flatMap {
            workflowRows($0, openedAgents: openedAgents, messageID: messageID, role: role)
        }
        let expanded =
            agents.expandedGroups.contains(group.id) || cards.count > members.count
            || members.contains { agents.openWorkflows.contains(workflowRowID($0.id)) }
        let line = ChatRow(
            id: group.id, messageID: messageID, role: role,
            content: .workflowGroup(
                WorkflowGroupRow(group: group, runs: members, expanded: expanded)))
        return expanded ? [line] + cards : [line]
    }

    /// The agents of a workflow someone opened, each as its own card right under the run's card.
    ///
    /// The run's card holds its agents as rows, so a workflow agent has no card of its own in the
    /// transcript — and opening one from the card or from the run's roster looked for a card that
    /// was never there and said the agent had not reported in. An opened agent gets one, under the
    /// card that ran it, for as long as it stays open.
    static func openedAgentRows(
        of run: WorkflowRun, among opened: [SubagentCard], messageID: String, role: MessageRole
    ) -> [ChatRow] {
        guard !opened.isEmpty else { return [] }
        let members = Set(run.agents.map(\.id))
        return opened.filter { members.contains($0.agentID) }.map { card in
            ChatRow(
                id: "agent:\(card.agentID)", messageID: messageID, role: role,
                content: .subagent(card))
        }
    }

    /// The cards for the runs one call started, in the order it started them. Past three they
    /// fold behind a group row, and a run that waits for the person floats out of it, because a
    /// decision is never hidden (docs/model-swarm.md §7.3).
    static func peerRows(
        _ runs: [PeerRun], groupID: String, agents: ChatViewController.SubagentPlacement, messageID: String,
        role: MessageRole
    ) -> [ChatRow] {
        let cards = runs.compactMap { agents.peerCards[$0.run] }
        guard !cards.isEmpty else { return [] }
        func row(_ card: PeerCardRow) -> ChatRow {
            ChatRow(id: "agent:\(card.agentID)", messageID: messageID, role: role, content: .peer(card))
        }
        guard cards.count > inlineAgentLimit else { return cards.map(row) }
        let id = "peers:\(groupID)"
        let expanded = agents.expandedPeerGroups.contains(id)
        let header = ChatRow(
            id: id, messageID: messageID, role: role,
            content: .peerGroup(PeerGroupRow(id: id, runs: cards.map(\.run), expanded: expanded)))
        let shown = expanded ? cards : cards.filter { PeerReading.floats($0.run) }
        return [header] + shown.map(row)
    }

    static func agentRows(
        _ cards: [SubagentCard], groupID: String, messageID: String, role: MessageRole,
        expandedGroups: Set<String>
    ) -> [ChatRow] {
        guard !cards.isEmpty else { return [] }
        func card(_ card: SubagentCard) -> ChatRow {
            ChatRow(
                id: "agent:\(card.agentID)", messageID: messageID, role: role,
                content: .subagent(card))
        }
        guard cards.count > inlineAgentLimit else { return cards.map(card) }
        let id = "agents:\(groupID)"
        let expanded = expandedGroups.contains(id)
        let header = ChatRow(
            id: id, messageID: messageID, role: role,
            content: .subagentGroup(
                SubagentGroup(
                    id: id, total: cards.count, live: cards.count(where: \.isActive),
                    expanded: expanded)))
        return expanded ? [header] + cards.map(card) : [header]
    }

    /// One line saying what a live agent is doing — the shared vocabulary's line, not this
    /// client's own copy of it, and read at a stated moment against the work that holds the agent.
    ///
    /// A sidecar goes on claiming it is working for as long as its window lasts and nothing
    /// corrects it afterwards, so a clock read off the agent's record and the reader's wall clock
    /// never stops: a four-minute errand under a Task call that ended last week reads as seven
    /// days, and grows again every time the transcript is drawn. The call that spawned it is what
    /// says when the work stopped, which is what `AgentHold` and `StatusFacts.liveDetail` decide
    /// once for all three clients.
    static func liveProgress(_ agent: SubagentSummary, at now: Date, under hold: AgentHold)
        -> String?
    {
        guard agent.isActive else { return nil }
        return StatusFacts.liveDetail(agent, at: now, under: hold)
    }

    static func digest(_ messages: [ChatMessage]?) -> (steps: [ActivityStep], report: String?) {
        guard let messages else { return ([], nil) }
        var steps: [ActivityStep] = []
        var report: String?
        for message in messages where message.role == .assistant {
            for part in message.parts {
                switch part.kind {
                case .reasoning(let text):
                    if !text.isEmpty { steps.append(.reasoning(text)) }
                case .tool(let call):
                    steps.append(.tool(call))
                case .text(let text):
                    if !text.isEmpty { report = text }
                case .file, .compaction, .note, .unknown:
                    continue
                }
            }
        }
        return (steps, report)
    }

    /// How long after the message before it a message has to come to be dated.
    static let stampGap: TimeInterval = 300

    static func relativeTimestamp(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return String(localized: "Today \(time)") }
        if Calendar.current.isDateInYesterday(date) {
            return String(localized: "Yesterday \(time)")
        }
        return "\(date.formatted(.dateTime.month(.abbreviated).day())), \(time)"
    }

    /// Joins the run a turn ended on to the run the next message opens with, so work split across
    /// messages reads as one group.
    ///
    /// Only across messages. Two runs the builder put back to back *inside* one message were split
    /// on purpose — the board card that used to sit between them has moved down to a newer plan —
    /// and merging them there is the very deletion the ordinals exist to prevent: the second run
    /// would vanish into the first and take the reader's open group with it.
    static func fuseActivity(_ rows: [ChatRow]) -> [ChatRow] {
        var merged: [ChatRow] = []
        for row in rows {
            if case .activity(let steps) = row.content, let last = merged.last,
                case .activity(let prior) = last.content, last.messageID != row.messageID
            {
                merged[merged.count - 1] = ChatRow(
                    id: last.id, messageID: last.messageID, role: last.role,
                    content: .activity(prior + steps))
            } else {
                merged.append(row)
            }
        }
        return merged
    }

}
