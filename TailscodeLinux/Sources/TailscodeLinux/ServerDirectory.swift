import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The servers this machine knows about, and the backends that talk to them.
///
/// Deliberately not a global actor: on Linux the main actor's executor is libdispatch's main
/// queue, and `g_application_run` blocks inside the GLib main context without ever draining it —
/// so anything awaited from a GTK signal handler would suspend forever, silently. This is a plain
/// actor, and the UI marshals back with `onMain`.
public actor ServerDirectory {
    public static let shared = ServerDirectory()

    private var cached: [ConnectionProfile] = []
    private var saved: [ConnectionProfile] = []
    private var backends: [String: any CodingAgentBackend] = [:]
    private var backendProfiles: [String: ConnectionProfile] = [:]
    private var ephemeralPasswords: [String: String] = [:]
    private var demoMode = false
    /// This computer's folder of chats as it was last read.
    private var localChats: LocalChats?
    /// Whether that folder could not be read when it was asked last: it was moved, or may not be read.
    private(set) var hasLostLocalChats = false
    /// The servers and this computer's own addresses when it was asked last whether one of them is here.
    private var askedWhetherServed: (servers: [URL], own: Set<String>)?
    private let store = LinuxProfileStore()
    /// The servers of a self test, which are kept nowhere, and the stand-in that answers for all of them.
    private var trial: (servers: [ConnectionProfile], standIn: any CodingAgentBackend)?

    /// Lists the servers a self test saves and none of the person's own, until it is given nil.
    func rehearse(with standIn: (any CodingAgentBackend)?) {
        trial = standIn.map { ([], $0) }
        reload()
    }

    /// The machines the chat list reads: every saved server, and last this computer's own folder of
    /// chats while that is on show (`LinuxLocalChats`). Whatever looks a chat's machine up reads this;
    /// what asks a server for something reads ``servers()``.
    public func profiles() -> [ConnectionProfile] { cached }
    /// ``profiles()`` without this computer's folder of chats, which answers no request.
    public func servers() -> [ConnectionProfile] { cached.filter { !$0.isLocalChats } }
    public func isDemoMode() -> Bool { demoMode }

    /// Re-reads the servers this machine is configured for.
    ///
    /// A server that did not change keeps the backend already talking to it. The list poll asks
    /// for this every ten seconds, and a backend is not a cheap thing to make: it carries a
    /// `URLSession`, which on Linux is a libcurl handle that nothing invalidates. Throwing them
    /// all away six times a minute meant the app was quietly accumulating one connection stack per
    /// server per poll for as long as it was open.
    public func reload() {
        if let (profile, password) = Self.environmentProfile() {
            cached = [profile]
            saved = []
            ephemeralPasswords = password.map { [profile.id: $0] } ?? [:]
            demoMode = false
            localChats = nil
            keepBackends(for: cached)
            return
        }
        ephemeralPasswords = [:]
        var listed: [ConnectionProfile] = []
        do {
            listed = try trial?.servers ?? store.profiles()
        } catch {
            AppLog.write(.persistence, "stored servers unreadable — showing none: \(error)")
        }
        saved = listed
        demoMode = DemoMode.isActive
        if demoMode {
            listed.append(contentsOf: DemoWorld.profiles)
            if SoakWorld.configuration != nil { listed.append(SoakWorld.profile) }
        }
        cached = listed.filter { !$0.isFormer }
        listLocalChats()
        keepBackends(for: cached)
    }

    /// This computer's chats stand last among the machines, unless a server of its own has their
    /// place. A folder chosen again is the same machine, read through another backend.
    private func listLocalChats() {
        let watched = LinuxLocalChats.current
        if let id = localChats?.id, watched?.path != localChats?.path { forgetBackend(id: id) }
        localChats = watched
        guard let watched, !saved.contains(where: { $0.id == watched.id }) else { return }
        cached.append(watched.profile(on: .linux))
    }

    /// A server of this computer lists the same chats as its folder, however it was added, and then the
    /// folder has nothing to add: it steps aside rather than have each chat twice. Names are looked up
    /// again only once a server or an address of this computer is another than it was.
    /// - Returns: the id of the folder that stepped aside.
    func stepAsideForAServer() async -> String? {
        guard let watched = localChats, cached.contains(where: \.isOwnServer) else { return nil }
        let asked = (servers: servers().map(\.baseURL), own: MachineAddresses.own())
        if let last = askedWhetherServed, last == asked { return nil }
        askedWhetherServed = asked
        guard await LocalChats.isServed(by: servers()), localChats?.id == watched.id else { return nil }
        LinuxLocalChats.stop()
        reload()
        return watched.id
    }

    /// Drops the backends whose server is gone or whose address, name or agent changed, and keeps
    /// the rest exactly as they are.
    private func keepBackends(for profiles: [ConnectionProfile]) {
        var kept: [String: any CodingAgentBackend] = [:]
        var keptProfiles: [String: ConnectionProfile] = [:]
        for profile in profiles {
            guard let existing = backends[profile.id], backendProfiles[profile.id] == profile
            else { continue }
            kept[profile.id] = existing
            keptProfiles[profile.id] = profile
        }
        backends = kept
        backendProfiles = keptProfiles
    }

    /// Forgets the backend for one server, so the next ask builds a fresh one. A password is not
    /// part of a profile, so a credential that changed has to say so.
    private func forgetBackend(id: String) {
        backends[id] = nil
        backendProfiles[id] = nil
    }

    /// The password a saved server was reached with, so an edit that changes only its name or its
    /// address can hand the same one back — `save` reads a missing password as an instruction to
    /// forget the stored one, which would silently lock the app out of a server the user merely
    /// renamed.
    public func password(for profile: ConnectionProfile) -> String? {
        if let ephemeral = ephemeralPasswords[profile.id] { return ephemeral }
        return (try? store.password(for: profile.id)) ?? nil
    }

    /// The backend for a profile named by id alone — what a stored intent carries, a listing
    /// having long since gone. Nil for a server that is no longer connected.
    public func backend(forProfileID id: String) -> (any CodingAgentBackend)? {
        guard let profile = cached.first(where: { $0.id == id }) else { return nil }
        return backend(for: profile)
    }

    public func backend(for profile: ConnectionProfile) -> (any CodingAgentBackend)? {
        if profile.id.hasPrefix(DemoWorld.profilePrefix) {
            return SoakWorld.backend(for: profile.id) ?? DemoWorld.backend(for: profile.id)
        }
        if let trial, !profile.isLocalChats { return trial.standIn }
        if let existing = backends[profile.id] { return existing }
        let made: (any CodingAgentBackend)?
        if profile.isLocalChats {
            made = localChats.map {
                LocalChats.makeBackend(
                    reading: URL(fileURLWithPath: $0.path, isDirectory: true), readsNamedFiles: true)
            }
        } else if let password = ephemeralPasswords[profile.id] {
            made = profile.makeBackend(password: password)
        } else {
            made = try? store.makeBackend(profile)
        }
        guard let made else { return nil }
        backends[profile.id] = made
        backendProfiles[profile.id] = profile
        return made
    }

    public func enterDemoMode() {
        DemoMode.enter()
        reload()
    }

    public func leaveDemoMode() {
        DemoMode.leave()
        reload()
    }

    public func save(_ profile: ConnectionProfile, password: String?) throws {
        let takesOver = profile.id == LinuxLocalChats.current?.id
        if trial == nil { try store.save(profile, password: password) } else { trial?.servers.append(profile) }
        forgetBackend(id: profile.id)
        if demoMode {
            DemoMode.leave()
        }
        if takesOver { LinuxLocalChats.handOver() }
        reload()
        guard takesOver, let backend = backend(for: profile) else { return }
        Gtk.onMain { LocalAnswerDesk.shared.serverTookOver(profile, backend: backend) }
    }

    /// Changes a saved server in place into the bridge on its machine (`BridgeMove`): the same
    /// entry, with exactly this password.
    public func replace(_ profile: ConnectionProfile, password: String?) throws {
        try store.save(profile, password: password)
        forgetBackend(id: profile.id)
        reload()
    }

    /// Forgets a saved server whose chats are now reached through another (`BridgeMove`). What
    /// this machine kept about those chats has already followed them.
    public func retire(_ id: String) throws {
        try store.delete(id: id)
        forgetBackend(id: id)
        reload()
    }

    /// The servers a launch finds, read before the directory itself is: what each saved bridge
    /// is asked for has to be said before the first listing (`AgentChatsGate`).
    public static func atLaunch() -> [ConnectionProfile] {
        if let (profile, _) = environmentProfile() { return [profile] }
        return (try? LinuxProfileStore().profiles()) ?? []
    }

    /// The servers as they are saved, for the move and the server list: the connected ones and
    /// those that still name a former server, which `profiles()` leaves out. Nothing when an
    /// environment names the one server of a build loop, which is written nowhere and so never
    /// moved.
    public func savedProfiles() -> [ConnectionProfile] { saved }

    /// Whether nothing of the person's own is connected while a saved server waits for the move to
    /// one server: the move then stands where the welcome and the first run would.
    public func waitsForTheMove() -> Bool {
        EmptyWelcome.waitsForTheMove(connected: cached, saved: saved)
    }

    public func delete(id: String) {
        forgetBackend(id: id)
        if id.hasPrefix(DemoWorld.profilePrefix) {
            DemoMode.leave()
            reload()
            return
        }
        try? store.delete(id: id)
        reload()
    }

    /// Every session on every configured server, as one list — the same shape the phone's list
    /// speaks, so the sidebar and a future shared view model agree on what a row is. `knownDirectories`
    /// seed the per-project walk: a chat the list already knows lives in a place worth asking
    /// about even when the server does not report a project for it.
    ///
    /// A server that throws keeps what it last reported rather than blanking: the listing is a
    /// merge over `previous`, not a wholesale replacement, so one missed fetch (or a project
    /// dropped from the server's own list between refreshes) cannot erase the sidebar's memory
    /// of chats it has shown before.
    ///
    /// This computer's folder of chats is no server: one that cannot be read is said for what it is
    /// (``hasLostLocalChats``), never as a machine that does not answer.
    ///
    /// Every machine is asked at once and `each` hears its answer as it lands: asked in turn, one
    /// that is asleep kept the list on the last launch's news of every machine after it.
    func entries(
        knownDirectories: [String] = [], previous: [SessionEntry] = [],
        each: @Sendable (Heard) -> Void = { _ in }
    ) async -> (entries: [SessionEntry], unreachable: [String]) {
        var collected: [SessionEntry] = []
        var silent: Set<String> = []
        let pass = passes.begin()
        let asked = cached.map { (profile: $0, backend: backend(for: $0)) }
        await withTaskGroup(of: (ConnectionProfile, FleetListing.Answer).self) { group in
            for (profile, backend) in asked {
                group.addTask {
                    guard let backend else { return (profile, .silent) }
                    return (profile, await FleetListing.ask(backend, knownDirectories: knownDirectories))
                }
            }
            for await (profile, answer) in group {
                let isNews = passes.takes(profile.id, from: pass, listed: cached.lazy.map(\.id))
                guard isNews || cached.contains(where: { $0.id == profile.id }) else { continue }
                let label = ServerLabel.display(profile)
                var rows: [SessionEntry]?
                switch answer {
                case .chats(let sessions):
                    lastHeard[label] = Date()
                    rows = sessions.map {
                        SessionEntry(
                            profileID: profile.id, profileName: profile.name,
                            host: profile.baseURL.host ?? profile.name,
                            backendType: profile.backend, session: $0)
                    }
                case .busy:
                    lastHeard[label] = Date()
                case .silent:
                    silent.insert(profile.id)
                }
                if isNews, !profile.isLocalChats {
                    each(Heard(profileID: profile.id, label: label, rows: rows, isSilent: answer == .silent))
                }
                if rows == nil, profile.isLocalChats { continue }
                collected += rows ?? previous.filter { $0.profileID == profile.id }
            }
        }
        hasLostLocalChats = asked.contains { $0.profile.isLocalChats && silent.contains($0.profile.id) }
        collected.sort { $0.session.updatedAt > $1.session.updatedAt }
        let down = asked.map(\.profile).filter { silent.contains($0.id) && !$0.isLocalChats }
        return (collected, down.map { ServerLabel.display($0) })
    }

    private var passes = FleetPasses()

    /// What one machine said to a pass over the fleet: its chats, nil when it listed none in time,
    /// and whether it said nothing at all.
    struct Heard: Sendable {
        let profileID: String
        let label: String
        let rows: [SessionEntry]?
        let isSilent: Bool
    }

    /// When each server was last heard from, keyed the way a row names it. A row whose server has
    /// stopped answering measures its age against this rather than against now, so the column
    /// freezes at the last reading instead of ageing a turn nobody can see any more.
    public private(set) var lastHeard: [String: Date] = [:]

    private static func environmentProfile() -> (ConnectionProfile, String?)? {
        let environment = ProcessInfo.processInfo.environment
        guard let raw = environment["TAILSCODE_HOST"], !raw.isEmpty else { return nil }
        guard
            case .address(let address) = HostAddress.read(
                raw, defaultPort: HostAddress.bridgePort)
        else { return nil }
        let profile = ConnectionProfile(
            id: "environment", name: address.displayHost, backend: .claudeCode, baseURL: address.url,
            username: ProbeSweep.bridgeUsername)
        return (profile, environment["TAILSCODE_PASSWORD"])
    }
}
