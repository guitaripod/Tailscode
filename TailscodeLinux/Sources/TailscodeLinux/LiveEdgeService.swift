import CodingAgentKit
import Foundation
import TailscodeCore

/// The work that belongs to a conversation rather than to a pane showing it, run by the hub once
/// per state per conversation on its stream task: the notification edges, the send-queue drain and
/// the presence a background watch publishes to the chat list.
///
/// Each used to run wherever a stream happened to be — in every pane's apply and again in the
/// window's background watch — so a chat shown in two panes, or a pane beside a watch, notified
/// twice and could send the queue's head twice. Here it runs once. Nothing in `observe` touches the
/// main context unless there is news: a notification to raise, a watched chat whose reading
/// changed, or a queue that may drain now, and the drain is asked for once until it is answered.
final class LiveEdgeService: LiveEdges, @unchecked Sendable {
    weak var hub: ConversationHub?
    weak var window: MainWindow?

    private struct Record {
        var entry: SessionEntry?
        var handoff = TurnHandoff()
        var sending = false
        var drainAsked = false
        var lastAsked = Date.distantPast
        var queue: ConversationQueue?
        var presence: SessionPresence = .running(nil)
        var watched = false
        var unsent = false
    }

    /// How often a conversation with something held is asked about while its turn runs, so a
    /// message waiting for the server goes when the server answers and not only when the turn ends.
    private static let handOverInterval: TimeInterval = 1

    private let lock = NSLock()
    private var records: [LiveKey: Record] = [:]

    /// Names a conversation, so its notifications carry its title. Any thread.
    func note(_ entry: SessionEntry) {
        let key = LiveKey(entry)
        lock.lock()
        records[key, default: Record()].entry = entry
        lock.unlock()
        Notifier.shared.noteServer(profileID: entry.profileID, name: entry.profileName)
    }

    /// Whether the window is watching a conversation nobody shows. A watch starts from a reading of
    /// running, as the window's own watch always did, so the first settled state is news.
    func setWatched(_ key: LiveKey, _ watched: Bool) {
        lock.lock()
        var record = records[key] ?? Record()
        if watched, !record.watched { record.presence = .running(nil) }
        record.watched = watched
        records[key] = record
        lock.unlock()
    }

    /// A pane sent into the conversation: the queue holds until the server shows the turn.
    func beganSend(_ key: LiveKey, after state: ConversationState?) {
        lock.lock()
        records[key, default: Record()].handoff.begin(after: state)
        lock.unlock()
    }

    /// A pane's send never left: the handoff it opened is over.
    func endedSend(_ key: LiveKey) {
        lock.lock()
        records[key, default: Record()].handoff.end()
        lock.unlock()
    }

    /// Whether a pane, or the shelf a pane left it on, holds a send of this conversation that did
    /// not go. The queue waits behind it wherever it is drained, so nothing written later
    /// overtakes it.
    func noteUnsent(_ key: LiveKey, _ unsent: Bool) {
        lock.lock()
        if records[key]?.unsent != unsent { records[key, default: Record()].unsent = unsent }
        lock.unlock()
    }

    /// The main loop answered a drain request, whatever it decided.
    func drainHandled(_ key: LiveKey) {
        lock.lock()
        records[key, default: Record()].drainAsked = false
        lock.unlock()
    }

    func observe(_ key: LiveKey, _ state: ConversationState) {
        lock.lock()
        var record = records[key] ?? Record()
        record.handoff.observe(state, sendsInFlight: record.sending)
        let reading = SessionPresence.reading(state, step: nil)
        let changed = reading != record.presence
        record.presence = reading
        var askDrain = false
        let now = Date()
        let held = SendQueueStore.queue(profileID: key.profileID, sessionID: key.sessionID).count
        if !record.drainAsked, !record.sending, held > 0,
            SendQueueDrain.mayDrain(state, handoff: record.handoff)
                || now.timeIntervalSince(record.lastAsked) > Self.handOverInterval
        {
            record.drainAsked = true
            record.lastAsked = now
            askDrain = true
        }
        let watched = record.watched
        let entry = record.entry
        records[key] = record
        lock.unlock()
        if let entry {
            Notifier.shared.observeConversationAnywhere(
                profileID: key.profileID, sessionID: key.sessionID,
                title: MissedActivity.name(
                    title: entry.session.title,
                    latestPrompt: state.messages.last { $0.role == .user }?
                        .parts.compactMap(\.text).joined(separator: "\n")),
                state: state, heldQueue: held)
        }
        if watched, changed {
            Gtk.onMain { [weak self] in self?.window?.watchedPresenceChanged(key, reading) }
        }
        if askDrain { askWindow(toDrain: key, after: state) }
    }

    /// A pane has caught up with the end of a turn and holds a message: one written after that end passed
    /// here and before the pane drew it, which no later state would ask about. Another pane of the chat may
    /// still hold a message that did not go, and this one never goes ahead of it.
    func caughtUp(_ key: LiveKey, _ state: ConversationState) {
        lock.lock()
        var record = records[key] ?? Record()
        let asks = !record.drainAsked && !record.sending && !record.unsent
            && SendQueueDrain.mayDrain(state, handoff: record.handoff)
        if asks {
            record.drainAsked = true
            records[key] = record
        }
        lock.unlock()
        if asks { askWindow(toDrain: key, after: state) }
    }

    private func askWindow(toDrain key: LiveKey, after state: ConversationState) {
        Gtk.onMain { [weak self] in
            guard let self else { return }
            guard let window = self.window else {
                self.drainHandled(key)
                return
            }
            window.drainLive(key, state)
        }
    }

    func needsStream(_ key: LiveKey) -> Bool {
        lock.lock()
        let inFlight = records[key]?.presence.isInFlight ?? false
        let sending = records[key]?.sending ?? false
        lock.unlock()
        return inFlight || sending
            || !SendQueueStore.queue(profileID: key.profileID, sessionID: key.sessionID).isEmpty
    }

    /// The queue this process keeps for a conversation no pane is showing.
    private func heldQueue(_ key: LiveKey) -> ConversationQueue {
        lock.lock()
        defer { lock.unlock() }
        if let held = records[key]?.queue { return held }
        let made = ConversationQueue(profileID: key.profileID, sessionID: key.sessionID)
        records[key, default: Record()].queue = made
        return made
    }

    /// What a conversation no pane is showing owes its queue. Whatever the server keeps the queue
    /// for is handed over, and the head the device drains itself is taken atomically from the
    /// store so no other surface or process can send the same message. A send that fails goes
    /// back to the head of the queue and the handoff it opened ends.
    func drainInBackground(_ key: LiveKey, after state: ConversationState) {
        lock.lock()
        let busy = records[key]?.sending ?? false
        let behindUnsent = records[key]?.unsent ?? false
        if !busy, !behindUnsent { records[key, default: Record()].sending = true }
        lock.unlock()
        guard !busy, !behindUnsent else { return }
        let hub = self.hub
        Task { [weak self] in
            guard let self else { return }
            guard let conversation = await hub?.conversation(for: key),
                let backend = await ServerDirectory.shared.backend(forProfileID: key.profileID)
            else {
                self.endedPass(key)
                return
            }
            let routing = QueueRouting(capabilities: backend.capabilities, profileID: key.profileID)
            let queue = self.heldQueue(key)
            queue.adopt()
            if queue.holdsServerBound(routing: routing),
                await queue.flush(through: conversation, routing: routing)
            {
                Gtk.onMain { [weak self] in self?.window?.liveQueueChanged(key) }
            }
            guard SendQueueDrain.mayDrain(state, handoff: self.handoff(of: key)),
                let next = queue.takeDeviceHead(routing: routing)
            else {
                self.endedPass(key)
                return
            }
            self.openHandoff(key, after: state)
            do {
                switch next.kind {
                case .prompt:
                    try await conversation.send(
                        next.text, model: next.model, reasoningEffort: next.effort,
                        attachments: next.attachments)
                case .command(let name, let arguments):
                    try await conversation.run(
                        AgentCommand(name: name, details: "", source: .builtin),
                        arguments: arguments.isEmpty ? nil : arguments, model: next.model,
                        reasoningEffort: next.effort)
                }
                self.finishedBackgroundSend(key, failed: nil)
            } catch {
                self.finishedBackgroundSend(key, failed: next)
            }
        }
    }

    private func handoff(of key: LiveKey) -> TurnHandoff {
        lock.lock()
        defer { lock.unlock() }
        return records[key]?.handoff ?? TurnHandoff()
    }

    private func openHandoff(_ key: LiveKey, after state: ConversationState) {
        lock.lock()
        records[key, default: Record()].handoff.begin(after: state)
        lock.unlock()
    }

    /// A pass that sent nothing: the conversation may be asked about again.
    private func endedPass(_ key: LiveKey) {
        lock.lock()
        records[key, default: Record()].sending = false
        lock.unlock()
    }

    private func finishedBackgroundSend(_ key: LiveKey, failed: QueuedSend?) {
        lock.lock()
        records[key, default: Record()].sending = false
        if failed != nil { records[key, default: Record()].handoff.end() }
        lock.unlock()
        if let failed {
            SendQueueStore.update(profileID: key.profileID, sessionID: key.sessionID) {
                $0.requeueAtHead(failed)
            }
        }
        Gtk.onMain { [weak self] in self?.window?.liveQueueChanged(key) }
        hub?.reevaluate(key)
    }

    /// Forgets a conversation nothing holds any more.
    func forget(_ key: LiveKey) {
        lock.lock()
        var released = false
        if let record = records[key], !record.watched, !record.sending {
            records[key] = nil
            released = true
        }
        lock.unlock()
        if released {
            Notifier.shared.releaseConversation(profileID: key.profileID, sessionID: key.sessionID)
        }
    }
}
