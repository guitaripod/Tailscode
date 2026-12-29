import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension ChatPane {
    /// The runs this chat leads, as the server last reported them.
    var peerRuns: [PeerRun] { agents.compactMap(\.peer) }

    /// Whether a run this chat leads is still going, which keeps the clock and the polls running
    /// after the lead's own turn has ended.
    var peersLive: Bool { peerRuns.contains { !$0.state.isSettled } }

    /// How often the runs are asked after while one is live: a peer's first step should be on its
    /// card within a few seconds.
    static let peerFactsInterval: TimeInterval = 2

    /// The model the chat's lead is, as its peer cards and toasts name it.
    var peerLeadWord: String { modelPillText() }

    /// Every hook a peer card calls back through.
    func wirePeerContext() {
        context.stopPeerRun = { [weak self] run in
            Gtk.onMain { [weak self] in self?.stopPeerRun(run) }
        }
        context.answerPeerAsk = { [weak self] run, ask, allow in
            Gtk.onMain { [weak self] in self?.answerPeerAsk(run, ask, allow: allow) }
        }
        context.speakTo = { [weak self] guest in
            Gtk.onMain { [weak self] in self?.speak(to: guest) }
        }
        context.openPeerChat = { [weak self] run in
            Gtk.onMain { [weak self] in self?.openPeerChat(run) }
        }
        context.requestPeerSteps = { [weak self] run in
            Gtk.onMain { [weak self] in self?.fetchPeerSteps(run) }
        }
    }

    /// Puts the next words to a guest: its chip opens the box, before whatever is written there.
    func speak(to guest: ChatSpeaker) {
        gtk_widget_grab_focus(entryView)
        let chip = PeerChip(guest: guest, servers: peerCatalogs.map(\.catalog))
        guard !peerBox.ordered(in: composerText()).contains(where: { $0.chip.isSameModel(as: chip) }) else { return }
        peerBox.insert(chip, replacing: 0..<0)
    }

    /// The chips a message is spoken to, none where the server takes no guests.
    func spokenTo(_ chips: [PeerChip], in words: String) -> Set<Int> {
        backend?.capabilities.supportsGuests == true ? PeerChip.speaking(chips, in: words) : []
    }

    /// Seats the runs again at their calls and redraws exactly the stacks whose runs changed. A
    /// state being applied redraws by itself, so it asks without `redraw`.
    func refreshPeerSeating(redraw: Bool = true) {
        let messages = lastState?.messages ?? []
        let calls = messages.flatMap(\.parts).compactMap { part -> ToolCall? in
            if case .tool(let call) = part.kind, PeerSeat.starts(call) { return call }
            return nil
        }
        let seating = PeerSeat.seat(PeerSeat.carded(peerRuns), calls: calls, in: messages)
        if rowBuilder.setWaitingGuests(PeerSeat.waiting(peerRuns)), let lastState { feed.rebuild(lastState) }
        refreshPeerPlaceholder()
        refreshAskedByLine()
        context.peerLead = peerLeadWord
        context.peerLeadModel = (chosenModel ?? activeSelection)?.modelID ?? ""
        context.peerHome = entry?.profileID ?? ""
        var summaries: [String: SubagentSummary] = [:]
        for agent in agents { if let run = agent.peer { summaries[run.run] = agent } }
        let summariesChanged = summaries != context.peerAgents
        context.peerAgents = summaries
        if summariesChanged { refreshPeerHeader() }
        let old = context.peerSeating
        guard seating != old || summariesChanged else { return }
        context.peerSeating = seating
        let stale = Set(seating.byCall.keys).union(old.byCall.keys).filter { call in
            summariesChanged || seating.byCall[call] != old.byCall[call]
        }
        let moved = old.unseated.isEmpty != seating.unseated.isEmpty || old.beforePrompt.keys != seating.beforePrompt.keys
        if redraw, moved, let state = lastState {
            apply(state: state, rows: lastFullRows)
        }
        replaceRows {
            switch $0.kind {
            case .peerStart(let call): return stale.contains(call.id)
            case .peerUnseated:
                return summariesChanged
                    || PeerCardView.unseatedRuns($0.key, in: seating) != PeerCardView.unseatedRuns($0.key, in: old)
            default: return false
            }
        }
    }

    /// The runs no call on this page names: over the message that came after the turn they began in,
    /// and docked after the last one for the turn that is the newest.
    func seatUnnamedPeers(_ rows: inout [TranscriptRow]) {
        rows = context.peerSeating.placing(
            in: rows, key: \.key, make: { TranscriptRow(key: $0, kind: .peerUnseated) })
        guard !context.peerSeating.unseated.isEmpty else { return }
        rows.append(TranscriptRow(key: PeerCardView.unseatedKey, kind: .peerUnseated))
    }

    /// Moves every live card's clock to the pane's current moment.
    func tickPeerClocks() {
        guard peersLive else { return }
        let runs = Dictionary(peerRuns.map { ($0.run, $0) }, uniquingKeysWith: { first, _ in first })
        for index in renderedRows.indices where index < rowWidgets.count {
            switch renderedRows[index].kind {
            case .peerStart, .peerUnseated:
                guard let raw = UnsafeMutableRawPointer(bitPattern: rowWidgets[index]) else { continue }
                PeerCardView.tick(ptr(raw), runs: runs, now: context.liveNow)
            default:
                continue
            }
        }
    }

    /// The chat header's count of peers: "Opus · 3 peers working", or "2 peers wait for you".
    var peerHeaderWords: String? {
        PeerReading.header(lead: peerLeadWord, runs: peerRuns)
    }

    /// The title the window's header wears for this chat: its name, then the count of its peers
    /// while any is going.
    var headerTitle: String? {
        guard let entry else { return nil }
        let title = Self.title(of: entry)
        return peerHeaderWords.map { title + " · " + $0 } ?? title
    }

    /// The header and the pane's strip count this chat's peers.
    func refreshPeerHeader() {
        host?.peerHeaderChanged(self)
        refreshIdentity()
    }

    /// The Asked-by line sits hidden under the pane's strip until the pane holds a peer chat.
    func buildAskedByLine() {
        Gtk.addClass(askedByButton, "flat")
        Gtk.addClass(askedByButton, "peer-asked-by")
        gtk_label_set_ellipsize(op(askedByLabel), PANGO_ELLIPSIZE_END)
        gtk_widget_set_halign(askedByLabel, GTK_ALIGN_START)
        gtk_button_set_child(ptr(askedByButton), askedByLabel)
        gtk_widget_set_halign(askedByButton, GTK_ALIGN_START)
        Gtk.margins(askedByButton, top: 2, bottom: 2, leading: 8)
        gtk_widget_set_visible(askedByButton, 0)
        Gtk.connect(UnsafeMutableRawPointer(askedByButton), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.openPeerLead() }
        }
        gtk_box_append(ptr(root), askedByButton)
    }

    /// Shows who asked for this chat, when a lead did, and whether pressing it can open the lead:
    /// only a window that lists the lead's chat can.
    func refreshAskedByLine() {
        guard let asked = entry?.session.askedBy else {
            gtk_widget_set_visible(askedByButton, 0)
            return
        }
        let reachable = host?.entries.contains { $0.session.id == asked.sessionID } == true
        let words = "⤷ " + PeerReading.askedBy(asked) + (reachable ? " ›" : "")
        gtk_label_set_text(op(askedByLabel), words)
        gtk_widget_set_sensitive(askedByButton, reachable ? 1 : 0)
        tailscode_set_accessible_label(askedByButton, words)
        Tip.set(askedByButton, reachable ? Localized.text("Open %@'s chat", asked.model) : PeerReading.forLead(asked))
        gtk_widget_set_visible(askedByButton, 1)
    }

    /// The chat this peer chat works for, opened where the window opens any chat by its id.
    func openPeerLead() {
        guard let asked = entry?.session.askedBy else { return }
        host?.openSession(withID: asked.sessionID)
    }

    /// The backend a run lives on: the server its chip named, or this chat's own.
    func peerBackend(_ run: PeerRun) async -> (any CodingAgentBackend)? {
        if let found = await ServerDirectory.shared.backend(forProfileID: run.server) { return found }
        return backend
    }

    /// Stops one run and nothing else: the lead and its other runs keep going.
    func stopPeerRun(_ run: PeerRun) {
        guard let hosting = backend as? PeerHostingBackend, let sessionID else { return }
        let name = run.name
        Task { [weak self] in
            do {
                try await hosting.stopPeerRun(sessionID: sessionID, run: run.run)
                Gtk.onMain { [weak self] in
                    self?.host?.toast(PeerReading.stopped(lead: name, runs: []))
                    self?.refreshTurnFacts(includeGit: false)
                }
            } catch {
                Gtk.onMain { [weak self] in self?.setNotice(AgentErrorText.readable(error)) }
            }
        }
    }

    /// An approval a peer asks for is the person's to give, never the lead's, and it is given on
    /// the peer's own server, in the peer's own conversation.
    func answerPeerAsk(_ run: PeerRun, _ ask: PeerAsk, allow: Bool) {
        guard let peerSession = run.sessionID else { return }
        Task { [weak self] in
            guard let target = await self?.peerBackend(run) else { return }
            do {
                try await target.respond(
                    to: PermissionRequest(id: ask.id, sessionID: peerSession, title: ask.title, toolName: ask.tool),
                    decision: allow ? .once : .reject)
                Gtk.onMain { [weak self] in self?.refreshTurnFacts(includeGit: false) }
            } catch {
                Gtk.onMain { [weak self] in self?.setNotice(AgentErrorText.readable(error)) }
            }
        }
    }

    /// A peer is a real chat on its own server: opening its card's door opens that chat.
    func openPeerChat(_ run: PeerRun) {
        guard let peerSession = run.sessionID else { return }
        host?.openSession(withID: peerSession)
    }

    /// The peer's last steps: its own conversation, which the lead's bridge hands over as the run's
    /// subagent wherever the run is, read from the peer's own server only when that ask fails.
    func fetchPeerSteps(_ run: PeerRun) {
        let agentID = "peer:" + run.run
        guard let sessionID, let lead = backend, inFlightSubagents.insert(agentID).inserted else { return }
        Task { [weak self] in
            var messages = (try? await lead.subagentMessages(sessionID: sessionID, agentID: agentID)) ?? []
            if messages.isEmpty, let peerSession = run.sessionID, let target = await self?.peerBackend(run) {
                messages = (try? await target.messages(for: peerSession)) ?? []
            }
            guard let web = self?.asksTheWeb else { return }
            let rows = TranscriptRow.rows(for: messages, web: web)
            let feeds = TurnPictures.feeds(in: messages)
            Gtk.onMain { [weak self] in
                guard let self, self.sessionID == sessionID else { return }
                self.inFlightSubagents.remove(agentID)
                self.context.peerSteps[run.run] = rows
                self.context.agentFeeds.merge(feeds) { _, new in new }
                self.replaceRows {
                    switch $0.kind {
                    case .peerStart(let call):
                        return self.context.peerSeating.byCall[call.id]?.contains { $0.run == run.run } == true
                    case .peerUnseated: return true
                    default: return false
                    }
                }
            }
        }
    }

    /// Ends the lead's turn alone while peers run; false when there are none to keep or the server
    /// cannot, so the ordinary Stop goes instead.
    func stopLeadKeepingPeers() -> Bool {
        guard peerRuns.contains(where: { !$0.state.isSettled }), let conversation,
            backend is any PeerHostingBackend
        else { return false }
        Task { [weak self] in
            let words: String
            do {
                try await conversation.cancelCurrentTurn(keepingPeers: true)
                words = PeerReading.peersKeepGoing
            } catch {
                words = error.localizedDescription
            }
            Gtk.onMain { [weak self] in self?.host?.toast(words) }
        }
        return true
    }

    /// Stop under the box ends the lead's turn and every run that turn started, and its toast
    /// names each one: the runs that were going before and are stopped after.
    func stopTurnNamingPeers(_ conversation: AgentConversation) {
        let live = Set(peerRuns.filter { !$0.state.isSettled }.map(\.run))
        let lead = peerLeadWord
        let sessionID = self.sessionID
        let backend = self.backend
        Task { [weak self] in
            do {
                try await conversation.cancelCurrentTurn()
            } catch {
                let words = error.localizedDescription
                Gtk.onMain { [weak self] in self?.host?.toast(words) }
                return
            }
            guard !live.isEmpty, let sessionID, let backend else { return }
            let after = ((try? await backend.subagents(for: sessionID)) ?? []).compactMap(\.peer)
            let stopped = after.filter { live.contains($0.run) && $0.state == .stopped }.map(\.name)
            Gtk.onMain { [weak self] in
                guard let self, self.sessionID == sessionID else { return }
                self.host?.toast(PeerReading.stopped(lead: lead, runs: stopped))
                self.refreshTurnFacts(includeGit: false)
            }
        }
    }
}
