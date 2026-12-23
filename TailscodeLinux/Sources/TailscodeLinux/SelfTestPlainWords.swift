import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A model that answers from a script and counts what it was sent, so the use of a local
/// model can be proved without a network: how many requests, to where, with what, and how many at once.
final class PlainStub: PlainWordsTransport, @unchecked Sendable {
    enum Mode {
        case line(String)
        case fail
    }

    private let lock = NSLock()
    private var _mode: Mode
    private var _posts: [Data] = []
    private var _urls: [URL] = []
    private var _gets: [URL] = []
    private var active = 0
    private var _widest = 0
    private let delay: Duration

    init(_ mode: Mode, delay: Duration = .milliseconds(20)) {
        _mode = mode
        self.delay = delay
    }

    var posts: [Data] { lock.withLock { _posts } }
    var urls: [URL] { lock.withLock { _urls } }
    var gets: [URL] { lock.withLock { _gets } }
    var widest: Int { lock.withLock { _widest } }
    var requests: Int { lock.withLock { _posts.count + _gets.count } }
    func set(_ mode: Mode) { lock.withLock { _mode = mode } }

    func get(_ url: URL) async throws -> Data {
        let mode = lock.withLock { () -> Mode in
            _gets.append(url)
            return _mode
        }
        if case .fail = mode { throw PlainWordsError.notAnswered }
        return Data(#"{"data":[{"id":"stub-model"},{"id":"other"}]}"#.utf8)
    }

    func post(_ url: URL, body: Data) async throws -> Data {
        let mode = lock.withLock { () -> Mode in
            _posts.append(body)
            _urls.append(url)
            active += 1
            _widest = max(_widest, active)
            return _mode
        }
        try? await Task.sleep(for: delay)
        lock.withLock { active -= 1 }
        switch mode {
        case .fail: throw PlainWordsError.notAnswered
        case .line(let text):
            let reply: [String: Any] = ["choices": [["message": ["role": "assistant", "content": text]]]]
            return (try? JSONSerialization.data(withJSONObject: reply)) ?? Data()
        }
    }
}

extension SelfTest {
    private static let deployCommand = "./deploy-edge --region eu --canary 5"
    private static let secretCommand = "TOKEN=abc123 ./deploy-edge --region us"
    private static let askedCommand = "./ship-it --now"
    private static let plainMachine = "studio"

    private static func plainSource(
        _ id: String, _ title: String, command: String, asking: Bool, now: Date
    ) -> AgentSource {
        let call = ToolCall(
            id: "c-" + id, name: "Bash", status: asking ? .pending : .running,
            input: .object(["command": .string(command)]))
        let user = ChatMessage(
            id: "u-" + id, role: .user, agentType: .claudeCode,
            parts: [MessagePart(id: "p", kind: .text("ship it"))], createdAt: now.addingTimeInterval(-400))
        let turn = ChatMessage(
            id: "a-" + id, role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "p-" + id, kind: .tool(call))], createdAt: now.addingTimeInterval(-380),
            isStreaming: true, providerID: "anthropic", modelID: "claude-opus-5", reasoningEffort: "xhigh")
        let request = PermissionRequest(id: "perm-" + id, sessionID: id, title: "Bash", toolName: "Bash")
        let state = ConversationState(
            messages: [user, turn], status: .running, pendingPermissions: asking ? [request] : [],
            hasLoadedTranscript: true)
        let session = AgentSession(
            id: id, agentType: .claudeCode, title: title, createdAt: now.addingTimeInterval(-7200),
            updatedAt: now, isActive: true, model: "claude-opus-5")
        let entry = SessionEntry(
            profileID: plainMachine, profileName: "studio", host: "studio", backendType: .claudeCode,
            session: session)
        let facts = AgentFacts.read(
            state: state, agents: [], seen: asking ? [request.id: now.addingTimeInterval(-20)] : [:],
            stamps: (0..<40).map { now.addingTimeInterval(-Double($0) * 1.4) }, now: now)
        return AgentSource(entry: entry, facts: facts, reachable: true, unread: false)
    }

    private static func plainBoard(now: Date) -> AgentBoard {
        AgentBoard.read(
            sources: [
                plainSource("pa", "Edge deploy", command: deployCommand, asking: false, now: now),
                plainSource("pb", "Other region", command: secretCommand, asking: false, now: now),
                plainSource("pc", "Shipping", command: askedCommand, asking: true, now: now),
            ], now: now)
    }

    private static func body(_ data: Data) -> NSDictionary? {
        (try? JSONSerialization.jsonObject(with: data)) as? NSDictionary
    }

    /// A local model saying the commands no rule could read: nothing is sent while it is off or
    /// pointed outside this machine and the person's network; when on, one line per unknown command
    /// comes back marked as written by a model with the raw command still under it, one request at
    /// a time, none for an approval, none twice, none carrying a secret, a reply that reads like a
    /// command is dropped, and a failure is left alone for a minute.
    static func checkPlainWords(_ check: ColosseumCheck) throws {
        let was = (Preferences.plainWords, Preferences.plainWordsAddress, Preferences.plainWordsModel)
        defer {
            Preferences.setPlainWords(was.0)
            Preferences.setPlainWordsAddress(was.1)
            Preferences.setPlainWordsModel(was.2)
        }
        Preferences.setPlainWords(false)
        Preferences.setPlainWordsAddress("")
        Preferences.setPlainWordsModel("")
        check.source.publish(plainBoard(now: Date()))
        defer { check.source.publish(AgentDemo.board(now: Date())) }
        let view = try check.open()
        defer { check.door.closeNow() }
        check.wait(4) { view.feed.news.wall.tiles.contains { $0.rewritable == deployCommand } }
        var deploy: WallTile? { view.feed.news.wall.tiles.first { $0.rewritable == deployCommand } }
        let marker = PlainWordsModel.marker, rules = "Running a command"
        guard let raw = deploy, let asked = view.feed.news.wall.tiles.first(where: { $0.state.isNeedsYou }) else {
            throw SelfTestFailure("plain words: the board lacks its agents: \(view.feed.news.wall.tiles.map { "\($0.title)=\($0.words)|\($0.rewritable ?? "-")" })")
        }
        try check.expect(raw.words == rules && raw.detail == deployCommand, "an unknown command reads as the rules' line over the raw command: \(raw.words) / \(raw.detail)")
        try check.expect(asked.rewritable == nil && asked.detail == askedCommand, "an approval keeps its whole command and is never offered to a model")

        let off = PlainStub(.line("Deploying to the edge servers"))
        view.plainWordsChanged(transport: off)
        check.pump(0.4)
        try check.expect(view.feed.news.says == nil && off.requests == 0 && deploy?.words == rules, "it is off by default: no model, no request, the rules' line")

        Preferences.setPlainWords(true)
        Preferences.setPlainWordsAddress("https://api.openai.com/v1")
        let outside = PlainStub(.line("Deploying to the edge servers"))
        view.plainWordsChanged(transport: outside)
        check.pump(0.4)
        try check.expect(
            view.feed.news.says == nil && outside.requests == 0 && deploy?.words == rules,
            "an address outside this machine and the private ranges is the same as off: no request")
        let stray = PlainWordsModel(endpoint: URL(string: "https://api.openai.com/v1")!, model: "m", transport: outside)
        stray.ask(deployCommand)
        check.pump(0.4)
        try check.expect(outside.requests == 0 && stray.said(for: deployCommand) == nil, "an endpoint is vetted again at request time")

        let trial = LinuxLocalChats.trial
        defer { LinuxLocalChats.trial = trial }
        LinuxLocalChats.trial = .ownFolder(LocalChats(id: plainMachine, path: "/nowhere"))
        Preferences.setPlainWordsAddress("http://10.255.255.254:8080/v1")
        view.plainWordsChanged(transport: outside)
        check.pump(1.2)
        try check.expect(
            view.feed.news.says != nil && outside.requests == 0 && deploy?.words == rules,
            "a model on another machine is never shown a command of a chat this computer only watches")

        Preferences.setPlainWordsAddress("http://127.0.0.1:8080/v1")
        Preferences.setPlainWordsModel("stub-model")
        let stub = PlainStub(.line("Deploying to the edge servers"))
        view.plainWordsChanged(transport: stub)
        let line = "Deploying to the edge servers" + marker
        check.wait(6) { stub.posts.count >= 2 && deploy?.words == line }
        try check.expect(deploy?.words == line && deploy?.detail == deployCommand, "the agent's plate says the model's line, marked, over the raw command: \(deploy?.words ?? "-")")
        check.wait(3) { view.buttons.controls.contains { $0.kind == .agent && $0.value.contains(marker) } }
        try check.expect(
            view.buttons.controls.contains { $0.kind == .agent && ColosseumButtons.spoken($0).contains(Localized.text("written by a model")) },
            "and a screen reader hears that a model wrote it")
        try check.expect(
            stub.posts.count == 2 && stub.widest == 1 && stub.gets.isEmpty
                && stub.urls.allSatisfy { $0.absoluteString == "http://127.0.0.1:8080/v1/chat/completions" },
            "two unknown commands made two requests, one at a time, to the chat route: \(stub.posts.count) \(stub.widest)")
        let wanted = body(PlainModel.request(model: "stub-model", raw: deployCommand))
        try check.expect(stub.posts.contains { body($0) == wanted }, "the body is exactly what PlainModel builds")
        try check.expect(
            stub.posts.contains { body($0) == body(PlainModel.request(model: "stub-model", raw: secretCommand)) }
                && !PlainModel.redact(secretCommand).contains("abc123")
                && stub.posts.allSatisfy { !String(decoding: $0, as: UTF8.self).contains("abc123") },
            "the command that carried a secret was asked about with the secret taken out")
        try check.expect(
            stub.posts.allSatisfy { !String(decoding: $0, as: UTF8.self).contains("ship-it") } && !asked.words.contains(marker),
            "an approval's command is never sent")
        check.pump(1.4)
        try check.expect(stub.posts.count == 2, "a line already written is kept in memory and not asked for twice")

        Preferences.setPlainWords(false)
        view.plainWordsChanged(transport: stub)
        try check.expect(view.feed.news.says == nil && deploy?.words == rules, "turning it off puts the rules' line back at once")
        try check.leave()
        try checkPlainWordsPatience(check)
    }

    /// What the model is asked for again and when, on a clock of its own.
    private static func checkPlainWordsPatience(_ check: ColosseumCheck) throws {
        let clock = PlainBox<Date>(), began = Date(), endpoint = URL(string: "http://127.0.0.1:8080/v1")!
        clock.value = began
        func model(_ stub: PlainStub, named name: String = "stub-model") -> PlainWordsModel {
            PlainWordsModel(endpoint: endpoint, model: name, transport: stub, clock: { clock.value! })
        }
        let command = PlainStub(.line("Running rm -rf /")), refused = model(command)
        refused.ask(deployCommand)
        check.wait(4) { command.posts.count == 1 }
        check.pump(0.3)
        refused.ask(deployCommand)
        check.pump(0.3)
        try check.expect(command.posts.count == 1 && refused.said(for: deployCommand) == nil, "a reply that reads like a command is dropped, and not asked for again at once")
        clock.value = began.addingTimeInterval(PlainWordsModel.retryAfter + 1)
        refused.ask(deployCommand)
        check.wait(4) { command.posts.count == 2 }
        try check.expect(command.posts.count == 2, "but is after a minute")

        clock.value = began
        let broken = PlainStub(.fail), failing = model(broken)
        failing.ask(deployCommand)
        check.wait(4) { broken.posts.count == 1 }
        check.pump(0.3)
        clock.value = began.addingTimeInterval(PlainWordsModel.retryAfter - 1)
        failing.ask(deployCommand)
        check.pump(0.3)
        try check.expect(broken.posts.count == 1, "a failed request is not repeated within sixty seconds")
        clock.value = began.addingTimeInterval(PlainWordsModel.retryAfter + 1)
        failing.ask(deployCommand)
        check.wait(4) { broken.posts.count == 2 }
        try check.expect(broken.posts.count == 2, "and is tried again after them")

        let named = PlainStub(.line("Deploying to the edge servers")), choosing = model(named, named: "")
        choosing.ask(deployCommand)
        check.wait(6) { choosing.said(for: deployCommand) != nil }
        let used = named.posts.compactMap { body($0)?["model"] as? String }
        try check.expect(
            named.gets.first?.absoluteString == "http://127.0.0.1:8080/v1/models" && used == ["stub-model", "stub-model"],
            "with no model named it asks the server what it has, proves the best one with one line and uses it: \(named.gets.count) \(used)")

        let crowd = PlainStub(.line("Deploying to the edge servers"), delay: .milliseconds(40)), queued = model(crowd)
        for index in 0..<10 { queued.ask("./job-\(index) run now") }
        check.wait(6) { crowd.posts.count >= 7 }
        check.pump(0.5)
        try check.expect(crowd.posts.count == 7 && crowd.widest == 1, "one request in flight and six waiting, the oldest dropped: \(crowd.posts.count) \(crowd.widest)")

        let up = agentsBlocking { await PlainWordsModel.check(endpoint: endpoint, transport: PlainStub(.line("x"))) }
        try check.expect(
            (try? up.get()) == ["stub-model", "other"] && SettingsPlainWords.reading(up) == Localized.text("Reachable \u{00B7} %d models", 2),
            "Check lists the server's models: \(up)")
        let down = agentsBlocking { await PlainWordsModel.check(endpoint: endpoint, transport: PlainStub(.fail)) }
        try check.expect(SettingsPlainWords.reading(down) == Localized.text("Could not reach it"), "Check says it could not reach a server that does not answer")
    }
}

/// A result handed from a task to the check that is pumping the main loop.
final class PlainBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var held: Value?

    var value: Value? {
        get { lock.withLock { held } }
        set { lock.withLock { held = newValue } }
    }
}
