import CodingAgentKit
import TailscodeCore
import UIKit

extension ChatViewController {
    /// The lead's model as the cards and the box name it: "Opus".
    var leadWord: String {
        viewModel.displayedModel.map { ModelBadge.word(for: $0, in: availableModels) }
            ?? String(localized: "the lead")
    }

    /// Every peer run seated at the call that started it, with the card each one draws.
    func seatPeers(_ agents: [SubagentSummary], messages: [ChatMessage], into placement: inout SubagentPlacement) {
        let runs = PeerSeat.carded(agents.compactMap(\.peer))
        composer.leadName = runs.isEmpty ? nil : leadWord
        guard !runs.isEmpty else { return }
        placement.peers = PeerSeat.seat(
            runs, calls: segmentMemo.scans.peerStarts(in: messages), in: messages)
        let lead = leadWord
        let leadModel = viewModel.displayedModel?.modelID ?? ""
        for agent in agents {
            guard let run = agent.peer else { continue }
            let id = agent.id
            placement.peerCards[run.run] = PeerCardRow(
                run: run, lead: lead, leadModel: leadModel, isAway: run.server != viewModel.contextID,
                expanded: viewModel.isSubagentExpanded(id),
                isLoading: viewModel.loadingSubagents.contains(id),
                steps: ChatRowBuilder.digest(viewModel.subagentTranscripts[id]).steps,
                todosDone: agent.todosDone, todosTotal: agent.todosTotal, currentTodo: agent.currentTodo)
        }
    }

    func peerActions(for card: PeerCardRow) -> PeerCardActions {
        let run = card.run
        return PeerCardActions(
            toggle: { [weak self] in self?.toggleSubagent(card.agentID) },
            stop: { [weak self] in self?.stopPeerRun(run) },
            answer: { [weak self] ask, allow in self?.answerPeer(run, ask: ask, allow: allow) },
            open: { [weak self] in self?.openPeerChat(run) })
    }

    /// Puts the next words to a guest: its chip opens the box, before whatever is written there.
    func speak(to guest: ChatSpeaker) {
        defer { composer.focus() }
        let chip = PeerChip(guest: guest, servers: peerServers())
        guard !composer.chips.contains(where: { $0.isSameModel(as: chip) }) else { return }
        composer.placeChip(chip, replacing: NSRange(location: 0, length: 0))
    }

    func togglePeerGroup(_ groupID: String) {
        userScrolledUp = true
        let opened = expandedPeerGroups.remove(groupID) == nil
        if opened { expandedPeerGroups.insert(groupID) }
        animateNextRender = true
        render(viewModel.state)
        if opened { revealToggledRow(groupID) }
    }

    /// ■ on a card stops that run alone; the lead and the other runs carry on.
    func stopPeerRun(_ run: PeerRun) {
        guard let hosting = viewModel.backend as? any PeerHostingBackend else { return }
        let session = viewModel.session.id
        Task { [weak self] in
            do {
                try await hosting.stopPeerRun(sessionID: session, run: run.run)
                self?.presentToast(PeerReading.stopped(lead: run.name, runs: []))
                await self?.viewModel.refreshPeers()
            } catch {
                self?.presentToast(String(localized: "Couldn't stop \(run.name): \(error.localizedDescription)"))
            }
        }
    }

    /// An approval a peer waits on is the person's to give, on the server the peer runs on: the
    /// lead never answers for them.
    func answerPeer(_ run: PeerRun, ask: PeerAsk, allow: Bool) {
        guard let sessionID = run.sessionID, let backend = peerServerBackend(run.server) else {
            presentToast(String(localized: "\(run.machine) is not one of your servers here."))
            return
        }
        let request = PermissionRequest(id: ask.id, sessionID: sessionID, title: ask.title, toolName: ask.tool)
        Task { [weak self] in
            do {
                try await backend.respond(to: request, decision: allow ? .once : .reject)
                await self?.viewModel.refreshPeers()
            } catch {
                self?.presentToast(String(localized: "\(run.machine) didn't take the answer: \(error.localizedDescription)"))
            }
        }
    }

    func openPeerChat(_ run: PeerRun) {
        guard let sessionID = run.sessionID, let url = SceneRouting.sessionURL(sessionID) else { return }
        PendingRoute.deliver(url)
    }

    /// The backend for the server a run is on: this chat's own, or the saved profile the roster
    /// named it by.
    func peerServerBackend(_ serverID: String) -> (any CodingAgentBackend)? {
        if serverID == viewModel.contextID { return viewModel.backend }
        guard let profile = ConnectionController.shared.profiles.first(where: { $0.id == serverID }) else {
            return serverID == viewModel.serverName ? viewModel.backend : nil
        }
        return ConnectionController.shared.makeBackend(for: profile)
    }
}

extension ChatViewModel {
    /// Reads the runs again at once, after the person changed one, instead of waiting for the poll.
    func refreshPeers() async {
        guard let fresh = try? await backend.subagents(for: session.id) else { return }
        guard fresh != trackedSubagents else { return }
        trackedSubagents = fresh
        onSubagentsChange?()
    }
}
