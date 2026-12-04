import CodingAgentKit
import Foundation

/// Tells the servers what this device decided about its conversations, and promptly.
///
/// A mark is made in a list that answers from the device, so the press cannot wait on a server and
/// must not be lost when there is none in reach. Each press leaves an intent behind
/// (``MarkIntent``, or ``PendingSaveIntent`` for a bookmark); this delivers them — a second after
/// the last press, so a swipe down a list that marks twelve chats read is twelve requests in one
/// breath rather than twelve round trips on the main thread's heels, and again whenever a listing
/// lands. A server that keeps no marks retires the intent unsent and the mark stays on the device,
/// which is where it has always lived; a server that could not be reached keeps it for next time.
public final class SessionMarkSync: @unchecked Sendable {
    public static let shared = SessionMarkSync()

    public typealias BackendFor = @Sendable (String) async -> (any CodingAgentBackend)?

    private let lock = NSLock()
    private var backendFor: BackendFor?
    private var scheduled: Task<Void, Never>?
    private var looking: [String: [String: Date]] = [:]
    private var lookedAt: [String: Date] = [:]
    private var lookups: Set<String> = []

    /// The least time between two looks at one server's read marks, so a listing that refreshes
    /// every few seconds, and the pushes between, ask once in that time.
    static let lookupSpacing: Duration = .seconds(8)

    /// Says how to reach the servers. Until a client does, a press only leaves its intent behind
    /// and the next listing's drain delivers it.
    public func configure(backendFor: @escaping BackendFor) {
        lock.lock()
        self.backendFor = backendFor
        lock.unlock()
        schedule(after: .seconds(2))
    }

    /// Asks for a drain soon. The first request in a burst sets the clock and the ones behind it
    /// ride along, so a press every second still reaches the server every second and a half.
    public func schedule(after delay: Duration = .milliseconds(1200)) {
        lock.lock()
        defer { lock.unlock() }
        guard backendFor != nil, scheduled == nil else { return }
        scheduled = Task { [weak self] in
            try? await Task.sleep(for: delay)
            await self?.run()
        }
    }

    private func run() async {
        guard let resolve = takeResolver() else { return }
        await Self.drain(backendFor: resolve)
    }

    private func takeResolver() -> BackendFor? {
        lock.lock()
        defer { lock.unlock() }
        scheduled = nil
        return backendFor
    }

    /// Delivers every undelivered decision, bookmarks and marks alike.
    /// - Returns: whether anything was delivered, which is the caller's cue to re-read the listing.
    @discardableResult
    public static func drain(backendFor: BackendFor) async -> Bool {
        let saved = await SavedChatSync.drain(backendFor: backendFor)
        let marks = await drain { intent in await deliver(intent, backendFor: backendFor) }
        return saved || marks
    }

    /// Delivers the marks one at a time, oldest first, so two presses on the same conversation
    /// reach the server in the order they were made.
    @discardableResult
    public static func drain(_ push: (MarkIntent) async -> SavedChatSync.Outcome) async -> Bool {
        let intents = MarkIntentStore.all().sorted { $0.at < $1.at }
        var delivered = false
        for intent in intents {
            switch await push(intent) {
            case .delivered:
                delivered = true
                MarkIntentStore.forget(intent, delivered: true)
            case .unsupported:
                MarkIntentStore.forget(intent)
            case .unreachable:
                continue
            }
        }
        return delivered
    }

    private static func deliver(_ intent: MarkIntent, backendFor: BackendFor) async
        -> SavedChatSync.Outcome
    {
        guard let profileID = intent.profileID ?? SessionOwners.profile(of: intent.sessionID)
        else { return .unreachable }
        guard let backend = await backendFor(profileID) else { return .unsupported }
        guard backend.capabilities.supportsSessionMarks else {
            guard intent.mark == .read else { return .unsupported }
            return await deliverToKeeper(intent, of: profileID, backendFor: backendFor)
        }
        return await push(intent, to: backend)
    }

    /// How long a look at a chat whose server's keeper is not known yet waits for it: at launch
    /// the opencode listing can land before the bridge's, and a press made then still belongs on
    /// the bridge. Past this, the look stays on the device, where it always lived.
    static let keeperWait: TimeInterval = 120

    /// Hands a look at a chat on a server that keeps no marks to the bridge on its machine.
    private static func deliverToKeeper(
        _ intent: MarkIntent, of profileID: String, backendFor: BackendFor
    ) async -> SavedChatSync.Outcome {
        guard let keeperID = await MarkKeepers.keeper(for: profileID) else {
            let young = Date().timeIntervalSince(intent.noted ?? intent.at) < keeperWait
            return young && !MarkKeepers.knows(profileID) ? .unreachable : .unsupported
        }
        guard let keeper = await backendFor(keeperID) else { return .unreachable }
        let outcome = await push(intent, to: keeper)
        if outcome == .unsupported { MarkKeepers.refused(keeperID) }
        return outcome
    }

    private static func push(_ intent: MarkIntent, to backend: any CodingAgentBackend) async
        -> SavedChatSync.Outcome
    {
        do {
            try await backend.setSessionMarks(intent.sessionID, intent.change)
            return .delivered
        } catch let error as AgentError {
            return error.isRetryable ? .unreachable : .unsupported
        } catch {
            return .unreachable
        }
    }

    /// Reads back the looks the keepers hold for chats on servers that keep no marks, for the rows
    /// a server just listed or pushed. One look per server at a time, at most every
    /// ``lookupSpacing``; rows that arrive meanwhile ride with the next.
    public func lookUpReads(_ entries: [SessionEntry]) {
        let rows = entries.filter { !$0.session.reportsMarks && $0.backendType != .claudeCode }
        guard !rows.isEmpty else { return }
        var start: [String] = []
        lock.lock()
        guard backendFor != nil else {
            lock.unlock()
            return
        }
        for row in rows { looking[row.profileID, default: [:]][row.session.id] = row.session.updatedAt }
        for profileID in Set(rows.map(\.profileID)) where lookups.insert(profileID).inserted {
            start.append(profileID)
        }
        lock.unlock()
        for profileID in start {
            Task { [weak self] in await self?.runLookups(for: profileID) }
        }
    }

    private func runLookups(for profileID: String) async {
        while let (resolve, rows, wait) = takeLookup(for: profileID) {
            if wait > .zero { try? await Task.sleep(for: wait) }
            let taken = takeRows(for: profileID) ?? rows
            await Self.lookUp(taken, of: profileID, backendFor: resolve)
        }
    }

    private func takeLookup(for profileID: String) -> (BackendFor, [String: Date], Duration)? {
        lock.lock()
        defer { lock.unlock() }
        guard let resolve = backendFor, let rows = looking[profileID], !rows.isEmpty else {
            lookups.remove(profileID)
            return nil
        }
        let since = lookedAt[profileID].map { Date().timeIntervalSince($0) } ?? .infinity
        let spacing = Double(Self.lookupSpacing.components.seconds)
        let wait = since >= spacing ? Duration.zero : .milliseconds(Int((spacing - since) * 1000))
        return (resolve, rows, wait)
    }

    private func takeRows(for profileID: String) -> [String: Date]? {
        lock.lock()
        defer { lock.unlock() }
        lookedAt[profileID] = Date()
        return looking.removeValue(forKey: profileID)
    }

    /// One look: what the keeper holds is taken unless this device is holding a decision about
    /// it, and what this device reads as read that the keeper holds nothing about is handed over.
    static func lookUp(_ rows: [String: Date], of profileID: String, backendFor: BackendFor) async {
        guard let keeperID = await MarkKeepers.keeper(for: profileID),
            let keeper = await backendFor(keeperID)
        else { return }
        let held: [String: Date]
        do {
            held = try await keeper.readMarks(of: Array(rows.keys))
        } catch let error as AgentError {
            if !error.isRetryable { MarkKeepers.refused(keeperID) }
            return
        } catch {
            return
        }
        let reports = held.map { (sessionID: $0.key, readAt: $0.value.timeIntervalSince1970) }
        SessionSeenStore.adopt(
            MarkReconcile.reads(
                local: SessionSeenStore.values(), reports: reports,
                held: MarkIntentStore.holding(.read)))
        handOver(rows.filter { held[$0.key] == nil }, of: profileID)
    }

    /// The looks this device made at chats nobody kept marks for, offered to their keeper: every
    /// chat the device reads as read and the keeper knows nothing about, dated by the device's own
    /// mark, or before any decision when it is read only for being older than the device's first
    /// look. The keeper weighs each by that date, so none overrules a decision another device
    /// made, and once delivered the keeper holds it, so each chat is offered once.
    static func handOver(_ unheld: [String: Date], of profileID: String) {
        let isUnread = SessionSeenStore.unreadEvaluator()
        let marks = SessionSeenStore.values()
        let intents = unheld.compactMap { sessionID, updatedAt -> MarkIntent? in
            guard !isUnread(sessionID, updatedAt) else { return nil }
            let at = marks[sessionID].map(Date.init(timeIntervalSince1970:))
                ?? SessionMarks.beforeAnyDecision
            return MarkIntent(
                sessionID: sessionID, profileID: profileID, mark: .read, on: true, at: at,
                updatedAt: updatedAt)
        }
        MarkIntentStore.note(intents)
    }
}
