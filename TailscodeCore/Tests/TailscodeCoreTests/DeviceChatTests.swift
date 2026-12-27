import CodingAgentKit
import Foundation
import Synchronization
import Testing

@testable import TailscodeCore

/// A model that answers from a script: it says back what it was asked, looks up what it is told to
/// and waits where a check wants to look at an answer half written.
private final class ScriptedModel: DeviceChatModel, @unchecked Sendable {
    private let lock = NSLock()
    private var heard: [DeviceChatAsk] = []
    private var standing = DeviceChatReadiness.ready
    let window: Int
    let seesPictures: Bool
    let reply: @Sendable (DeviceChatAsk, @Sendable (DeviceChatPiece) -> Void) async throws -> Void

    init(
        window: Int = 8_192, seesPictures: Bool = true,
        reply: @escaping @Sendable (DeviceChatAsk, @Sendable (DeviceChatPiece) -> Void) async throws -> Void = { ask, say in
            say(.answer("You"))
            say(.answer("You said: \(ask.turns.last?.text ?? "")"))
            say(.usage(read: 120, written: 9))
        }
    ) {
        self.window = window
        self.seesPictures = seesPictures
        self.reply = reply
    }

    var asks: [DeviceChatAsk] { lock.withLock { heard } }
    var readiness: DeviceChatReadiness { lock.withLock { standing } }
    func stand(_ readiness: DeviceChatReadiness) { lock.withLock { standing = readiness } }

    func weight(of turn: DeviceChatTurn) async -> Int { turn.text.count + turn.pictures.count * 100 }
    func weight(of instructions: String, tools: [DeviceChatTool]) async -> Int { 0 }

    func answer(_ ask: DeviceChatAsk) -> AsyncThrowingStream<DeviceChatPiece, any Error> {
        lock.withLock { heard.append(ask) }
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await self.reply(ask) { continuation.yield($0) }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func title(for words: String) async -> String? { "Named by the model" }
}

private func folder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("device-chat-\(UUID().uuidString)", isDirectory: true)
}

private func desk(_ model: ScriptedModel, at place: URL = folder(), reach: DeviceChatReach = .nothing) -> DeviceChatDesk {
    let desk = DeviceChatDesk(shelf: DeviceChatShelf(folder: place))
    desk.use(model, reach: reach)
    return desk
}

/// Waits until a chat's newest answer is closed and its name has settled.
private func settled(_ desk: DeviceChatDesk, _ id: String) async throws -> [ChatMessage] {
    for _ in 0..<400 {
        let snapshot = try await desk.snapshot(id)
        if snapshot.status == .idle, snapshot.messages.last?.role == .assistant { return snapshot.messages }
        try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("the answer never settled")
    return []
}

private func entry(
    _ title: String, folder: String, at time: TimeInterval, last: String? = nil, works: Bool = false, asks: String? = nil
) -> SessionEntry {
    SessionEntry(
        profileID: "desk", profileName: "arch", host: "arch", backendType: .claudeCode,
        session: AgentSession(
            id: title, agentType: .claudeCode, title: title, directory: "/home/person/\(folder)",
            createdAt: Date(timeIntervalSince1970: time), updatedAt: Date(timeIntervalSince1970: time), isActive: works,
            lastWords: last, asks: asks.map { AskedQuestion(id: "q", text: $0) }))
}

@Suite struct DeviceChatTests {
    @Test func aChatIsAnsweredNamedAndStillThereAfterALaunch() async throws {
        let place = folder()
        let model = ScriptedModel()
        let first = desk(model, at: place)
        let session = await first.create(title: nil)
        try await first.send(SendPrompt(text: "What is an actor?\nIn Swift."), to: session.id)
        let messages = try await settled(first, session.id)
        #expect(messages.map(\.role) == [.user, .assistant])
        #expect(messages[1].text == "You said: What is an actor?\nIn Swift.")
        #expect(messages[1].usage?.read == 120)
        #expect(messages[1].context?.read == messages[0].text.count)
        #expect(messages[1].context?.output == messages[1].text.count)
        #expect(messages[1].completedAt != nil)
        for _ in 0..<200 {
            if await first.sessions().first?.title == "Named by the model" { break }
            try await Task.sleep(for: .milliseconds(5))
        }

        let next = desk(model, at: place)
        #expect(next.isOffered)
        let listed = await next.sessions()
        #expect(listed.map(\.title) == ["Named by the model"])
        #expect(listed.first?.agentID == DeviceChat.agentID)
        #expect(listed.first?.lastWords == "In Swift.")
        #expect(try await next.snapshot(session.id).messages.map(\.text) == messages.map(\.text))
    }

    @Test func aNameThePersonGaveIsNeverReplaced() async throws {
        let desk = desk(ScriptedModel())
        let session = await desk.create(title: nil)
        try await desk.rename(session.id, to: "Mine")
        try await desk.send(SendPrompt(text: "Hello"), to: session.id)
        _ = try await settled(desk, session.id)
        try await Task.sleep(for: .milliseconds(40))
        #expect(await desk.sessions().first?.title == "Mine")
    }

    @Test func aConversationOpenOnItHearsTheWordsAndTheEnd() async throws {
        let desk = desk(ScriptedModel())
        let backend = DeviceChatBackend(desk: desk)
        let session = try await backend.createSession(title: nil, directory: nil)
        let conversation = AgentConversation(backend: backend, sessionID: session.id)
        let states = await conversation.states()
        try await conversation.send("Hello there")
        var heard: ConversationState?
        for await state in states {
            heard = state
            if state.messages.last?.role == .assistant, state.messages.last?.isStreaming == false { break }
        }
        #expect(heard?.messages.last?.text == "You said: Hello there")
        #expect(heard?.messages.filter { $0.role == .user }.count == 1)
    }

    @Test func aLongChatIsReadFromItsEndAndSaysWhere() async throws {
        let model = ScriptedModel(window: 1_000)
        let desk = desk(model)
        let session = await desk.create(title: "Long")
        for turn in 0..<6 {
            try await desk.send(SendPrompt(text: "\(turn)" + String(repeating: "a", count: 99)), to: session.id)
            _ = try await settled(desk, session.id)
        }
        let messages = try await desk.snapshot(session.id).messages
        let seams = messages.indices.filter { messages[$0].id == DeviceChat.seamID }
        #expect(seams.count == 1)
        let last = try #require(model.asks.last)
        #expect(last.turns.first?.speaker == .person)
        #expect(last.turns.map(\.text.count).reduce(0, +) <= 750)
        let seam = try #require(seams.first)
        #expect(messages[seam + 1].text == last.turns.first?.text)
        #expect(messages.filter { $0.role == .user }.count == 6)
    }

    @Test func aMessageTheModelCannotHoldIsRefusedBeforeItIsWrittenDown() async throws {
        let desk = desk(ScriptedModel(window: 1_000))
        let session = await desk.create(title: nil)
        await #expect(throws: AgentError.server(DeviceChatWords.tooLong(takes: 900, most: 750))) {
            try await desk.send(SendPrompt(text: String(repeating: "b", count: 900)), to: session.id)
        }
        #expect(try await desk.snapshot(session.id).messages.isEmpty)
        try await desk.send(SendPrompt(text: "short"), to: session.id)
        #expect(try await settled(desk, session.id).count == 2)
    }

    @Test func stoppingKeepsWhatWasSaidAndFreesTheChat() async throws {
        let desk = desk(
            ScriptedModel { _, say in
                say(.answer("Half an"))
                try await Task.sleep(for: .seconds(30))
            })
        let session = await desk.create(title: nil)
        try await desk.send(SendPrompt(text: "Go"), to: session.id)
        for _ in 0..<200 where try await desk.snapshot(session.id).messages.last?.text != "Half an" {
            try await Task.sleep(for: .milliseconds(5))
        }
        await #expect(throws: AgentError.server(DeviceChatWords.busy)) {
            try await desk.send(SendPrompt(text: "And?"), to: session.id)
        }
        await desk.abort(session.id)
        let messages = try await settled(desk, session.id)
        #expect(messages.last?.text == "Half an")
        #expect(messages.last?.isHaltedByHand == true)
        #expect(messages.last?.error == nil)
    }

    @Test func aFailureIsSaidInTheAnswer() async throws {
        let desk = desk(ScriptedModel { _, _ in throw DeviceChatFailure.refused })
        let session = await desk.create(title: nil)
        try await desk.send(SendPrompt(text: "Hm"), to: session.id)
        let messages = try await settled(desk, session.id)
        #expect(messages.last?.error == DeviceChatWords.said(of: DeviceChatFailure.refused))
    }

    @Test func aModelThatCannotAnswerSaysWhyAndIsNotOfferedWithoutChats() async throws {
        let model = ScriptedModel()
        model.stand(.off)
        let desk = desk(model)
        #expect(!desk.isOffered)
        let session = await desk.create(title: nil)
        #expect(desk.isOffered)
        await #expect(throws: AgentError.server(DeviceChatWords.said(of: DeviceChatReadiness.off))) {
            try await desk.send(SendPrompt(text: "Hello"), to: session.id)
        }
    }

    @Test func aPictureIsKeptBesideTheChatAndGoesWithIt() async throws {
        let place = folder()
        let model = ScriptedModel()
        let desk = desk(model, at: place)
        let backend = DeviceChatBackend(desk: desk)
        let session = await desk.create(title: nil)
        let bytes = Data([1, 2, 3])
        try await desk.send(
            SendPrompt(text: "What is this?", attachments: [PromptAttachment(mime: "image/png", data: bytes)]),
            to: session.id)
        let messages = try await settled(desk, session.id)
        guard case .file(let file) = messages[0].parts.last?.kind else {
            Issue.record("no picture on the message")
            return
        }
        #expect(try await backend.attachmentData(file) == bytes)
        #expect(model.asks[0].turns.last?.pictures.count == 1)
        let copy = try await desk.fork(session.id)
        await desk.delete(session.id)
        await #expect(throws: (any Error).self) { try await backend.attachmentData(file) }
        guard case .file(let copied) = try await desk.snapshot(copy.id).messages[0].parts.last?.kind else {
            Issue.record("no picture on the copy")
            return
        }
        #expect(try await backend.attachmentData(copied) == bytes)
        await #expect(throws: (any Error).self) {
            try await backend.attachmentData(FileReference(url: "on-device://\(copy.id)/../../secrets.png"))
        }
    }

    @Test func aFileTheModelCannotReadIsRefusedInWords() async throws {
        let pictures = desk(ScriptedModel())
        let words = desk(ScriptedModel(seesPictures: false))
        let pdf = PromptAttachment(mime: "application/pdf", data: Data([1]))
        let one = await pictures.create(title: nil)
        let two = await words.create(title: nil)
        await #expect(throws: AgentError.server(DeviceChatWords.onlyPictures)) {
            try await pictures.send(SendPrompt(text: "Read", attachments: [pdf]), to: one.id)
        }
        await #expect(throws: AgentError.server(DeviceChatWords.noPictures)) {
            try await words.send(SendPrompt(text: "Read", attachments: [pdf]), to: two.id)
        }
    }

    @Test func theModelIsToldOfTheChatsAndReadsOneWhenItAsks() async throws {
        let chats = [entry("Fix the login", folder: "flaccy", at: 200, last: "All green"), entry("Old one", folder: "app", at: 100)]
        let reach = DeviceChatReach(
            chats: { _ in DeviceChatListing(chats) },
            messages: { _ in
                [
                    ChatMessage(id: "u", role: .user, agentType: .claudeCode, parts: [MessagePart(id: "t", kind: .text("The login test fails"))], createdAt: .now),
                    ChatMessage(id: "a", role: .assistant, agentType: .claudeCode, parts: [MessagePart(id: "t", kind: .text("The clock was mocked wrongly"))], createdAt: .now, completedAt: .now),
                ]
            })
        let model = ScriptedModel { ask, say in
            let listed = await ask.tools[0].run("login")
            #expect(listed.contains("- \"Fix the login\" in flaccy on arch: finished") && listed.contains("All green"))
            say(.toolStarted(id: "1", seeks: ask.tools[1].seeks("the login fix")))
            let read = await ask.tools[1].run("the login fix")
            say(.toolEnded(id: "1", output: read))
            say(.answer(read.contains("mocked wrongly") ? "Read it" : "Did not"))
        }
        let desk = desk(model, reach: reach)
        let session = await desk.create(title: nil)
        try await desk.send(SendPrompt(text: "What happened with the login?"), to: session.id)
        let messages = try await settled(desk, session.id)
        #expect(messages.last?.text == "Read it")
        #expect(messages.last?.parts.count == 2)
        guard case .tool(let call)? = messages.last?.parts.first?.kind else { return #expect(Bool(false), "no lookup") }
        #expect(call.summaryKind == .fileSearch)
        #expect(call.summary.title == "Fix the login")
        let told = try #require(model.asks.first?.instructions)
        #expect(told.contains("list_chats") && !told.contains("Fix the login") && !told.contains("All green"))
        #expect(messages.last?.context?.total == messages[0].text.count + "Read it".count)
    }

    @Test func whoWaitsAndWhoWorksIsNamedBeforeWhatIsDone() {
        let waits = entry("Waits", folder: "app", at: 1, asks: "Seven days or thirty?")
        let works = entry("Works", folder: "app", at: 2, works: true)
        let done = (0..<12).map { entry("Done \($0)", folder: "app", at: 100 + TimeInterval($0)) }
        let overview = DeviceChatOverview(
            DeviceChatListing(done + [works, waits]), now: Date(timeIntervalSince1970: 200))
        let lines = overview.list.split(separator: "\n").map(String.init)
        #expect(lines[0] == "Waiting for the person (1), newest first:")
        #expect(lines[1] == "- \"Waits\" in app on arch: waiting for the person to answer: Seven days or thirty?")
        #expect(lines[2] == "Working now (1), newest first:")
        #expect(lines[3] == "- \"Works\" in app on arch: working now")
        #expect(lines[4] == "Finished (12, the newest 8), newest first:")
        #expect(lines.last == "4 older ones are not in this list.")
        #expect(overview.list(seeking: "running") == overview.list)
        #expect(overview.list(seeking: "Done 0").hasSuffix("Older ones about Done 0:\n" + overview.line(done[0])))
        let quiet = DeviceChatOverview(DeviceChatListing([done[0]]))
        #expect(quiet.list.hasPrefix("Waiting for the person: none\nWorking now: none\nFinished (1), newest first:"))
    }

    /// The list a launch reads from disk never says who is working, and the model said nobody was.
    @Test func aListFromTheLastLaunchNeverSaysWhoIsWorking() {
        let works = entry("Works", folder: "app", at: 100, last: "Half way", works: true)
        let overview = DeviceChatOverview(
            DeviceChatListing([works], isLive: false), now: Date(timeIntervalSince1970: 200))
        #expect(overview.list.hasPrefix("Nobody knows yet which of these are running or waiting"))
        #expect(overview.list.hasSuffix("- \"Works\" in app on arch: last seen 1 minutes ago, last said: Half way"))
        #expect(!overview.list.contains("none") && !overview.list.contains("Finished"))

        var heard = HeardChats()
        heard.hear([works], listed: false)
        #expect(heard.entries == nil)
        heard.hear([], listed: true)
        heard.hear([works], listed: false)
        #expect(heard.entries == [works])
    }

    /// Told of a tool it does not have, the model writes the call into its answer.
    @Test func theAnswerWrittenWithoutToolsIsToldOfNone() {
        let whole = DeviceChatBrief.instructions(device: "this iPad", looksUp: true)
        let closing = DeviceChatBrief.instructions(device: "this iPad", looksUp: false)
        #expect(whole.contains("list_chats"))
        #expect(!closing.contains("list_chats") && !closing.contains("read_chat") && !closing.contains("agents"))
        #expect(whole.hasPrefix(closing))
    }

    /// With its chats in what it is told, it said of a cake that it cannot help with baking.
    @Test func aQuestionIsAskedWithoutTheChatsAndWithoutWaitingForThem() async throws {
        let waited = Mutex<[Duration]>([])
        let chats = [entry("Fix the login", folder: "flaccy", at: 200)]
        let model = ScriptedModel()
        let desk = desk(
            model,
            reach: DeviceChatReach(
                chats: { patience in
                    waited.withLock { $0.append(patience) }
                    return DeviceChatListing(chats)
                }, messages: { _ in [] }))
        let session = await desk.create(title: nil)
        try await desk.send(SendPrompt(text: "How long does rice take?"), to: session.id)
        _ = try await settled(desk, session.id)
        #expect(waited.withLock { $0 } == [.zero])
        let ask = try #require(model.asks.first)
        #expect(ask.tools.map(\.name) == ["list_chats", "read_chat"])
        _ = await ask.tools[0].run("all")
        #expect(waited.withLock { $0 } == [.zero, DeviceChatOverview.patience])
    }

    /// The example of a question in the reply style came back as a question to the person.
    @Test func theReplyStyleReachesItWithoutTheWayToAsk() throws {
        for level in [CleanLevel.briefing, .telegram, .grunt] {
            let style = try #require(CleanBrief.text(for: level, recipe: .standard))
            let told = DeviceChatBrief.instructions(device: "this iPad", style: style, looksUp: false)
            #expect(style.contains("Cap at 12") && !told.contains("Cap at 12"))
            #expect(told.contains("Never end with a question."))
        }
    }

    @Test func aMarkTheModelLeavesAmongItsWordsIsNeverShown() {
        #expect(DeviceChatMarks.plain("The newest is <ctrl46>Login<ctrl46>.<ctrl7>") == "The newest is \"Login\".")
        #expect(DeviceChatMarks.plain("The newest is <ctrl4", isWhole: false) == "The newest is ")
        #expect(DeviceChatMarks.plain("The newest is <", isWhole: false) == "The newest is ")
        #expect(DeviceChatMarks.plain("a <b> and a < b", isWhole: false) == "a <b> and a < b")
        #expect(DeviceChatMarks.plain("if a <") == "if a <")
    }

    @Test func whatIsLookedUpNeverRunsPastTheWindow() async throws {
        let model = ScriptedModel()
        let room = DeviceChatRoom(10, model: model)
        let tool = room.holding(
            DeviceChatTool(name: "t", purpose: "", argument: "a", argumentPurpose: "", seeks: { $0 }, run: { $0 }))
        #expect(await tool.run("eight ch") == "eight ch")
        #expect(await tool.run("eight ch").hasPrefix("There is no room"))
        #expect(await tool.run("ok") == "ok")
        let closing = await room.closing(DeviceChatTurn(.person, "Which?"))
        #expect(closing.text.hasPrefix("Which?\n") && closing.text.hasSuffix("eight ch\n\nok"))
    }

    /// A small model asks for one chat after another, several at a time and the same one again.
    @Test func aFewLookupsAreGrantedNoneOfThemTwiceAndThenTheAnswerIsWritten() async throws {
        let room = DeviceChatRoom(1_000, model: ScriptedModel())
        let gate = AsyncStream<Void>.makeStream()
        let tool = room.holding(
            DeviceChatTool(
                name: "t", purpose: "", argument: "a", argumentPurpose: "", seeks: { $0 },
                run: { words in
                    for await _ in gate.stream { break }
                    return "found \(words)"
                }))
        #expect(await tool.leave("one") == .granted)
        guard case .held = await tool.leave("one") else { return #expect(Bool(false), "the same chat was read twice") }
        #expect(await tool.leave("two") == .granted)
        let spent = Task { await tool.leave("three") }
        let first = Task { await tool.run("one") }
        gate.continuation.yield()
        #expect(await first.value == "found one")
        let second = Task { await tool.run("two") }
        gate.continuation.yield()
        #expect(await second.value == "found two")
        #expect(await spent.value == .spent)
        let said = await room.closing(DeviceChatTurn(.person, "Which?")).text
        #expect(said.contains("found one") && said.contains("found two"))
        #expect(await DeviceChatRoom(10, model: ScriptedModel()).closing(DeviceChatTurn(.person, "Which?")).text == "Which?")
    }

    @Test func theWindowIsReadFromTheEndAndOpensWithThePerson() {
        #expect(DeviceChatWindow.fit(weights: [10, 10, 10], opens: [true, false, true], window: 100, fixed: 0) == .from(0))
        #expect(DeviceChatWindow.fit(weights: [50, 20, 20], opens: [true, false, true], window: 100, fixed: 0) == .from(2))
        #expect(DeviceChatWindow.fit(weights: [80], opens: [true], window: 100, fixed: 0) == .tooLong(takes: 80, most: 75))
        #expect(DeviceChatWindow.words(tokens: 8_192) == 6_000)
        #expect(DeviceChatWindow.words(tokens: 4_096) == 3_000)
    }

    @Test func itIsAMachineButNoServer() {
        #expect(DeviceChat.profile.isDeviceChat)
        #expect(!DeviceChat.profile.isServer)
        #expect(!DeviceChat.profile.isLocalChats)
        #expect(DeviceChat.staysHere(profileID: DeviceChat.profile.id))
    }

    @Test func theChooserHasNoServerDefaultForItAndHandsOverToAServer() throws {
        let own = ModelSource(
            profileID: DeviceChat.profileID, name: DeviceChat.agentName, backend: .claudeCode,
            models: [ModelInfo(id: DeviceChat.modelID, name: DeviceChatWords.model, providerID: DeviceChat.agentID)],
            isCurrent: true, allowsServerDefault: false, acceptsAnyModelID: false)
        func server(_ id: String, reachable: Bool?) -> ModelSource {
            ModelSource(
                profileID: id, name: id, backend: .claudeCode,
                models: [ModelInfo(id: "opus", name: "Opus", providerID: "anthropic")],
                isCurrent: false, allowsServerDefault: true, acceptsAnyModelID: true, isReachable: reachable)
        }
        var chooser = ModelChooser(
            sources: [server("asleep", reachable: false), own, server("awake", reachable: true)], selected: nil,
            recents: [], favorites: [])
        #expect(chooser.machine == DeviceChat.profileID)
        #expect(chooser.selected == DeviceChat.selection)
        #expect(Set(chooser.rows.filter(\.isSelected).map(\.title)) == [DeviceChatWords.model])
        #expect(!chooser.rows.contains { if case .auto = $0.kind { true } else { false } })
        let moved = chooser.showAgents()
        #expect(moved)
        #expect(chooser.machine == "awake")

        var alone = ModelChooser(sources: [own], selected: nil, recents: [], favorites: [])
        let left = alone.showAgents()
        #expect(!left)
        #expect(alone.machine == DeviceChat.profileID)

        let dial = ModelDialState(
            sources: [own], selected: nil, effort: nil, options: [], modelWord: "", recents: [], presets: [])
        #expect(!dial.rows.contains { $0.kind == .serverDefault })
        let now = PartyReading.now(sources: [own], model: nil, effort: nil, agentOptions: [])
        #expect(now?.title == DeviceChatWords.model)
    }

    @Test func aChatIsFoundByItsWords() async throws {
        let desk = desk(ScriptedModel())
        let session = await desk.create(title: "Actors")
        try await desk.send(SendPrompt(text: "Tell me of Réentrancy"), to: session.id)
        _ = try await settled(desk, session.id)
        let found = await desk.search("reentrancy", limit: 5)
        #expect(found.hits.map(\.sessionID) == [session.id])
        #expect(found.hits.first?.total == 2)
        #expect(await desk.search("nothing like it", limit: 5).hits.isEmpty)
    }
}
