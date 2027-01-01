import CodingAgentKit
import Foundation

/// One live conversation's address: the profile it lives under and the session.
public struct LiveKey: Hashable, Sendable {
    public let profileID: String
    public let sessionID: String

    public init(profileID: String, sessionID: String) {
        self.profileID = profileID
        self.sessionID = sessionID
    }
}

/// What a consumer wants from a conversation. It decides what the hub does, not what the consumer
/// sees: every lease is handed the newest state. `full` and `glance` keep the stream open;
/// `watching` keeps it only while the edge services need it.
public enum LiveInterest: Int, Comparable, Sendable {
    case watching = 0
    case glance = 1
    case full = 2

    public static func < (lhs: LiveInterest, rhs: LiveInterest) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// The work that belongs to a conversation rather than to a pane showing it: notifications, the
/// send-queue drain, the presence ledger, the turn handoff. The hub calls it once per state per
/// conversation, however many panes show the chat, which is what ends duplicate notifications and
/// a queue head sent twice.
public protocol LiveEdges: Sendable {
    /// Called on the hub's stream task, in order, for every state the hub receives for `key`.
    func observe(_ key: LiveKey, _ state: ConversationState)

    /// Whether a conversation held only by `watching` leases still needs its stream: a held send
    /// queue, a turn the person asked to be told about. Called outside the hub's lock.
    func needsStream(_ key: LiveKey) -> Bool
}

extension LiveEdges {
    public func needsStream(_ key: LiveKey) -> Bool { true }
}

/// One state as a lease sees it, numbered per conversation so a consumer can tell it skipped some.
public struct LiveFrame: Sendable, Equatable {
    public let state: ConversationState
    public let sequence: UInt64

    public init(state: ConversationState, sequence: UInt64) {
        self.state = state
        self.sequence = sequence
    }
}

/// One live conversation per `(profile, session)`, process-wide, fanned out to every consumer
/// through a latest-wins mailbox each.
///
/// Every pane used to build its own `AgentConversation`, so two panes on one chat, or a pane and a
/// background watch, ran two reducers, two refresh chains and two persist chains and could each
/// send the queue's head. The hub owns the one conversation and its one `states()` subscription,
/// posts every state into each lease's mailbox (with its lock held, so no lease is ever left on the
/// older of two, and firing the lease's `dirty` once per clean-to-dirty transition) and runs the
/// edge services once. When nothing needs the stream any more it waits a grace period, so a
/// rebalance of densities does not redial, and then cancels the subscription, which stops the Kit's
/// run loop.
public final class ConversationHub: @unchecked Sendable {
    public typealias Scheduler = @Sendable (TimeInterval, @escaping @Sendable () -> Void) -> Void

    /// How long a stream outlives its last lease.
    public static let defaultGrace: TimeInterval = 5

    /// How many conversations keep their last transcript after the stream is gone.
    public static let shelfLimit = 6

    /// How long a shelved transcript is still worth showing first.
    public static let shelfLife: TimeInterval = 900

    /// Runs `work` after `delay` seconds on a background task; never on a main queue.
    public static let sleepScheduler: Scheduler = { delay, work in
        Task.detached(priority: .utility) {
            try? await Task.sleep(for: .seconds(max(0, delay)))
            work()
        }
    }

    private struct LeaseRecord {
        let mailbox: LatestWins<LiveFrame>
        let dirty: @Sendable () -> Void
        var interest: LiveInterest
    }

    private final class Entry: @unchecked Sendable {
        var opening: Task<AgentConversation?, Never>?
        var subscription: Task<Void, Never>?
        var subscriptionID: UInt64 = 0
        var leases: [UInt64: LeaseRecord] = [:]
        var latest: LiveFrame?
        /// When `latest` was received, so an open can tell a conversation it watched a moment ago
        /// from one it has held, quiet, for long enough that the server may have moved.
        var latestAt: TimeInterval?
        var lastOpenRead: TimeInterval?
        var sequence: UInt64 = 0
        var releaseDue: TimeInterval?
        var graceID: UInt64 = 0
        var redials = 0
        var refreshPriority: RefreshPriority?
        var revision: UInt64 = 0
        var seed: [ChatMessage]?
    }

    private struct Shelved {
        let state: ConversationState
        let sequence: UInt64
        let at: TimeInterval
    }

    private let open: @Sendable (LiveKey) async -> AgentConversation?
    private let clock: HostClock
    private let edges: LiveEdges
    private let grace: TimeInterval
    private let schedule: Scheduler
    private let lock = NSLock()
    private var entries: [LiveKey: Entry] = [:]
    private var shelf: [LiveKey: Shelved] = [:]
    private var shelfOrder: [LiveKey] = []
    private var shelfSweepArmed = false
    private var letGo: (@Sendable () -> Void)?
    private var nextID: UInt64 = 0
    private var reliefToken: MemoryReliefToken?

    public init(
        open: @escaping @Sendable (LiveKey) async -> AgentConversation?,
        clock: HostClock,
        edges: LiveEdges,
        grace: TimeInterval = ConversationHub.defaultGrace,
        schedule: @escaping Scheduler = ConversationHub.sleepScheduler
    ) {
        self.open = open
        self.clock = clock
        self.edges = edges
        self.grace = grace
        self.schedule = schedule
        reliefToken = MemoryRelief.shared.register(name: "shelved transcripts") {
            [weak self] _ in self?.clearShelf()
        }
    }

    deinit {
        reliefToken?.cancel()
    }

    /// Takes an interest in a conversation. The lease is handed the newest state the hub already
    /// holds at once, and every later one through its mailbox; `dirty` must be O(1) and callable on
    /// any thread.
    public func lease(
        _ key: LiveKey, interest: LiveInterest, dirty: @escaping @Sendable () -> Void
    ) -> LiveLease {
        let mailbox = LatestWins<LiveFrame>()
        lock.lock()
        nextID += 1
        let id = nextID
        let entry = entries[key] ?? Entry()
        if entries[key] == nil, let shelved = takeShelved(key) {
            entry.latest = LiveFrame(state: shelved.state, sequence: shelved.sequence)
            entry.latestAt = shelved.at
            entry.sequence = shelved.sequence
            entry.seed = shelved.state.messages
        }
        entries[key] = entry
        if entry.opening == nil {
            let open = self.open
            entry.opening = Task { await open(key) }
        }
        entry.leases[id] = LeaseRecord(mailbox: mailbox, dirty: dirty, interest: interest)
        entry.revision &+= 1
        let held = entry.latest
        let reading = clock.now()
        let askAgain =
            interest >= .full && entry.subscription != nil
            && ChatOpenRead.needed(
                hasTranscript: held?.state.hasLoadedTranscript ?? false,
                changedAt: entry.latestAt, lastAsked: entry.lastOpenRead, now: reading)
        let opening = askAgain ? entry.opening : nil
        if askAgain { entry.lastOpenRead = reading }
        let landed = held.map(mailbox.post) ?? false
        lock.unlock()
        if landed { dirty() }
        if let opening {
            Task { try? await opening.value?.refresh() }
        }
        reconcile(key)
        return LiveLease(hub: self, key: key, id: id, mailbox: mailbox)
    }

    /// The shared conversation for a key something already holds a lease on, for sending through
    /// it. Nil when nothing does, or when the open failed.
    public func conversation(for key: LiveKey) async -> AgentConversation? {
        await opening(key)?.value
    }

    private func opening(_ key: LiveKey) -> Task<AgentConversation?, Never>? {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]?.opening
    }

    /// The newest state the hub holds for a key.
    public func latest(_ key: LiveKey) -> LiveFrame? {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]?.latest
    }

    /// Whether the hub holds a subscription for a key, counting one inside its grace period.
    public func isStreaming(_ key: LiveKey) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]?.subscription != nil
    }

    /// Every key the hub holds anything for.
    public var keys: [LiveKey] {
        lock.lock()
        defer { lock.unlock() }
        return Array(entries.keys)
    }

    public func leaseCount(_ key: LiveKey) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]?.leases.count ?? 0
    }

    /// Asks the hub to decide again whether a key needs its stream, after something the edge
    /// services read changed (a message queued, a notification asked for).
    public func reevaluate(_ key: LiveKey) {
        reconcile(key)
    }

    /// The chat behind `key` is reached another way now, under the same name: its conversation is
    /// opened again through `open`, and every lease on it stays. What is on screen stays with them,
    /// as it does for a chat visited again, until the new conversation has a transcript of its own.
    public func reopen(_ key: LiveKey) {
        lock.lock()
        shelf[key] = nil
        shelfOrder.removeAll { $0 == key }
        guard let entry = entries[key] else {
            lock.unlock()
            return
        }
        let subscription = entry.subscription
        let opening = entry.opening
        let open = self.open
        entry.subscription = nil
        entry.subscriptionID &+= 1
        entry.graceID &+= 1
        entry.releaseDue = nil
        entry.redials = 0
        entry.refreshPriority = nil
        entry.lastOpenRead = nil
        entry.revision &+= 1
        if let latest = entry.latest, latest.state.hasLoadedTranscript { entry.seed = latest.state.messages }
        entry.opening = Task { await open(key) }
        lock.unlock()
        subscription?.cancel()
        opening?.cancel()
        reconcile(key)
    }

    func setInterest(_ key: LiveKey, id: UInt64, interest: LiveInterest) {
        lock.lock()
        guard let entry = entries[key], entry.leases[id] != nil else {
            lock.unlock()
            return
        }
        entry.leases[id]?.interest = interest
        entry.revision &+= 1
        lock.unlock()
        reconcile(key)
    }

    func release(_ key: LiveKey, id: UInt64) {
        lock.lock()
        guard let entry = entries[key], entry.leases.removeValue(forKey: id) != nil else {
            lock.unlock()
            return
        }
        entry.revision &+= 1
        lock.unlock()
        reconcile(key)
    }

    /// The one place the stream is started, kept, put on grace or ended. The edge services are
    /// asked outside the lock, so an implementation may call back into the hub.
    private func reconcile(_ key: LiveKey) {
        lock.lock()
        guard let entry = entries[key] else {
            lock.unlock()
            return
        }
        let interests = entry.leases.values.map(\.interest)
        let revision = entry.revision
        let priority = Self.refreshPriority(for: interests)
        let changed = !interests.isEmpty && entry.refreshPriority != priority
        if changed { entry.refreshPriority = priority }
        let opening = changed ? entry.opening : nil
        lock.unlock()
        if let opening {
            Task { await opening.value?.setRefreshPriority(priority) }
        }
        let wants: Bool
        if interests.contains(where: { $0 >= .glance }) {
            wants = true
        } else if !interests.isEmpty {
            wants = edges.needsStream(key)
        } else {
            wants = false
        }
        lock.lock()
        defer { lock.unlock() }
        guard let current = entries[key], current === entry else { return }
        guard current.revision == revision else {
            lock.unlock()
            reconcile(key)
            lock.lock()
            return
        }
        if wants {
            current.releaseDue = nil
            current.graceID &+= 1
            if current.subscription == nil { subscribe(key, entry: current) }
            return
        }
        guard current.subscription != nil else {
            if current.leases.isEmpty { drop(key, entry: current) }
            return
        }
        guard current.releaseDue == nil else { return }
        armGrace(key, entry: current, delay: grace)
    }

    /// Where a conversation's transcript refetches stand when several wait: the one a full pane
    /// shows goes first, one only a glance or a watch holds goes last.
    static func refreshPriority(for interests: [LiveInterest]) -> RefreshPriority {
        if interests.contains(.full) { return .foreground }
        if interests.contains(.glance) { return .normal }
        return .background
    }

    private func armGrace(_ key: LiveKey, entry: Entry, delay: TimeInterval) {
        entry.graceID &+= 1
        let graceID = entry.graceID
        entry.releaseDue = clock.now() + delay
        schedule(delay) { [weak self] in self?.graceElapsed(key, graceID: graceID) }
    }

    /// The grace timer firing. A timer that fires early is re-armed for what is left, so the
    /// injected clock, not the scheduler, decides when the stream ends.
    private func graceElapsed(_ key: LiveKey, graceID: UInt64) {
        lock.lock()
        guard let entry = entries[key], entry.graceID == graceID, let due = entry.releaseDue else {
            lock.unlock()
            return
        }
        let remaining = due - clock.now()
        if remaining > 0 {
            armGrace(key, entry: entry, delay: remaining)
            entry.releaseDue = due
            lock.unlock()
            return
        }
        entry.releaseDue = nil
        entry.subscriptionID &+= 1
        let subscription = entry.subscription
        entry.subscription = nil
        if entry.leases.isEmpty { drop(key, entry: entry) }
        lock.unlock()
        subscription?.cancel()
    }

    private func drop(_ key: LiveKey, entry: Entry) {
        entry.subscription?.cancel()
        entry.subscription = nil
        entry.opening?.cancel()
        entries[key] = nil
        if let frame = entry.latest { shelve(key, frame) }
        letGo?()
    }

    /// Tells the host each time the hub lets go of a conversation or of a shelved transcript, so a
    /// host whose allocator keeps what is freed can hand it back to the system. Called with the
    /// hub's lock held: `handler` must be O(1), callable on any thread, and must not call the hub.
    public func onLetGo(_ handler: @escaping @Sendable () -> Void) {
        lock.lock()
        letGo = handler
        lock.unlock()
    }

    /// Keeps what a conversation last said once nothing is listening, as the transcript alone:
    /// the words, none of the live facts around them. A lease taken on the key before the shelf
    /// expires starts from them, so a chat visited again is on screen before the conversation is
    /// rebuilt and its server asked, and what arrives then is a refinement of a page that is
    /// already there rather than a replacement for a blank one. Called with the lock held.
    private func shelve(_ key: LiveKey, _ frame: LiveFrame) {
        guard frame.state.hasLoadedTranscript, !frame.state.messages.isEmpty else { return }
        let transcript = ConversationState(
            messages: frame.state.messages, status: .unknown, connection: .connecting,
            hasLoadedTranscript: true)
        shelf[key] = Shelved(state: transcript, sequence: frame.sequence, at: clock.now())
        shelfOrder.removeAll { $0 == key }
        shelfOrder.append(key)
        while shelfOrder.count > Self.shelfLimit {
            shelf[shelfOrder.removeFirst()] = nil
        }
        armShelfSweep(after: Self.shelfLife)
    }

    /// One timer for the whole shelf, due when its oldest transcript stops being worth showing.
    /// Called with the lock held.
    private func armShelfSweep(after delay: TimeInterval) {
        guard !shelfSweepArmed else { return }
        shelfSweepArmed = true
        schedule(delay + 1) { [weak self] in self?.sweepShelf() }
    }

    /// Lets go of every shelved transcript too old to be shown first. A transcript used to stay
    /// until six newer ones pushed it off, so a chat closed in the morning was still held, whole,
    /// in the evening. A timer that fires early is re-armed for what is left, so the injected
    /// clock decides.
    private func sweepShelf() {
        lock.lock()
        defer { lock.unlock() }
        shelfSweepArmed = false
        let now = clock.now()
        let expired = shelfOrder.filter { key in shelf[key].map { now - $0.at > Self.shelfLife } ?? true }
        for key in expired { shelf[key] = nil }
        shelfOrder.removeAll { shelf[$0] == nil }
        if let oldest = shelfOrder.compactMap({ shelf[$0]?.at }).min() {
            armShelfSweep(after: max(0, Self.shelfLife - (now - oldest)))
        }
        if !expired.isEmpty { letGo?() }
    }

    /// The shelved transcript for a key if it is still young enough, taken off the shelf: the next
    /// drop puts back whatever is newest. Called with the lock held.
    private func takeShelved(_ key: LiveKey) -> Shelved? {
        guard let shelved = shelf.removeValue(forKey: key) else { return nil }
        shelfOrder.removeAll { $0 == key }
        return clock.now() - shelved.at <= Self.shelfLife ? shelved : nil
    }

    /// Whether a state from a conversation that has only just been rebuilt says anything the
    /// shelved transcript does not: words, or a connection that has stopped being a first try.
    /// The empty state a conversation opens with is neither and is not posted, and one that says
    /// something before its transcript has loaded (connected, or failed) is posted over the
    /// shelved words rather than none, so the page never goes blank to be filled in again.
    private static func isMoreThanBlank(_ state: ConversationState) -> Bool {
        state.hasLoadedTranscript || state.lastFailure != nil || state.connection != .connecting
    }

    /// Lets go of every shelved transcript, for a host under memory pressure.
    public func clearShelf() {
        lock.lock()
        let held = !shelf.isEmpty
        shelf = [:]
        shelfOrder = []
        if held { letGo?() }
        lock.unlock()
    }

    /// How many transcripts are on the shelf, for a harness.
    public var shelved: Int {
        lock.lock()
        defer { lock.unlock() }
        return shelf.count
    }

    private func subscribe(_ key: LiveKey, entry: Entry) {
        if entry.opening == nil {
            let open = self.open
            entry.opening = Task { await open(key) }
        }
        guard let opening = entry.opening else { return }
        entry.subscriptionID &+= 1
        let id = entry.subscriptionID
        entry.subscription = Task { [weak self, weak entry] in
            guard let conversation = await opening.value, !Task.isCancelled else {
                if let entry { self?.subscriptionEnded(key, entry: entry, id: id, opened: false) }
                return
            }
            let stream = await conversation.states()
            for await state in stream {
                if Task.isCancelled { break }
                guard let entry else { break }
                self?.receive(key, entry: entry, state, subscriptionID: id)
            }
            if let entry { self?.subscriptionEnded(key, entry: entry, id: id, opened: true) }
        }
    }

    /// A subscription that ended on its own — an open that failed, a stream that finished — leaves
    /// the entry ready for the next lease or reevaluation to try again, rather than looking live.
    /// A stream that opened and then ended while leases still hold the key is dialled again after a
    /// backoff (2, 4, 8 … 30 s, reset by a live state), because the Kit finishes its subscribers on
    /// a failure it calls terminal and a pane that is still showing the chat must not go quiet for
    /// good; an open that failed waits for the next lease, as a server nobody has configured does.
    ///
    /// The entry is compared by identity as well as by subscription number: a key dropped and
    /// leased again starts a fresh entry whose numbering starts again, and a cancelled
    /// subscription of the old one must not be read as the new one ending.
    private func subscriptionEnded(_ key: LiveKey, entry ended: Entry, id: UInt64, opened: Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[key], entry === ended, entry.subscriptionID == id else { return }
        entry.subscription = nil
        if !opened { entry.opening = nil }
        if entry.leases.isEmpty {
            drop(key, entry: entry)
            return
        }
        guard opened else { return }
        entry.redials += 1
        let delay = min(Self.maxRedialDelay, pow(2, Double(min(entry.redials, 5))))
        schedule(delay) { [weak self] in self?.reconcile(key) }
    }

    /// The longest wait before a finished stream is dialled again.
    public static let maxRedialDelay: TimeInterval = 30

    private func receive(
        _ key: LiveKey, entry received: Entry, _ state: ConversationState, subscriptionID: UInt64
    ) {
        lock.lock()
        guard let entry = entries[key], entry === received, entry.subscriptionID == subscriptionID
        else {
            lock.unlock()
            return
        }
        var state = state
        if let seed = entry.seed {
            guard Self.isMoreThanBlank(state) else {
                lock.unlock()
                return
            }
            if state.hasLoadedTranscript {
                entry.seed = nil
            } else {
                state.messages = seed
            }
        }
        entry.sequence &+= 1
        if state.connection == .live { entry.redials = 0 }
        let frame = LiveFrame(state: state, sequence: entry.sequence)
        entry.latest = frame
        entry.latestAt = clock.now()
        let records = Array(entry.leases.values)
        let watchingOnly = !records.isEmpty && records.allSatisfy { $0.interest == .watching }
        let woken = records.filter { $0.mailbox.post(frame) }
        lock.unlock()
        for record in woken { record.dirty() }
        edges.observe(key, state)
        if watchingOnly { reconcile(key) }
    }
}

/// A consumer's hold on one live conversation. Cancelled by hand, by its `PaneLifetime`, or when
/// it is released; cancelling twice is harmless.
public final class LiveLease: @unchecked Sendable {
    public let key: LiveKey
    private let hub: ConversationHub
    private let id: UInt64
    private let mailbox: LatestWins<LiveFrame>
    private let lock = NSLock()
    private var cancelled = false

    init(hub: ConversationHub, key: LiveKey, id: UInt64, mailbox: LatestWins<LiveFrame>) {
        self.hub = hub
        self.key = key
        self.id = id
        self.mailbox = mailbox
    }

    deinit {
        hub.release(key, id: id)
    }

    /// The newest frame since the last take, or nil when nothing new arrived. O(1).
    public func take() -> LiveFrame? {
        mailbox.take()
    }

    /// Whether a frame is waiting, for a drain slot's `hasWork`.
    public var hasFrame: Bool { mailbox.isDirty }

    public func set(interest: LiveInterest) {
        guard !isCancelled else { return }
        hub.setInterest(key, id: id, interest: interest)
    }

    /// The shared conversation, for sending through it.
    public func conversation() async -> AgentConversation? {
        await hub.conversation(for: key)
    }

    public func cancel() {
        lock.lock()
        let first = !cancelled
        cancelled = true
        lock.unlock()
        if first { hub.release(key, id: id) }
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}
