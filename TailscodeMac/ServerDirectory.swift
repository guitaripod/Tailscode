import CodingAgentKit
import CodingAgentKitApple
import Foundation
import MidgarCore
import TailscodeCore

/// The servers this Mac knows about, and the backends that talk to them.
///
/// Profiles live where the Kit already puts them — `profiles.json` in Application Support with the
/// password in the Keychain — so the desktop is a peer of the phone rather than a second store to
/// keep in step.
///
/// `TAILSCODE_HOST` / `TAILSCODE_PASSWORD` override that entirely and are never written anywhere.
/// A build loop reaches this Mac over ssh, where the Keychain has no session to prompt in and a
/// read can block forever; an environment-only path keeps the loop honest without asking the
/// login keychain for anything.
@MainActor
final class ServerDirectory {
    static let shared = ServerDirectory()

    /// Posted when the servers this Mac connects change without anybody here saving or removing one: the Pro week ending,
    /// Pro bought, a resting server kept in place of another.
    static let didChange = Notification.Name("ServerDirectory.didChange")

    /// The machines the chat list reads: every saved server except those resting after the Pro week, then this Mac's
    /// own folder of chats while that is on show (`MacLocalChats`), and last the model inside this Mac (`DeviceChat`). Whatever looks a chat's machine up reads this; what
    /// asks a server for something reads `servers`, and the servers window and the add gate read `savedProfiles`.
    private(set) var profiles: [ConnectionProfile] = []
    /// The servers this Mac connects: `profiles` without its own folder of chats, which answers no request, and
    /// without the model inside it, which is no server.
    var servers: [ConnectionProfile] { profiles.filter(\.isServer) }
    /// Every saved server, the resting ones included, in the order they were saved.
    private(set) var savedProfiles: [ConnectionProfile] = []
    private(set) var restingIDs: Set<String> = []
    private var proObserver: NSObjectProtocol?
    private var localChatsObserver: NSObjectProtocol?
    private var deviceChatObserver: NSObjectProtocol?
    /// This Mac's folder of chats as the list last read it.
    private var localChats: LocalChats?
    /// Whether that folder could not be read when it was asked last: it was moved, or the leave to read it taken back.
    private(set) var hasLostLocalChats = false
    private(set) var isDemoMode = false
    private var backends: [String: any CodingAgentBackend] = [:]
    private var ephemeralPasswords: [String: String] = [:]
    private let store: ConnectionProfileStore?

    /// `TAILSCODE_DEMO_ONLY=1` leaves the stored servers out of a demo launch, so a picture of the
    /// demo world shows nothing that belongs to the person whose Mac took it. Debug builds only.
    private static var showsOnlyTheDemo: Bool {
        #if DEBUG
            return KeyChecks.isRunning && standIn == nil
                || ProcessInfo.processInfo.environment["TAILSCODE_DEMO_ONLY"] == "1"
        #else
            return false
        #endif
    }

    #if DEBUG
        /// What answers for every server this Mac saves, in a check that saves one in a home of its own.
        static var standIn: (any CodingAgentBackend)?
    #endif

    init() {
        store = try? ConnectionProfileStore()
        importStagedSecrets()
        reload()
        proObserver = NotificationCenter.default.addObserver(
            forName: ProAccess.didChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { ServerDirectory.shared.restingMayHaveChanged() }
        }
        localChatsObserver = NotificationCenter.default.addObserver(
            forName: LocalChatsStore.didChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { ServerDirectory.shared.localChatsChanged() }
        }
        deviceChatObserver = NotificationCenter.default.addObserver(
            forName: DeviceChatDesk.didChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { ServerDirectory.shared.deviceChatMayHaveChanged() }
        }
    }

    /// Whether the model inside this Mac stands among the machines.
    var offersDeviceChat: Bool { profiles.contains(where: \.isDeviceChat) }

    /// Whether a new chat with it could be answered now, which is when a place to start one is offered.
    var answersOnDevice: Bool { offersDeviceChat && DeviceChatDesk.shared.readiness == .ready }

    /// The model inside this Mac began to answer or stopped, or its first chat began or its last one went.
    private func deviceChatMayHaveChanged() {
        let before = offersDeviceChat
        reload()
        MidgarLog.info("device chat: \(DeviceChatDesk.shared.readiness), listed \(offersDeviceChat)", category: .connection)
        guard offersDeviceChat != before else { return }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// `TAILSCODE_DEVICE_CHAT=1` lists it in a staged launch, whose pictures are compared without it.
    private static var asksForDeviceChat: Bool {
        #if DEBUG
            return ProcessInfo.processInfo.environment["TAILSCODE_DEVICE_CHAT"] != nil
        #else
            return false
        #endif
    }

    private static let showsDeviceChat: Bool = {
        #if DEBUG
            return asksForDeviceChat || (!KeyChecks.isRunning && !StagedRun.isOn)
        #else
            return true
        #endif
    }()

    /// This Mac's folder of chats was put on show or away, or another was chosen. A leave to read it that was only
    /// renewed changes nothing here.
    private func localChatsChanged() {
        let now = MacLocalChats.current
        guard now?.id != localChats?.id || now?.path != localChats?.path else { return }
        if let id = localChats?.id { backends[id] = nil }
        reload()
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// Re-reads the servers when the Pro week, the purchase or a pick changed which of them rest, and tells the windows.
    private func restingMayHaveChanged() {
        let before = restingIDs
        reload()
        guard restingIDs != before else { return }
        MidgarLog.info("resting servers: \(restingIDs.count)", category: .connection)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    func isResting(_ id: String) -> Bool { restingIDs.contains(id) }

    /// Whether this machine's chats can be read here and nothing more (`MacLocalChats`).
    func watchesOnly(_ id: String) -> Bool { profiles.contains { $0.id == id && $0.isLocalChats } }

    /// Whether nothing of the person's own is connected while a saved server waits for the move to
    /// one server: the move then stands where the welcome and the first run would.
    var waitsForTheMove: Bool { EmptyWelcome.waitsForTheMove(connected: profiles, saved: savedProfiles) }

    /// Keeps a resting server connected in place of `replacing`, which rests instead.
    func keepConnected(_ id: String, replacing: String) {
        let connected = profiles.filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }.map(\.id)
        ProAccess.shared.keepServer(id, replacing: replacing, connected: connected)
    }

    /// A store copy cannot read the unsandboxed profile file, so a one-time import drops passwords
    /// into the keychain this process can use and then deletes the file. Absent, it does nothing.
    private func importStagedSecrets() {
        #if TAILSCODE_MAS
            guard let store else { return }
            let url = store.directory.appendingPathComponent("import-secrets.json")
            guard let data = try? Data(contentsOf: url),
                let map = try? JSONDecoder().decode([String: String].self, from: data)
            else { return }
            let keychain = KeychainSecretStore()
            var failed = false
            for (id, password) in map where !password.isEmpty {
                do { try keychain.setValue(password, for: id) } catch { failed = true }
            }
            if !failed { try? FileManager.default.removeItem(at: url) }
        #endif
    }

    /// Re-reads the profiles, keeping the backend of every server whose profile did not change.
    /// The chat list reloads on every sweep, and dropping every backend each time handed each
    /// sweep fresh connections and an empty transcript cache, and left the list's live streams
    /// talking to backends nobody else held.
    func reload() {
        let before = profiles
        defer {
            backends = backends.filter { id, _ in
                profiles.first { $0.id == id } == before.first { $0.id == id }
            }
        }
        if let (profile, password) = Self.environmentProfile() {
            profiles = [profile]
            savedProfiles = [profile]
            restingIDs = []
            ephemeralPasswords = [profile.id: password].compactMapValues { $0 }
            isDemoMode = false
            localChats = nil
            listDeviceChat(staged: true)
            return
        }
        ephemeralPasswords = [:]
        var listed = Self.showsOnlyTheDemo ? [] : (try? store?.profiles()) ?? []
        isDemoMode = DemoMode.isActive
        if isDemoMode {
            listed.append(contentsOf: DemoWorld.profiles)
        }
        savedProfiles = listed
        restingIDs = ProAccess.shared.restingServerIDs(
            saved: listed.filter { !$0.isFormer }.map(\.id).filter { !$0.hasPrefix(DemoWorld.profilePrefix) })
        profiles = listed.filter { !$0.isFormer && !restingIDs.contains($0.id) }
        localChats = MacLocalChats.current
        if let localChats, !savedProfiles.contains(where: { $0.id == localChats.id }) {
            profiles.append(localChats.profile(on: .mac))
        }
        listDeviceChat()
        if let directory = store?.directory { RestingServersFile.write(restingIDs, in: directory) }
    }

    /// Puts the model inside this Mac last among the machines while it can answer or has chats to read. An empty
    /// window still meets the welcome, and the demo world is all scripted.
    /// - Parameter staged: the servers are a build loop's, which looks at it only when it asks to.
    private func listDeviceChat(staged: Bool = false) {
        guard !isDemoMode, !profiles.isEmpty, DeviceChatDesk.shared.isOffered,
            staged ? Self.asksForDeviceChat : Self.showsDeviceChat
        else { return }
        profiles.append(DeviceChat.profile)
    }

    /// The backend for a profile named by id alone — what a stored intent carries, a listing
    /// having long since gone. Nil for a server that is no longer connected.
    func backend(forProfileID id: String) -> (any CodingAgentBackend)? {
        guard let profile = profiles.first(where: { $0.id == id }) else { return nil }
        return backend(for: profile)
    }

    func backend(for profile: ConnectionProfile) -> (any CodingAgentBackend)? {
        if profile.id.hasPrefix(DemoWorld.profilePrefix) {
            return DemoWorld.backend(for: profile.id)
        }
        if profile.isDeviceChat { return DeviceChatBackend() }
        #if DEBUG
            if !profile.isLocalChats, let standIn = Self.standIn { return standIn }
        #endif
        if let existing = backends[profile.id] { return existing }
        let made: (any CodingAgentBackend)?
        if profile.isLocalChats {
            made = localChats.map(MacLocalChats.makeBackend)
        } else if let password = ephemeralPasswords[profile.id] {
            made = profile.makeBackend(password: password)
        } else {
            made = try? store?.makeBackend(profile)
        }
        guard let made else { return nil }
        backends[profile.id] = made
        return made
    }

    /// What a diagnostic probe needs to send: the password this device holds for a server, from
    /// wherever it is held. Never used to build a backend — `backend(for:)` is still the one way
    /// in — only to ask a machine who is there when something has already gone wrong.
    func password(for profile: ConnectionProfile) -> String? {
        ephemeralPasswords[profile.id] ?? (try? store?.password(for: profile.id)) ?? nil
    }

    func enterDemoMode() {
        DemoMode.enter()
        CloudDesk.shared.followDemo()
        reload()
    }

    func leaveDemoMode() {
        DemoMode.leave()
        CloudDesk.shared.followDemo()
        reload()
    }

    /// The one gate in the app, and it is a price rather than a refusal: the free copy holds one
    /// server, and the machine after that is what Pro is for. A profile already saved is always
    /// editable — the limit is on adding, never on keeping what somebody already has.
    struct ProRequired: LocalizedError {
        var errorDescription: String? { ProOffer.requirement }
    }

    func save(_ profile: ConnectionProfile, password: String?) throws {
        guard let store else { throw AgentError.unsupported("no profile store") }
        let existing = (try? store.profiles()) ?? []
        let isNew = !existing.contains { $0.id == profile.id }
        let real = existing.filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }
        if isNew, ProAccess.shared.sellsPro,
            !ProOffer.allowsAnotherServer(existing: real.count, isPro: ProAccess.shared.hasProAccess)
        {
            throw ProRequired()
        }
        let takesOver = profile.id == localChats?.id
        if takesOver {
            try store.replace(profile, password: password)
        } else {
            try store.save(profile, password: password)
        }
        if isNew { ProAccess.shared.noteServerAdded(profile.id) }
        backends[profile.id] = nil
        if isDemoMode { leaveDemoMode() } else { reload() }
        guard takesOver else { return }
        MacLocalChats.handOver()
        LocalAnswerDesk.shared.serverTookOver(profile)
    }

    /// Changes a saved server in place into the bridge on its machine (`BridgeMove`). The id is
    /// one this Mac already holds, so it is never a new connection and never Pro-gated, and the
    /// password is set exactly as given: the old server's must not outlive the change.
    func replace(_ profile: ConnectionProfile, password: String?) throws {
        guard let store else { throw AgentError.unsupported("no profile store") }
        try store.replace(profile, password: password)
        backends[profile.id] = nil
        reload()
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// Forgets a saved server whose chats are now reached through `survivor` (`BridgeMove`).
    /// What this Mac kept about those chats has already followed them.
    func retire(_ id: String, survivor: String) throws {
        guard let store else { throw AgentError.unsupported("no profile store") }
        try store.delete(id: id)
        ProAccess.shared.forgetServer(id)
        backends[id] = nil
        reload()
        MidgarLog.info("retired profile \(id) into \(survivor)", category: .connection)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// Whether the servers are the one an environment named for a build loop, which is never
    /// written anywhere and so never moved.
    var isFromEnvironment: Bool { Self.environmentProfile() != nil }

    func delete(id: String) throws {
        if id.hasPrefix(DemoWorld.profilePrefix) {
            leaveDemoMode()
            return
        }
        guard let store else { throw AgentError.unsupported("no profile store") }
        defer { reload() }
        try store.delete(id: id)
        ActivityInbox.forget(profileID: id)
        ProAccess.shared.forgetServer(id)
    }

    /// When each server was last heard from, keyed the way a row names it. A row whose server has
    /// stopped answering measures its age against this rather than against now, so the column
    /// freezes at the last reading instead of ageing a turn nobody can see any more.
    private(set) var lastHeard: [String: Date] = [:]

    private var passes = FleetPasses()

    /// What one machine said to one pass over the fleet, its chats already made rows.
    struct Heard {
        let profile: ConnectionProfile
        let answer: FleetListing.Answer
        let entries: [SessionEntry]
    }

    /// Asks every configured server for its sessions at once and hands each answer over as it
    /// comes, because a list that waits for a sleeping machine shows yesterday's news of the one
    /// beside it, which had already answered. An answer that is no longer news is dropped
    /// (`FleetPasses`). `knownDirectories` seed the per-project walk: a chat
    /// the list already knows lives in a place worth asking about even when the server does not
    /// report a project for it.
    func ask(knownDirectories: [String] = [], each: (Heard) -> Void) async {
        let pass = passes.begin()
        await withTaskGroup(of: (ConnectionProfile, FleetListing.Answer).self) { group in
            for profile in profiles {
                let backend = backend(for: profile)
                group.addTask {
                    guard let backend else { return (profile, .silent) }
                    return (profile, await FleetListing.ask(backend, knownDirectories: knownDirectories))
                }
            }
            for await (profile, answer) in group {
                guard passes.takes(profile.id, from: pass, listed: profiles.lazy.map(\.id)) else { continue }
                if case .silent = answer {} else { lastHeard[ServerLabel.display(profile)] = Date() }
                if profile.isLocalChats { hasLostLocalChats = answer == .silent }
                each(Heard(profile: profile, answer: answer, entries: Self.rows(answer, of: profile)))
            }
        }
        if !profiles.contains(where: \.isLocalChats) { hasLostLocalChats = false }
    }

    private static func rows(_ answer: FleetListing.Answer, of profile: ConnectionProfile) -> [SessionEntry] {
        guard case .chats(let sessions) = answer else { return [] }
        return sessions.map {
            SessionEntry(
                profileID: profile.id, profileName: profile.name,
                host: profile.baseURL.host ?? profile.name, backendType: profile.backend, session: $0)
        }
    }

    /// Every session on every server that answered, newest first, for a bench that reads the fleet once.
    func entries() async -> [SessionEntry] {
        var collected: [SessionEntry] = []
        await ask { collected += $0.entries }
        return collected.sorted { $0.session.updatedAt > $1.session.updatedAt }
    }

    private static func environmentProfile() -> (ConnectionProfile, String?)? {
        let environment = ProcessInfo.processInfo.environment
        guard let raw = environment["TAILSCODE_HOST"], !raw.isEmpty else { return nil }
        guard case .address(let address) = HostAddress.read(raw, defaultPort: HostAddress.bridgePort)
        else { return nil }
        let profile = ConnectionProfile(
            id: "environment", name: address.displayHost, backend: .claudeCode, baseURL: address.url,
            username: ProbeSweep.bridgeUsername)
        return (profile, environment["TAILSCODE_PASSWORD"])
    }
}
