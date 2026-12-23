#if os(macOS) || os(Linux)
    import AgentTestSupport
    import CodingAgentKit
    import CodingAgentKitApple
    import Foundation
    import Testing

    @testable import TailscodeCore

    private func folder(_ name: String = UUID().uuidString) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(
            "local-chats-\(name)", isDirectory: true)
    }

    /// A turn that stopped on a question with two answers, as Claude Code writes one down now.
    private func ask(_ question: String, in id: String, of projects: URL, project: String = "-home-person-app") throws {
        let stamp = ISO8601DateFormatter()
        stamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let line =
            #"{"type":"assistant","uuid":"\#(UUID().uuidString)","sessionId":"\#(id)","cwd":"/home/person/app","#
            + #""timestamp":"\#(stamp.string(from: Date()))","message":{"id":"m1","role":"assistant","#
            + #""model":"claude-opus-5-6","stop_reason":"tool_use","content":[{"type":"tool_use","id":"ask1","#
            + #""name":"AskUserQuestion","input":{"questions":[{"question":"\#(question)","header":"Name","#
            + #""options":[{"label":"Yes"},{"label":"No"}]}]}}]}}"# + "\n"
        let file = projects.appendingPathComponent(project).appendingPathComponent("\(id).jsonl")
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line.utf8))
    }

    @discardableResult
    private func chat(in projects: URL, project: String = "-home-person-app") throws -> String {
        let id = UUID().uuidString.lowercased()
        let home = projects.appendingPathComponent(project, isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let line =
            #"{"parentUuid":null,"type":"user","uuid":"\#(UUID().uuidString)","sessionId":"\#(id)","#
            + #""cwd":"/home/person/app","timestamp":"2026-12-23T04:00:00.000Z","#
            + #""message":{"role":"user","content":"Why does the build fail?"}}"# + "\n"
        try Data(line.utf8).write(to: home.appendingPathComponent("\(id).jsonl"))
        return id
    }

    @Suite("The folder Claude Code keeps its chats in")
    struct LocalChatsFolderTests {
        @Test("The folder itself, .claude and the home folder all lead to the same place")
        func everyStepLeadsThere() throws {
            let home = folder()
            defer { try? FileManager.default.removeItem(at: home) }
            let projects = home.appendingPathComponent(".claude/projects", isDirectory: true)
            try chat(in: projects)
            try chat(in: projects, project: "-home-person-site")
            for picked in [projects, home.appendingPathComponent(".claude"), home] {
                guard case .chats(let found, let count) = LocalChatsFolder.read(picked) else {
                    Issue.record("\(picked.lastPathComponent) was not read as the chats")
                    continue
                }
                #expect(found.standardizedFileURL.path == projects.standardizedFileURL.path)
                #expect(count == 2)
            }
        }

        @Test("One project's folder, somebody else's folder and one that is not there are told apart")
        func wrongFoldersSayWhichWrong() throws {
            let home = folder()
            defer { try? FileManager.default.removeItem(at: home) }
            let projects = home.appendingPathComponent(".claude/projects", isDirectory: true)
            try chat(in: projects)
            #expect(LocalChatsFolder.read(projects.appendingPathComponent("-home-person-app")) == .project)
            let other = home.appendingPathComponent("Pictures", isDirectory: true)
            try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
            #expect(LocalChatsFolder.read(other) == .elsewhere)
            #expect(LocalChatsFolder.read(home.appendingPathComponent("gone")) == .unreadable)
        }

        @Test("Claude Code's folder with nothing in it yet is still its folder")
        func emptyIsNotWrong() throws {
            let home = folder()
            defer { try? FileManager.default.removeItem(at: home) }
            let projects = home.appendingPathComponent(".claude/projects", isDirectory: true)
            try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
            guard case .none(let found) = LocalChatsFolder.read(home) else {
                Issue.record("an empty folder was not recognised")
                return
            }
            #expect(found.standardizedFileURL.path == projects.standardizedFileURL.path)
        }

        @Test("Only the folders of projects are looked into, and only chats are counted")
        func countsChatsAlone() throws {
            let projects = folder()
            defer { try? FileManager.default.removeItem(at: projects) }
            let id = try chat(in: projects)
            let project = projects.appendingPathComponent("-home-person-app")
            for name in ["notes.jsonl", "agent-a1b2.jsonl", "\(id).jsonl.bak"] {
                try Data().write(to: project.appendingPathComponent(name))
            }
            try chat(in: projects, project: "Documents")
            #expect(LocalChatsFolder.count(in: projects) == 1)
        }

        @Test("A moved configuration folder is where the chats are")
        func movedConfiguration() {
            let home = URL(fileURLWithPath: "/home/person", isDirectory: true)
            #expect(LocalChatsFolder.usual(home: home, environment: [:]).path == "/home/person/.claude/projects")
            #expect(
                LocalChatsFolder.usual(home: home, environment: ["CLAUDE_CONFIG_DIR": "/srv/claude"]).path
                    == "/srv/claude/projects")
            #expect(
                LocalChatsFolder.usual(home: home, environment: ["CLAUDE_CONFIG_DIR": ""]).path
                    == "/home/person/.claude/projects")
        }

        @Test("A server is told of a folder Claude Code was moved to, and of no other")
        func movedIsNamed() throws {
            let home = folder()
            defer { try? FileManager.default.removeItem(at: home) }
            for name in [".claude", "config/claude", "copy", "."] {
                try chat(in: home.appendingPathComponent(name).appendingPathComponent("projects", isDirectory: true))
            }
            for used in [".claude.json", "config/claude/.claude.json", ".claude/.claude.json"] {
                try Data("{}".utf8).write(to: home.appendingPathComponent(used))
            }
            func moved(_ name: String) -> String? { LocalChatsFolder.moved(home.appendingPathComponent(name), home: home) }
            #expect(moved("config/claude/projects") == home.appendingPathComponent("config/claude").standardizedFileURL.path)
            #expect(moved("config/claude/projects/") == moved("config/claude/projects"))
            #expect(moved(".claude/projects") == nil)
            #expect(moved("copy/projects") == nil)
            #expect(moved("projects") == nil)
            #expect(moved("config/claude") == nil)
        }
    }

    @Suite("This computer as a machine in the lists")
    struct LocalChatsMachineTests {
        private let chats = LocalChats(id: "watch", path: "/home/person/.claude/projects")

        @Test("It is told from a server by its profile alone, and is no server of anybody's")
        func isNoServer() {
            let machine = chats.profile(on: .mac)
            #expect(machine.id == "watch" && machine.name == "This Mac")
            #expect(machine.isLocalChats && !machine.isOwnServer && !machine.isFormer)
            #expect(chats.profile(on: .linux).name == "This computer")
            let server = ConnectionProfile(
                id: "watch", name: "This Mac", backend: .claudeCode, baseURL: LocalAnswer.loopback)
            #expect(!server.isLocalChats && server.isOwnServer)
            #expect(DemoWorld.profiles.allSatisfy { !$0.isOwnServer })
            #expect(EmptyWelcome.holdsNoRealServer([machine]))
            #expect(!EmptyWelcome.holdsNoRealServer([machine, server]))
            #expect(ServerLabel.address(machine) == "Read only")
        }

        @Test("Its chats are listed and read, and nothing can be sent to them")
        func watchesOnly() async throws {
            let projects = folder()
            defer { try? FileManager.default.removeItem(at: projects) }
            let id = try chat(in: projects)
            let backend = LocalChats.makeBackend(reading: projects, readsNamedFiles: false)
            #expect(backend.capabilities.watchesOnly)
            let listed = try await backend.listSessions()
            #expect(listed.map(\.id) == [id])
            #expect(listed.first?.title == "Why does the build fail?")
            await #expect(throws: AgentError.self) {
                try await backend.send(SendPrompt(text: "Hello"), to: id)
            }
        }

        @Test("A shell beside a chat that is only read says what it takes, and nothing of an old server")
        func terminal() async {
            let projects = folder()
            defer { try? FileManager.default.removeItem(at: projects) }
            let session = TerminalSession(
                backend: LocalChats.makeBackend(reading: projects, readsNamedFiles: false),
                target: .init(server: "This Mac", directory: nil, sessionID: nil), desk: "desk",
                colors: TerminalColors(
                    foreground: 0xffffff, background: 0, cursor: 0xffffff, ansi: Array(repeating: 0x808080, count: 16),
                    selectionForeground: 0, selectionBackground: 0xffffff, isDark: true),
                cols: 60, rows: 8)
            session.start()
            var patience = Patience(seconds: 5, rest: .milliseconds(10))
            repeat {
                if case .unavailable = session.reading.phase { break }
            } while await patience.wait()
            #expect(session.reading.phase == .unavailable(.noServerYet))
            #expect(session.reading.caption.contains("Set this computer up") && !session.reading.caption.contains("Update"))
            #expect(!session.reading.acceptsInput)
        }

        @Test("A server on this computer takes the folder's id, whichever way it was added")
        func adoptsItsOwnServer() async {
            for host in ["127.0.0.1", "localhost"] {
                let server = ConnectionProfile(
                    id: "typed", name: "macbook", backend: .claudeCode,
                    baseURL: URL(string: "http://\(host):4098")!)
                let adopted = await LocalChats.adopting(server, watched: chats)
                #expect(adopted.id == "watch" && adopted.name == "macbook")
                #expect(adopted.baseURL == server.baseURL)
                #expect(await LocalChats.adopting(server, watched: nil) == server)
                #expect(await LocalChats.isServed(by: [server]))
            }
            let elsewhere = ConnectionProfile(
                id: "typed", name: "studio", backend: .claudeCode,
                baseURL: URL(string: "http://203.0.113.7:4098")!)
            #expect(await LocalChats.adopting(elsewhere, watched: chats) == elsewhere)
            #expect(await !LocalChats.isServed(by: [elsewhere, chats.profile(on: .mac)]))
        }

        @Test("A link to this computer is the server it was saved as the first day, on its port alone")
        func adoptsTheServerSavedAsLoopback() async {
            func server(_ id: String, _ address: String) -> ConnectionProfile {
                ConnectionProfile(
                    id: id, name: "macbook", backend: .claudeCode, baseURL: URL(string: address)!)
            }
            let first = server("first", "http://127.0.0.1:4098")
            let link = server("link", "http://localhost:4098")
            #expect(await LocalChats.adopting(link, watched: nil, saved: [first]).id == "first")
            #expect(await LocalChats.adopting(link, watched: chats, saved: [first]).id == "watch")
            #expect(await LocalChats.adopting(server("omp", "http://localhost:4099"), watched: nil, saved: [first]).id == "omp")
            let studio = server("studio", "http://203.0.113.7:4098")
            #expect(await LocalChats.adopting(studio, watched: nil, saved: [first]).id == "studio")
            #expect(await LocalChats.adopting(link, watched: nil, saved: [studio]).id == "link")
        }

        @Test("Another agent's server on this computer is no server of these chats, and takes nobody's place")
        func anotherAgentsServer() async {
            for (backend, port) in [(AgentType.openCode, 4096), (.omp, 4099), (.openCode, 4098)] {
                let server = ConnectionProfile(
                    id: "typed", name: "macbook", backend: backend, baseURL: URL(string: "http://127.0.0.1:\(port)")!)
                #expect(await LocalChats.adopting(server, watched: chats).id == "typed")
                #expect(await !LocalChats.isServed(by: [server]))
                let kept = ConnectionProfile(
                    id: "first", name: "macbook", backend: .claudeCode, baseURL: URL(string: "http://127.0.0.1:\(port)")!)
                #expect(await LocalChats.adopting(server, watched: nil, saved: [kept]).id == "typed")
                #expect(await LocalChats.isServed(by: [server, kept]))
            }
        }

        @Test("This computer is one server under all of its names, and its folder is none")
        func oneServerUnderEveryName() {
            let saved = ConnectionProfile(
                id: "first", name: "This Mac", backend: .claudeCode, baseURL: LocalAnswer.loopback)
            let own: Set = ["127.0.0.1", "::1", "100.64.0.9"]
            func isConfigured(_ address: String, _ profiles: [ConnectionProfile]) -> Bool {
                ConfiguredServers.isConfigured(
                    URL(string: address)!, profiles: profiles, devices: [], own: own)
            }
            #expect(isConfigured("http://100.64.0.9:4098", [saved]))
            #expect(isConfigured("http://localhost:4098", [saved]))
            #expect(!isConfigured("http://100.64.0.9:4099", [saved]))
            #expect(!isConfigured("http://100.64.0.10:4098", [saved]))
            #expect(!isConfigured("http://localhost:4098", [chats.profile(on: .mac)]))
            for host in ["127.0.0.1", "127.0.1.1", "127.1", "localhost", "LOCALHOST", "::1"] {
                #expect(MachineAddresses.isLoopback(host), "\(host)")
            }
            for host in [nil, "", "100.64.0.9", "studio", "localhost.example.com", "127.studio.ts.net"] as [String?] {
                #expect(!MachineAddresses.isLoopback(host), "\(host ?? "nil")")
            }
        }

        @Test("A scan reads this computer's interfaces only where no name settles it")
        func interfacesComeLast() {
            var reads = 0
            func own() -> Set<String> {
                reads += 1
                return ["127.0.0.1", "100.64.0.9"]
            }
            func isConfigured(_ address: String, saved: String = "http://arch:4098") -> Bool {
                ConfiguredServers.isConfigured(
                    URL(string: address)!,
                    profiles: [
                        ConnectionProfile(id: "first", name: "arch", backend: .claudeCode, baseURL: URL(string: saved)!)
                    ], devices: [], own: own())
            }
            #expect(isConfigured("http://arch:4098") && !isConfigured("http://arch:4096") && reads == 0)
            #expect(!isConfigured("http://studio:4098") && reads == 1)
            #expect(isConfigured("http://100.64.0.9:4098", saved: "http://localhost:4098") && reads == 2)
        }

        @Test("This computer's own tailnet address is one an interface of its holds")
        func tailnetAddress() {
            #expect(MachineAddresses.onTailnet(among: ["127.0.0.1", "192.168.1.20", "100.90.1.2", "fe80::1"]) == "100.90.1.2")
            #expect(MachineAddresses.onTailnet(among: ["127.0.0.1", "100.63.0.1", "100.128.0.1", "10.0.0.4"]) == nil)
            #expect(MachineAddresses.onTailnet(among: []) == nil)
        }

        @Test("What asks a server for something leaves this computer's folder out")
        func servesNothing() {
            let machine = chats.profile(on: .linux)
            #expect(MediaEndpointPlan.choose(profiles: [machine], filed: { _ in nil }) == nil)
            #expect(YourModelSurvey.places(profiles: [machine], painting: nil, thisDevice: false).isEmpty)
            #expect(
                YourModelSurvey.places(profiles: [machine], painting: nil, thisDevice: true).map(\.host)
                    == ["127.0.0.1"])
        }

        @Test("In an empty pane its chats come first, and a new one says what it takes")
        func chooserLeadsWithTheChats() throws {
            func server(watchesOnly: Bool) -> PaneChooserServer {
                PaneChooserServer(
                    profileID: "watch", name: "This Mac", backend: .claudeCode, address: "Read only",
                    isLocal: true, watchesOnly: watchesOnly)
            }
            let entry = SessionEntry(
                profileID: "watch", profileName: "This Mac", host: "localhost", backendType: .claudeCode,
                session: AgentSession(
                    id: "s1", agentType: .claudeCode, title: "A chat", createdAt: .distantPast,
                    updatedAt: Date()))
            var watched = PaneChooser(servers: [server(watchesOnly: true)], entries: [entry])
            #expect(watched.rows.first?.action == .openChat(profileID: "watch", sessionID: "s1"))
            #expect(watched.handle(.activate).action == .openChat(profileID: "watch", sessionID: "s1"))
            let newChat = try #require(watched.rows.dropFirst().first)
            #expect(newChat.action == .newChat(profileID: "watch") && !newChat.isPrimary)
            #expect(newChat.note?.isEmpty == false)
            let served = PaneChooser(servers: [server(watchesOnly: false)], entries: [entry])
            let first = try #require(served.rows.first)
            #expect(first.action == .newChat(profileID: "watch") && first.isPrimary && first.note == nil)
        }
    }

    @Suite("This computer's chats on the agents board")
    struct LocalChatsOnTheBoardTests {
        @Test("An agent that asks is shown asking, and everything pressed on it opens its chat", .timeLimit(.minutes(1)))
        func opensTheChat() async throws {
            let projects = folder()
            defer { try? FileManager.default.removeItem(at: projects) }
            let id = try chat(in: projects)
            try ask("Keep the old name?", in: id, of: projects)
            let backend = LocalChats.makeBackend(reading: projects, readsNamedFiles: false)
            let session = try #require(try await backend.listSessions().first)
            let tower = AgentTower(setup: AgentTowerSetup(backend: { _ in backend }, catalog: { _ in [] }))
            await tower.update(
                entries: [
                    SessionEntry(
                        profileID: "watch", profileName: "This Mac", host: "", backendType: .claudeCode, session: session)
                ], reachability: ["watch": true], unread: [])
            await tower.open()
            var asked: AgentAsk?
            while asked == nil {
                try await Task.sleep(for: .milliseconds(100))
                asked = await tower.current.needsYou.first?.ask
            }
            let agent = "watch/\(id)"
            #expect(await tower.answer(agent, ask: try #require(asked).id, option: "Yes") == .needsChat)
            #expect(await tower.nudge(agent, text: "Keep it") == .needsChat)
            #expect(await tower.stop(agent) == .needsChat)
            await tower.close()
        }
    }

    @Suite("The invented chats the desktops check themselves with")
    struct LocalChatsFixtureTests {
        @Test("They read as three chats of Claude Code's, and one of them asks")
        func read() async throws {
            let home = folder()
            defer { try? FileManager.default.removeItem(at: home) }
            let projects = home.appendingPathComponent(".claude/projects", isDirectory: true)
            try LocalChatsFixture.write(into: projects)
            #expect(LocalChatsFolder.read(home) == .chats(projects, count: 3))
            let backend = LocalChats.makeBackend(reading: projects, readsNamedFiles: false)
            let sessions = try await backend.listSessions()
            #expect(
                sessions.map(\.id) == [LocalChatsFixture.finished, LocalChatsFixture.asking, LocalChatsFixture.older])
            #expect(sessions.map(\.title).first == "Make the forecast command faster")
            #expect(sessions.filter { $0.openQuestion != nil }.map(\.id) == [LocalChatsFixture.asking])
            let asked = backend.pendingQuestions(
                in: try await backend.messages(for: LocalChatsFixture.asking), sessionID: LocalChatsFixture.asking)
            #expect(asked.first?.questions.first?.options.map(\.label) == LocalChatsFixture.choices)
        }

        @Test("Every phase of the answer's card has a name, and no other name is one")
        func phases() {
            for name in LocalAnswerFixtures.names {
                #expect(LocalAnswerFixtures.phase(named: name, platform: .mac) != nil)
            }
            #expect(LocalAnswerFixtures.phase(named: "nothing", platform: .linux) == nil)
        }
    }

    @Suite("The welcome of a computer with chats of its own")
    struct LocalWelcomeTests {
        @Test("Its chats are the one step, a machine comes after them, and nothing warns")
        func offer() {
            let welcome = EmptyWelcome.make(showing: LocalChatsReading(.mac), count: 315)
            #expect(welcome.step.fix?.intent == .showLocalChats && welcome.step.fix?.title == "Show Them")
            #expect(welcome.step.offers && welcome.primary == nil)
            #expect(welcome.step.detail.contains("315 chats on this Mac"))
            #expect(welcome.secondary.map(\.intent) == [.setUpMachine, .pasteLink, .tryDemo])
            #expect(
                EmptyWelcome.make(showing: LocalChatsReading(.mac), count: 3, demoActive: true)
                    .secondary.map(\.intent) == [.setUpMachine, .pasteLink])
            for count in [nil, 0, 1] {
                let unsure = EmptyWelcome.make(showing: LocalChatsReading(.linux), count: count)
                #expect(!unsure.step.detail.contains("%") && !unsure.step.detail.contains("Mac"))
            }
        }

        @Test("Beside the shown chats the pane says how to answer them")
        func watching() {
            let card = LocalAnswerCard.make(
                .line("curl", copied: false), on: .mac, asked: .nothing, startsWeek: false)
            let welcome = EmptyWelcome.make(
                watching: LocalChatsReading(.mac), hasChats: true, answer: card)
            #expect(welcome.title == "Pick a chat to read it" && welcome.step.answer == card)
            #expect(
                EmptyWelcome.make(watching: LocalChatsReading(.mac), hasChats: false, answer: card).title
                    == "No chats yet")
        }

        @Test("A folder that cannot be read any more is chosen again, and nothing says there are no chats")
        func lost() {
            let welcome = EmptyWelcome.make(lost: LocalChatsReading(.linux))
            #expect(welcome.step.fix?.intent == .showLocalChats && welcome.step.offers)
            #expect(welcome.step.answer == nil && welcome.title != LocalChatsReading(.linux).emptyTitle)
        }

        @Test("Only the answer's own card is changed in place")
        func onlyTheAnswerMoves() {
            func welcome(_ phase: LocalAnswer.Phase, hasChats: Bool = true) -> EmptyWelcome {
                EmptyWelcome.make(
                    watching: LocalChatsReading(.mac), hasChats: hasChats,
                    answer: .make(phase, on: .mac, asked: .nothing, startsWeek: false))
            }
            let line = welcome(.line("curl", copied: false))
            #expect(line.movesOnlyTheAnswer(since: welcome(.looking)))
            #expect(!line.movesOnlyTheAnswer(since: welcome(.looking, hasChats: false)))
            #expect(!line.movesOnlyTheAnswer(since: nil))
            #expect(!line.movesOnlyTheAnswer(since: .make(showing: LocalChatsReading(.mac), count: 3)))
        }

        @Test("A folder that is not shown says why, and one that is says nothing")
        func refusals() {
            let reading = LocalChatsReading(.mac)
            let here = URL(fileURLWithPath: "/chats")
            #expect(reading.refusal(.chats(here, count: 2)) == nil && reading.refusal(.none(here)) == nil)
            for wrong in [LocalChatsFolder.Reading.project, .elsewhere, .unreadable] {
                #expect(reading.refusal(wrong)?.isEmpty == false)
            }
        }
    }

    extension DeviceStores {
        @Suite("Which folder this computer shows")
        struct LocalChatsStoreTests {
            @Test("Off stays off when the settings are copied out and back")
            func offIsKept() {
                let before = LocalChatsStore.current
                defer { LocalChatsStore.keep(before) }
                let chats = LocalChats(id: "watch", path: "/home/person/.claude/projects")
                LocalChatsStore.keep(chats)
                #expect(LocalChatsStore.current == chats)
                LocalChatsStore.keep(nil)
                #expect(LocalChatsStore.current == nil)
                #expect(UserDefaults.standard.object(forKey: LocalChatsStore.storageKey) != nil)
            }

            @Test("Shown again it goes by the id it had, until a server has taken that")
            func theSameFolderAgain() {
                let before = (LocalChatsStore.current, UserDefaults.standard.string(forKey: LocalChatsStore.idKey))
                defer {
                    LocalChatsStore.keep(before.0)
                    UserDefaults.standard.set(before.1, forKey: LocalChatsStore.idKey)
                }
                let folder = LocalChats(id: "watch", path: "/home/person/.claude/projects")
                LocalChatsStore.keep(folder)
                LocalChatsStore.keep(nil)
                #expect(LocalChatsStore.idForNext == "watch")
                LocalChatsStore.keep(folder)
                LocalChatsStore.handOver()
                #expect(LocalChatsStore.current == nil)
                #expect(LocalChatsStore.idForNext != "watch" && LocalChatsStore.idForNext != LocalChatsStore.idForNext)
                #expect(UserDefaults.standard.object(forKey: LocalChatsStore.idKey) != nil)
                UserDefaults.standard.removeObject(forKey: LocalChatsStore.idKey)
                #expect(!LocalChatsStore.idForNext.isEmpty && LocalChatsStore.idForNext != "watch")
                #expect(LocalChatsStore.idKey.hasPrefix(LocalChatsStore.storageKey))
            }
        }

        @Suite("What was pressed while this computer was only watched")
        struct WatchedMarksTests {
            @Test("Saves and marks wait for the server that takes the folder's place")
            func theyWait() async throws {
                SavedChatStore.forgetForTesting()
                MarkIntentStore.forgetAllForTesting()
                defer {
                    SavedChatStore.forgetForTesting()
                    MarkIntentStore.forgetAllForTesting()
                }
                let watched = LocalChats.makeBackend(reading: folder(), readsNamedFiles: false)
                SavedChatStore.save(
                    SessionEntry(
                        profileID: "watch", profileName: "This Mac", host: "localhost",
                        backendType: .claudeCode,
                        session: AgentSession(
                            id: "s1", agentType: .claudeCode, title: "A chat", createdAt: .distantPast,
                            updatedAt: Date())))
                MarkIntentStore.note(sessionID: "s1", profileID: "watch", mark: .pinned, on: true)
                #expect(await !SessionMarkSync.drain(backendFor: { _ in watched }))
                #expect(SavedChatStore.pending().map(\.sessionID) == ["s1"])
                #expect(MarkIntentStore.all().map(\.sessionID) == ["s1"])
                _ = await SessionMarkSync.drain(backendFor: { _ in nil })
                #expect(SavedChatStore.pending().isEmpty && MarkIntentStore.all().isEmpty)
            }
        }
    }
#endif
