#if os(macOS) || os(Linux)
    import AgentTestSupport
    import CodingAgentKit
    import CodingAgentKitApple
    import Foundation
    import Testing

    @testable import TailscodeCore

    /// A computer whose server can be put in any state, and a record of what the engine did to it.
    private actor Computer {
        /// `stranger` is a program that says it is up and no more, and `free` a server that asks for no password.
        enum Server { case none, open(String), locked(String), free, stranger }

        var server = Server.none
        var tailnet: String?
        var passwords: [String: String] = [:]
        var saved: [(profile: ConnectionProfile, password: String?)] = []
        var answer = FirstRunSave.saved
        var watched: LocalChats? = LocalChats(id: "watch", path: "/chats")
        var probes = 0
        /// The passwords this computer's own port was asked with.
        var offered: [String] = []
        var slowness = Duration.zero
        var phases: [LocalAnswer.Phase] = []

        func run(_ next: Server) { server = next }
        func install(_ password: String) { server = .open(password) }
        func lock(_ password: String) { server = .locked(password) }
        func watch(_ chats: LocalChats) { watched = chats }
        func join(_ address: String) { tailnet = address }
        func refuse(_ save: FirstRunSave) { answer = save }
        func stopWatching() { watched = nil }
        func note(_ phase: LocalAnswer.Phase) { phases.append(phase) }
        func keep(_ password: String, _ id: String) { passwords[id] = password }

        func slowDown(by wait: Duration) { slowness = wait }

        func probe(_ url: URL, _ password: String?) async -> ConnectionProbe.Outcome {
            probes += 1
            if slowness > .zero { try? await Task.sleep(for: slowness) }
            let isLoopback = url == LocalAnswer.loopback
            if isLoopback, let password { offered.append(password) }
            switch server {
            case .none: return .unreachable("")
            case .stranger: return .ok(agentType: .claudeCode, version: nil)
            case .free: return .ok(agentType: .claudeCode, version: "1.87.0")
            case .open(let own), .locked(let own):
                if !isLoopback { return .ok(agentType: .claudeCode, version: "1.87.0") }
                return password == own ? .ok(agentType: .claudeCode, version: "1.87.0") : .authFailed(.password)
            }
        }

        /// A server saved takes the folder's place, as the clients have it.
        func save(_ profile: ConnectionProfile, _ password: String?) -> FirstRunSave {
            if answer == .saved {
                saved.append((profile, password))
                watched = nil
            }
            return answer
        }

        nonisolated func environment(
            quiet: Duration = .seconds(60), patience: Duration = .seconds(60), restingPace: Duration = .milliseconds(5)
        ) -> LocalAnswerEnvironment {
            LocalAnswerEnvironment(
                platform: .mac, watched: { await self.watched },
                password: { await self.passwords[$0] },
                keepPassword: { await self.keep($0, $1) },
                tailnetAddress: { await self.tailnet },
                probe: { await self.probe($0, $1) },
                save: { await self.save($0, $1) },
                changed: { phase in Task { await self.note(phase) } },
                pace: .milliseconds(5), restingPace: restingPace, quiet: quiet, patience: patience)
        }
    }

    /// Waits for the server to be saved in the folder's place, and nothing to be left to say about it.
    private func connects(_ answer: LocalAnswer, _ computer: Computer, times: Int = 1) async -> Bool {
        for _ in 0..<600 {
            if await computer.saved.count == times, await answer.phase == .idle { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    private func settles(
        _ answer: LocalAnswer, _ wanted: @Sendable (LocalAnswer.Phase) -> Bool
    ) async -> LocalAnswer.Phase {
        for _ in 0..<600 {
            let phase = await answer.phase
            if wanted(phase) { return phase }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return await answer.phase
    }

    private func isLine(_ phase: LocalAnswer.Phase) -> Bool {
        if case .line = phase { return true }
        return false
    }

    private func isLocked(_ phase: LocalAnswer.Phase) -> Bool {
        if case .locked = phase { return true }
        return false
    }

    @Suite("Answering this computer's chats")
    struct LocalAnswerTests {
        @Test("The line carries a password the app holds, and the server it installs is connected by itself")
        func installsAndConnects() async throws {
            let computer = Computer()
            let answer = LocalAnswer(environment: computer.environment())
            await answer.open(UUID())
            guard case .line(let line, copied: false) = await settles(answer, isLine) else {
                Issue.record("no line was shown")
                return
            }
            let password = try #require(BridgeInstall.password(in: line))
            #expect(await computer.passwords["watch"] == password)
            #expect(line.hasPrefix("curl -fsSL https://raw.githubusercontent.com/guitaripod/tailscode-server/"))
            #expect(line.hasSuffix("| BRIDGE_PASSWORD=\(password) bash"))
            #expect(password.count == 20 && password.allSatisfy { $0.isLetter || $0.isNumber })
            #expect(await computer.offered.isEmpty)
            await computer.install(password)
            #expect(await connects(answer, computer))
            let saved = await computer.saved
            #expect(saved.count == 1)
            #expect(saved.first?.profile.id == "watch")
            #expect(saved.first?.profile.name == "This Mac")
            #expect(saved.first?.profile.baseURL == LocalAnswer.loopback)
            #expect(saved.first?.profile.isLocalChats == false)
            #expect(saved.first?.password == password)
        }

        @Test("A server the person's own tailnet lets them into needs no line at all")
        func alreadyHere() async {
            let computer = Computer()
            await computer.lock("older-password")
            await computer.join("100.64.0.7")
            let answer = LocalAnswer(environment: computer.environment())
            await answer.open(UUID())
            #expect(await connects(answer, computer))
            #expect(await computer.saved.first?.profile.baseURL.host == "100.64.0.7")
            #expect(await computer.saved.first?.password == nil)
            try? await Task.sleep(for: .milliseconds(30))
            #expect(await !computer.phases.contains(where: isLine))
        }

        @Test("A server that asks for no password is saved with none, and is never offered the line's")
        func asksForNoPassword() async {
            let computer = Computer()
            await computer.keep("handed-out-before", "watch")
            await computer.run(.free)
            let answer = LocalAnswer(environment: computer.environment())
            await answer.open(UUID())
            #expect(await connects(answer, computer))
            #expect(await computer.saved.first?.password == nil)
            #expect(await computer.saved.first?.profile.baseURL == LocalAnswer.loopback)
            #expect(await computer.offered.isEmpty)
        }

        @Test("A program that only says it is up is no server of these chats")
        func aStranger() async {
            let computer = Computer()
            await computer.run(.stranger)
            let answer = LocalAnswer(environment: computer.environment())
            await answer.wake()
            await answer.open(UUID())
            #expect(isLine(await settles(answer, isLine)))
            try? await Task.sleep(for: .milliseconds(30))
            #expect(await computer.saved.isEmpty)
            #expect(await computer.offered.isEmpty)
        }

        @Test("A folder watched again once its server is gone is answered as the first time")
        func watchedAgain() async {
            let computer = Computer()
            let answer = LocalAnswer(environment: computer.environment())
            let seat = UUID()
            await answer.open(seat)
            _ = await settles(answer, isLine)
            await computer.install(await computer.passwords["watch"] ?? "")
            #expect(await connects(answer, computer))
            await answer.close(seat)
            await computer.run(.none)
            await computer.watch(LocalChats(id: "again", path: "/chats"))
            await answer.open(UUID())
            #expect(isLine(await settles(answer, isLine)))
            await computer.install(await computer.passwords["again"] ?? "")
            #expect(await connects(answer, computer, times: 2))
            #expect(await computer.saved.last?.profile.id == "again")
        }

        @Test("Beneath a card that has stood for long the server is looked for now and then")
        func restsUnderAStandingCard() async {
            let computer = Computer()
            let answer = LocalAnswer(
                environment: computer.environment(patience: .milliseconds(40), restingPace: .seconds(30)))
            await answer.open(UUID())
            _ = await settles(answer, isLine)
            try? await Task.sleep(for: .milliseconds(120))
            let asked = await computer.probes
            try? await Task.sleep(for: .milliseconds(80))
            #expect(await computer.probes == asked)
            #expect(isLine(await answer.phase))
        }

        @Test("A server with a password of its own asks for its link, and only its own opens it")
        func lockedAsksForItsLink() async throws {
            let computer = Computer()
            await computer.lock("older-password")
            let answer = LocalAnswer(environment: computer.environment())
            await answer.open(UUID())
            guard case .locked(let line, refused: false) = await settles(answer, isLocked) else {
                Issue.record("no link was asked for")
                return
            }
            #expect(line.contains("pair --link-only --any-host") && line.hasSuffix("| pbcopy"))
            for wrong in [
                "hello", "tailscode://connect?v=1&host=studio&port=4098&agent=claude&key=another",
            ] {
                await answer.paste(wrong)
                guard case .locked(_, refused: true) = await answer.phase else {
                    Issue.record("\(wrong) was taken")
                    return
                }
            }
            let link = try #require(
                PairingLink(host: "macbook", port: 4098, agent: .claude, key: "older-password"))
            await answer.paste(link.url.absoluteString)
            #expect(await connects(answer, computer))
            #expect(await computer.saved.first?.password == "older-password")
        }

        @Test("The look ends with the card, and outlives it once the line was copied")
        func looksOnlyWhileWanted() async {
            let computer = Computer()
            let answer = LocalAnswer(environment: computer.environment())
            let seat = UUID()
            await answer.open(seat)
            _ = await settles(answer, isLine)
            await answer.close(seat)
            #expect(await settles(answer) { $0 == .idle } == .idle)
            let asked = await computer.probes
            try? await Task.sleep(for: .milliseconds(60))
            #expect(await computer.probes == asked)

            await answer.open(seat)
            _ = await settles(answer, isLine)
            await answer.copied()
            guard case .line(_, copied: true) = await answer.phase else {
                Issue.record("the copy was not noticed")
                return
            }
            await answer.close(seat)
            await computer.install(await computer.passwords["watch"] ?? "")
            #expect(await connects(answer, computer))
        }

        @Test("A card gone before it was announced is not looked for")
        func givenBackFirst() async {
            let computer = Computer()
            let answer = LocalAnswer(environment: computer.environment())
            let seat = UUID()
            await answer.close(seat)
            await answer.open(seat)
            #expect(await answer.phase == .idle)
            try? await Task.sleep(for: .milliseconds(30))
            #expect(await computer.probes == 0)
            await answer.open(seat)
            #expect(isLine(await settles(answer, isLine)))
            await answer.close(seat)
        }

        @Test("A look answered at once is never said, and one that takes its time is")
        func saysItLooksOnlyWhenItDoes() async {
            let quick = Computer()
            let answer = LocalAnswer(environment: quick.environment())
            await answer.open(UUID())
            #expect(isLine(await settles(answer, isLine)))
            #expect(await !quick.phases.contains(.looking))
            let slow = Computer()
            await slow.slowDown(by: .seconds(20))
            let waited = LocalAnswer(environment: slow.environment(quiet: .milliseconds(5)))
            await waited.open(UUID())
            #expect(await settles(waited) { $0 == .looking } == .looking)
        }

        @Test("A port of this computer nobody listens on is sent no request, which would wait out its time")
        func refusedWithoutARequest() async throws {
            let server = try #require(URL(string: "http://127.0.0.1:1"))
            let asked = await ProbeSweep.probe(
                baseURL: server, password: "abc", preferring: .claudeCode, policy: ProbeSweep.typingPolicy,
                retryUnreachable: false)
            #expect(asked != .unreachable(""), "a request that fails says why, so the two can be told apart")
            #expect(await LocalAnswerEnvironment.liveProbe(server, "abc") == .unreachable(""))
        }

        @Test("A copied line is not waited for forever")
        func patienceEnds() async {
            let computer = Computer()
            let answer = LocalAnswer(environment: computer.environment(patience: .milliseconds(40)))
            let seat = UUID()
            await answer.open(seat)
            _ = await settles(answer, isLine)
            await answer.copied()
            await answer.close(seat)
            #expect(await settles(answer) { $0 == .idle } == .idle)
        }

        @Test("A line pasted while the app was closed is a connection the next time it opens")
        func wakesConnected() async {
            let computer = Computer()
            let answer = LocalAnswer(environment: computer.environment())
            await answer.wake()
            #expect(await computer.probes == 0)
            await computer.keep("handed-out-before", "watch")
            await answer.wake()
            #expect(await answer.phase == .idle)
            await computer.install("handed-out-before")
            await answer.wake()
            #expect(await connects(answer, computer))
            #expect(await computer.saved.first?.password == "handed-out-before")
        }

        @Test("A save that needs Pro says so, and one that failed is tried again")
        func savesThatFail() async {
            let computer = Computer()
            await computer.keep("kept", "watch")
            await computer.install("kept")
            await computer.refuse(.needsPro)
            let answer = LocalAnswer(environment: computer.environment())
            await answer.open(UUID())
            #expect(await settles(answer) { $0 == .failed(nil) } == .failed(nil))
            await computer.refuse(.failed("The disk is full"))
            await answer.retry()
            #expect(await settles(answer) { $0 == .failed("The disk is full") } == .failed("The disk is full"))
            await computer.refuse(.saved)
            await answer.retry()
            #expect(await connects(answer, computer))
        }

        @Test("Nothing is connected for a computer that is watched no longer")
        func switchedOffMeanwhile() async {
            let computer = Computer()
            let answer = LocalAnswer(environment: computer.environment())
            await answer.open(UUID())
            _ = await settles(answer, isLine)
            await computer.stopWatching()
            await computer.install(await computer.passwords["watch"] ?? "")
            #expect(await settles(answer) { $0 == .idle } == .idle)
            #expect(await computer.saved.isEmpty)
        }
    }

    @Suite("The line for a folder that was moved")
    struct LocalAnswerMovedFolderTests {
        @Test("It names the folder, whatever is in its name, and still ends in a server with the app's password")
        func namesTheFolder() async throws {
            let own = FileManager.default.temporaryDirectory
                .appendingPathComponent("it's $HOME \(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: own) }
            let projects = own.appendingPathComponent("projects", isDirectory: true)
            try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: own.appendingPathComponent(".claude.json"))
            let computer = Computer()
            await computer.watch(LocalChats(id: "watch", path: projects.path))
            let answer = LocalAnswer(environment: computer.environment())
            await answer.open(UUID())
            guard case .line(let line, copied: false) = await settles(answer, isLine) else {
                Issue.record("no line was shown")
                return
            }
            let password = try #require(await computer.passwords["watch"])
            #expect(BridgeInstall.password(in: line) == password)
            let environment = try #require(line.range(of: "| ")).upperBound
            let told = try shell(line[environment...].replacingOccurrences(of: " bash", with: " env"))
            #expect(told.contains("BRIDGE_PASSWORD=\(password)"))
            #expect(told.contains("CLAUDE_CONFIG_DIR=\(own.standardizedFileURL.path)"))
        }

        /// The lines a shell prints for the command, as the person's own would.
        private func shell(_ command: String) throws -> [String] {
            let run = Process()
            run.executableURL = URL(fileURLWithPath: "/bin/sh")
            run.arguments = ["-c", command]
            let output = Pipe()
            run.standardOutput = output
            try run.run()
            let said = output.fileHandleForReading.readDataToEndOfFile()
            run.waitUntilExit()
            return String(decoding: said, as: UTF8.self).split(separator: "\n").map(String.init)
        }
    }

    @Suite("The words where an answer was asked for")
    struct LocalAnswerCardTests {
        @Test("The line is on the card as it is copied, and the promise follows the copy")
        func line() {
            let line = BridgeInstall.installCommand(carrying: "abc")
            let card = LocalAnswerCard.make(
                .line(line, copied: false), on: .mac, asked: .answer, startsWeek: false)
            #expect(card.title == "To answer from here, paste this in Terminal")
            #expect(card.command == line && card.buttons.map(\.press) == [.copy(line)])
            #expect(card.detail?.hasSuffix("Claude then works without asking for permission first.") == true)
            #expect(card.foot == "Your answer is kept and goes out by itself." && !card.isWaiting)
            let copied = LocalAnswerCard.make(
                .line(line, copied: true), on: .mac, asked: .answer, startsWeek: true)
            #expect(copied.isWaiting)
            #expect(
                copied.foot
                    == "Waiting for the server. Your answer goes out by itself. The first answer starts your free Pro week: seven days of use."
            )
        }

        @Test("While it looks it asks for nothing, and the title names no line there is not")
        func looking() {
            let card = LocalAnswerCard.make(.looking, on: .mac, asked: .answer, startsWeek: false)
            #expect(card.title == "Looking for a server on this Mac" && card.isWaiting)
            #expect(card.foot == "Your answer is kept and goes out by itself.")
            #expect(card.command == nil && card.buttons.isEmpty && card.detail == nil)
            for asked in [LocalAnswerCard.Asked.draft, .newChat, .nothing] {
                let card = LocalAnswerCard.make(.looking, on: .mac, asked: asked, startsWeek: false)
                #expect(card.foot == "This connects by itself once it answers.")
                let connecting = LocalAnswerCard.make(.connecting, on: .mac, asked: asked, startsWeek: true)
                #expect(connecting.foot == "Its server answers." && connecting.isWaiting)
            }
        }

        @Test("An answer that stands in no box is quoted, so it can be told which one is kept")
        func quoted() {
            func card(_ phase: LocalAnswer.Phase) -> LocalAnswerCard {
                LocalAnswerCard.make(phase, on: .mac, asked: .answer, said: "Keep them signed in", startsWeek: false)
            }
            #expect(card(.looking).foot == "“Keep them signed in” is kept and goes out by itself.")
            #expect(card(.line("curl", copied: false)).foot == card(.looking).foot)
            #expect(card(.connecting).foot == card(.looking).foot)
            #expect(
                card(.line("curl", copied: true)).foot
                    == "Waiting for the server. “Keep them signed in” goes out by itself.")
        }

        @Test("Every state says something on both desktops and offers a press only where there is one")
        func everyState() {
            let phases: [LocalAnswer.Phase] = [
                .idle, .looking, .line("curl", copied: false), .line("curl", copied: true),
                .locked("pair", refused: false), .locked("pair", refused: true), .connecting,
                .failed(nil), .failed("The disk is full"),
            ]
            for phase in phases {
                for platform in [FirstRunPlatform.mac, .linux] {
                    for asked in [LocalAnswerCard.Asked.answer, .draft, .newChat, .nothing] {
                        let card = LocalAnswerCard.make(phase, on: platform, asked: asked, startsWeek: false)
                        #expect(!card.title.isEmpty && (card.detail ?? card.foot)?.isEmpty == false)
                        #expect(!card.isWaiting || card.foot != nil)
                        #expect(!(card.isWaiting && card.buttons.contains { $0.press == .retry }))
                        let words = [card.title, card.detail ?? "", card.foot ?? ""].joined(separator: " ")
                        #expect(platform == .mac || !words.contains("Mac"))
                    }
                }
            }
        }
    }

    private func watchedChat(_ id: String, _ title: String = "A chat") -> SessionEntry {
        SessionEntry(
            profileID: "watch", profileName: "This Mac", host: "localhost", backendType: .claudeCode,
            session: AgentSession(
                id: id, agentType: .claudeCode, title: title, createdAt: .distantPast, updatedAt: .distantPast))
    }

    @Suite("What waits for this computer's server")
    struct LocalAnswerWaitTests {
        private let chat = watchedChat("s1")
        private let key = LiveKey(profileID: "watch", sessionID: "s1")
        private let other = LiveKey(profileID: "watch", sessionID: "s2")

        @Test("An answer goes out by itself in its own chat while its box is as it was sent")
        func theSameAnswer() {
            let wait = LocalAnswerWait(answering: chat, words: "Use the second one")
            #expect(wait.chat == key && wait.asked(now: "Use the second one") == .answer)
            #expect(wait.goesOn(in: key, words: "Use the second one"))
            #expect(!wait.goesOn(in: other, words: "Use the second one"))
            #expect(!wait.goesOn(in: nil, words: "Use the second one"))
        }

        @Test("Words changed since are a draft, and the card promises nothing about them")
        func aDraft() {
            let wait = LocalAnswerWait(answering: chat, words: "Use the second one")
            for now in ["Use the first one", "", nil] {
                #expect(wait.asked(now: now) == .draft)
                #expect(!wait.goesOn(in: key, words: now))
            }
            let card = LocalAnswerCard.make(
                .line("curl", copied: true), on: .mac, asked: .draft, startsWeek: false)
            #expect(card.foot?.contains("by itself") == true && card.foot?.contains("answer") == false)
            #expect(card.title == "To answer from here, paste this in Terminal")
        }

        @Test("An answer that never was in the box goes on whatever the box holds")
        func aPressedAnswer() {
            let wait = LocalAnswerWait(answering: chat, words: nil)
            #expect(wait.asked(now: "Something half written") == .answer)
            #expect(wait.goesOn(in: key, words: "Something half written"))
            #expect(!wait.goesOn(in: other, words: nil))
        }

        @Test("What was sent goes out without a pane while it is still its chat's draft, and a command never does")
        func sentAlone() {
            let wait = LocalAnswerWait(answering: chat, words: "Use Redis", message: "Use Redis")
            #expect(wait.errand?.message == "Use Redis" && wait.errand?.words == "Use Redis")
            #expect(wait.isKept { $0 == key ? "Use Redis" : "" } && !wait.isKept { _ in "Use Redis, no" })
            let picked = LocalAnswerWait(answering: chat, words: nil, said: "Yes", message: "Yes")
            #expect(picked.errand?.words == nil && picked.isKept { _ in "Something half written" })
            #expect(LocalAnswerWait(answering: chat, words: "/compact", message: "/compact").errand == nil)
            #expect(LocalAnswerWait.newChat.errand == nil && LocalAnswerWait.later.errand == nil)
        }

        @Test("What goes out where no box shows it is kept in one line, and the box speaks for itself")
        func said() {
            func said(_ words: String?, box: String? = nil) -> String? {
                LocalAnswerWait(answering: chat, words: box, said: words).said
            }
            #expect(said(LocalAnswerWait.line(of: [["Keep them signed in"], ["7 days", "Only on phones"]]))
                == "Keep them signed in, 7 days, Only on phones")
            #expect(said(LocalAnswerWait.line(of: [[], []])) == nil)
            #expect(said("one\n\ntwo") == "one two")
            #expect(said("Use Redis", box: "Something half written") == nil)
            let long = said(String(repeating: "word ", count: 40)) ?? ""
            #expect(long.count == LocalAnswerWait.lineLimit && long.hasSuffix("word…"))
            #expect(LocalAnswerWait.steer("status?").said == "status?" && LocalAnswerWait.newChat.said == nil)
        }

        @Test("Words to be asked later open their window, and the card does not say they go out")
        func askedLater() {
            #expect(LocalAnswerWait.later.goesOn(in: nil, words: nil) && LocalAnswerWait.later.steers)
            let card = LocalAnswerCard.make(
                .line("curl", copied: false), on: .mac, asked: LocalAnswerWait.later.asked(now: nil), startsWeek: false)
            #expect(card.foot == "This connects by itself once it is installed.")
        }

        @Test("A nudge no box holds goes on once no pane is asked for, and it starts the week as an answer does")
        func aNudge() {
            let nudge = LocalAnswerWait.steer("status?")
            #expect(nudge.asked(now: nil) == .answer)
            #expect(nudge.goesOn(in: nil, words: nil))
            #expect(nudge.steers && LocalAnswerWait.newChat.steers)
            #expect(LocalAnswerWait(answering: chat, words: "Yes").steers)
            #expect(!LocalAnswerWait.nothing.steers)
        }

        @Test("A new chat goes on from anywhere, and with nothing asked nothing does")
        func withoutAChat() {
            #expect(LocalAnswerWait.newChat.asked(now: nil) == .newChat)
            #expect(LocalAnswerWait.newChat.goesOn(in: other, words: "x"))
            #expect(LocalAnswerWait.nothing.asked(now: "x") == .nothing)
            #expect(!LocalAnswerWait.nothing.goesOn(in: key, words: nil))
        }
    }

    /// Answers that wait in several chats at once, in panes that may have moved on by the time the server is here.
    @Suite("Everything that waits for this computer's server")
    struct LocalAnswerWaitsTests {
        /// A pane as far as the waits know one: the chat it shows and what is in its box.
        private final class Pane {
            var chat: LiveKey?
            var box = ""

            init(_ entry: SessionEntry?, _ box: String = "") {
                show(entry, box)
            }

            func show(_ entry: SessionEntry?, _ box: String = "") {
                chat = entry.map { LiveKey(profileID: $0.profileID, sessionID: $0.session.id) }
                self.box = box
            }
        }

        private typealias Waits = LocalAnswerWaits<Pane, String>

        private let login = watchedChat("s1", "Fix the login redirect loop")
        private let forecast = watchedChat("s2", "Make the forecast command faster")

        private func release(
            _ waits: inout Waits, after seconds: TimeInterval = 10, drafts: [String: String] = [:]
        ) -> Waits.Release {
            waits.release(
                now: Date(timeIntervalSinceNow: seconds), showing: { $0.chat }, box: { $0.box },
                draft: { drafts[$0.sessionID] ?? "" })
        }

        private func typed(_ words: String, in entry: SessionEntry) -> LocalAnswerWait {
            LocalAnswerWait(answering: entry, words: words, message: words)
        }

        @Test("Each chat has its own, the last thing asked in it, and each goes on in its own pane")
        func oneForEachChat() {
            var waits = Waits()
            let left = Pane(login, "Second")
            let right = Pane(forecast, "Yes")
            waits.hold(typed("First", in: login), in: left, then: "first")
            waits.hold(typed("Yes", in: forecast), in: right, then: "yes")
            waits.hold(typed("Second", in: login), in: left, then: "second")
            waits.hold(.newChat, in: nil, then: "new")
            #expect(waits.wait(in: left) { $0.chat }?.words == "Second")
            #expect(waits.wait(in: right) { $0.chat }?.words == "Yes")
            #expect(waits.sheet == .newChat && waits.steers)
            let released = release(&waits)
            #expect(released.here.map(\.action) == ["yes", "second", "new"])
            #expect(released.elsewhere.isEmpty && released.left.isEmpty && waits.isEmpty)
        }

        @Test("What is put away in one place leaves the others waiting")
        func putAway() {
            var waits = Waits()
            let left = Pane(login)
            waits.hold(typed("Yes", in: login), in: left, then: "yes")
            waits.hold(.nothing, in: nil, then: "")
            waits.letGo(of: nil)
            #expect(waits.sheet == .nothing && waits.wait(in: left) { $0.chat } != nil)
            waits.letGo(of: left.chat)
            #expect(waits.isEmpty && !waits.steers)
            #expect(release(&waits).isEmpty)
        }

        @Test("The card stands in the pane it was asked in, and moves with the chat once that one leaves it")
        func followsTheChat() {
            var waits = Waits()
            let asked = Pane(login, "Yes")
            let beside = Pane(login)
            waits.hold(typed("Yes", in: login), in: asked, then: "yes")
            #expect(waits.wait(in: asked) { $0.chat } != nil && waits.wait(in: beside) { $0.chat } == nil)
            asked.show(forecast)
            #expect(waits.wait(in: asked) { $0.chat } == nil && waits.wait(in: beside) { $0.chat } != nil)
            asked.show(login, "Yes")
            #expect(waits.wait(in: asked) { $0.chat } != nil && waits.wait(in: beside) { $0.chat } == nil)
        }

        @Test("An answer whose pane shows another chat by now is sent without one, while its draft is what was sent")
        func sentWithoutAPane() {
            var waits = Waits()
            let pane = Pane(login, "Use Redis")
            func ask(_ wait: LocalAnswerWait) {
                pane.show(login, "Use Redis")
                waits.hold(wait, in: pane, then: "in the pane")
                pane.show(forecast)
            }
            ask(typed("Use Redis", in: login))
            var released = release(&waits, drafts: ["s1": "Use Redis"])
            #expect(released.here.isEmpty && released.left.isEmpty)
            #expect(released.elsewhere.map(\.message) == ["Use Redis"] && released.elsewhere.first?.words == "Use Redis")

            ask(typed("Use Redis", in: login))
            #expect(release(&waits, drafts: ["s1": "Use Redis, no"]).isEmpty)

            ask(LocalAnswerWait(answering: login, words: nil, said: "Redis", message: "Answering “Which store?”: Redis"))
            released = release(&waits, drafts: ["s1": "Something half written"])
            #expect(released.elsewhere.map(\.message) == ["Answering “Which store?”: Redis"])
            #expect(released.elsewhere.first?.words == nil)
        }

        @Test("A pane that is gone is a pane that shows something else")
        func aClosedPane() {
            var waits = Waits()
            do {
                let pane = Pane(login, "Yes")
                waits.hold(typed("Yes", in: login), in: pane, then: "in the pane")
            }
            #expect(release(&waits, drafts: ["s1": "Yes"]).elsewhere.map(\.message) == ["Yes"])
        }

        @Test("What takes its pane, or waited too long to go out unseen, is said to be still to send")
        func leftToSend() {
            var waits = Waits()
            let pane = Pane(forecast)
            waits.hold(LocalAnswerWait(answering: login, words: "/compact", message: "/compact"), in: pane, then: "")
            var released = release(&waits, drafts: ["s1": "/compact"])
            #expect(released.elsewhere.isEmpty && released.left.count == 1)
            #expect(
                LocalAnswerErrand.sentence([], reasons: [], left: released.left)
                    == "Open “Fix the login redirect loop” to send “/compact”.")
            waits.hold(LocalAnswerWait(answering: login, words: "See the picture"), in: pane, then: "")
            #expect(release(&waits, drafts: ["s1": "See the picture"]).left.count == 1)
            waits.hold(typed("Yes", in: login), in: pane, then: "")
            released = release(&waits, after: Waits.patience + 1, drafts: ["s1": "Yes"])
            #expect(released.elsewhere.isEmpty && released.left.map(\.words) == ["Yes"])
            pane.show(login, "Yes")
            waits.hold(typed("Yes", in: login), in: pane, then: "yes")
            #expect(release(&waits, after: Waits.patience + 1).here.map(\.action) == ["yes"])
        }

        @Test("Each goes to its own chat on the model it runs, and one that did not go says why", .timeLimit(.minutes(1)))
        func errands() async {
            let server = MockBackend(agentType: .claudeCode, scripts: [:], interactive: true, sessions: [login.session])
            let errands = [
                LocalAnswerErrand(entry: login, message: "Use Redis", words: "Use Redis", quote: "Use Redis"),
                LocalAnswerErrand(entry: login, message: "Yes", words: nil, quote: "Yes"),
            ]
            #expect(await LocalAnswerErrand.send(errands, through: server) == [nil, nil])
            #expect(Set(server.recordedPrompts.map(\.text)) == ["Use Redis", "Yes"])
            #expect(
                LocalAnswerErrand.sentence(errands, reasons: [nil, "The disk is full"], left: [])
                    == "Sent “Use Redis” · “Yes” did not go: The disk is full")
            let readOnly = LocalChats.makeBackend(reading: URL(fileURLWithPath: "/no/chats"), readsNamedFiles: false)
            #expect(await LocalAnswerErrand.send(errands, through: readOnly).allSatisfy { $0?.isEmpty == false })
        }
    }
#endif
