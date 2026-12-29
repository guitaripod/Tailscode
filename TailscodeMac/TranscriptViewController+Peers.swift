import AppKit
import CodingAgentKit
import TailscodeCore

extension TranscriptViewController {
    /// The runs a lead started and the questions it put to other chats, with what a card says about
    /// its lead. Only the rows whose runs changed are drawn again.
    func applyPeerRuns(_ agents: [SubagentSummary]) {
        var summaries: [String: SubagentSummary] = [:]
        for agent in agents {
            if let run = agent.peer?.run { summaries[run] = agent }
        }
        context.peerLead = peerLeadWord
        context.peerLeadModel = composer.activeSelection?.modelID ?? entry?.session.model ?? ""
        context.peerHome = entry?.profileID ?? ""
        refreshIdentity()
        context.peerSummaries = summaries
        let moved = seatPeerRuns(agents)
        wirePeerVerbs()
        for run in agents.compactMap(\.peer) where context.openPeers.contains(run.run) && !run.state.isSettled {
            fetchPeerSteps(PeerCardView.stepsKey(run))
        }
        if moved.apart, let state = lastState {
            apply(state: state, rows: lastFullRows)
        }
        redrawPeerStacks(moved.calls)
    }

    /// Seats runs at their `peer_start` and `chat_ask` calls in the transcript as it stands, with the
    /// lead's calls about each run gathered for its card, and answers the calls whose runs changed. The
    /// runs can be told before the words that hold their calls, so every newer transcript asks again.
    func seatPeerRuns(_ agents: [SubagentSummary]) -> (calls: Set<String>, apart: Bool) {
        let all = agents.compactMap(\.peer)
        rowBuilder.waitingGuests = PeerSeat.waiting(all)
        let runs = PeerSeat.carded(all)
        let before = context.peerSeating
        guard !runs.isEmpty || before != .empty else { return ([], false) }
        let messages = lastState?.messages ?? []
        let calls = messages.flatMap(\.parts).compactMap { part -> ToolCall? in
            if case .tool(let call) = part.kind { return call }
            return nil
        }
        let seating = PeerSeat.seat(runs, calls: calls, in: messages)
        var about: [String: [ToolCall]] = [:]
        for call in calls {
            if let run = PeerSeat.run(of: call) { about[run, default: []].append(call) }
        }
        context.peerSeating = seating
        context.peerCalls = about
        var changed = Set(seating.byCall.keys).union(before.byCall.keys).filter {
            seating.byCall[$0] != before.byCall[$0]
        }
        let unseated = seating.unseated != before.unseated
        if unseated { changed.insert(PeerRowView.unseatedID) }
        let placed = Set(seating.beforePrompt.keys).union(before.beforePrompt.keys).filter {
            seating.beforePrompt[$0] != before.beforePrompt[$0]
        }
        changed.formUnion(placed.map(PeerSeating.key(before:)))
        return (changed, unseated || !placed.isEmpty)
    }

    func redrawPeerStacks(_ calls: Set<String>) {
        guard !calls.isEmpty else { return }
        replaceRows { row in
            guard case .peers(let call) = row.kind else { return false }
            return calls.contains(call.id)
        }
    }

    /// The rows with the ones the runs no call here names stand in: over the message that came after
    /// the turn they began in, and after the last one for the turn that is the newest.
    func withPeerRows(_ rows: [TranscriptRow]) -> [TranscriptRow] {
        let seating = context.peerSeating
        var rows = seating.placing(in: rows, key: \.key, make: Self.peerRow)
        if !seating.unseated.isEmpty { rows.append(Self.peerRow(PeerRowView.unseatedID)) }
        return rows
    }

    private static func peerRow(_ id: String) -> TranscriptRow {
        TranscriptRow(key: id, kind: .peers(ToolCall(id: id, name: "peer_start", status: .completed)))
    }

    /// The lead's model as a card names it: "Applied by Opus".
    var peerLeadWord: String {
        guard let selection = composer.activeSelection else { return entry?.session.model ?? "" }
        return ModelBadge.word(for: selection, in: composer.catalog)
    }

    /// What a card's controls do: ■ stops that run on the lead's server, Deny and Allow answer on
    /// the server the run is on, Open chat opens the peer's own conversation there.
    func wirePeerVerbs() {
        guard context.stopPeerRun == nil else { return }
        context.stopPeerRun = { [weak self] run in self?.stopPeer(run) }
        context.answerPeer = { [weak self] run, ask, allow in self?.answerPeer(run, ask: ask, allow: allow) }
        context.openPeerChat = { [weak self] run in self?.openPeerChat(run) }
        context.peerToggled = { [weak self] _ in self?.redrawPeerRows() }
        context.requestPeerSteps = { [weak self] id in self?.fetchPeerSteps(id) }
        context.openPeerLead = { [weak self] in self?.openPeerLead() }
        context.speakTo = { [weak self] guest in self?.composer.speak(to: guest) }
    }

    /// The peer's own conversation, read through the lead's bridge (`subagentMessages` answers a
    /// `peer:<run>` id wherever the run is), and its card drawn again with it.
    func fetchPeerSteps(_ agentID: String) {
        guard let backend, let entry, !inFlightSubagents.contains(agentID) else { return }
        inFlightSubagents.insert(agentID)
        let sessionID = entry.session.id
        Task { [weak self] in
            let messages = (try? await backend.subagentMessages(sessionID: sessionID, agentID: agentID)) ?? []
            guard let self else { return }
            self.inFlightSubagents.remove(agentID)
            self.context.subagentRows[agentID] = TranscriptRow.rows(for: messages, web: self.asksTheWeb)
            self.context.agentFeeds.merge(TurnPictures.feeds(in: messages)) { _, new in new }
            self.redrawPeerRows()
        }
    }

    private func redrawPeerRows() {
        replaceRows { row in
            if case .peers = row.kind { return true }
            return false
        }
    }

    private func stopPeer(_ run: PeerRun) {
        guard let entry, let hosting = backend as? PeerHostingBackend else {
            onToast?(Localized.text("This server can't stop a peer"))
            return
        }
        let session = entry.session.id
        Task { [weak self] in
            do {
                try await hosting.stopPeerRun(sessionID: session, run: run.run)
                self?.onToast?(PeerReading.stopped(lead: run.name, runs: []))
                self?.refreshTurnFacts(includeGit: false)
            } catch {
                self?.onToast?(Localized.text("Couldn't stop %@", run.name))
            }
        }
    }

    private func answerPeer(_ run: PeerRun, ask: PeerAsk, allow: Bool) {
        guard let sessionID = run.sessionID, let backend = peerBackend(run) else {
            onToast?(Localized.text("%@ is not connected here", run.machine))
            return
        }
        let request = PermissionRequest(id: ask.id, sessionID: sessionID, title: ask.title, toolName: ask.tool)
        Task { [weak self] in
            do {
                try await backend.respond(to: request, decision: allow ? .once : .reject)
                self?.refreshTurnFacts(includeGit: false)
            } catch {
                self?.onToast?(Localized.text("Couldn't answer %@", run.name))
            }
        }
    }

    /// The chat this peer chat works for, opened where the window opens any chat by its id.
    private func openPeerLead() {
        guard let asked = entry?.session.askedBy else { return }
        onOpenPeerChat?(asked.sessionID)
    }

    private func openPeerChat(_ run: PeerRun) {
        guard let sessionID = run.sessionID else { return }
        guard peerBackend(run) != nil else {
            onToast?(Localized.text("%@ is not connected here", run.machine))
            return
        }
        onOpenPeerChat?(sessionID)
    }

    /// The server a run is on, as this Mac holds it: the profile the chip named, else the lead's own.
    func peerProfileID(_ run: PeerRun) -> String? {
        if ServerDirectory.shared.backend(forProfileID: run.server) != nil { return run.server }
        if run.server == entry?.profileID || run.machine == entry?.profileName { return entry?.profileID }
        return ServerDirectory.shared.profiles.first { $0.name == run.machine }?.id
    }

    func peerBackend(_ run: PeerRun) -> (any CodingAgentBackend)? {
        guard let id = peerProfileID(run) else { return nil }
        if id == entry?.profileID { return backend }
        return ServerDirectory.shared.backend(forProfileID: id)
    }

    /// Stop's toast names the lead and every run it stopped: the runs that were live before the
    /// abort and read `.stopped` after it, so a run of an earlier turn that goes on is not named.
    func sayWhichPeersStopped(_ live: Set<String>) async {
        guard let backend, let entry else { return }
        let sessionID = entry.session.id
        let agents = (try? await backend.subagents(for: sessionID)) ?? []
        guard self.entry?.session.id == sessionID else { return }
        let stopped = agents.compactMap(\.peer).filter { live.contains($0.run) && $0.state == .stopped }
        applyAgentSummaries(agents)
        onToast?(PeerReading.stopped(lead: peerLeadWord, runs: stopped.map(\.name)))
    }

    /// A send with chips: each other server the chips run on is asked for its grant first, side by
    /// side, and the words go out with the roster. A send with no chips, or only the lead's own,
    /// goes at once.
    func sendWithPeers(
        _ text: String, model: ModelSelection?, effort: String?, attachments: [PromptAttachment], chips: [PeerChip]
    ) {
        guard !chips.isEmpty else {
            sendPrompt(text, model: model, effort: effort, attachments: attachments)
            return
        }
        let hosts = peerHosts(chips)
        guard !hosts.isEmpty, let entry else {
            sendPrompt(text, model: model, effort: effort, attachments: attachments, peers: PeerChip.roster(chips, speaking: spokenTo(chips, in: text)))
            return
        }
        let leadSession = entry.session.id
        let leadMachine = entry.profileName
        Task { [weak self] in
            let grants = await Self.grants(hosts, leadSession: leadSession, leadMachine: leadMachine)
            guard let self, self.entry?.session.id == leadSession else { return }
            let missing = Set(hosts.keys).subtracting(grants.keys)
            if let name = chips.first(where: { missing.contains($0.server.id) })?.server.name {
                self.onToast?(Localized.text("%@ didn't give leave to start peers", name))
            }
            self.sendPrompt(
                text, model: model, effort: effort, attachments: attachments,
                peers: PeerChip.roster(chips, grants: grants, speaking: self.spokenTo(chips, in: text)))
        }
    }

    /// The chips a message is spoken to, none where the server takes no guests.
    private func spokenTo(_ chips: [PeerChip], in words: String) -> Set<Int> {
        backend?.capabilities.supportsGuests == true ? PeerChip.speaking(chips, in: words) : []
    }

    /// The other servers the chips run on, with the backend that grants on each and the chats there
    /// the message names.
    private func peerHosts(_ chips: [PeerChip]) -> [String: (host: any PeerHostingBackend, chats: [String])] {
        var hosts: [String: (host: any PeerHostingBackend, chats: [String])] = [:]
        for (server, chats) in PeerChip.chatsByServer(PeerChip.roster(chips)) {
            if let host = ServerDirectory.shared.backend(forProfileID: server.id) as? PeerHostingBackend {
                hosts[server.id] = (host, chats)
            }
        }
        return hosts
    }

    /// Each server's leave for this lead, by server id, which opens the chats named there and no
    /// others; a server that refuses has none.
    private nonisolated static func grants(
        _ hosts: [String: (host: any PeerHostingBackend, chats: [String])], leadSession: String, leadMachine: String
    ) async -> [String: String] {
        await withTaskGroup(of: (String, String?).self) { group in
            for (id, asked) in hosts {
                group.addTask {
                    let grant = try? await asked.host.peerGrant(
                        leadSession: leadSession, leadMachine: leadMachine, chats: asked.chats)
                    return (id, grant?.grant)
                }
            }
            var found: [String: String] = [:]
            for await (id, grant) in group { if let grant { found[id] = grant } }
            return found
        }
    }
}
