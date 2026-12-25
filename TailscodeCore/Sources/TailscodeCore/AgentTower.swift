import CodingAgentKit
import Foundation

/// What the board is built from and how it reaches a machine: a client says which backend answers
/// for a profile and what its catalog holds, and the tower does the rest.
public struct AgentTowerSetup: Sendable {
    public let backend: @Sendable (String) -> (any CodingAgentBackend)?
    public let catalog: @Sendable (String) -> [ModelInfo]

    public init(
        backend: @escaping @Sendable (String) -> (any CodingAgentBackend)?,
        catalog: @escaping @Sendable (String) -> [ModelInfo]
    ) {
        self.backend = backend
        self.catalog = catalog
    }
}

/// Keeps the Colosseum's board true while it is open: it watches the running sessions the cap allows,
/// each over its own conversation at the lowest refresh priority, reads them into facts, and
/// publishes the board at most once a second. Closed, it holds nothing.
///
/// A device that is not looking costs the machines nothing: watching is the board's, opened and
/// closed with it, never a standing subscription. A tower is not on the main actor and its
/// streams are plain `AsyncStream`s, so a client with an event loop of its own can consume them.
public actor AgentTower {
    private struct Watch {
        var conversation: AgentConversation
        var consumer: Task<Void, Never>
        var agentsTask: Task<Void, Never>?
        var stamps: [Date] = []
        var seen: [String: Date] = [:]
        var agents: [SubagentSummary] = []
        var signature = 0
        /// How its work stood when it was last read.
        var standing: Standing?
        var endedAt: Date?
        /// When the work this watch is following began: the first turn of it, not the last, so an
        /// ending that came after background work says how long the person was waited on.
        var workBegan: Date?
        /// The agent's plan, read again only when the conversation moved: it reaches back past the
        /// turn, and a streamed word changes nothing on it.
        var plan: TaskBoard?
        var planSignature: Int?
    }

    /// What of a conversation opens, closes or holds up its work, and nothing of what it says.
    private struct Standing: Equatable {
        private let status: BackendStatus
        private let retry: Int?
        private let isCompacting: Bool
        private let work: BackgroundWork?
        private let queued: Int
        private let asks: [String]
        private let hasFailed: Bool
        private let isStopped: Bool

        init(_ state: ConversationState) {
            status = state.status
            retry = state.retry?.attempt
            isCompacting = state.compaction?.isRunning == true
            work = state.backgroundWork
            queued = state.queuePaused ? 0 : state.queue.count
            asks = state.pendingPermissions.map(\.id) + state.pendingQuestions.map(\.id)
            hasFailed = state.lastFailure != nil
            isStopped = state.interruption != nil
        }
    }

    public static let linger: TimeInterval = 8
    public static let agentPoll: Duration = .seconds(4)

    private let setup: AgentTowerSetup
    private var entries: [SessionEntry] = []
    private var reachability: [String: Bool] = [:]
    private var unread: Set<String> = []
    private var pinned: Set<String> = []
    private var watches: [String: Watch] = [:]
    private var facts: [String: AgentFacts] = [:]
    private var finished: [AgentFinish] = []
    private var log = AgentHourLog()
    private var board: AgentBoard = .empty
    private var subscribers: [UUID: AsyncStream<AgentBoard>.Continuation] = [:]
    private var isOpen = false
    /// When it was opened, for the moments in which everything is news.
    private var openedAt = Date.distantPast
    private var dirty = false
    private var publisher: Task<Void, Never>?
    private var clock: @Sendable () -> Date
    private let poll: Duration

    public init(
        setup: AgentTowerSetup, poll: Duration = AgentTower.agentPoll,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.setup = setup
        self.poll = poll
        self.clock = clock
    }

    public var current: AgentBoard { board }

    /// How an action on an agent ended. `needsChat` means this agent's backend takes it only through
    /// its chat's own paths — a Claude question is answered by the chat's send, a queue the server
    /// does not keep is the chat's own — so the client opens the chat rather than going round it.
    public enum Reply: Sendable, Equatable {
        case sent
        case needsChat
        case failed(String)
    }

    /// Approves or denies the tool an agent is waiting on, through the same shared answer a
    /// notification's button uses, so whoever answers first settles it for both. `ask` is the one the
    /// person was shown: an answer meant for it is never given to the one that came after.
    public func approve(_ id: String, ask: String, allow: Bool) async -> Reply {
        guard let watch = watches[id], let waiting = facts[id]?.ask else { return .needsChat }
        guard waiting.id == ask else { return .failed(Self.hasMovedOn) }
        guard case .approval(let request) = waiting.kind else { return .needsChat }
        do {
            let outcome = try await PermissionAnswer.answer(
                request, decision: allow ? .once : .reject, through: watch.conversation,
                backend: nil)
            return outcome == .answered ? .sent : .failed(Self.wasAnswered)
        } catch {
            return .failed(Self.said(error))
        }
    }

    /// What is said to an answer that comes after somebody else's.
    static var wasAnswered: String { Localized.text("Already answered somewhere else") }

    /// What is said to an answer that comes after its question.
    static var hasMovedOn: String { Localized.text("It is asking for something else now") }

    /// Picks one of the options of a question, where the backend has a side channel for it. `ask` is
    /// the question the person was shown.
    public func answer(_ id: String, ask: String, option: String) async -> Reply {
        guard let watch = watches[id], let waiting = facts[id]?.ask else { return .needsChat }
        guard waiting.id == ask else { return .failed(Self.hasMovedOn) }
        guard case .question(let request) = waiting.kind, request.questions.count == 1,
            let able = capabilities(of: id), able.supportsQuestions, !able.watchesOnly
        else { return .needsChat }
        do {
            try await watch.conversation.answer(request, answers: [[option]])
            return .sent
        } catch {
            return .failed(Self.said(error))
        }
    }

    private func capabilities(of id: String) -> BackendCapabilities? {
        entries.first { key($0) == id }.flatMap { setup.backend($0.profileID) }?.capabilities
    }

    /// Ends the turn an agent is on. One that can only be watched is ended where it runs.
    public func stop(_ id: String) async -> Reply {
        guard let watch = watches[id], capabilities(of: id)?.watchesOnly != true else { return .needsChat }
        do {
            try await watch.conversation.cancelCurrentTurn()
            return .sent
        } catch {
            return .failed(Self.said(error))
        }
    }

    /// Puts a message in an agent's queue, where the server keeps one; it is read when the turn
    /// yields.
    public func nudge(_ id: String, text: String) async -> Reply {
        guard let watch = watches[id], capabilities(of: id)?.supportsServerQueue == true else { return .needsChat }
        do {
            _ = try await watch.conversation.enqueue(text)
            return .sent
        } catch {
            return .failed(Self.said(error))
        }
    }

    private static func said(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }

    public func hour() -> AgentHour { log.hour(now: clock()) }

    public func boards() -> AsyncStream<AgentBoard> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: AgentBoard.self, bufferingPolicy: .bufferingNewest(1))
        subscribers[id] = continuation
        if isOpen { continuation.yield(board) }
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSubscriber(id) }
        }
        return stream
    }

    private func removeSubscriber(_ id: UUID) {
        subscribers[id] = nil
        guard let gone = factSubscribers.removeValue(forKey: id) else { return }
        if !isPeeked(gone.key) { tellings[gone.key] = nil }
    }

    /// The turn a peeked agent's telling is of, and when the desk was last shown it.
    private struct Telling {
        var turn: String
        var shownAt: Date
        var settled: Bool
    }

    /// How often a running turn is shown to the desk again: it tells a running turn again only
    /// after it grew by several steps and never within twenty seconds, so more often buys nothing.
    public static let tellEvery: TimeInterval = 5

    private var tellings: [String: Telling] = [:]
    private var gistObserver: NSObjectProtocol?
    private var looksObserver: NSObjectProtocol?

    /// An icon chosen while the board is on screen is worn on it at once.
    private func listenForLooks() {
        guard looksObserver == nil else { return }
        looksObserver = NotificationCenter.default.addObserver(
            forName: MarkLookStore.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            Task { await self?.publish() }
        }
    }

    private func stopListeningForLooks() {
        if let looksObserver { NotificationCenter.default.removeObserver(looksObserver) }
        looksObserver = nil
    }

    private func isPeeked(_ key: String) -> Bool {
        factSubscribers.values.contains { $0.key == key }
    }

    /// What the desk holds for the agent's last turn, asked of it only while a peek shows the
    /// agent: the board's six watches never spend the person's model on turns nobody opened.
    private func told(_ id: String, state: ConversationState, settled: Bool, at now: Date) -> NeuralGistLine? {
        guard isPeeked(id) else {
            tellings[id] = nil
            return nil
        }
        if let last = tellings[id], last.settled == settled,
            settled || now.timeIntervalSince(last.shownAt) < Self.tellEvery
        {
            return NeuralGistDesk.shared.line(for: last.turn)
        }
        let staysHere = entries.first { key($0) == id }.map {
            DeviceChat.staysHere(profileID: $0.profileID) || setup.backend($0.profileID)?.capabilities.watchesOnly == true
        } ?? false
        guard let turn = NeuralGistLastTurn.want(messages: state.messages, settled: settled, staysHere: staysHere)
        else {
            tellings[id] = nil
            return nil
        }
        tellings[id] = Telling(turn: turn, shownAt: now, settled: settled)
        listenForTellings()
        return NeuralGistDesk.shared.line(for: turn)
    }

    private func listenForTellings() {
        guard gistObserver == nil else { return }
        gistObserver = NotificationCenter.default.addObserver(
            forName: NeuralGistDesk.didChange, object: nil, queue: nil
        ) { [weak self] note in
            let key = NeuralGistDesk.changedKey(note)
            Task { await self?.tellingChanged(key) }
        }
    }

    private func stopListeningForTellings() {
        if let gistObserver { NotificationCenter.default.removeObserver(gistObserver) }
        gistObserver = nil
        tellings.removeAll()
    }

    private func tellingChanged(_ key: String?) {
        for (id, telling) in tellings where key == nil || telling.turn == key {
            let line = NeuralGistDesk.shared.line(for: telling.turn)
            guard var known = facts[id], known.told != line else { continue }
            known.told = line
            facts[id] = known
            tell(id)
        }
    }

    private var factSubscribers: [UUID: (key: String, continuation: AsyncStream<AgentFacts?>.Continuation)] = [:]

    /// What the tower knows of one agent, now and every time it learns more: the peek's own
    /// stream. Nil while nothing is watching it.
    public func facts(for key: String) -> AsyncStream<AgentFacts?> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(
            of: AgentFacts?.self, bufferingPolicy: .bufferingNewest(1))
        factSubscribers[id] = (key, continuation)
        continuation.yield(facts[key])
        if let state = lastState[key] { absorb(key, state, quiet: true) }
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSubscriber(id) }
        }
        return stream
    }

    private func tell(_ key: String) {
        for subscriber in factSubscribers.values where subscriber.key == key {
            subscriber.continuation.yield(facts[key])
        }
    }

    /// The board is on screen: watch what is running, and say at once what the listing knows of it.
    public func open() {
        guard !isOpen else { return }
        isOpen = true
        openedAt = clock()
        log.beginObserving(at: openedAt)
        listenForLooks()
        rebalance()
        publisher?.cancel()
        publisher = nil
        board = read()
        for continuation in subscribers.values { continuation.yield(board) }
    }

    /// A row the cap left as listed asks to be watched: it takes the slot of the least recent
    /// watched session that is not waiting on the person.
    public func watch(_ key: String) {
        guard isOpen else { return }
        pinned.insert(key)
        rebalance()
        publish()
    }

    /// The board is gone: let every watch go.
    public func close() {
        guard isOpen else { return }
        isOpen = false
        pinned.removeAll()
        log.endObserving(at: clock())
        for key in Array(watches.keys) { release(key) }
        stopListeningForTellings()
        stopListeningForLooks()
        facts.removeAll()
        lastState.removeAll()
        behind.removeAll()
        publish()
    }

    /// A fresh listing: the sessions every machine reported, which of those answered, which the
    /// person has not read. Called by a client whenever its own list refreshes.
    public func update(
        entries: [SessionEntry], reachability: [String: Bool], unread: Set<String>
    ) {
        self.entries = entries
        self.reachability = reachability
        self.unread = unread
        if isOpen { rebalance() }
        publish()
    }

    private func key(_ entry: SessionEntry) -> String {
        entry.profileID + "/" + entry.session.id
    }

    private func rebalance() {
        let now = clock()
        let live = entries.filter { !$0.session.isSubagent && $0.session.archived != true }
        let candidates = live.map { entry -> AgentWatch.Candidate in
            let id = key(entry)
            let held = watches[id] != nil
            let known = facts[id]
            let lingering = held && (watches[id]?.endedAt.map { now.timeIntervalSince($0) < Self.linger } ?? false)
            let carrying = known.map { $0.phase != .idle } ?? false
            return AgentWatch.Candidate(
                key: id, isRunning: entry.session.isWorking || carrying,
                waiting: known.map { $0.ask != nil } ?? (entry.session.openQuestion != nil),
                updatedAt: entry.session.updatedAt, held: held,
                pinned: pinned.contains(id), lingering: lingering)
        }
        let plan = AgentWatch.plan(candidates: candidates)
        for id in plan.release { release(id) }
        for id in plan.attach {
            if let entry = live.first(where: { key($0) == id }) { attach(id, entry) }
        }
        let valid = Set(live.map(key))
        for id in Array(watches.keys) where !valid.contains(id) { release(id) }
    }

    private func attach(_ id: String, _ entry: SessionEntry) {
        guard watches[id] == nil, let backend = setup.backend(entry.profileID) else { return }
        let conversation = AgentConversation(backend: backend, sessionID: entry.session.id)
        let consumer = Task { [weak self] in
            await conversation.setRefreshPriority(.background)
            let stream = await conversation.states()
            for await state in stream {
                if Task.isCancelled { break }
                await self?.hear(id, state)
            }
        }
        let sessionID = entry.session.id
        let pollEvery = poll
        let agentsTask = Task { [weak self] in
            if let streaming = backend as? SubagentStreaming,
                let changes = await streaming.subagentChanges(for: sessionID)
            {
                await Self.follow(changes, backend: backend, sessionID: sessionID, tick: pollEvery) {
                    [weak self] agents in await self?.hear(id, agents: agents)
                } tick: { [weak self] in
                    await self?.tick(id)
                }
                return
            }
            while !Task.isCancelled {
                if let agents = try? await backend.subagents(for: sessionID) {
                    await self?.hear(id, agents: agents)
                }
                try? await Task.sleep(for: pollEvery)
            }
        }
        watches[id] = Watch(conversation: conversation, consumer: consumer, agentsTask: agentsTask)
    }

    private func release(_ id: String) {
        guard let watch = watches[id] else { return }
        watch.consumer.cancel()
        watch.agentsTask?.cancel()
        watches[id] = nil
        facts[id] = nil
        lastState[id] = nil
        behind.remove(id)
        tellings[id] = nil
        tell(id)
    }

    /// The poll is also the board's clock: a session that has gone quiet sends no events, so its
    /// heartbeat is read again here, which is how a stall draws as a flat strip.
    private func hear(_ id: String, agents: [SubagentSummary]) {
        guard var watch = watches[id] else { return }
        if watch.agents != agents {
            watch.agents = agents
            watches[id] = watch
        }
        tick(id)
    }

    private func tick(_ id: String) {
        if let state = lastState[id] { absorb(id, state, quiet: true) }
    }

    /// How often a session whose agents arrive on the server's stream is still read outright. The
    /// stream carries every change; the read is only there for a server whose stream cannot say,
    /// and for a frame lost in a reconnect.
    public static let agentReread: Duration = .seconds(30)

    /// A session's agents from the server's own stream, which says the moment one starts, moves or
    /// ends, instead of asking every few seconds whether anything did. The board's clock keeps
    /// ticking on its own beat, and the agents are still read outright now and then.
    private static func follow(
        _ changes: AsyncStream<[SubagentSummary]>, backend: any CodingAgentBackend,
        sessionID: String, tick beat: Duration,
        hear: @escaping @Sendable ([SubagentSummary]) async -> Void,
        tick: @escaping @Sendable () async -> Void
    ) async {
        let frames = FrameCount()
        let clock = Task {
            var sinceRead = Duration.zero
            while !Task.isCancelled {
                let before = frames.value
                if sinceRead == .zero, let agents = try? await backend.subagents(for: sessionID),
                    frames.value == before
                {
                    await hear(agents)
                }
                try? await Task.sleep(for: beat)
                await tick()
                sinceRead += beat
                if sinceRead >= agentReread { sinceRead = .zero }
            }
        }
        defer { clock.cancel() }
        for await agents in changes {
            if Task.isCancelled { break }
            frames.increment()
            await hear(agents)
        }
    }

    /// How many frames the stream has delivered, so a read that was out while one landed — and so
    /// is older than what the frame said — is dropped rather than put over it.
    private final class FrameCount: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func increment() { lock.withLock { count += 1 } }
    }

    private var lastState: [String: ConversationState] = [:]
    /// Those that have moved on since they were last read.
    private var behind: Set<String> = []

    /// Takes a conversation as it streams in. A change to how its work stands is read at once, and so
    /// is everything an open peek shows. Any other only moves words the board says again in a moment:
    /// it is noted now and read with the next publication, so six agents writing at once cost a
    /// reading each a publication, and not one for every word.
    private func hear(_ id: String, _ state: ConversationState) {
        let standing = Standing(state)
        guard facts[id] != nil, var watch = watches[id], watch.standing == standing, !isPeeked(id) else {
            catchUp(id)
            watches[id]?.standing = standing
            return absorb(id, state)
        }
        lastState[id] = state
        behind.insert(id)
        if Self.signature(of: state) != watch.signature {
            Self.mark(state, in: &watch, at: clock())
            watches[id] = watch
        }
        publish()
    }

    /// Reads what an agent has said since it was last read, if anything.
    private func catchUp(_ id: String) {
        guard behind.contains(id), let state = lastState[id] else { return }
        absorb(id, state)
    }

    /// Writes down that a conversation moved, and when this device first saw each call of its turn.
    private static func mark(_ state: ConversationState, in watch: inout Watch, isQuiet: Bool = false, at now: Date) {
        let signature = signature(of: state)
        if signature != watch.signature, !isQuiet {
            watch.signature = signature
            watch.stamps = AgentBeat.pruned(watch.stamps + [now], now: now)
        }
        for call in LiveActivityReading.turnCalls(in: state) where watch.seen[call.id] == nil {
            watch.seen[call.id] = now
        }
    }

    private func absorb(_ id: String, _ state: ConversationState, quiet: Bool = false) {
        guard var watch = watches[id], let entry = entries.first(where: { key($0) == id }) else {
            return
        }
        guard facts[id] != nil || !state.isLoadingTranscript else { return }
        let now = clock()
        lastState[id] = state
        behind.remove(id)
        let signature = Self.signature(of: state)
        Self.mark(state, in: &watch, isQuiet: quiet, at: now)
        for ask in state.pendingPermissions.map(\.id) + state.pendingQuestions.map(\.id)
        where watch.seen[ask] == nil {
            watch.seen[ask] = now
        }
        let before = facts[id]
        var after = AgentFacts.read(
            state: state, agents: watch.agents, seen: watch.seen, stamps: watch.stamps, now: now,
            catalog: setup.catalog(entry.profileID))
        if watch.planSignature != signature {
            watch.plan = AgentLine.plan(in: state)
            watch.planSignature = signature
        }
        after.plan = watch.plan
        if let before, before.isRunning, !after.isRunning {
            watch.endedAt = now
        } else if after.isRunning {
            watch.endedAt = nil
        }
        let busy = after.phase != .idle || WorkSettle.Reading(state).isBusy
        if busy, watch.workBegan == nil {
            watch.workBegan = after.startedAt ?? now
        } else if !busy, let began = watch.workBegan {
            record(ending: entry, before: before ?? after, state: state, began: began, at: now)
            watch.workBegan = nil
        }
        after.told = told(id, state: state, settled: !busy, at: now)
        facts[id] = after
        watches[id] = watch
        tell(id)
        note(entry, facts: after, at: now)
        if before?.isRunning != after.isRunning || before?.ask != after.ask { rebalance() }
        publish()
    }

    private static func signature(of state: ConversationState) -> Int {
        var hasher = Hasher()
        hasher.combine(state.messages.count)
        hasher.combine(state.status)
        hasher.combine(state.pendingPermissions.count)
        hasher.combine(state.pendingQuestions.count)
        if let last = state.messages.last {
            hasher.combine(last.id)
            hasher.combine(last.parts.count)
            if let part = last.parts.last, case .tool(let call) = part.kind {
                hasher.combine(call.status)
            }
        }
        return hasher.finalize()
    }

    /// Writes down an ending once the work is over — the turn closed and nothing it started is
    /// still running — so a session that handed its work to the background is never filed as done
    /// while that work goes on.
    private func record(
        ending entry: SessionEntry, before: AgentFacts, state: ConversationState, began: Date?,
        at now: Date
    ) {
        let outcome: AgentFinish.Outcome =
            state.lastFailure != nil ? .failed : (state.interruption != nil ? .stopped : .done)
        let id = key(entry)
        finished.removeAll { $0.id == id }
        let edits = AgentLine.edits(in: state)
        var finish = AgentFinish(
            id: id, profileID: entry.profileID, sessionID: entry.session.id,
            title: AgentSession.isPlaceholderTitle(entry.session.title)
                ? Localized.text("New chat") : entry.session.title,
            machine: entry.profileName, outcome: outcome,
            line: AgentFinish.line(
                outcome: outcome,
                duration: (began ?? before.startedAt).map { now.timeIntervalSince($0) },
                tools: before.toolCount, files: max(edits.count, before.touched.count),
                failure: state.lastFailure?.message),
            endedAt: now, unread: true,
            reason: outcome == .failed ? state.lastFailure?.message : nil)
        finish.brief = WallBrief(
            said: outcome == .failed ? nil : AgentLine.said(in: state), files: edits)
        finish.crest = AgentCrest.read(entry)
        finished.append(finish)
        finished = Array(
            finished.filter { now.timeIntervalSince($0.endedAt) < AgentBoard.finishedWindow }
                .suffix(30))
        log.end(id: id, outcome: outcome, at: now)
    }

    private func note(_ entry: SessionEntry, facts: AgentFacts, at now: Date) {
        let id = key(entry)
        let phase: AgentHourPhase?
        switch facts.phase {
        case .working, .retrying: phase = .working
        case .needsYou: phase = .needsYou
        case .background: phase = .background
        case .idle: phase = nil
        }
        let title =
            AgentSession.isPlaceholderTitle(entry.session.title)
            ? Localized.text("New chat") : entry.session.title
        log.note(
            id: id, profileID: entry.profileID, sessionID: entry.session.id, title: title,
            machine: entry.profileName, phase: phase, at: now)
        for child in facts.children {
            log.note(
                id: id + "#" + child.id, parentID: id, profileID: entry.profileID,
                sessionID: entry.session.id, title: child.title, machine: entry.profileName,
                phase: child.isActive ? (child.kind == .background ? .background : .working) : nil,
                at: now)
        }
    }

    private func publish() {
        dirty = true
        guard publisher == nil else { return }
        publisher = Task { [weak self] in
            while !Task.isCancelled, let self, await self.flush() {
                try? await Task.sleep(for: await self.breath)
            }
        }
    }

    /// How long the board rests between two publications: the best part of a second, and hardly at
    /// all just after it was opened, when every transcript that comes in is what the person waits for.
    private var breath: Duration {
        clock().timeIntervalSince(openedAt) < 3 ? .milliseconds(120) : .milliseconds(900)
    }

    private func flush() -> Bool {
        guard dirty else {
            publisher = nil
            return false
        }
        for id in behind { catchUp(id) }
        dirty = false
        let next = read()
        if next != board {
            board = next
            for continuation in subscribers.values { continuation.yield(next) }
        }
        return true
    }

    private func read() -> AgentBoard {
        let sources = entries.map { entry in
            AgentSource(
                entry: entry, facts: facts[key(entry)], reachable: reachability[entry.profileID],
                unread: unread.contains(key(entry)), isComing: watches[key(entry)] != nil)
        }
        return AgentBoard.read(sources: sources, finished: finished, now: clock())
    }
}
