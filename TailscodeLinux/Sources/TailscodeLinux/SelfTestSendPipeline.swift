import AgentTestSupport
import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension SelfTest {
    private static let freshChat = "pipeline-fresh-\(UUID().uuidString)"
    private static let oldChat = "pipeline-old-\(UUID().uuidString)"

    /// A message on its way through a real window at the two moments it used to stay there: the
    /// news that a chat has loaded arriving in the same breath as a rebuild of the page before it,
    /// and that news never arriving at all. A stand-in answers for the server.
    static func checkSendPipeline() throws -> Int {
        var claims = 0
        func expect(_ condition: Bool, _ label: @autoclosure () -> String) throws {
            guard condition else { throw SelfTestFailure("send pipeline: \(label())") }
            claims += 1
        }
        guard Gtk.hasDisplay else { return 0 }
        adw_init()
        Gtk.installStyle()
        tailscode_set_animations_enabled(0)
        let before = (listed: SessionListCache.load(), last: Preferences.lastSession, isDemo: DemoMode.isActive)
        DemoMode.leave()
        let server = standInWithTwoChats()
        let profile = ConnectionProfile(
            id: "pipeline", name: "Pipeline", backend: .claudeCode, baseURL: URL(string: "http://127.0.0.1:9")!)
        defer {
            Preferences.setLastSession(before.last)
            SessionListCache.save(before.listed)
            if before.isDemo { DemoMode.enterForThisLaunch() }
            try? runBlocking { await ServerDirectory.shared.rehearse(with: nil) }
            forgetCachedChats()
            tailscode_set_animations_enabled(1)
        }
        try runBlocking {
            await ServerDirectory.shared.rehearse(with: server)
            try await ServerDirectory.shared.save(profile, password: nil)
        }
        let host = MainWindow()
        let known = mainWindow
        mainWindow = host
        let tile = TileHost(host: host)
        host.installTiling(tile)
        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(window), 1000, 700)
        gtk_window_set_child(ptr(window), tile.container)
        host.window = window
        gtk_window_present(ptr(window))
        defer {
            host.window = nil
            gtk_window_destroy(ptr(window))
            mainWindow = known
        }
        try theNewsSurvivesARebuild(host, profile, server, expect)
        try aSendNeedsNoNews(host, profile, server, expect)
        return claims
    }

    /// Takes back what opening the two chats left in the cache. A later run would find them there,
    /// already loaded, which is the opposite of what is being tested; so their names are new each
    /// time as well.
    private static func forgetCachedChats() {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let folder = caches.appendingPathComponent("Sessions", isDirectory: true)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where name.contains(freshChat) || name.contains(oldChat) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static func standInWithTwoChats() -> MockBackend {
        let asked = ChatMessage(
            id: "u1", role: .user, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text("An old question."))], createdAt: Date(timeIntervalSince1970: 1))
        let answered = ChatMessage(
            id: "a1", role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text("An old answer."))], createdAt: Date(timeIntervalSince1970: 2))
        return MockBackend(
            agentType: .claudeCode,
            scripts: [
                freshChat: [],
                oldChat: [asked, answered].map {
                    MockScriptStep(.messageUpserted($0, replaceParts: true), delay: .zero)
                },
            ], interactive: true, sessions: [freshChat, oldChat].map(chat))
    }

    /// A chat whose record names a model, which the page learns as it applies its first state and
    /// asks for a rebuild over.
    private static func chat(_ id: String) -> AgentSession {
        AgentSession(
            id: id, agentType: .claudeCode, title: id, createdAt: Date(), updatedAt: Date(),
            model: "claude-\(id)")
    }

    private static func entry(_ id: String, _ profile: ConnectionProfile) -> SessionEntry {
        SessionEntry(
            profileID: profile.id, profileName: profile.name, host: "127.0.0.1", backendType: .claudeCode,
            session: chat(id))
    }

    /// Holds every build that has not begun until the answer is called.
    private static func holdBuilds() -> () -> Void {
        let gate = BuildGate.shared
        let release = DispatchSemaphore(value: 0)
        for _ in 0..<gate.limit { gate.run { release.wait() } }
        return { for _ in 0..<gate.limit { release.signal() } }
    }

    /// The page has the state from before the load in hand and the one from after it is waiting to
    /// be built; applying the first asks for a rebuild. The second is the one that has to win.
    private static func theNewsSurvivesARebuild(
        _ host: MainWindow, _ profile: ConnectionProfile, _ server: MockBackend,
        _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        let pane = host.activePane
        server.delayTranscript(by: .milliseconds(250))
        let key = LiveKey(entry(freshChat, profile))
        pane.open(entry(freshChat, profile), freshlyCreated: true)
        let deadline = Date().addingTimeInterval(5)
        while !pane.feed.hasBuilt, Date() < deadline { Thread.sleep(forTimeInterval: 0.002) }
        try expect(pane.feed.hasBuilt, "a chat being opened has a page before it has loaded")
        let letBuildsGo = holdBuilds()
        while host.live.hub.latest(key)?.state.hasLoadedTranscript != true, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.005)
        }
        Thread.sleep(forTimeInterval: 0.3)
        try expect(host.live.hub.latest(key)?.state.hasLoadedTranscript == true, "the chat loads behind it")
        _ = brainPump(0.3, until: { pane.lastState != nil })
        try expect(
            pane.lastState?.hasLoadedTranscript == false,
            "the page is given the state from before the load first: \(String(describing: pane.lastState?.hasLoadedTranscript))")
        letBuildsGo()
        try expect(
            brainPump(3, until: { pane.lastState?.hasLoadedTranscript == true }),
            "and is told that the chat has loaded, though it asked for a rebuild in between")
        server.delayTranscript(by: .zero)
    }

    /// A page cut off from its stream never hears that anything loaded, and the message goes all
    /// the same, counted against the messages the chat already had.
    private static func aSendNeedsNoNews(
        _ host: MainWindow, _ profile: ConnectionProfile, _ server: MockBackend,
        _ expect: (Bool, @autoclosure () -> String) throws -> Void
    ) throws {
        let pane = host.activePane
        server.delayTranscript(by: .milliseconds(400))
        pane.open(entry(oldChat, profile))
        try expect(brainPump(5, until: { pane.conversation != nil }), "the chat has a conversation to send through")
        pane.feed.detach()
        try expect(pane.lastState?.hasLoadedTranscript != true, "and the page has not heard that it loaded")
        guard let conversation = pane.conversation else { return }
        let words = "Does this one go?"
        pane.deliver(QueuedSend(text: words), through: conversation)
        try expect(!server.recordedPrompts.contains { $0.text == words }, "nothing goes before the chat has been read")
        try expect(
            brainPump(6, until: { server.recordedPrompts.contains { $0.text == words } }),
            "a message goes without the page being told: \(pane.sendReading)")
        try expect(
            pane.pending.sends.first { $0.text == words }?.baselineUserCount == 1,
            "and stands after the one message the chat already had, not \(pane.pending.sends.first { $0.text == words }?.baselineUserCount ?? -1): \(pane.sendReading)")
        _ = brainPump(0.5)
        try expect(
            server.recordedPrompts.count { $0.text == words } == 1, "once: \(server.recordedPrompts.map(\.text))")
    }
}
