import AppKit
import CodingAgentKit
import QuartzCore
import TailscodeCore

/// The Mac's side of Core's `HostClock`: a monotonic clock and one display link that runs the
/// window's `TileDrain` once a frame, paused whenever nothing is dirty.
///
/// A stream used to hand every state to the main thread as it arrived and build it there and
/// then; now a state lands in its pane's latest-wins mailbox and the frame applies whatever is
/// newest, focused pane first, inside a 4 ms budget. A display link is not served to a window that
/// is occluded, on a sleeping screen or never shown, so a guard 100 ms after any request drains
/// anyway: a stream's last state can never wait on a frame that is not coming.
final class MacHostClock: NSObject, HostClock, @unchecked Sendable {
    private let lock = NSLock()
    private var pending = false
    weak var drain: TileDrain?
    /// Work that rides the same pass ahead of the panes: the edge services' newest states.
    @MainActor var beforePass: (() -> Void)?
    @MainActor private var link: CADisplayLink?
    @MainActor private var guardArmed = false
    @MainActor private var wakeArmed: TimeInterval?
    @MainActor private var lastRun: TimeInterval = 0
    @MainActor private var lastEdgePass: TimeInterval = 0
    /// When the next pass may run. A pass is charged for everything it set off — its applies and
    /// the layout, display and Core Animation commit AppKit runs for them before the run loop turns
    /// again — and the next one waits until that cost is `duty` of the time since it started, so
    /// streaming panes never take more than that share of the main thread however heavy one frame
    /// is. Charging the applies alone left the commit, which costs three to five times as much,
    /// uncounted: the main thread sat at 0.8 with five panes in a Release build.
    @MainActor private var restUntil: TimeInterval = 0
    static let duty: Double = 0.25
    /// The start of the pass whose commit has not been measured yet.
    @MainActor private var chargedFrom: TimeInterval?
    @MainActor private var turnObserver: CFRunLoopObserver?
    @MainActor private(set) var linkTicks = 0
    @MainActor private(set) var guardRuns = 0
    @MainActor private(set) var drainPasses = 0
    @MainActor private(set) var worstPass: TimeInterval = 0
    /// Passes charged with their commit, and the time those frames cost, for the bench.
    @MainActor private(set) var chargedFrames = 0
    @MainActor private(set) var chargedTime: TimeInterval = 0
    @MainActor private(set) var worstFrame: TimeInterval = 0

    static let starvationGuard: TimeInterval = 0.1

    /// The view whose screen paces the link. Changing it retires the link it had.
    @MainActor weak var host: NSView? {
        didSet {
            guard host !== oldValue else { return }
            link?.invalidate()
            link = nil
        }
    }

    @MainActor override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(budgetChanged), name: MotionBudget.didChange, object: nil)
    }

    func now() -> TimeInterval { CACurrentMediaTime() }

    func requestDrain() {
        lock.lock()
        let first = !pending
        pending = true
        lock.unlock()
        guard first else { return }
        if Thread.isMainThread {
            MainThread.call { arm() }
        } else {
            DispatchQueue.main.async { MainThread.call { self.arm() } }
        }
    }

    private var isPending: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pending
    }

    /// Whether the link exists and is running, for a selftest that proves a settled window owns
    /// no clock.
    @MainActor var isTicking: Bool { link.map { !$0.isPaused } ?? false }

    /// Runs one pass now, whatever the frame is doing; the selftest's way of saying "one frame".
    @MainActor func drainNow() {
        runDrain()
    }

    /// The set host, or else the window on screen: a harness that never names one still gets
    /// frames.
    @MainActor private var pacing: NSView? {
        host ?? NSApp?.windows.first { $0.isVisible && $0.contentView != nil }?.contentView
    }

    /// Whether the window the link would pace is one nobody can see: covered, minimised or in a hidden
    /// app. Such a window is not served frames, and a link left running for it would be woken for
    /// nothing; the guard below drains what is pending on its own clock.
    ///
    /// A window that is on screen in an app that is not in front is NOT hidden: the person is looking
    /// at it while they work in another app, and the compositor serves it frames. Asking for the app
    /// to be in front as well (`DisplayGate.allows`) parked every pane's mailbox until the window was
    /// clicked, so a running turn stayed frozen on screen while its states arrived.
    /// `allowsColosseum` is the rule for a window that is drawn without being the front one.
    @MainActor private var pacingIsHidden: Bool {
        guard let watching = pacing, watching.window != nil else { return false }
        return !DisplayGate.allowsColosseum(watching)
    }

    @MainActor private func arm() {
        if pacingIsHidden {
            link?.isPaused = true
            armGuard()
            return
        }
        if link == nil, let host = pacing, host.window != nil {
            let made = host.displayLink(target: self, selector: #selector(tick))
            made.preferredFrameRateRange = Self.range
            made.add(to: .main, forMode: .common)
            link = made
        }
        if let link {
            link.isPaused = false
        } else {
            DispatchQueue.main.async { MainThread.call { self.runIfPending() } }
        }
        armGuard()
    }

    @MainActor private func armGuard() {
        guard !guardArmed else { return }
        guardArmed = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.starvationGuard) {
            MainThread.call { self.guardFired() }
        }
    }

    @MainActor private func guardFired() {
        guardArmed = false
        guard isPending else { return }
        if pacingIsHidden {
            runEdgesOnly()
            armGuard()
            return
        }
        if now() >= restUntil, now() - lastRun >= Self.starvationGuard {
            guardRuns += 1
            runDrain()
        }
        if isPending { armGuard() }
    }

    /// The frame a hidden window is not given still has a duty to the person: a notice for a turn
    /// that ended while they were in another app has to be raised. Only the edge services run —
    /// never layout or a commit for a window nobody can see — and at a quarter-second, which is
    /// faster than a notice can be read and slower than a frame.
    @MainActor private func runEdgesOnly() {
        let moment = now()
        guard moment - lastEdgePass >= 0.25 else { return }
        lastEdgePass = moment
        beforePass?()
    }

    @MainActor private func runIfPending() {
        guard isPending else { return }
        let wait = restUntil - now()
        guard wait <= 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                MainThread.call { self.runIfPending() }
            }
            return
        }
        runDrain()
    }

    @objc private func tick(_ link: CADisplayLink) {
        MainThread.call {
            linkTicks += 1
            guard now() >= restUntil else { return }
            runDrain()
        }
    }

    @MainActor private func runDrain() {
        lock.lock()
        pending = false
        lock.unlock()
        let start = now()
        lastRun = start
        beforePass?()
        let outcome = drain?.run()
        drainPasses += 1
        let took = now() - start
        worstPass = max(worstPass, took)
        restUntil = start + took / Self.duty
        if outcome?.applied.isEmpty == false {
            chargedFrom = start
            observeTurn()
        }
        if !isPending { link?.isPaused = true }
        if let wakeAt = outcome?.wakeAt, wakeArmed.map({ wakeAt < $0 }) ?? true {
            wakeArmed = wakeAt
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, wakeAt - now())) {
                MainThread.call {
                    self.wakeArmed = nil
                    self.requestDrain()
                }
            }
        }
    }

    /// Watches for the end of the run-loop turn a pass ran in. The display link fires inside the
    /// update cycle's step and AppKit lays out, displays and commits in the same step, so the first
    /// observer callout after a pass — the next turn starting, or the loop going to sleep — is where
    /// the frame it caused has been paid for.
    @MainActor private func observeTurn() {
        guard turnObserver == nil else { return }
        let activities: CFRunLoopActivity = [.beforeTimers, .beforeWaiting, .exit]
        let clock = WeakBox(self)
        let observer = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, activities.rawValue, true, CFIndex.max
        ) { @Sendable _, _ in
            DispatchQueue.main.async { MainThread.call { clock.value?.turnEnded() } }
        }
        guard let observer else { return }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        turnObserver = observer
    }

    @MainActor private func turnEnded() {
        removeTurnObserver()
        guard let started = chargedFrom else { return }
        chargedFrom = nil
        let cost = now() - started
        chargedFrames += 1
        chargedTime += cost
        worstFrame = max(worstFrame, cost)
        restUntil = max(restUntil, started + cost / Self.duty)
    }

    /// The observer lives for the one turn it was made for. Left installed it enqueued a main-queue
    /// block on every run-loop turn for the life of the process — two per turn of an idle window —
    /// which kept the loop from ever resting and made the governor read its own bookkeeping as load.
    @MainActor private func removeTurnObserver() {
        guard let observer = turnObserver else { return }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        CFRunLoopObserverInvalidate(observer)
        turnObserver = nil
    }

    /// The governor's tick cap, read the same way the cascade reads it.
    @MainActor private static var range: CAFrameRateRange { MotionBudget.cascadeRange }

    @objc private func budgetChanged() {
        MainThread.call { link?.preferredFrameRateRange = Self.range }
    }
}

/// The edge services' doorway out of the hub. The hub calls it on its stream task for every state;
/// one latest-wins box per conversation, read at the start of the frame's drain pass, means the
/// main thread is woken no more often than the frame and never sees more than the newest state —
/// waking it once per state, with nothing to draw, cost a run-loop pass and a commit every time.
final class MacLiveEdges: LiveEdges, @unchecked Sendable {
    private let lock = NSLock()
    private var boxes: [LiveKey: LatestWins<ConversationState>] = [:]
    private var dirty: [LiveKey] = []
    private let clock: HostClock

    init(clock: HostClock) {
        self.clock = clock
    }

    func observe(_ key: LiveKey, _ state: ConversationState) {
        lock.lock()
        let box = boxes[key] ?? LatestWins<ConversationState>()
        boxes[key] = box
        let fresh = box.post(state)
        if fresh { dirty.append(key) }
        lock.unlock()
        if fresh { clock.requestDrain() }
    }

    /// Every conversation's newest state since the last pass, once each.
    func take() -> [(LiveKey, ConversationState)] {
        lock.lock()
        let keys = dirty
        dirty = []
        let held = keys.compactMap { key in boxes[key].map { (key, $0) } }
        lock.unlock()
        return held.compactMap { key, box in box.take().map { (key, $0) } }
    }

    func forget(_ key: LiveKey) {
        lock.lock()
        boxes[key] = nil
        lock.unlock()
    }
}

/// The process's live conversations and the work that belongs to a conversation rather than to a
/// pane: one `AgentConversation` per chat however many panes, watches and warm-ups hold it, one
/// notification per state, one drain of the send queue, one presence reading for the list.
///
/// Every pane, the window's background watch and the hover warmer used to build an instance of
/// their own, so a chat in two panes ran two reducers and two persist chains, notified twice and
/// could send its queue's head twice. Here the hub owns the stream; `instances` is only how a pane
/// gets the same conversation synchronously for sending, and it forgets a chat once the hub has.
@MainActor
final class TileRuntime {
    static let shared = TileRuntime()

    let clock = MacHostClock()
    let drain: TileDrain
    let edges: MacLiveEdges
    let hub: ConversationHub

    private var instances: [LiveKey: AgentConversation] = [:]
    private var backends: [LiveKey: any CodingAgentBackend] = [:]
    private var entries: [LiveKey: SessionEntry] = [:]
    /// The panes holding each chat in the order they took it; the first drains its queue.
    private var holders: [LiveKey: [ObjectIdentifier]] = [:]
    private var watches: [LiveKey: LiveLease] = [:]
    private var watchReadings: [LiveKey: SessionPresence] = [:]
    private var handoffs: [LiveKey: TurnHandoff] = [:]
    private var draining: Set<LiveKey> = []
    private var heldQueues: [LiveKey: ConversationQueue] = [:]
    private var redialDelay: [LiveKey: TimeInterval] = [:]
    private var redialArmed: Set<LiveKey> = []

    /// What each watched conversation's last state said, for the chat list's WORKING, keyed the
    /// way the stores are keyed.
    private(set) var backgroundPresence: [String: SessionPresence] = [:]
    /// Told when a watched conversation's reading changes or its watch ends.
    var onPresenceChanged: (() -> Void)?
    /// States the edge services handled, per conversation: at most one per state the hub received,
    /// whatever the pane count.
    private(set) var edgeStates: [LiveKey: Int] = [:]

    private init() {
        drain = TileDrain(clock: clock)
        edges = MacLiveEdges(clock: clock)
        hub = ConversationHub(
            open: { key in await TileRuntime.shared.instance(for: key) },
            clock: clock, edges: edges)
        clock.drain = drain
        clock.beforePass = { [weak self] in self?.serviceEdges() }
    }

    private func serviceEdges() {
        for (key, state) in edges.take() { process(key, state) }
    }

    static func key(_ entry: SessionEntry) -> LiveKey {
        LiveKey(profileID: entry.profileID, sessionID: entry.session.id)
    }

    static func storeKey(_ key: LiveKey) -> String {
        SessionPinStore.key(key.profileID, key.sessionID)
    }

    private func instance(for key: LiveKey) -> AgentConversation? {
        if let held = instances[key] { return held }
        guard let backend = backends[key] else { return nil }
        let made = AgentConversation(
            backend: backend, sessionID: key.sessionID, cache: AppCache.sessionCache)
        instances[key] = made
        return made
    }

    /// The one conversation for a chat, made now if nobody holds it. Chats the hub has let go of
    /// are forgotten first, so a chat opened again later dials fresh the way an open always did.
    func conversation(for entry: SessionEntry, backend: any CodingAgentBackend) -> AgentConversation {
        sweep()
        let key = Self.key(entry)
        backends[key] = backend
        entries[key] = entry
        if let held = instances[key] { return held }
        let made = AgentConversation(
            backend: backend, sessionID: entry.session.id, cache: AppCache.sessionCache)
        instances[key] = made
        return made
    }

    /// The chats of a machine are reached another way now, under the names every pane and watch already
    /// holds them by: each is opened again through `backend` and nobody loses their hold on it.
    func reseat(_ profileID: String, through backend: any CodingAgentBackend) {
        for key in instances.keys where key.profileID == profileID {
            instances[key] = nil
            backends[key] = backend
            hub.reopen(key)
        }
    }

    /// Hands every chat the hub holds the title the chat list now carries, so a notice raised
    /// for a conversation the server named after it opened wears that name rather than the one
    /// it opened under. Says whether any title moved.
    @discardableResult
    func adoptTitles(from listed: [SessionEntry]) -> Bool {
        var moved = false
        for (key, held) in entries {
            guard let fresh = listed.first(where: {
                $0.profileID == held.profileID && $0.session.id == held.session.id
            }), let renamed = held.adoptingTitle(from: fresh)
            else { continue }
            entries[key] = renamed
            moved = true
        }
        return moved
    }

    private var sweepPending = false

    private func sweep() {
        let live = Set(hub.keys)
        for key in instances.keys where !live.contains(key) && holders[key] == nil {
            instances[key] = nil
            backends[key] = nil
            entries[key] = nil
            edgeStates[key] = nil
            redialDelay[key] = nil
            edges.forget(key)
            MacNotifier.shared.releaseConversation(profileID: key.profileID, sessionID: key.sessionID)
        }
    }

    /// The conversation a chat already has in this process, if any: what an answer from a
    /// notification goes through so the open chat's card settles with the server.
    func heldConversation(_ key: LiveKey) -> AgentConversation? {
        instances[key]
    }

    /// An interest in a chat, with the conversation to send through.
    func lease(
        _ entry: SessionEntry, backend: any CodingAgentBackend, interest: LiveInterest,
        dirty: @escaping @Sendable () -> Void
    ) -> (LiveLease, AgentConversation) {
        let conversation = conversation(for: entry, backend: backend)
        return (hub.lease(Self.key(entry), interest: interest, dirty: dirty), conversation)
    }

    /// A pane taking a chat: a full lease whose every new state wakes the frame's drain.
    func attach(
        _ pane: AnyObject, entry: SessionEntry, backend: any CodingAgentBackend
    ) -> (LiveLease, AgentConversation) {
        let drain = self.drain
        let taken = lease(entry, backend: backend, interest: .full) { drain.wake() }
        let key = Self.key(entry)
        let id = ObjectIdentifier(pane)
        if !(holders[key]?.contains(id) ?? false) { holders[key, default: []].append(id) }
        return taken
    }

    func detach(_ pane: ObjectIdentifier, from key: LiveKey) {
        holders[key]?.removeAll { $0 == pane }
        if holders[key]?.isEmpty == true { holders[key] = nil }
        sweepAfterGrace()
    }

    /// Forgets the chats nobody holds once the hub's grace has let their streams go. A sweep ran
    /// only when the next chat was opened, so the last chat a closed pane showed kept its
    /// conversation, and every message in it, for as long as nothing else was opened.
    private func sweepAfterGrace() {
        guard !sweepPending else { return }
        sweepPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + ConversationHub.defaultGrace + 2) { [weak self] in
            MainThread.call {
                self?.sweepPending = false
                self?.sweep()
            }
        }
    }

    /// Whether this pane is the one that drains its chat's queue: the first that took it. A chat in
    /// two panes drains once.
    func ownsQueue(_ pane: AnyObject, of key: LiveKey) -> Bool {
        holders[key]?.first == ObjectIdentifier(pane)
    }

    func paneCount(_ key: LiveKey) -> Int { holders[key]?.count ?? 0 }

    /// Keeps a chat's stream for its edge services after the pane showing it moved on, so a turn
    /// still in flight keeps its WORKING seat, notifies when it ends and drains its queue.
    func watch(_ entry: SessionEntry, backend: any CodingAgentBackend) {
        let key = Self.key(entry)
        guard watches[key] == nil else { return }
        let (taken, _) = lease(entry, backend: backend, interest: .watching) {}
        watches[key] = taken
        watchReadings[key] = .running(nil)
        handoffs[key] = TurnHandoff()
    }

    func isWatching(_ key: LiveKey) -> Bool { watches[key] != nil }

    /// Lets go of every chat of a machine this Mac no longer shows.
    func stopWatching(profileID: String) {
        for key in watches.keys where key.profileID == profileID { stopWatching(key) }
    }

    func stopWatching(_ key: LiveKey) {
        watches.removeValue(forKey: key)?.cancel()
        watchReadings[key] = nil
        handoffs[key] = nil
        heldQueues[key] = nil
        backgroundPresence[Self.storeKey(key)] = nil
    }

    /// One state, once per conversation however many panes show it.
    func process(_ key: LiveKey, _ state: ConversationState) {
        edgeStates[key, default: 0] += 1
        if let entry = entries[key] {
            MacNotifier.shared.observeConversation(
                profileID: key.profileID, sessionID: key.sessionID,
                title: MissedActivity.name(
                    title: entry.session.title,
                    latestPrompt: state.messages.last { $0.role == .user }?
                        .parts.compactMap(\.text).joined(separator: "\n")),
                state: state, heldQueue: heldQueues[key]?.count ?? 0)
        }
        noteConnection(key, state)
        guard watches[key] != nil, paneCount(key) == 0 else { return }
        watchStep(key, state)
    }

    /// A stream the Kit gave up on ends, and the hub does not redial on its own; while anything
    /// still holds the chat it is asked again, backing off from 2 s to 30 s as a pane's own loop
    /// used to.
    private func noteConnection(_ key: LiveKey, _ state: ConversationState) {
        if state.connection == .live {
            redialDelay[key] = nil
            return
        }
        guard state.connection == .offline, !redialArmed.contains(key) else { return }
        let delay = redialDelay[key] ?? 2
        redialDelay[key] = min(30, delay * 2)
        redialArmed.insert(key)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            MainThread.call {
                let runtime = TileRuntime.shared
                runtime.redialArmed.remove(key)
                guard runtime.hub.leaseCount(key) > 0, !runtime.hub.isStreaming(key) else { return }
                runtime.hub.reevaluate(key)
            }
        }
    }

    private func watchStep(_ key: LiveKey, _ state: ConversationState) {
        var handoff = handoffs[key] ?? TurnHandoff()
        handoff.observe(state, sendsInFlight: draining.contains(key))
        handoffs[key] = handoff
        if drainHeld(key, state: state) { return }
        let reading = SessionPresence.reading(state, step: nil)
        let changed = reading != watchReadings[key]
        watchReadings[key] = reading
        backgroundPresence[Self.storeKey(key)] = reading
        if reading == .unobserved {
            stopWatching(key)
            onPresenceChanged?()
            return
        }
        if changed { onPresenceChanged?() }
    }

    /// A conversation no pane shows still owes its queue: the next waiting message goes the moment
    /// the turn yields, taken atomically from the store so nothing else can send the same head.
    /// The disk read and the send run off the main thread; the handoff opens at once so the next
    /// state cannot start a second drain.
    private func drainHeld(_ key: LiveKey, state: ConversationState) -> Bool {
        handOverHeld(key)
        guard !draining.contains(key), let handoff = handoffs[key],
            SendQueueDrain.mayDrain(state, handoff: handoff),
            let routing = queueRouting(key),
            heldQueue(key).holdsDeviceHead(routing: routing),
            let conversation = instances[key]
        else { return false }
        draining.insert(key)
        handoffs[key]?.begin(after: state)
        Task.detached {
            guard let next = SendQueueStore.takeFirst(
                profileID: key.profileID, sessionID: key.sessionID,
                where: { routing.holder(of: $0) == .device })
            else {
                await TileRuntime.shared.drainEnded(key, sent: false)
                return
            }
            do {
                try await conversation.send(
                    next.text, model: next.model, reasoningEffort: next.effort,
                    attachments: next.attachments)
                await TileRuntime.shared.drainEnded(key, sent: true)
            } catch {
                SendQueueStore.update(profileID: key.profileID, sessionID: key.sessionID) {
                    $0.requeueAtHead(next)
                }
                await TileRuntime.shared.drainEnded(key, sent: false)
            }
        }
        return true
    }

    private func heldQueue(_ key: LiveKey) -> ConversationQueue {
        if let held = heldQueues[key] { return held }
        let made = ConversationQueue(profileID: key.profileID, sessionID: key.sessionID)
        heldQueues[key] = made
        return made
    }

    private func queueRouting(_ key: LiveKey) -> QueueRouting? {
        backends[key].map { QueueRouting(capabilities: $0.capabilities, profileID: key.profileID) }
    }

    /// A conversation no pane shows still owes the server what was written for it: a message
    /// written offline, or left in the store by a version that held everything on the device,
    /// is handed over the moment a state shows the server answering.
    private func handOverHeld(_ key: LiveKey) {
        guard let conversation = instances[key], let routing = queueRouting(key) else { return }
        let queue = heldQueue(key)
        queue.adopt()
        guard queue.holdsServerBound(routing: routing) else { return }
        Task { await queue.flush(through: conversation, routing: routing) }
    }

    private func drainEnded(_ key: LiveKey, sent: Bool) {
        draining.remove(key)
        if !sent { handoffs[key]?.end() }
    }
}
