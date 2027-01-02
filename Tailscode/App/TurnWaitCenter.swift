import CodingAgentKit
import CodingAgentKitApple
import Foundation
import MidgarCore
import TailscodeCore
import UIKit
import UserNotifications

/// The phone-held half of ``AppCapability/turnEndWhileAway``: one background-`URLSession` request
/// per running turn, answered only when it ends or needs the person, over the tailnet, with no
/// relay anywhere in the middle.
///
/// A task is armed while the app is still in front — a background session's task started there
/// runs at once, like a foreground request; one started after the app has already backgrounded is
/// merely discretionary and may never run at all — and is read back by whichever process is alive
/// when the daemon delivers the answer, this one or a fresh one the system launched to receive it.
/// Every wait is idempotent and carries no side effect, so two of them at once, a silent retry, or
/// one that simply drops is never a fault to fix, only a gap this device closes at the next chance.
@MainActor
final class TurnWaitCenter {
    static let shared = TurnWaitCenter()

    nonisolated static let sessionIdentifier = "com.guitaripod.tailscode.turnwait"
    nonisolated private static let maxConcurrentWaits = 8
    /// Comfortably past the bridges' own three-hour hold, so a `running` answer is read as the cap
    /// having been hit server-side rather than this session giving up first.
    nonisolated private static let resourceTimeout: TimeInterval = 3 * 60 * 60 + 5 * 60

    private struct TaskInfo: Codable {
        var profileID: String
        var sessionID: String
        var backend: String
        var armedAt: Date
        /// `desk` for a wait on the person leaving their desk, `renders` for one on pictures and clips;
        /// absent for a turn's.
        var kind: String?
    }

    nonisolated private static let deskKind = "desk"
    nonisolated private static let rendersKind = "renders"

    private struct Armed {
        let task: URLSessionTask
        let armedAt: Date
    }

    /// A profile's answer to "can this be waited on at all", held only long enough to be worth
    /// skipping a retry over — a transient misdiagnosis (a rotated password, a session that
    /// happened to be deleted, a tunnel hiccup mid-probe) must not read as a permanent fact about
    /// the server's age for the rest of the process's life.
    private struct UnsupportedMark {
        let support: TurnWaitSupport
        let markedAt: Date
    }

    private let sessionDelegate = TurnWaitSessionDelegate()
    /// The background session, built off the main thread: making one waits on `nsurlsessiond`,
    /// which can take longer than the launch watchdog's 30 seconds while the phone is still booting.
    private lazy var session: Task<URLSession, Never> = {
        let delegate = sessionDelegate
        return Task.detached(priority: .userInitiated) { Self.makeSession(delegate: delegate) }
    }()

    nonisolated private static func makeSession(delegate: TurnWaitSessionDelegate) -> URLSession {
        let config = URLSessionConfiguration.background(withIdentifier: sessionIdentifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.httpMaximumConnectionsPerHost = maxConcurrentWaits
        config.timeoutIntervalForResource = resourceTimeout
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    private var armed: [String: Armed] = [:]
    /// Keys claimed between the synchronous decision to arm and `armAsync` actually storing an
    /// `Armed` entry — without this, two calls to `arm` for the same turn (`SessionActivity`
    /// noticing `.running` and `sceneWillResignActive` walking every running conversation, say)
    /// can both pass the `armed[key] == nil` check across the `await`s in between and open two
    /// wait requests for one turn.
    private var arming: Set<String> = []
    private var unsupportedProfiles: [String: UnsupportedMark] = [:]
    /// How long an unsupported mark stands before the next `arm()` is allowed to ask again — long
    /// enough that a genuinely old server isn't reprobed on every backgrounding, short enough that
    /// a server updated or a password fixed mid-session recovers within the hour rather than
    /// needing a relaunch.
    private static let unsupportedRecheckInterval: TimeInterval = 30 * 60
    private var retriedOnce: Set<String> = []
    /// Keys this device cancelled on purpose, from `cancel(sessionID:)` — the completion that
    /// follows is expected and carries no news, whatever error it completes with, and must never
    /// be read as a transport failure worth retrying.
    private var cancelling: Set<String> = []
    private var pendingSystemCompletion: (() -> Void)?
    private var inFlight: [UUID: Task<Void, Never>] = [:]

    private(set) var lastCompletion: (sessionID: String, title: String?, state: String, at: Date)?

    private init() {
        sessionDelegate.center = self
    }

    /// Materializes the background session so its delegate reconnects to whatever the daemon is
    /// still holding for `sessionIdentifier` — an ordinary launch with waits still in flight, or
    /// one the system caused by delivering an answer. Idempotent: the session is a `lazy var`, so
    /// this only ever starts building it once per process, and never blocks the caller.
    func start() {
        _ = session
    }

    /// Called from `AppDelegate.application(_:handleEventsForBackgroundURLSession:completionHandler:)`.
    /// The handler is called once every completion this wake delivered has become a notification, a
    /// settled Live Activity and a diagnostics line — never before, or the process may be suspended
    /// mid-write.
    func awaitBackgroundEvents(completion: @escaping () -> Void) {
        pendingSystemCompletion = completion
        start()
    }

    /// Every conversation this device is driving whose turn the server has confirmed is running,
    /// most recently active first.
    private func armableSessions() -> [ChatViewModel] {
        SessionActivity.shared.runningConversations.sorted {
            ($0.state.messages.last?.createdAt ?? .distantPast)
                > ($1.state.messages.last?.createdAt ?? .distantPast)
        }
    }

    /// Called from `sceneWillResignActive`: everything already running when the app leaves the
    /// foreground needs a wait armed for it now, because nothing else will tell this device when it
    /// ends.
    func armForBackground() {
        let sessions = armableSessions()
        for viewModel in sessions.prefix(Self.maxConcurrentWaits) {
            arm(profileID: viewModel.contextID, sessionID: viewModel.session.id, backend: viewModel.backend)
        }
        for viewModel in sessions.dropFirst(Self.maxConcurrentWaits) {
            MidgarLog.info(
                "turnwait cap reached, not arming profile=\(viewModel.contextID) session=\(viewModel.session.id)",
                category: .lifecycle
            )
        }
        armRenderWaits()
    }

    /// One wait for each machine that has pictures or clips out and a server of this person's beside its
    /// ComfyUI, answered when the last of them is over. A machine that has no such server, or one from before
    /// the route, wakes nobody.
    private func armRenderWaits() {
        for (machine, ids) in StudioOut.jobs() {
            guard let profile = StudioOut.server(of: machine),
                let backend = ConnectionController.shared.makeBackend(for: profile)
            else { continue }
            let key = Self.key(profile.id, Self.rendersKind)
            guard armed[key] == nil, !arming.contains(key) else { continue }
            arming.insert(key)
            let box = BackgroundTaskBox()
            box.identifier = UIApplication.shared.beginBackgroundTask(withName: "TurnWaitCenter.renders") {
                MainActor.assumeIsolated { box.end() }
            }
            track { [weak self] in
                await self?.armRenders(ids, on: machine, profileID: profile.id, backend: backend)
                box.end()
            }
        }
    }

    private func armRenders(
        _ ids: [String], on machine: ForgeEndpoint, profileID: String, backend: any CodingAgentBackend
    ) async {
        let key = Self.key(profileID, Self.rendersKind)
        defer { arming.remove(key) }
        guard let request = try? await backend.renderWaitRequest(for: ids, port: machine.port) else { return }
        let session = await session.value
        let info = TaskInfo(
            profileID: profileID, sessionID: Self.rendersKind, backend: Self.rendersKind, armedAt: Date(),
            kind: Self.rendersKind)
        guard UIApplication.shared.applicationState != .active, let description = Self.encode(info) else { return }
        let task = session.downloadTask(with: request.request)
        task.taskDescription = description
        armed[key] = Armed(task: task, armedAt: info.armedAt)
        task.resume()
        MidgarLog.info("render wait armed for \(ids.count) on profile=\(profileID)", category: .connection)
        StudioActivity.shared.look()
    }

    /// Whether everything out is on a machine whose server wakes this app when it is over.
    var watchesRenders: Bool {
        let machines = StudioOut.jobs().keys
        guard !machines.isEmpty, ImageGenQueue.shared.out.allSatisfy({ $0.confirmed && !$0.endpoint.isCloud }) else { return false }
        return machines.allSatisfy { machine in
            StudioOut.server(of: machine).map { armed[Self.key($0.id, Self.rendersKind)] != nil } ?? false
        }
    }

    /// The app is in front and hears for itself.
    func cancelRenderWaits() {
        for key in armed.keys where key.hasSuffix("|\(Self.rendersKind)") {
            cancelling.insert(key)
            armed.removeValue(forKey: key)?.task.cancel()
        }
    }

    /// The machine is done, or the wait was cut short, which says nothing about the renders and is worth one
    /// more try.
    private func rendersAnswered(_ info: TaskInfo, status: Int, data: Data, error: Error?) async {
        let key = Self.key(info.profileID, info.sessionID)
        let answer = error == nil ? try? RenderWaitState.decode(status: status, body: data) : nil
        MidgarLog.info(
            "render wait on profile=\(info.profileID): \(answer?.rawValue ?? error?.localizedDescription ?? "status \(status)")",
            category: .connection)
        guard UIApplication.shared.applicationState != .active else { return }
        switch answer {
        case .ended?:
            retriedOnce.remove(key)
            await StudioAway.shared.wakeAndHear()
        case .running?: armRenderWaits()
        case .unknown?: StudioActivity.shared.look()
        case nil:
            guard error != nil, retriedOnce.insert(key).inserted else { return StudioActivity.shared.look() }
            armRenderWaits()
        }
    }

    /// One task per `(profileID, sessionID)` — a session already held, already known unsupported,
    /// or pressed against the cap is left alone. Safe to call for a turn seen running while the app
    /// is not active from anywhere: arming twice for the same turn is exactly what idempotent means
    /// here.
    ///
    /// Every call that actually spawns the arming `Task` holds one background-task assertion for
    /// the whole of it — the synchronous decision here through `armAsync` reaching `task.resume()`
    /// or bailing out — because `arm()` only ever runs while the app is backgrounding or already
    /// backgrounded, exactly where the system is free to suspend this process the moment this
    /// method returns, before the `Task` it just spawned gets a chance to run at all.
    func arm(profileID: String, sessionID: String, backend: any CodingAgentBackend) {
        let key = Self.key(profileID, sessionID)
        guard armed[key] == nil, !arming.contains(key), !isUnsupported(profileID: profileID)
        else { return }
        guard armed.count + arming.count < Self.maxConcurrentWaits else {
            MidgarLog.info(
                "turnwait cap reached, not arming profile=\(profileID) session=\(sessionID)", category: .lifecycle)
            return
        }
        arming.insert(key)
        let box = BackgroundTaskBox()
        box.identifier = UIApplication.shared.beginBackgroundTask(withName: "TurnWaitCenter.arm") {
            MainActor.assumeIsolated { box.end() }
        }
        track { [weak self] in
            await self?.armAsync(profileID: profileID, sessionID: sessionID, backend: backend)
            box.end()
        }
    }

    /// Runs one piece of arming or completion work and keeps a handle to it only while it runs, so
    /// `finishBackgroundEvents` can wait for whatever is still going without the list growing for
    /// the life of a process that is never woken for a background-session event.
    private func track(_ work: @escaping @MainActor () async -> Void) {
        let id = UUID()
        inFlight[id] = Task { [weak self] in
            await work()
            self?.inFlight[id] = nil
        }
    }

    private func armAsync(profileID: String, sessionID: String, backend: any CodingAgentBackend) async {
        let key = Self.key(profileID, sessionID)
        defer { arming.remove(key) }
        let support = await backend.turnWaitSupport()
        guard support == .supported else {
            markUnsupported(profileID: profileID, support: support)
            return
        }
        guard
            let request = try? await backend.turnWaitRequest(
                for: sessionID, until: Self.waitsForSettledWork ? .workSettles : .turnEnds)
        else { return }
        let session = await session.value
        guard armed[key] == nil else { return }
        let kind =
            ConnectionController.shared.profiles.first { $0.id == profileID }?.backend.rawValue
            ?? "unknown"
        let info = TaskInfo(profileID: profileID, sessionID: sessionID, backend: kind, armedAt: Date())
        guard let description = Self.encode(info) else { return }
        let task: URLSessionTask
        if request.uploadsEmptyBody {
            task = session.uploadTask(with: request.request, fromFile: Self.emptyBodyFile())
        } else {
            task = session.downloadTask(with: request.request)
        }
        task.taskDescription = description
        armed[key] = Armed(task: task, armedAt: info.armedAt)
        task.resume()
        MidgarLog.info(
            "turnwait armed profile=\(profileID) session=\(sessionID)", category: .connection)
    }

    /// One wait on the person leaving their desk, held on a server that keeps desks, so what the
    /// phone held back while they were there goes out once they are not. Armed from the
    /// background it is the system's to start when it likes, which can be late; a server that can
    /// push takes the notice instead (`DeskHold`), and this is what remains without one.
    func armDeskWait(profileID: String, backend: any CodingAgentBackend, awayAfter: TimeInterval) async {
        let key = Self.key(profileID, Self.deskKind)
        guard !armed.keys.contains(where: { $0.hasSuffix("|\(Self.deskKind)") }), !arming.contains(key)
        else { return }
        arming.insert(key)
        defer { arming.remove(key) }
        guard let request = try? await backend.deskAwayRequest(awayAfter: awayAfter) else { return }
        let session = await session.value
        let info = TaskInfo(
            profileID: profileID, sessionID: Self.deskKind, backend: "desk", armedAt: Date(),
            kind: Self.deskKind)
        guard let description = Self.encode(info) else { return }
        let task = session.downloadTask(with: request.request)
        task.taskDescription = description
        armed[key] = Armed(task: task, armedAt: info.armedAt)
        task.resume()
        MidgarLog.info("desk wait armed on profile=\(profileID)", category: .connection)
    }

    /// The person came back to the phone: nothing waits for them to leave a desk any more.
    func cancelDeskWait() {
        for key in armed.keys where key.hasSuffix("|\(Self.deskKind)") {
            cancelling.insert(key)
            armed.removeValue(forKey: key)?.task.cancel()
        }
    }

    /// The conversation was watched to its end from here, so the wait held for it is redundant —
    /// cancelled rather than left to complete on its own and risk a second, later notification.
    /// Marked in `cancelling` first: the completion this cancellation produces carries no news
    /// (whatever error it lands with) and must never be read as a transport failure worth retrying.
    func cancel(sessionID: String) {
        for key in armed.keys where key.hasSuffix("|\(sessionID)") {
            let profileID = Self.profileID(fromKey: key)
            cancelling.insert(key)
            armed.removeValue(forKey: key)?.task.cancel()
            MidgarLog.info(
                "turnwait cancelled profile=\(profileID) session=\(sessionID) (seen ending locally)",
                category: .lifecycle
            )
        }
    }

    /// Never latches `.undetermined`: a transport failure, a 401, a 5xx or an undecodable status
    /// says nothing about the server's age and must be asked again at the next real opportunity,
    /// not remembered as if it were a fact. A genuine determination stands for
    /// `unsupportedRecheckInterval` before the next `arm()` is allowed to re-probe it.
    private func markUnsupported(profileID: String, support: TurnWaitSupport) {
        guard support != .undetermined else { return }
        unsupportedProfiles[profileID] = UnsupportedMark(support: support, markedAt: Date())
        MidgarLog.info(
            "turnwait unsupported profile=\(profileID) reason=\(Self.describe(support))", category: .connection)
    }

    private func isUnsupported(profileID: String) -> Bool {
        guard let mark = unsupportedProfiles[profileID] else { return false }
        guard Date().timeIntervalSince(mark.markedAt) < Self.unsupportedRecheckInterval else {
            unsupportedProfiles.removeValue(forKey: profileID)
            return false
        }
        return true
    }

    fileprivate func registerCompletion(
        description: String?, status: Int, headers: [String: String], data: Data, error: Error?
    ) {
        track { [weak self] in
            await self?.taskDidComplete(
                description: description, status: status, headers: headers, data: data,
                error: error)
        }
    }

    private func taskDidComplete(
        description: String?, status: Int, headers: [String: String], data: Data, error: Error?
    ) async {
        guard let description, let info = Self.decode(description) else {
            MidgarLog.error(
                "turnwait completion carried no task info (status=\(status))",
                category: .connection
            )
            return
        }
        let key = Self.key(info.profileID, info.sessionID)
        armed.removeValue(forKey: key)
        guard cancelling.remove(key) == nil else {
            MidgarLog.info(
                "turnwait completion for a wait this device cancelled on purpose profile=\(info.profileID) session=\(info.sessionID); not re-arming",
                category: .lifecycle
            )
            return
        }
        if info.kind == Self.rendersKind {
            return await rendersAnswered(info, status: status, data: data, error: error)
        }
        if info.kind == Self.deskKind {
            let presence = error == nil ? try? DeskPresence.decode(status: status, body: data) : nil
            if let error {
                MidgarLog.info(
                    "desk wait ended without an answer: \(error.localizedDescription)", category: .connection)
            }
            let backend = ConnectionController.shared.profiles
                .first { $0.id == info.profileID }
                .flatMap { ConnectionController.shared.makeBackend(for: $0) }
            await DeskHold.shared.waitAnswered(presence, profileID: info.profileID, backend: backend)
            return
        }
        guard
            let profile = ConnectionController.shared.profiles.first(where: {
                $0.id == info.profileID
            }),
            let backend = ConnectionController.shared.makeBackend(for: profile)
        else {
            MidgarLog.info(
                "turnwait completion for a profile no longer on this device: \(info.profileID)", category: .connection)
            return
        }
        if let error {
            handleTransportFailure(info: info, error: error, backend: backend)
            return
        }
        do {
            let result = try await backend.turnWaitResult(
                status: status, headers: headers, body: data, sessionID: info.sessionID)
            retriedOnce.remove(key)
            unsupportedProfiles.removeValue(forKey: info.profileID)
            await apply(result, info: info, profile: profile, backend: backend)
        } catch let agentError as AgentError {
            if case .http(let code, _) = agentError, code == 404 {
                MidgarLog.info(
                    "turnwait session gone (404) profile=\(info.profileID) session=\(info.sessionID); dropping without marking the server unsupported",
                    category: .connection
                )
            } else if case .http(let code, _) = agentError, code == 401 {
                MidgarLog.info(
                    "turnwait auth failure (401) profile=\(info.profileID) session=\(info.sessionID); will try again once credentials are current, not marking the server unsupported",
                    category: .connection
                )
            } else {
                MidgarLog.error(
                    "turnwait result error profile=\(info.profileID) session=\(info.sessionID): \(agentError)",
                    category: .connection
                )
                rearmAfterFailure(info: info, backend: backend)
            }
        } catch {
            MidgarLog.error(
                "turnwait decode failed profile=\(info.profileID) session=\(info.sessionID): \(error)",
                category: .connection
            )
            rearmAfterFailure(info: info, backend: backend)
        }
    }

    /// A dropped connection is unknown, never an ending: a Tailscale tunnel reconfiguration or a
    /// force-quit can both kill the socket outright, and only the second of those should stay
    /// silent forever.
    private func handleTransportFailure(info: TaskInfo, error: Error, backend: any CodingAgentBackend) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled,
            nsError.userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] != nil
        {
            MidgarLog.info(
                "turnwait cancelled by the system (force-quit or Background App Refresh off) profile=\(info.profileID) session=\(info.sessionID)",
                category: .lifecycle
            )
            return
        }
        MidgarLog.info(
            "turnwait transport failure profile=\(info.profileID) session=\(info.sessionID): \(error.localizedDescription)",
            category: .connection
        )
        rearmAfterFailure(info: info, backend: backend)
    }

    private func rearmAfterFailure(info: TaskInfo, backend: any CodingAgentBackend) {
        guard UIApplication.shared.applicationState != .active else { return }
        let key = Self.key(info.profileID, info.sessionID)
        guard !retriedOnce.contains(key) else {
            MidgarLog.info(
                "turnwait already retried once, not arming again profile=\(info.profileID) session=\(info.sessionID)",
                category: .lifecycle
            )
            return
        }
        retriedOnce.insert(key)
        arm(profileID: info.profileID, sessionID: info.sessionID, backend: backend)
    }

    private func apply(
        _ result: TurnWaitResult, info: TaskInfo, profile: ConnectionProfile,
        backend: any CodingAgentBackend
    ) async {
        switch result.state {
        case .running:
            MidgarLog.info(
                "turnwait still running, re-arming profile=\(info.profileID) session=\(info.sessionID)",
                category: .lifecycle
            )
            guard UIApplication.shared.applicationState != .active else { return }
            arm(profileID: info.profileID, sessionID: info.sessionID, backend: backend)
        case .ended, .needsYou:
            await complete(result, info: info, profile: profile)
        }
    }

    /// Whether finished work is news only once it settles, which is what the person chose unless
    /// they asked for every turn. A bridge that holds the wait for that answers when the work is
    /// over; an older one answers at the turn's end, and when it says background work is still
    /// running that answer is not news: the settled card says what the machine carries, and the
    /// wait is not armed again, because such a bridge answers at once while the work runs.
    private static var waitsForSettledWork: Bool {
        switch AppPreferences.noticeRules.finish {
        case .settled, .failures: return true
        case .everyTurn, .never: return false
        }
    }



    private func complete(_ result: TurnWaitResult, info: TaskInfo, profile: ConnectionProfile) async {
        lastCompletion = (
            sessionID: info.sessionID, title: result.title, state: result.state.rawValue, at: Date()
        )
        let detail =
            result.ending.flatMap { LiveActivityDetail(rawValue: $0.rawValue) }
            ?? (result.state == .needsYou ? .question : .lost)
        let toolCount = result.toolCount ?? 0
        let background = result.background ?? 0
        let body = detail.line(tool: nil, toolCount: toolCount, background: background)
        let title = MissedActivity.name(title: result.title ?? "", latestPrompt: result.prompt)
        await AppActivityController.shared.settleHeardAway(
            sessionID: info.sessionID,
            reading: LiveActivityReading(
                detail: detail, toolCount: toolCount, background: background,
                endedAt: result.endedAt),
            title: title)

        if detail == .cancelled {
            MidgarLog.info(
                "turnwait profile=\(info.profileID) session=\(info.sessionID) was stopped by hand; a stopped turn is no news and nothing banners",
                category: .lifecycle
            )
            return
        }

        let (kind, identifier, reason) = Self.notification(for: result, sessionID: info.sessionID)
        let wire = Self.wire(
            for: result, kind: kind, reason: reason, toolCount: toolCount, profile: profile)

        if kind == .turnComplete, Self.waitsForSettledWork, result.settled == nil,
            let carried = result.background, carried > 0
        {
            MidgarLog.info(
                "turnwait profile=\(info.profileID) session=\(info.sessionID) ended a turn with \(carried) background task(s) still running on a bridge that cannot hold for the work; the card says so and nothing banners",
                category: .lifecycle
            )
            return
        }

        if kind == .turnComplete,
            !AppPreferences.noticeRules.admits(
                failed: reason == .turnFailed, length: result.duration ?? 0,
                sessionID: info.sessionID)
        {
            MidgarLog.info(
                "turnwait \(result.state) profile=\(info.profileID) session=\(info.sessionID) ends quietly: the person's notification rules leave it out",
                category: .lifecycle
            )
            return
        }

        if kind == .turnComplete {
            AppActivityController.shared.workSettled(
                sessionID: info.sessionID, failed: reason == .turnFailed, length: result.duration ?? 0)
        }

        if Self.pushAlreadyCovers(profileID: info.profileID) {
            MidgarLog.info(
                "turnwait \(result.state) profile=\(info.profileID) session=\(info.sessionID); the bridge's own push covers it",
                category: .lifecycle
            )
            recordMissedIfAway(
                identifier: identifier, profileID: info.profileID,
                sessionID: info.sessionID, title: title, body: body, reason: reason, notice: wire)
            return
        }

        guard TurnEndGate.claim(profileID: info.profileID, sessionID: info.sessionID) else {
            MidgarLog.info(
                "turnwait profile=\(info.profileID) session=\(info.sessionID) already claimed by the live-stream path; skipping",
                category: .lifecycle
            )
            return
        }

        guard !(await alreadyNotified(sessionID: info.sessionID, since: info.armedAt)) else {
            MidgarLog.info(
                "turnwait profile=\(info.profileID) session=\(info.sessionID) already notified since it was armed; skipping",
                category: .lifecycle
            )
            return
        }

        var notice = wire
        if let wire {
            let work = FinishedWork(
                title: title, prompts: [result.prompt].compactMap(\.self), answer: result.text ?? "")
            notice = await NoticeGist.told(wire, title: title, work: work)
        }
        NotificationManager.notify(
            kind: kind, title: title, body: body, identifier: identifier,
            sessionID: info.sessionID, profileID: info.profileID,
            notice: notice,
            activity: reason)
        MidgarLog.info(
            "turnwait posted for profile=\(info.profileID) session=\(info.sessionID) (\(result.state))", category: .lifecycle)
    }

    /// What this device knows of an ending it was told about over the wait: that it happened, how
    /// many tools the turn ran, how long it took, the one line it last wrote, the words that began
    /// it, and where. A needs-you ending says nothing of what is being asked, so it stays an
    /// open-only notice, as before.
    private static func wire(
        for result: TurnWaitResult, kind: NotificationManager.Kind, reason: MissedActivity.Reason,
        toolCount: Int, profile: ConnectionProfile
    ) -> NoticeWire? {
        guard kind == .turnComplete else { return nil }
        return NoticeWire(
            kind: reason == .turnFailed ? .failed : .done,
            seconds: result.duration.map { Int($0.rounded()) },
            tools: toolCount > 0 ? toolCount : nil,
            text: result.text.map { String($0.prefix(NoticeWords.passageLimit)) },
            prompt: result.prompt
        ).located(on: profile.name, agent: profile.backend.rawValue)
    }

    /// Whether a bridge's own remote push already covers this profile's turn endings — every one
    /// of them, since tailscode-server posts its alert unconditionally whenever a turn finishes,
    /// question or approval included, never only when it reaches a plain finish.
    private static func pushAlreadyCovers(profileID: String) -> Bool {
        PushRegistrar.covers(profileID: profileID)
    }

    /// `.needsYou` always posts as an open-only question, whatever the ending: the `/wait` wire
    /// contract carries no `PermissionRequest`, so an approval notification here could never give
    /// its own Approve/Deny buttons anything to act on. The body still says "Awaiting your
    /// approval" rather than a generic question line — that comes from `LiveActivityDetail
    /// .approval`'s own line in `complete(_:info:profile:)`, not from the kind chosen here.
    private static func notification(for result: TurnWaitResult, sessionID: String) -> (
        NotificationManager.Kind, String, MissedActivity.Reason
    ) {
        switch result.state {
        case .needsYou:
            let isApproval = result.ending == .approval
            let identifier = isApproval ? "turnwait-approval:\(sessionID)" : "turnwait-question:\(sessionID)"
            let reason: MissedActivity.Reason = isApproval ? .needsApproval : .needsAnswer
            return (.question, identifier, reason)
        default:
            let reason: MissedActivity.Reason = result.ending == .failed ? .turnFailed : .turnEnded
            return (.turnComplete, "done:\(sessionID)", reason)
        }
    }

    /// Mirrors the local-notification path's own bookkeeping for a turn a remote push already
    /// covers: still worth remembering in the inbox, never worth a second banner.
    private func recordMissedIfAway(
        identifier: String, profileID: String, sessionID: String, title: String, body: String,
        reason: MissedActivity.Reason, notice: NoticeWire?
    ) {
        guard AppPreferences.notifyTurnComplete, UIApplication.shared.applicationState != .active
        else { return }
        let news = notice.map { NoticeContent.carriedBody($0, keeping: body) } ?? body
        ActivityInbox.record([
            MissedActivity(
                identifier: identifier, profileID: profileID, sessionID: sessionID, title: title,
                body: news, reason: reason)
        ])
    }

    /// A secondary guard behind `TurnEndGate`, for a completion this process did not itself
    /// witness arm — a system-relaunched process reading a wait its predecessor started. `TurnEndGate`
    /// is the one that actually keeps the in-process live-stream path and this background wait from
    /// both notifying for the same ending: this check is `await`-suspended and non-atomic against a
    /// concurrent writer, so it alone was never enough.
    private func alreadyNotified(sessionID: String, since: Date) async -> Bool {
        let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
        return delivered.contains { notice in
            notice.date >= since
                && notice.request.content.userInfo["sessionID"] as? String == sessionID
        }
    }

    fileprivate func finishBackgroundEvents() {
        guard let completion = pendingSystemCompletion else { return }
        pendingSystemCompletion = nil
        let handles = Array(inFlight.values)
        let box = BackgroundTaskBox()
        box.identifier = UIApplication.shared.beginBackgroundTask(withName: "TurnWaitCenter.finish") {
            MainActor.assumeIsolated { box.end() }
        }
        Task {
            for handle in handles { await handle.value }
            completion()
            box.end()
        }
    }

    var armedDescriptions: [String] {
        armed.keys.sorted().map { $0.replacingOccurrences(of: "|", with: " → ") }
    }

    var lastCompletionDescription: String? {
        guard let lastCompletion else { return nil }
        return
            "\(lastCompletion.sessionID) — \(lastCompletion.state) at \(lastCompletion.at.formatted(date: .omitted, time: .shortened))"
    }

    private static func key(_ profileID: String, _ sessionID: String) -> String {
        "\(profileID)|\(sessionID)"
    }

    private static func profileID(fromKey key: String) -> String {
        String(key.split(separator: "|", maxSplits: 1).first ?? "")
    }

    private static let coder: (encoder: JSONEncoder, decoder: JSONDecoder) = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (encoder, decoder)
    }()

    private static func encode(_ info: TaskInfo) -> String? {
        (try? coder.encoder.encode(info)).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func decode(_ text: String) -> TaskInfo? {
        text.data(using: .utf8).flatMap { try? coder.decoder.decode(TaskInfo.self, from: $0) }
    }

    private static func emptyBodyFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "turnwait-empty-body")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: Data())
        }
        return url
    }

    private static func describe(_ support: TurnWaitSupport) -> String {
        switch support {
        case .supported: return "supported"
        case .serverTooOld: return "serverTooOld"
        case .unavailable: return "unavailable"
        case .undetermined: return "undetermined"
        }
    }
}

extension TurnWaitAvailability {
    /// Translates the Kit's own verdict into the words Core owns — Core is pinned behind the Kit
    /// version this capability shipped in, so this mapping lives here rather than there.
    /// `.unavailable` is the protocol-extension default for a backend that never overrides
    /// any of this (nothing this app talks to takes that road today), read as `.unknown` since
    /// Core's vocabulary has no case for "no server to wait on at all". `.undetermined` reads as
    /// `.unreachable` rather than `.unknown`: this device did ask, and "hasn't checked yet" would
    /// be false for a check that was tried and failed.
    static func from(_ support: TurnWaitSupport, agent: AgentType) -> TurnWaitAvailability {
        switch support {
        case .supported: return .waits
        case .serverTooOld: return .serverTooOld(product: UpdateProduct.name)
        case .unavailable: return .unknown
        case .undetermined: return .unreachable
        }
    }
}

/// The synchronous, in-process record of which turn endings have already been announced. Shared
/// between `TurnWaitCenter`'s background wait and `SessionActivity`'s own live-stream watch — the
/// two witnesses that can both notice the same turn end within the same brief backgrounding
/// window — this is what an `await`-ed `UNUserNotificationCenter` query alone cannot promise:
/// there is no suspension point between the check and the claim for the other witness to land in.
@MainActor
enum TurnEndGate {
    private static var claimed: Set<String> = []

    /// The first witness to this turn's ending wins the right to notify; every later witness for
    /// the same session — the live stream and the background wait noticing within moments of each
    /// other — must stay silent.
    static func claim(profileID: String, sessionID: String) -> Bool {
        let key = "\(profileID)|\(sessionID)"
        guard !claimed.contains(key) else { return false }
        claimed.insert(key)
        return true
    }

    /// Cleared the moment a fresh turn starts, so the ending after this one is announced again.
    static func reset(profileID: String, sessionID: String) {
        claimed.remove("\(profileID)|\(sessionID)")
    }
}

/// Ends the one background task `finishBackgroundEvents` opens to cover its async cleanup, from
/// whichever of its two callers gets there first — the expiration handler, if the cleanup
/// overruns, or the ordinary completion path once every wait has resolved. A class rather than a
/// captured local: a `UIBackgroundTaskIdentifier` variable written after being captured by the
/// expiration handler's `@Sendable` closure is a data race by the compiler's own reading, even
/// though both callers reach this in practice from the main thread.
private final class BackgroundTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: UIBackgroundTaskIdentifier = .invalid

    var identifier: UIBackgroundTaskIdentifier {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set {
            lock.lock()
            value = newValue
            lock.unlock()
        }
    }

    /// `beginBackgroundTask`'s own expiration handler is documented to run synchronously on the
    /// main thread, which is what lets `MainActor.assumeIsolated` call this from it directly.
    @MainActor
    func end() {
        lock.lock()
        let current = value
        value = .invalid
        lock.unlock()
        guard current != .invalid else { return }
        UIApplication.shared.endBackgroundTask(current)
    }
}

/// Forwards background-session callbacks to `TurnWaitCenter` on the main actor. A plain `NSObject`
/// rather than the center itself, since `URLSessionDelegate` conformance requires one and its
/// methods arrive on the session's own delegate queue, never the main actor.
private final class TurnWaitSessionDelegate: NSObject, URLSessionDataDelegate,
    URLSessionDownloadDelegate, @unchecked Sendable
{
    weak var center: TurnWaitCenter?

    private let lock = NSLock()
    private var buffers: [Int: Data] = [:]

    /// The wait's response body arrives as ordinary streamed data — a heartbeat's blank lines
    /// followed eventually by the real JSON — for the upload tasks opencode's POST route rides.
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        buffers[dataTask.taskIdentifier, default: Data()].append(data)
        lock.unlock()
    }

    /// The GET routes ride a download task, whose body lands in a temp file the system deletes the
    /// moment this method returns — read in full before that happens.
    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let data = (try? Data(contentsOf: location)) ?? Data()
        lock.lock()
        buffers[downloadTask.taskIdentifier] = data
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let data = buffers.removeValue(forKey: task.taskIdentifier) ?? Data()
        lock.unlock()
        let response = task.response as? HTTPURLResponse
        let status = response?.statusCode ?? -1
        var headers: [String: String] = [:]
        for (key, value) in response?.allHeaderFields ?? [:] {
            if let key = key as? String { headers[key] = "\(value)" }
        }
        let description = task.taskDescription
        Task { @MainActor [center] in
            center?.registerCompletion(
                description: description, status: status, headers: headers, data: data, error: error)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor [center] in
            center?.finishBackgroundEvents()
        }
    }
}
