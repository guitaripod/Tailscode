import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit
import UserNotifications

/// Tracks the live status of sessions across the app so the list can show pills and completion
/// notifications fire even after you leave the chat. Keeps an in-flight conversation's view model
/// alive until its turn settles, then releases it.
@MainActor
final class SessionActivity {
    static let shared = SessionActivity()

    enum Status: Equatable {
        case idle, running, awaitingApproval
        /// No turn is open here, and the conversation's process is still working on the machine.
        case background(tasks: Int)
        /// No turn is open here, the process still holds the chat, and the server has found the
        /// work stuck.
        case stalled(tasks: Int)
    }

    static let didChange = Notification.Name("SessionActivity.didChange")

    private(set) var statuses: [String: Status] = [:]
    private var retained: [String: ChatViewModel] = [:]

    private init() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                for viewModel in SessionActivity.shared.retained.values {
                    viewModel.resync()
                }
            }
        }
    }

    func status(for sessionID: String) -> Status {
        statuses[sessionID] ?? .idle
    }

    /// Whether the turn running in `entry`'s chat runs at ultracode, as far as this device can tell without asking
    /// anyone: the word in the prompt of a turn it follows, or the tier picked for the chat.
    func runsUltracode(_ entry: SessionEntry) -> Bool {
        if let held = retained[entry.session.id],
            Ultracode.turnInvoked(held.state) || held.currentEffort == Ultracode.effortLevel
        {
            return true
        }
        return ModelBadge.chip(for: entry)?.isUltracode == true
    }

    /// The view model kept alive for an in-flight turn, so reopening the chat
    /// reuses it instead of building a fresh one — otherwise queued messages
    /// and optimistic echoes, which live only on the view model, are lost.
    /// Wakes a view model for every conversation the store is holding a message for, so a queue
    /// written before the process ended goes when its turn yields rather than when somebody
    /// happens to open the chat. Called once the chat list can name the sessions; a held
    /// conversation the list no longer has is left in the store for a listing that does.
    func wakeHeldQueues(
        entries: [SessionEntry], backend: (String) -> (any CodingAgentBackend)?
    ) {
        for record in SendQueueStore.all() {
            guard retained[record.sessionID] == nil,
                let entry = entries.first(where: {
                    $0.session.id == record.sessionID && $0.profileID == record.profileID
                }),
                let backend = backend(record.profileID)
            else { continue }
            let viewModel = ChatViewModel(
                backend: backend, session: entry.session, contextID: entry.profileID,
                serverName: entry.profileName)
            retained[record.sessionID] = viewModel
            MidgarLog.info(
                "queue wake session=\(record.sessionID) held=\(record.items.count)", category: .chat)
            viewModel.start()
        }
    }

    /// Opens a card for every conversation the listing says is working while the app is in front —
    /// a turn sent from a desktop, drained from a queue, run on a schedule or begun by the machine
    /// itself — so leaving the app leaves every turn in progress on the Lock Screen, and wakes a
    /// view model to follow each one to its end. Only while cards for turns started elsewhere are
    /// on and the listing itself still says the turn runs; never for a muted chat, and never past
    /// `LiveActivityFollow.limit` cards standing at once, ended ones included.
    func followRunning(
        entries: [SessionEntry], backend: (String) -> (any CodingAgentBackend)?
    ) {
        guard UIApplication.shared.applicationState == .active,
            AppPreferences.liveActivitiesEnabled, LiveActivitySettings.followsElsewhere,
            AppActivityController.allowed
        else { return }
        let cards = AppActivityController.shared
        for entry in entries where entry.session.isActive != true { cards.rested(entry.session.id) }
        let running = entries.filter { entry in
            entry.session.archived != true && !entry.session.isSubagent
                && !entry.profileID.hasPrefix(DemoWorld.profilePrefix) && entry.profileID != DeviceChat.profileID
                && turnRunning(entry.session)
        }
        rewatch(running, following: cards, backend: backend)
        let opening = running.filter { LiveActivityRoom.listedRunning($0.session) }
        guard !opening.isEmpty else { return }
        let candidates = opening.map { entry in
            LiveActivityFollow.Candidate(
                sessionID: entry.session.id, movedAt: entry.session.updatedAt,
                waitsOnYou: status(for: entry.session.id) == .awaitingApproval)
        }
        let following = Set(opening.map(\.session.id).filter { cards.follows($0) })
            .union(cards.declined)
        let chosen = LiveActivityFollow.choose(
            candidates, following: following, muted: AppPreferences.noticeRules.muted,
            standing: ProAccess.shared.hasProAccess ? cards.standingCount : cards.liveCount,
            limit: ProAccess.shared.hasProAccess ? LiveActivityFollow.limit(for: LiveActivitySettings.size) : 1)
        for sessionID in chosen {
            guard let entry = opening.first(where: { $0.session.id == sessionID }),
                let backend = backend(entry.profileID)
            else { continue }
            let title =
                AgentSession.isPlaceholderTitle(entry.session.title)
                ? String(localized: "Agent session") : entry.session.title
            cards.start(
                sessionID: sessionID, sessionTitle: title, serverName: entry.profileName,
                profileID: entry.profileID,
                onPushToken: AppActivityController.tokenSink(
                    backend: backend, sessionID: sessionID, title: title),
                serverAlerts: AppActivityController.serverAlerts(profileID: entry.profileID),
                claim: .followed)
            MidgarLog.info("Live Activity opened for a turn working elsewhere \(sessionID)", category: .chat)
            if let held = retained[sessionID] {
                held.cardFollowed = true
                continue
            }
            let viewModel = ChatViewModel(
                backend: backend, session: entry.session, contextID: entry.profileID,
                serverName: entry.profileName)
            viewModel.isBound = false
            viewModel.cardFollowed = true
            retained[sessionID] = viewModel
            viewModel.start()
        }
    }

    /// Whether a conversation has a turn running, as well as this device can tell: first-hand for
    /// one it streams, and otherwise the listing's own word (`LiveActivityRoom.listedRunning`).
    private func turnRunning(_ session: AgentSession) -> Bool {
        if retained[session.id] != nil { return status(for: session.id) == .running }
        return LiveActivityRoom.listedRunning(session)
    }

    /// A card that is live for a running turn nothing here is watching any more — its stream gave
    /// up — gets a view model again, so it still settles when the turn ends.
    private func rewatch(
        _ running: [SessionEntry], following cards: AppActivityController,
        backend: (String) -> (any CodingAgentBackend)?
    ) {
        for entry in running where retained[entry.session.id] == nil && cards.isTracking(entry.session.id) {
            guard let backend = backend(entry.profileID) else { continue }
            let viewModel = ChatViewModel(
                backend: backend, session: entry.session, contextID: entry.profileID,
                serverName: entry.profileName)
            viewModel.isBound = false
            retained[entry.session.id] = viewModel
            MidgarLog.info("live card rewatch session=\(entry.session.id)", category: .chat)
            viewModel.start()
        }
    }

    /// Wakes a view model for every conversation whose Live Activity a previous process left live,
    /// so the turn it follows is watched to its end and the card settles when it does — rather than
    /// standing at whatever it last said until the platform ends it hours later. Each is woken once
    /// a launch: a server that cannot be reached is not asked again on every listing.
    func wakeLiveCards(
        entries: [SessionEntry], backend: (String) -> (any CodingAgentBackend)?
    ) {
        for sessionID in AppActivityController.shared.unwatchedLiveSessions
        where retained[sessionID] == nil && !wokenForCards.contains(sessionID) {
            guard let entry = entries.first(where: { $0.session.id == sessionID }),
                let backend = backend(entry.profileID)
            else { continue }
            wokenForCards.insert(sessionID)
            let viewModel = ChatViewModel(
                backend: backend, session: entry.session, contextID: entry.profileID,
                serverName: entry.profileName)
            viewModel.isBound = false
            retained[sessionID] = viewModel
            MidgarLog.info("live card wake session=\(sessionID)", category: .chat)
            viewModel.start()
        }
    }

    private var wokenForCards: Set<String> = []

    func retainedViewModel(for sessionID: String, contextID: String) -> ChatViewModel? {
        guard let viewModel = retained[sessionID], viewModel.contextID == contextID else {
            return nil
        }
        return viewModel
    }

    /// The conversations this device is driving whose turn the server has confirmed is running
    /// right now — the ones worth holding a background wait open for. A turn already waiting on
    /// the person needs no wait of its own: it has its own approval/question notification already.
    var runningConversations: [ChatViewModel] {
        retained.values.filter { statuses[$0.session.id] == .running }
    }

    /// What a session this device is driving is doing right now ("Running
    /// Edit"), for Home's live cards. Nil for sessions running elsewhere — their
    /// transcripts aren't streaming here, so nothing beyond liveness is known.
    func liveDetail(for sessionID: String) -> String? {
        guard let viewModel = retained[sessionID] else { return nil }
        return ChatViewModel.liveLine(for: viewModel.state)
    }

    /// What this device knows first-hand about a conversation, in the vocabulary a row is decided
    /// from. A conversation nothing here is driving is `.unobserved`, so the listing is the only
    /// witness and says no more than it knows.
    func presence(for sessionID: String) -> SessionPresence {
        switch status(for: sessionID) {
        case .running: return .running(liveDetail(for: sessionID))
        case .awaitingApproval: return .awaitingApproval
        case .background(let tasks): return .background(tasks: tasks)
        case .stalled(let tasks): return .stalled(tasks: tasks)
        case .idle: return .unobserved
        }
    }

    /// Every conversation this device is driving, read once, **without the step each is on**. A
    /// board walking a fleet asks this once and looks nothing up for the rest: everything missing
    /// is `.unobserved`.
    ///
    /// Naming the step reads the live transcript afresh (`LiveActivityReading.live`, which walks
    /// every message), and a board that asked for it paid milliseconds for each running turn on
    /// every rebuild — a second of that was most of the hitch during a live session. A row says
    /// the listing's own task line instead, and the chat's status line, which is drawn once and
    /// for the turn in front of the person, is where the step is spelled out.
    func presenceSummary() -> [String: SessionPresence] {
        var presence: [String: SessionPresence] = [:]
        presence.reserveCapacity(statuses.count)
        for (sessionID, status) in statuses {
            switch status {
            case .running: presence[sessionID] = .running(nil)
            case .awaitingApproval: presence[sessionID] = .awaitingApproval
            case .background(let tasks): presence[sessionID] = .background(tasks: tasks)
            case .stalled(let tasks): presence[sessionID] = .stalled(tasks: tasks)
            case .idle: break
            }
        }
        return presence
    }

    /// Every question a conversation this device streams is stopped on, by its chat.
    func approvalAsks() -> [String: ApprovalAsk] {
        var asks: [String: ApprovalAsk] = [:]
        for (sessionID, status) in statuses where status == .awaitingApproval {
            asks[sessionID] = approvalAsk(for: sessionID)
        }
        return asks
    }

    /// What a turn waiting on the person is asking to do, for a conversation this device is
    /// streaming. Anything else has no call in hand and the row says the plain thing.
    func approvalAsk(for sessionID: String) -> ApprovalAsk? {
        guard status(for: sessionID) == .awaitingApproval, let viewModel = retained[sessionID]
        else { return nil }
        return ApprovalAsk.reading(in: viewModel.state)
    }

    /// The view model following a listed chat's conversation here, if one is.
    func followed(_ entry: SessionEntry) -> ChatViewModel? {
        guard let held = retained[entry.session.id], held.contextID == entry.profileID else { return nil }
        return held
    }

    /// How many turns this device is driving on one server right now — which is exactly what a
    /// restart of that server would stop, and so what a person is owed before pressing it.
    func workingCount(onProfile profileID: String) -> Int {
        retained.values.filter { $0.contextID == profileID && status(for: $0.session.id) != .idle }
            .count
    }

    /// What a conversation this device is driving has told it, in the vocabulary the row and the
    /// desktop bands share. A reading nobody has answered yet says nothing at all: it leaves the
    /// last thing a witness did say standing, because settling on the gap between two witnesses
    /// drops the retained view model and announces a turn nobody watched finish.
    func update(
        sessionID: String, profileID: String, title: String, presence: SessionPresence,
        keepAlive: ChatViewModel
    ) {
        guard let status = Self.status(for: presence) else { return }
        switch status {
        case .running, .awaitingApproval, .background, .stalled:
            retained[sessionID] = keepAlive
        case .idle:
            retained[sessionID] = nil
        }
        let previous = statuses[sessionID] ?? .idle
        if status == .running, previous != .running {
            TurnEndGate.reset(profileID: profileID, sessionID: sessionID)
            if UIApplication.shared.applicationState != .active {
                TurnWaitCenter.shared.arm(profileID: profileID, sessionID: sessionID, backend: keepAlive.backend)
            }
        }
        follow(
            sessionID: sessionID, profileID: profileID, title: title, keepAlive: keepAlive)
        guard previous != status else {
            if status != .idle { postLiveTick() }
            return
        }
        statuses[sessionID] = status
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    private var settle = WorkSettle()

    /// Folds the conversation into the settle and says what the person asked to hear: the work
    /// ending, once nothing it started is still running and nothing has started again for the
    /// grace, or every turn when they chose that. A settled ending is handed to the system to
    /// deliver after the grace, so a phone the system suspends in the meantime still says it, and
    /// is taken back the moment the work starts again.
    private func follow(
        sessionID: String, profileID: String, title: String, keepAlive: ChatViewModel
    ) {
        let rules = AppPreferences.noticeRules
        let reading = WorkSettle.Reading(
            keepAlive.state,
            heldQueue: keepAlive.queueHeldAfterFailure ? 0 : keepAlive.queue.count)
        let change = settle.observe("\(profileID)/\(sessionID)", reading, at: Date())
        _ = settle.due(at: Date())
        let identifier = "done:\(sessionID)"
        noteCard(change, sessionID: sessionID)
        if change.resumed {
            summaries.removeValue(forKey: sessionID)?.cancel()
            NotificationManager.withdraw(identifiers: [identifier])
            TurnEndGate.reset(profileID: profileID, sessionID: sessionID)
        }
        let ending: WorkSettle.Ending?
        let delay: TimeInterval?
        switch rules.finish {
        case .everyTurn:
            ending = change.turnEnded
            delay = nil
        case .settled, .failures:
            ending = change.settling
            delay = WorkSettle.grace
        case .never:
            ending = nil
            delay = nil
        }
        guard let ending,
            rules.admits(failed: ending.failed, length: ending.length, sessionID: sessionID)
        else { return }
        TurnWaitCenter.shared.cancel(sessionID: sessionID)
        let body =
            ending.failed
            ? String(localized: "The turn failed.") : String(localized: "Your agent finished.")
        if PushRegistrar.covers(profileID: profileID) {
            recordMissed(
                identifier: identifier, profileID: profileID, sessionID: sessionID,
                title: title, body: body, failed: ending.failed)
            return
        }
        guard TurnEndGate.claim(profileID: profileID, sessionID: sessionID) || change.settling?.failed == true
        else {
            MidgarLog.info(
                "work ended locally but already claimed by the background wait; skipping duplicate banner for session=\(sessionID)",
                category: .lifecycle
            )
            return
        }
        let ended = keepAlive.state
        var notice = (ending.failed
            ? NoticeReader.wire(turnFailed: ended) : NoticeReader.wire(turnEnded: ended))
            .located(on: keepAlive.serverName, agent: keepAlive.backend.agentType.rawValue)
        notice.seconds = Int(ending.length.rounded())
        NotificationManager.notify(
            kind: .turnComplete, title: title, body: body, identifier: identifier,
            sessionID: sessionID, profileID: profileID, notice: notice,
            activity: ending.failed ? .turnFailed : .turnEnded, after: delay)
        if let delay {
            sumUp(
                notice, work: NoticeGist.work(in: ended, title: title), title: title, body: body, identifier: identifier,
                sessionID: sessionID, profileID: profileID, due: Date().addingTimeInterval(delay))
        }
    }

    private var summaries: [String: Task<Void, Never>] = [:]

    /// Has the notice that waits out its grace say what the work came to, when the person's own model
    /// answers before it is due. It is raised again in its own place, and only while it still waits
    /// there: one that was taken back, held for a desk or delivered is left as it is.
    private func sumUp(
        _ notice: NoticeWire, work: FinishedWork, title: String, body: String, identifier: String,
        sessionID: String, profileID: String, due: Date
    ) {
        summaries.removeValue(forKey: sessionID)?.cancel()
        summaries[sessionID] = Task { [weak self] in
            let told = await NoticeGist.told(notice, title: title, work: work, within: due.timeIntervalSinceNow - 2)
            guard told.gist != nil, !Task.isCancelled else { return }
            let waiting = await UNUserNotificationCenter.current().pendingNotificationRequests()
            guard !Task.isCancelled, waiting.contains(where: { $0.identifier == identifier }),
                UIApplication.shared.applicationState != .active
            else { return }
            self?.summaries[sessionID] = nil
            ActivityInbox.retell(identifier, as: NoticeContent.carriedBody(told, keeping: body))
            NotificationManager.notify(
                kind: .turnComplete, title: title, body: body, identifier: identifier, sessionID: sessionID,
                profileID: profileID, notice: told, activity: .turnEnded, after: max(1, due.timeIntervalSinceNow))
        }
    }

    private var cardSettles: [String: Task<Void, Never>] = [:]

    /// Has the conversation's Live Activity speak once the work has stayed over for the grace, and
    /// not when it started again inside it. A phone suspended through the grace says nothing late:
    /// whatever woke it since has its own word for the ending.
    private func noteCard(_ change: WorkSettle.Change, sessionID: String) {
        if change.resumed { cardSettles.removeValue(forKey: sessionID)?.cancel() }
        guard let ending = change.settling else { return }
        cardSettles.removeValue(forKey: sessionID)?.cancel()
        let due = Date().addingTimeInterval(WorkSettle.grace)
        cardSettles[sessionID] = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(WorkSettle.grace))) != nil, let self else { return }
            self.cardSettles[sessionID] = nil
            guard Date().timeIntervalSince(due) < WorkSettle.grace else { return }
            AppActivityController.shared.workSettled(
                sessionID: sessionID, failed: ending.failed, length: ending.length)
        }
    }

    /// Nil for a witness that has not been told anything yet — the one reading this list must not
    /// act on. A failure and a turn nothing here can see any more are both idle: the pill says
    /// what is running, and neither of them is.
    private static func status(for presence: SessionPresence) -> Status? {
        switch presence {
        case .unsettled: return nil
        case .running: return .running
        case .awaitingApproval: return .awaitingApproval
        case .background(let tasks): return .background(tasks: tasks)
        case .stalled(let tasks): return .stalled(tasks: tasks)
        case .failed, .unobserved: return .idle
        }
    }

    /// A turn the bridge's own push already announced still happened, and is still something that
    /// can be missed — the notification came from somewhere else, but it lasts exactly as long.
    /// Only while the app is away: a turn that ends under your eyes is not news.
    private func recordMissed(
        identifier: String, profileID: String, sessionID: String, title: String, body: String,
        failed: Bool
    ) {
        guard UIApplication.shared.applicationState != .active else { return }
        ActivityInbox.record([
            MissedActivity(
                identifier: identifier, profileID: profileID, sessionID: sessionID, title: title,
                body: body, reason: failed ? .turnFailed : .turnEnded)
        ])
    }

    private var lastLiveTick: Date = .distantPast

    /// A running turn changes its detail line ("Thinking", "Running Edit") many
    /// times a second. Home shows that at a glance, so ticks are rate limited to
    /// one every two seconds — enough to look alive, cheap enough to ignore.
    private func postLiveTick() {
        guard Date().timeIntervalSince(lastLiveTick) > 2 else { return }
        lastLiveTick = Date()
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// A view model that stopped streaming is no longer a witness, so it stops speaking for its
    /// conversation and the listing says what the session is doing. It stays kept, because what
    /// it holds that did not go lives nowhere else, and the next open picks it up and streams.
    func stoppedWatching(_ viewModel: ChatViewModel) {
        guard retained[viewModel.session.id] === viewModel else { return }
        settleUnobserved(viewModel.session.id)
    }

    /// Drops a session whose observing stream died without reaching idle — the
    /// turn may still be running server-side, but nothing on this device can
    /// see it finish, so keeping the pill and the retained view model would
    /// show "working" forever. No completion notification: the agent didn't
    /// finish, we just lost sight of it.
    func markUnobserved(sessionID: String) {
        retained[sessionID] = nil
        settleUnobserved(sessionID)
    }

    private func settleUnobserved(_ sessionID: String) {
        guard let current = statuses[sessionID], current != .idle else { return }
        statuses[sessionID] = .idle
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    #if DEBUG
        /// A turn starting or stopping on a conversation nothing here is driving, for `ActivitySoak`.
        func soakFlip(_ sessionID: String) {
            statuses[sessionID] = status(for: sessionID) == .running ? .idle : .running
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }

        /// The live tick a running turn posts, for `ActivitySoak`.
        func soakTick() {
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    #endif
}
