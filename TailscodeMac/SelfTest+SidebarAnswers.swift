import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

extension SelfTest {
    /// A list opened on what the last launch saved, with one machine up and one that is off: no chat
    /// is called working on the word of a file, the machine that answers is right the moment it
    /// does, and the one that is off holds nobody else back and says that it is off.
    static func checkSidebarAnswers() async throws -> Int {
        var checks = 0
        func claim(_ holds: Bool, _ words: @autoclosure () -> String) throws {
            guard holds else { throw SelfTestFailure("chat list answers failed: \(words())") }
            checks += 1
        }
        let since = Date().addingTimeInterval(-15 * 3600)
        func profile(_ name: String) throws -> ConnectionProfile {
            guard let url = URL(string: "http://\(name):4098") else { throw SelfTestFailure("no address for \(name)") }
            return ConnectionProfile(id: name, name: name, backend: .claudeCode, baseURL: url, username: "probe")
        }
        func entry(_ id: String, on machine: ConnectionProfile, working: Bool) -> SessionEntry {
            SessionEntry(
                profileID: machine.id, profileName: machine.name, host: machine.name, backendType: .claudeCode,
                session: AgentSession(
                    id: id, agentType: .claudeCode, title: "Pricing rollout \(id)", createdAt: since,
                    updatedAt: since, isActive: working,
                    backgroundWork: working ? BackgroundWork(tasks: 1, task: "Wait for storebot", since: since) : nil))
        }
        let mac = try profile("answers-mac")
        let arch = try profile("answers-arch")
        let live = SidebarViewController()
        let stage = NSWindow(
            contentRect: NSRect(x: -30_000, y: -30_000, width: 320, height: 520),
            styleMask: [.borderless], backing: .buffered, defer: false)
        stage.isReleasedWhenClosed = false
        stage.contentViewController = live
        stage.setFrame(NSRect(x: -30_000, y: -30_000, width: 320, height: 520), display: true)
        defer { stage.orderOut(nil) }
        live.refreshTask?.cancel()
        live.selectedID = "elsewhere"
        live.heardMachines = []
        live.silentMachines = [:]

        let saved = [entry("a", on: arch, working: true), entry("m", on: mac, working: true)]
        func state(_ id: String) -> SessionRowState? {
            live.known.first { $0.entry.session.id == id }?.state
        }
        func say(_ machine: ConnectionProfile, _ answer: FleetListing.Answer, _ rows: [SessionEntry] = []) {
            live.take(ServerDirectory.Heard(profile: machine, answer: answer, entries: rows))
            live.render()
        }

        let cached = reopened(saved)
        live.applyEntries(cached, unreachable: [], fromNetwork: false)
        live.render()
        try claim(live.known.count == 2, "the saved chats stand at once: \(live.known.count)")
        try claim(
            state("a") == .idle && state("m") == .idle,
            "nothing saved is called working: \(String(describing: state("a"))) \(String(describing: state("m")))")

        let resting = entry("m", on: mac, working: false)
        let begun = entry("n", on: mac, working: true)
        say(mac, .chats([resting.session, begun.session]), [resting, begun])
        try claim(
            state("m") == .idle && state("n")?.isInFlight == true,
            "the machine that answered is right while the other is still asked")
        try claim(state("a") == .idle, "and the one not heard keeps its chat, at rest")
        try claim(live.unreachable.isEmpty, "which nobody calls unreachable yet: \(live.unreachable)")

        say(arch, .silent)
        try claim(state("a") == .offline, "a machine that is off has its chat offline: \(String(describing: state("a")))")
        try claim(live.unreachable == [ServerLabel.display(arch)], "and is named: \(live.unreachable)")
        try claim(state("n")?.isInFlight == true, "and takes nothing from the one that is up")

        let back = entry("a", on: arch, working: true)
        say(arch, .chats([back.session]), [back])
        try claim(
            state("a")?.isInFlight == true && live.unreachable.isEmpty,
            "it comes back at its first answer, not at the end of a pass")

        say(arch, .busy)
        try claim(state("a")?.isInFlight == true && live.unreachable.isEmpty, "a busy machine is not a silent one")

        say(arch, .silent)
        let kept = live.witnessedEntries.first { $0.session.id == "a" }
        try claim(
            state("a") == .offline && kept?.session.isWorking == false && kept?.session.backgroundWork == nil,
            "one that goes off in the middle of a turn vouches for nobody")
        return checks
    }

    /// The chats as a launch reads them back from what the one before it wrote.
    private static func reopened(_ entries: [SessionEntry]) -> [SessionEntry] {
        entries.map {
            SessionEntry(
                profileID: $0.profileID, profileName: $0.profileName, host: $0.host,
                backendType: $0.backendType, session: $0.session.remembered)
        }
    }
}
