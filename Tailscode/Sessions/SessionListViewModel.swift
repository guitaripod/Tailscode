import MidgarCore
import TailscodeCore
import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// Each section in the session list represents one backend server.
@MainActor
final class SessionListViewModel {
    struct Source {
        let profile: ConnectionProfile
        let backend: any CodingAgentBackend
    }

    private var sources: [Source]
    private var sourcesRevision: Int
    private(set) var entries: [SessionEntry] = [] {
        didSet { entriesRevision &+= 1 }
    }
    /// Moves whenever `entries` is touched, so a reading derived from the whole listing can be held
    /// until the listing changes instead of being worked out again for every redraw.
    private(set) var entriesRevision = 0
    private(set) var unreachable: [String] = []
    /// When each server was last heard from, by this device's clock. Cards measure their durations
    /// against this rather than against `now`, so a machine that stopped answering stops its clocks
    /// instead of ageing a turn nobody can see any more.
    private(set) var observedAt: [String: Date] = [:]

    var onChange: (() -> Void)?
    var onError: ((String) -> Void)?
    private var streamTasks: [Task<Void, Never>] = []

    init(sources: [Source]) {
        self.sources = sources
        self.sourcesRevision = ConnectionController.shared.revision
        let profileIDs = Set(sources.map(\.profile.id))
        entries = SessionListCache.load().filter { profileIDs.contains($0.profileID) }
        startStreams()
    }

    deinit {
        for task in streamTasks { task.cancel() }
        flushTask?.cancel()
    }

    /// A proto-2 bridge pushes every list change the moment it happens: a row updates, moves, or
    /// appears without a single poll. The load() path survives as the hydrate and as the whole
    /// story for servers that cannot push.
    private func startStreams() {
        for task in streamTasks { task.cancel() }
        streamTasks = []
        for source in sources {
            if let follow = MachineFollow.listen(profileID: source.profile.id, backend: source.backend) {
                streamTasks.append(follow)
            }
            guard let streaming = source.backend as? SessionListStreaming else { continue }
            let profile = source.profile
            let task = Task { [weak self] in
                guard let changes = await streaming.sessionListChanges() else { return }
                for await change in changes {
                    guard let self, !Task.isCancelled else { return }
                    self.apply(change, profile: profile)
                }
            }
            streamTasks.append(task)
        }
    }

    /// Puts a freshly minted conversation at the top of the list without ever letting it be
    /// there twice. Every mint awaits the server before it inserts, and a listing that landed
    /// during that await already carries the new session — a second copy is not a cosmetic
    /// duplicate but a duplicate identifier, which is a hard trap in every diffable list built
    /// from this array.
    ///
    /// A conversation is its server and its id, never its whole value: the copy a listing carries
    /// has already moved on — one more message, a title the server minted, a later `updatedAt` —
    /// so matching on equality finds nothing and leaves both. That is the identity every other
    /// mutation here uses, and using a different one in the one place that inserts is what let a
    /// session be in this array twice.
    private func adopt(_ entry: SessionEntry) {
        entries.removeAll { $0.profileID == entry.profileID && $0.session.id == entry.session.id }
        entries.insert(entry, at: 0)
    }

    private struct PendingChange {
        let change: SessionListChange
        let profile: ConnectionProfile
    }

    /// Every project directory any listing has named, held in memory. A listing asks for them so a
    /// server can look in each; reading them back off disk on every poll put a decode of the
    /// whole cached list on the main thread twice a minute for nothing the entries did not
    /// already say.
    private var knownDirectories: Set<String> = []

    private func rememberDirectories(_ directories: some Sequence<String>) {
        knownDirectories.formUnion(directories)
    }

    private var pendingChanges: [PendingChange] = []
    private var flushTask: Task<Void, Never>?

    /// How long a burst of list changes is gathered before it is applied as one. A bridge that
    /// pushes a row every time a status moves, or that has just handed over what a long absence
    /// missed, would otherwise cost a merge, a sort, a cache write and a board rebuild per row;
    /// gathered, the whole burst costs what one change costs and the board moves once.
    private static let gatherWindow: Duration = .milliseconds(80)

    private func apply(_ change: SessionListChange, profile: ConnectionProfile) {
        if case .invalidated = change {
            flushPending()
            Task { [weak self] in await self?.refetch(profile) }
            return
        }
        pendingChanges.append(PendingChange(change: change, profile: profile))
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: Self.gatherWindow)
            guard !Task.isCancelled else { return }
            self?.flushPending()
        }
    }

    /// Applies everything gathered, in the order it arrived, then merges and sorts once. A later
    /// change to the same conversation replaces an earlier one, so the burst is folded rather
    /// than replayed.
    private func flushPending() {
        flushTask?.cancel()
        flushTask = nil
        let batch = pendingChanges
        pendingChanges = []
        guard !batch.isEmpty else { return }
        var upserts: [EntryKey: SessionEntry] = [:]
        var removals: Set<EntryKey> = []
        for pending in batch {
            let profile = pending.profile
            observedAt[profile.id] = Date()
            switch pending.change {
            case .upsert(let session):
                let id = EntryKey(profileID: profile.id, sessionID: session.id)
                removals.remove(id)
                upserts[id] = SessionEntry(
                    profileID: profile.id, profileName: profile.name,
                    host: profile.baseURL.host ?? profile.name,
                    backendType: profile.backend, session: session)
            case .remove(let sessionID):
                let id = EntryKey(profileID: profile.id, sessionID: sessionID)
                upserts[id] = nil
                removals.insert(id)
            case .invalidated:
                break
            }
        }
        var list = entries
        entries = []
        Self.merge(&list, upserts: Array(upserts.values), removals: removals)
        entries = list
        rememberDirectories(upserts.values.compactMap(\.session.directory))
        if !upserts.isEmpty {
            SessionListCache.scheduleSave(entries)
            SessionMarks.reconcile(with: Array(upserts.values))
        }
        onChange?()
    }

    /// A conversation in the listing, named without building a string for every entry.
    struct EntryKey: Hashable {
        let profileID: String
        let sessionID: String
    }

    /// The listing with a burst's changes folded in, newest first. A burst touches a handful of
    /// the thousands of chats a fleet holds, so the touched ones are taken out and the changed
    /// ones put back where their time places them, instead of keying and sorting every entry: that
    /// cost the main thread twenty to thirty milliseconds a push on a 2,000-chat fleet, a dropped
    /// frame under any list or chat being scrolled. A listing that was not in order is sorted.
    static func merge(
        _ list: inout [SessionEntry], upserts: [SessionEntry], removals: Set<EntryKey>
    ) {
        let touchedSessions = Set(upserts.map(\.session.id)).union(removals.map(\.sessionID))
        if !touchedSessions.isEmpty {
            let touched = Set(upserts.map { EntryKey(profileID: $0.profileID, sessionID: $0.session.id) })
                .union(removals)
            list.removeAll {
                touchedSessions.contains($0.session.id)
                    && touched.contains(EntryKey(profileID: $0.profileID, sessionID: $0.session.id))
            }
        }
        var ordered = true
        var index = 1
        while ordered, index < list.count {
            ordered = list[index - 1].session.updatedAt >= list[index].session.updatedAt
            index += 1
        }
        guard ordered else {
            list.append(contentsOf: upserts)
            list.sort { $0.session.updatedAt > $1.session.updatedAt }
            return
        }
        for entry in upserts.sorted(by: { $0.session.updatedAt > $1.session.updatedAt }) {
            var low = 0
            var high = list.count
            while low < high {
                let middle = (low + high) / 2
                if list[middle].session.updatedAt >= entry.session.updatedAt {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            list.insert(entry, at: low)
        }
    }

    /// Rebuilds the backends from the saved profiles, dropping entries whose
    /// server is gone. Called when Settings edits connections, so the list
    /// follows an add, a removal, a rename, or a new address without the screen
    /// being recreated. Every verdict is torn up with them: the user just
    /// changed what these servers are, so what the old ones failed to answer
    /// says nothing about the new ones.
    func refreshSources() {
        sourcesRevision = ConnectionController.shared.revision
        sources = ConnectionController.shared.allMachines()
            .map { Source(profile: $0.profile, backend: $0.backend) }
        let live = Set(sources.map(\.profile.id))
        entries.removeAll { !live.contains($0.profileID) }
        unreachable = []
        failureStreaks = [:]
        confirmationTask?.cancel()
        confirmationTask = nil
        startStreams()
        onChange?()
    }

    var servers: [ConnectionProfile] { sources.map(\.profile) }
    /// The machines that are servers, for what counts them, checks them or asks which of them to use.
    var realServers: [ConnectionProfile] { servers.filter(\.isServer) }
    var isEmptyOfServers: Bool { !sources.contains { $0.profile.isServer } }

    func backend(for entry: SessionEntry) -> (any CodingAgentBackend)? {
        backend(forProfileID: entry.profileID)
    }

    func backend(forProfileID profileID: String) -> (any CodingAgentBackend)? {
        sources.first { $0.profile.id == profileID }?.backend
    }

    func supportsMultipleSessions(_ entry: SessionEntry) -> Bool {
        backend(for: entry)?.capabilities.supportsMultipleSessions ?? false
    }

    func supportsRenaming(_ entry: SessionEntry) -> Bool {
        backend(for: entry)?.capabilities.supportsRenaming ?? false
    }

    func supportsForking(_ entry: SessionEntry) -> Bool {
        backend(for: entry)?.capabilities.supportsForking ?? false
    }

    func supportsBackgroundStop(_ entry: SessionEntry) -> Bool {
        backend(for: entry)?.capabilities.supportsBackgroundStop ?? false
    }

    func supportsStopTurn(_ entry: SessionEntry) -> Bool {
        backend(for: entry)?.capabilities.supportsAbort ?? false
    }

    /// Stops the turn a chat has open, the way the composer's stop control does. The row settles at
    /// the press: through the chat's own conversation when this device is following it, and in the
    /// listing it stands in either way. The server is then listed again, so a stop that did not
    /// land puts the turn back beside the reason.
    func stopOpenTurn(_ entry: SessionEntry) async {
        guard let backend = backend(for: entry) else { return }
        let followed = SessionActivity.shared.followed(entry)?.stopTurn()
        settleStopped(entry)
        if let followed {
            _ = await followed.value
        } else {
            do {
                try await backend.abort(sessionID: entry.session.id)
            } catch {
                onError?(Self.readable(error))
            }
        }
        await load(fresh: true)
    }

    /// Takes the open turn off a listed chat, and the question it had stopped to ask.
    private func settleStopped(_ entry: SessionEntry) {
        guard let index = entries.firstIndex(where: { ChatSelection.key($0) == ChatSelection.key(entry) })
        else { return }
        let listed = entries[index]
        var session = listed.session
        session.isActive = false
        session.activeAgents = nil
        session.asks = nil
        session.turnStartedAt = nil
        entries[index] = SessionEntry(
            profileID: listed.profileID, profileName: listed.profileName, host: listed.host,
            backendType: listed.backendType, session: session)
        onChange?()
    }

    /// Ends the background work a chat's process is carrying, then lists again so the row
    /// settles on what the server now says rather than on what this device last heard. True once
    /// the server has ended it.
    func stopBackgroundWork(_ entry: SessionEntry) async -> Bool {
        guard let backend = backend(for: entry) else { return false }
        do {
            try await backend.stopBackgroundWork(sessionID: entry.session.id)
            await load(fresh: true)
            return true
        } catch {
            onError?(Self.readable(error))
            return false
        }
    }

    /// Forks server-side and returns the copy as a listable entry, so the caller can open it
    /// the same way a tapped row opens.
    func fork(_ entry: SessionEntry) async -> SessionEntry? {
        guard let backend = backend(for: entry) else { return nil }
        do {
            let forked = try await backend.forkSession(entry.session.id)
            let new = SessionEntry(
                profileID: entry.profileID, profileName: entry.profileName,
                host: entry.host, backendType: entry.backendType, session: forked)
            adopt(new)
            onChange?()
            Task { await load(fresh: true) }
            return new
        } catch {
            onError?(Self.readable(error))
            return nil
        }
    }

    func rename(_ entry: SessionEntry, to title: String) async {
        guard let backend = backend(for: entry) else { return }
        do {
            try await backend.renameSession(entry.session.id, title: title)
            await load(fresh: true)
        } catch {
            onError?(Self.readable(error))
        }
    }

    /// A server is only called unreachable once a second attempt agrees. The
    /// first fan-out after the app comes back from a long pause fails on servers
    /// that were up the whole time — the tailnet tunnel has to re-handshake and
    /// the sockets the app left open died while it was away — so publishing that
    /// first answer accused a healthy machine of being down every single time
    /// the app was reopened.
    private var failureStreaks: [String: Int] = [:]
    private var confirmationTask: Task<Void, Never>?

    private static let failuresBeforeVerdict = 2
    private static let confirmationDelay: Duration = .seconds(2)

    /// Re-reads the profile list on every load so servers added or removed
    /// in Settings appear without recreating this screen.
    ///
    /// A load joins any listing of a server that is already on its way, from this screen or any
    /// other. A caller that has just changed what a listing holds passes `fresh`, because a
    /// listing begun before its change would hand the old list back.
    func load(fresh: Bool = false) async {
        if ConnectionController.shared.revision != sourcesRevision {
            sourcesRevision = ConnectionController.shared.revision
            sources = ConnectionController.shared.allMachines()
                .map { Source(profile: $0.profile, backend: $0.backend) }
            startStreams()
        }
        await refresh(sources, deadline: Self.sourceDeadline, fresh: fresh)
        await syncBookmarks()
    }

    /// One server's stream lost its place, so that server is asked again and no other. A stream
    /// says so every time it attaches — at launch, and again when a machine comes back from a
    /// reboot — and four servers each asking all four of them what they already knew is how a
    /// reconnect once cost sixteen listings of a few hundred kilobytes for four.
    private func refetch(_ profile: ConnectionProfile) async {
        guard let source = sources.first(where: { $0.profile.id == profile.id }) else { return }
        await refresh([source], deadline: Self.sourceDeadline)
        await syncBookmarks()
    }

    /// Tells each server what this device decided about its conversations — saved, pinned, filed
    /// away, read — so a chat saved here is on the shortlist at the desk and one dropped there is
    /// gone from here. What the servers then say comes back on their own stream within a second, so
    /// nothing is re-read here: reading the listing that was fetched before the press was delivered
    /// would hand the old answer back as the server's last word. Runs after the listing
    /// rather than on the press: the press has to answer instantly and may be made with no server
    /// in reach at all, so it leaves an intent behind and this is what delivers it.
    private func syncBookmarks() async {
        let sources = sources
        await SessionMarkSync.drain(backendFor: { profileID in
            sources.first { $0.profile.id == profileID }?.backend
        })
    }

    /// Lists `targets` concurrently and merges their answers into what is
    /// already on screen, so a server that stayed silent keeps the sessions it
    /// last reported rather than blanking. Servers outside `targets` are left
    /// untouched, which is what lets a doubted server be re-checked on its own.
    private func refresh(_ targets: [Source], deadline: Duration, fresh startsOwn: Bool = false)
        async
    {
        var fresh: [String: [SessionEntry]] = [:]
        rememberDirectories(entries.compactMap(\.session.directory))
        let directories = knownDirectories
        await withTaskGroup(of: (Source, Result<[AgentSession], Error>).self) { group in
            for source in targets {
                group.addTask {
                    let key = ListingKey(profileID: source.profile.id, deadline: deadline)
                    let result = await Self.listings.run(key, joining: !startsOwn) {
                        do {
                            return .success(
                                try await Self.listWithDeadline(
                                    source, knownDirectories: directories, deadline: deadline))
                        } catch {
                            return .failure(error)
                        }
                    }
                    return (source, result)
                }
            }
            for await (source, result) in group {
                switch result {
                case .success(let list):
                    failureStreaks[source.profile.id] = 0
                    observedAt[source.profile.id] = Date()
                    healthilySlow.remove(source.profile.id)
                    fresh[source.profile.id] = list.map {
                        SessionEntry(
                            profileID: source.profile.id,
                            profileName: source.profile.name,
                            host: source.profile.baseURL.host ?? source.profile.name,
                            backendType: source.profile.backend,
                            session: $0)
                    }
                case .failure(let error):
                    let streak = (failureStreaks[source.profile.id] ?? 0) + 1
                    failureStreaks[source.profile.id] = streak
                    MidgarLog.error(
                        "load failed for \(source.profile.name) (attempt \(streak)): "
                            + Self.readable(error), category: .session)
                }
            }
        }
        await publish(fresh)
    }

    /// Servers whose listing keeps missing the deadline while their `/status` answers instantly:
    /// busy, not down. They keep their last-known sessions and never raise the banner.
    private var healthilySlow: Set<String> = []

    /// The listing route can take longer than any reasonable deadline while the bridge folds a
    /// live turn — and a slow answer is not a dead server. Before a server is pronounced
    /// unreachable, it gets asked the cheap question directly; only silence there too earns the
    /// banner.
    private func confirmedDown(_ ids: [String]) async -> Set<String> {
        guard !ids.isEmpty else { return [] }
        return await withTaskGroup(of: (String, Bool).self) { group in
            for id in ids {
                guard let source = sources.first(where: { $0.profile.id == id }) else { continue }
                group.addTask {
                    let healthy: Bool = await {
                        do {
                            return try await withThrowingTaskGroup(of: Bool.self) { probe in
                                probe.addTask { try await source.backend.health().healthy }
                                probe.addTask {
                                    try await Task.sleep(for: .seconds(4))
                                    throw SourceTimeout()
                                }
                                guard let first = try await probe.next() else { return false }
                                probe.cancelAll()
                                return first
                            }
                        } catch {
                            return false
                        }
                    }()
                    return (id, healthy)
                }
            }
            var down = Set(ids)
            for await (id, healthy) in group where healthy { down.remove(id) }
            return down
        }
    }

    /// Merged onto whatever is on screen at this moment rather than onto a
    /// snapshot taken before the fan-out: the confirmation pass and the cadence
    /// can be in flight together, and neither may republish the other's servers
    /// from a list it read minutes ago.
    private func publish(_ fresh: [String: [SessionEntry]]) async {
        let byProfile = Dictionary(grouping: entries, by: \.profileID)
            .merging(fresh) { _, new in new }
        let live = sources.map(\.profile.id)
        let collected = live.flatMap { byProfile[$0] ?? [] }
        let candidates = live.filter { (failureStreaks[$0] ?? 0) >= Self.failuresBeforeVerdict }
        let down = await confirmedDown(candidates.filter { !healthilySlow.contains($0) })
        for id in candidates where !down.contains(id) { healthilySlow.insert(id) }
        let verdicts = candidates.filter { down.contains($0) || !healthilySlow.contains($0) }
        let changed = collected.count != entries.count || verdicts != unreachable
        entries = await Task.detached(priority: .userInitiated) { Self.ordered(collected) }.value
        unreachable = verdicts
        SessionListCache.scheduleSave(entries, listed: true)
        SessionMarks.reconcile(with: fresh.values.flatMap { $0 })
        ActivityInbox.reconcile(
            entries.map {
                ActivityObservation(
                    profileID: $0.profileID, sessionID: $0.session.id, title: $0.session.title,
                    isActive: $0.session.isActive == true, updatedAt: $0.session.updatedAt,
                    atRest: $0.session.isActive == false)
            },
            authoritativeProfileIDs: Set(fresh.keys))
        Task { await NotificationManager.withdrawRead() }
        if changed {
            MidgarLog.info(
                "loaded \(entries.count) sessions across \(sources.count) servers", category: .session)
        }
        onChange?()
        scheduleConfirmation(live.filter { failureStreaks[$0] == 1 })
    }

    /// The listing with each conversation once, the first copy kept, newest first. Telling copies
    /// apart by their whole value hashed every field of every row, titles and last words included,
    /// on each refresh of a fleet of over a thousand; and ordering two thousand chats on the main
    /// thread cost a dropped frame under any list being scrolled, so this runs away from it.
    nonisolated static func ordered(_ entries: [SessionEntry]) -> [SessionEntry] {
        var seen = Set<EntryKey>()
        seen.reserveCapacity(entries.count)
        return entries
            .filter { seen.insert(EntryKey(profileID: $0.profileID, sessionID: $0.session.id)).inserted }
            .sorted { $0.session.updatedAt > $1.session.updatedAt }
    }

    /// A server that has missed once is re-checked on its own a moment later
    /// instead of waiting for the next cadence tick or a pull: the verdict has
    /// to settle by itself, and a tunnel that was still coming up gets the
    /// seconds it needs. The second look is generous with time where the first
    /// is deliberately short — nothing is waiting on it, the list is already
    /// painted, and the only thing it decides is whether to raise an alarm.
    private func scheduleConfirmation(_ ids: [String]) {
        confirmationTask?.cancel()
        confirmationTask = nil
        guard !ids.isEmpty else { return }
        confirmationTask = Task { [weak self] in
            try? await Task.sleep(for: Self.confirmationDelay)
            guard !Task.isCancelled, let self else { return }
            self.confirmationTask = nil
            await self.refresh(
                self.sources.filter { ids.contains($0.profile.id) },
                deadline: Self.confirmationDeadline)
        }
    }

    /// The same mint, with the reason kept instead of thrown away. A new chat is the one place a
    /// silent failure is unforgivable — the person asked for a conversation and got a closed
    /// sheet — so the caller is handed the diagnosis to show where the asking happened.
    func createSession(on profile: ConnectionProfile, directory: String?) async
        -> Result<SessionEntry, NewChatFailure>
    {
        let server = NewChatServer(
            profileID: profile.id, name: profile.name, backend: profile.backend,
            address: ServerLabel.address(profile))
        guard let source = sources.first(where: { $0.profile.id == profile.id }) else {
            return .failure(NewChatDiagnosis.noCredentials(server: server))
        }
        let minted = await NewChatAttempt.mint(
            using: source.backend, server: server, baseURL: profile.baseURL,
            password: ConnectionController.shared.password(for: profile.id), directory: directory)
        guard case .success(let session) = minted else {
            return .failure(minted.failureValue ?? NewChatDiagnosis.noSuchServer())
        }
        stampStart(of: session, on: source)
        let entry = SessionEntry(
            profileID: source.profile.id, profileName: source.profile.name,
            host: source.profile.baseURL.host ?? source.profile.name,
            backendType: source.profile.backend, session: session)
        adopt(entry)
        onChange?()
        Task { await load(fresh: true) }
        return .success(entry)
    }

    /// A chat just minted opens on what the new-chat sheet showed for its server, never on the
    /// server's record of its default model, which a fresh session carries and the chat would
    /// otherwise read first. A surface with its own choice (Home's composer, a party seat) seeds
    /// the chat after this, and its seed wins.
    private func stampStart(of session: AgentSession, on source: Source) {
        let backend = source.backend
        NewChatDefaults.stampMinted(
            profileID: source.profile.id, sessionID: session.id,
            agentOptions: backend.capabilities.supportsReasoningEffort
                ? backend.reasoningEffortOptions : [])
    }

    func newSession(on profile: ConnectionProfile, directory: String? = nil) async -> SessionEntry? {
        guard let source = sources.first(where: { $0.profile.id == profile.id }) else { return nil }
        do {
            let session = try await source.backend.createSession(title: nil, directory: directory)
            stampStart(of: session, on: source)
            let entry = SessionEntry(
                profileID: source.profile.id, profileName: source.profile.name,
                host: source.profile.baseURL.host ?? source.profile.name,
                backendType: source.profile.backend, session: session)
            adopt(entry)
            onChange?()
            Task { await load(fresh: true) }
            return entry
        } catch {
            onError?(Self.readable(error))
            return nil
        }
    }

    /// Takes the row off the list first and tells the server after, because a delete that waits on
    /// a tailnet round trip reads as a tap that did nothing. A refusal reloads the listing, which
    /// resurfaces the conversation the server still holds — a deleted row must never sit on screen
    /// waiting, and a failed delete must never leave the list pretending it worked.
    func delete(_ entry: SessionEntry) async {
        guard let backend = backend(for: entry) else { return }
        entries.removeAll { $0 == entry }
        forgetLocally(entry)
        SessionListCache.scheduleSave(entries)
        onChange?()
        do {
            try await backend.deleteSession(entry.session.id)
        } catch {
            onError?(Self.readable(error))
            await load(fresh: true)
        }
    }

    /// Deletes a whole selection, fanning the requests out concurrently rather than queueing one
    /// round trip per chat: every row leaves at once and the servers are told in parallel, so
    /// clearing a week of dead conversations costs one wait instead of thirty. The answer counts
    /// what survived and carries the first failure's reason, since a fan-out that fails usually
    /// fails the same way for every row; a partial failure is never reported as a clean run.
    func delete(_ targets: [SessionEntry]) async -> BulkChatOutcome {
        let deletable = targets.filter { backend(for: $0) != nil }
        guard !deletable.isEmpty else { return BulkChatOutcome(deleted: 0, failed: 0, reason: nil) }
        let doomed = Set(deletable)
        entries.removeAll { doomed.contains($0) }
        for entry in deletable { forgetLocally(entry) }
        SessionListCache.scheduleSave(entries)
        onChange?()
        let results = await withTaskGroup(of: (Int, String?).self) { group in
            for (index, entry) in deletable.enumerated() {
                guard let backend = backend(for: entry) else { continue }
                let sessionID = entry.session.id
                group.addTask {
                    do {
                        try await backend.deleteSession(sessionID)
                        return (index, nil)
                    } catch {
                        return (index, Self.readable(error))
                    }
                }
            }
            var collected: [(Int, String?)] = []
            for await result in group { collected.append(result) }
            return collected.sorted { $0.0 < $1.0 }
        }
        let failures = results.compactMap(\.1)
        if !failures.isEmpty { await load(fresh: true) }
        MidgarLog.info(
            "bulk delete: \(results.count - failures.count) removed, \(failures.count) failed", category: .session)
        return BulkChatOutcome(
            deleted: results.count - failures.count, failed: failures.count, reason: failures.first)
    }

    /// Everything this device kept about a deleted conversation goes with it: a bookmark, an
    /// archive entry or a pin left behind would keep listing, hiding or reserving a place at the
    /// top of the list for a session no server has any more. Never leaves a local store pointing
    /// at a chat that is gone.
    private func forgetLocally(_ entry: SessionEntry) {
        AppActivityController.shared.withdraw(entry.session.id)
        SavedChatStore.remove(profileID: entry.profileID, sessionID: entry.session.id)
        SavedChatStore.forget(profileID: entry.profileID, sessionID: entry.session.id)
        if ArchivedChatStore.contains(profileID: entry.profileID, sessionID: entry.session.id) {
            ArchivedChatStore.toggle(profileID: entry.profileID, sessionID: entry.session.id)
        }
        if SessionPinStore.contains(profileID: entry.profileID, sessionID: entry.session.id) {
            SessionPinStore.toggle(profileID: entry.profileID, sessionID: entry.session.id)
        }
        MarkIntentStore.discard(sessionID: entry.session.id)
    }

    private struct ListingKey: Hashable, Sendable {
        let profileID: String
        let deadline: Duration
    }

    /// Every screen keeps its own listing, and all of them ask the same servers the same question,
    /// so the listings in the air are shared across them.
    private static let listings = KeyedFlights<ListingKey, Result<[AgentSession], any Error>>()

    private struct SourceTimeout: LocalizedError {
        var errorDescription: String? { String(localized: "The server did not answer in time.") }
    }

    /// A session list is a refresh, not a long-running turn, so it must not
    /// inherit the transport's 30s request timeout: one peer that has dropped
    /// off the tailnet would otherwise hold the whole fan-out — and the
    /// pull-to-refresh spinner — for half a minute per attempt. A source that
    /// misses this deadline is treated exactly like any other failure, so its
    /// cached entries survive and the reachable servers paint immediately.
    private static let sourceDeadline: Duration = .seconds(8)

    /// The confirmation pass runs off-screen with the list already painted, so
    /// it can afford to wait out a tailnet that is still re-establishing itself
    /// rather than inheriting a deadline sized for a spinner.
    private static let confirmationDeadline: Duration = .seconds(20)

    private static func listWithDeadline(
        _ source: Source, knownDirectories: Set<String>, deadline: Duration
    ) async throws -> [AgentSession] {
        try await withThrowingTaskGroup(of: [AgentSession].self) { group in
            group.addTask {
                try await source.backend.listAllSessions(knownDirectories: Array(knownDirectories))
            }
            group.addTask {
                try await Task.sleep(for: deadline)
                throw SourceTimeout()
            }
            guard let first = try await group.next() else { throw SourceTimeout() }
            group.cancelAll()
            return first
        }
    }

    nonisolated static func readable(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }
}
