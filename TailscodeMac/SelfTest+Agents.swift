import AppKit
import CodingAgentKit
import TailscodeCore

/// What `--selftest` holds the Colosseum to with no server: every agent it watches can be pressed where
/// it stands, a verb in flight is never sent twice, Stop asks first, the tower opens and closes without
/// leaving a watch behind, the longest title and command a person can make wrap whole in the closer
/// look, a machine that stopped answering offers no answer, and the way in and out, its keys and its
/// style do what they say.
/// Run in a child under a running application, as the world clock's audit is, because AppKit lays
/// views out on the real main thread there and a suspension resumes on it.
@MainActor
enum AgentsChecks {
    nonisolated static let spec = "agents-check"

    static func runAsChild() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let notes = try await run()
                print("AGENTS_NOTES \(notes)")
                print("AGENTS_OK")
                exit(0)
            } catch {
                print("AGENTS_FAILED \(error)")
                exit(1)
            }
        }
        app.run()
        exit(1)
    }

    final class Child {
        private let process = Process()
        private let pipe = Pipe()
        private var startFailure: String?

        init() {
            guard let executable = Bundle.main.executablePath else {
                startFailure = "no executable path"
                return
            }
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = ["--bench", AgentsChecks.spec]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            do {
                try process.run()
            } catch {
                startFailure = "could not start the audit: \(error)"
            }
        }

        func verdict(timeout: TimeInterval = 120) -> (failure: String?, notes: String) {
            if let startFailure { return (startFailure, "") }
            let deadline = Date().addingTimeInterval(timeout)
            let pid = process.processIdentifier
            var exited = false
            while !exited, Date() < deadline {
                var status: Int32 = 0
                let reaped = waitpid(pid, &status, WNOHANG)
                exited = reaped == pid || reaped == -1
                if !exited { usleep(50_000) }
            }
            if !exited {
                kill(pid, SIGKILL)
                return ("the agents audit did not finish in \(Int(timeout)) s", "")
            }
            let lines = String(
                decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self
            ).split(separator: "\n")
            let notes = lines.last { $0.hasPrefix("AGENTS_NOTES ") }
                .map { String($0.dropFirst("AGENTS_NOTES ".count)) } ?? ""
            guard
                let verdict = lines.last(where: { $0 == "AGENTS_OK" || $0.hasPrefix("AGENTS_FAILED") })
            else { return ("the agents audit printed no verdict", notes) }
            return (
                verdict == "AGENTS_OK" ? nil : String(verdict.dropFirst("AGENTS_FAILED ".count)),
                notes
            )
        }
    }

    static func trace(_ line: String) {
        print("AGENTS_STEP \(line)")
        fflush(stdout)
    }

    static func run() async throws -> String {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("agents: \(label)") }
            checks += 1
        }
        func step(_ name: String) { trace(name) }
        let kept = UserDefaults.standard.string(forKey: ColosseumStyleStore.key)
        ColosseumStyleStore.save(.standard)
        defer { UserDefaults.standard.set(kept, forKey: ColosseumStyleStore.key) }
        step("everyAgentCanBePressed")
        for room in ColosseumRoom.allCases { try await everyAgentCanBePressed(in: room, expect) }
        step("anEmptyColosseumIsACamp")
        try await anEmptyColosseumIsACamp(expect)
        step("aVerbInFlightIsSentOnce")
        try await aVerbInFlightIsSentOnce(expect)
        step("aFailureSaysWhyAndCanBeTriedAgain")
        try await aFailureSaysWhyAndCanBeTriedAgain(expect)
        step("aReplyThatNeedsTheChatOpensIt")
        try await aReplyThatNeedsTheChatOpensIt(expect)
        step("stopAsksFirst")
        try await stopAsksFirst(expect)
        step("aMultiLineCommandShowsEveryLine")
        try await aMultiLineCommandShowsEveryLine(expect)
        step("theLongestWordsWrapWhole")
        try await theLongestWordsWrapWhole(expect)
        step("anAwayMachineOffersNoAnswer")
        try await anAwayMachineOffersNoAnswer(expect)
        step("theTowerOpensAndClosesWithTheWorld")
        try await theTowerOpensAndClosesWithTheWorld(expect)
        step("theRealPathApproves")
        try await theRealPathApproves(expect)
        step("theObjectSitsUnderWhatItIsDoing")
        try await theObjectSitsUnderWhatItIsDoing(expect)
        step("aListedAgentSaysSo")
        try await aListedAgentSaysSo(expect)
        step("theShortcutOpensTheColosseum")
        try await theShortcutOpensTheColosseum(expect)
        step("theKeyboardDoesWhatAPointerDoes")
        try await theKeyboardDoesWhatAPointerDoes(expect)
        step("theGlobeComesOutOfItsMarkAndGoesHome")
        try await theGlobeComesOutOfItsMarkAndGoesHome(expect)
        step("aPinchCarriesTheGlobe")
        try await aPinchCarriesTheGlobe(expect)
        step("nothingRunsUnseen")
        try await nothingRunsUnseen(expect)
        step("theStyleIsKeptAndFollowed")
        try await theStyleIsKeptAndFollowed(expect)
        return "\(checks) agents claims"
    }

    private static func everyAgentCanBePressed(in room: ColosseumRoom, _ expect: (Bool, String) throws -> Void) async throws {
        ColosseumStyleStore.save(ColosseumStyle(room: room))
        defer { ColosseumStyleStore.save(.standard) }
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        await AgentsFixtures.settle(controller)
        let board = feed.board
        let watched = board.needsYou.count + (board.working + board.background).filter { $0.isWatched || $0.isAway }.count
        guard let stage = controller.stage else { throw SelfTestFailure("agents: a stage") }
        try expect(stage.buttons.agents.count == min(watched, AgentWall.maxTiles), "every agent it watches can be pressed in the \(room) (\(stage.buttons.agents.count) of \(watched))")
        let controls = AgentsFixtures.controls(controller)
        try expect(room != .board || controls.contains { $0.kind == .chip }, "and the ones it only lists have a place in the stands")
        try expect(controls.contains { $0.kind == .more } && !controls.contains { $0.kind == .close }, "the corner has its menu, and the window's own buttons are the way out")
        try expect(controls.allSatisfy { stage.bounds.insetBy(dx: -1, dy: -1).contains($0.rect.rect) }, "nothing to press lies outside the window")
        try expect(controls.allSatisfy { !$0.label.isEmpty }, "and everything says what it is")
        try expect(controls.filter { $0.kind == .more }.allSatisfy { $0.rect.y < 60 }, "the menu stands in the corner")
        guard let ask = board.needsYou.first else { throw SelfTestFailure("agents: the demo asks") }
        let kinds = Set(AgentsFixtures.controls(controller, of: ask.id).map { "\($0.kind)" })
        try expect(kinds.isSuperset(of: ["agent", "approve", "deny"]), "the one waiting on the person can be answered where it stands in the \(room): \(kinds)")
        try expect(stage.buttons.accessibilityChildrenInNavigationOrder()?.count == controls.count + 1, "VoiceOver finds the headline and every one of them")
        for control in controls {
            let middle = NSPoint(x: control.rect.midX, y: control.rect.midY)
            let hit = stage.hitTest(stage.convert(middle, to: stage.superview)) as? ColosseumButton
            try expect(hit != nil && (control.kind == .agent || hit?.control?.id == control.id), "a press on \(control.id) lands on it")
        }
        controller.closeNow()
    }

    private static func anEmptyColosseumIsACamp(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        await AgentsFixtures.settle(controller)
        feed.replace(.empty)
        let quiet = await AgentsFixtures.wait { controller.stage?.buttons.agents.isEmpty == true }
        try expect(quiet && controller.feed.news.wall.mood == .calm, "with nothing running there is nobody to press")
        try expect(controller.stage?.buttons.headline.isEmpty == false, "and it says so")
        controller.closeNow()
    }

    private static func press(_ kind: ColosseumControl.Kind, of agent: String, in controller: ColosseumWindowController) throws {
        guard let control = controller.stage?.buttons.button(kind, of: agent)?.control else {
            throw SelfTestFailure("agents: \(agent) has no \(kind)")
        }
        controller.press(control)
    }

    private static func aVerbInFlightIsSentOnce(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        feed.replyDelay = .milliseconds(600)
        let controller = AgentsFixtures.controller(feed)
        await AgentsFixtures.settle(controller)
        guard let card = feed.board.needsYou.first else { throw SelfTestFailure("agents: the demo asks") }
        try press(.approve, of: card.id, in: controller)
        controller.actions.decide(card.id, ask: card.ask, allow: true)
        try expect(controller.feed.news.answers[card.id] == .sending(allow: true), "the plate says it is on its way")
        let gone = await AgentsFixtures.wait(timeout: 0.5) { controller.stage?.buttons.button(.approve, of: card.id) == nil }
        try expect(gone, "and has nothing to press meanwhile")
        let sent = await AgentsFixtures.wait { controller.feed.news.answers[card.id] == .sent(allow: true) }
        try expect(sent, "then says it was approved")
        try expect(feed.asked == ["approve:true:" + card.id], "a double press sends one answer: \(feed.asked)")
        let first = AgentAsk(kind: .approval(PermissionRequest(id: "first", sessionID: "s")), lead: "Wants to run", object: nil, options: [], since: nil)
        let second = AgentAsk(kind: .approval(PermissionRequest(id: "second", sessionID: "s")), lead: "Wants to run", object: nil, options: [], since: nil)
        feed.replyDelay = .milliseconds(100)
        controller.actions.decide(card.id, ask: first, allow: true)
        await Task.yield()
        feed.replyDelay = .milliseconds(700)
        controller.actions.decide(card.id, ask: second, allow: true)
        try? await Task.sleep(for: .milliseconds(350))
        try expect(controller.actions.phase(for: card.id, askID: second.id) == .inFlight(.approve), "a reply to one request says nothing of the next")
        controller.closeNow()
    }

    private static func aFailureSaysWhyAndCanBeTriedAgain(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        feed.replyDelay = .milliseconds(50)
        feed.reply = .failed("the machine did not answer")
        let controller = AgentsFixtures.controller(feed)
        await AgentsFixtures.settle(controller)
        guard let card = feed.board.needsYou.first else { throw SelfTestFailure("agents: the demo asks") }
        try press(.deny, of: card.id, in: controller)
        let failed = await AgentsFixtures.wait { controller.feed.news.answers[card.id] == .failed("the machine did not answer") }
        try expect(failed, "a failure says why, on the plate")
        controller.actions.decide(card.id, ask: card.ask, allow: false)
        let again = await AgentsFixtures.wait { feed.asked.count == 2 }
        try expect(again, "and can be tried again")
        controller.closeNow()
    }

    private static func aReplyThatNeedsTheChatOpensIt(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        feed.replyDelay = .milliseconds(30)
        feed.reply = .needsChat
        let controller = AgentsFixtures.controller(feed)
        var opened: [String] = []
        controller.onOpenChat = {
            opened.append($0)
            return true
        }
        await AgentsFixtures.settle(controller)
        guard let card = feed.board.needsYou.first else { throw SelfTestFailure("agents: the demo asks") }
        try press(.approve, of: card.id, in: controller)
        let didOpen = await AgentsFixtures.wait { !opened.isEmpty }
        try expect(didOpen && opened == [card.id], "needsChat opens that session's chat and nothing else")
        try expect(controller.feed.news.answers[card.id] == nil, "and the plate has nothing to say of it")
        ColosseumStyleStore.save(ColosseumStyle(approvals: .openChat))
        let asked = feed.asked.count
        let offered = await AgentsFixtures.wait { controller.stage?.buttons.button(.answer, of: card.id) != nil }
        try expect(offered && controller.stage?.buttons.button(.approve, of: card.id) == nil, "a style that opens the chat instead is followed at once")
        try press(.answer, of: card.id, in: controller)
        try expect(opened == [card.id, card.id] && feed.asked.count == asked, "and its button opens the chat and sends nothing")
        ColosseumStyleStore.save(.standard)
        controller.closeNow()
    }

    private static func stopAsksFirst(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        feed.replyDelay = .milliseconds(30)
        let controller = AgentsFixtures.controller(feed)
        var asked: [String] = []
        var proceed: (() -> Void)?
        controller.confirmStopOverride = { title, go in
            asked.append(title)
            proceed = go
        }
        await AgentsFixtures.settle(controller)
        guard let row = feed.board.working.first else { throw SelfTestFailure("agents: a working row") }
        try press(.agent, of: row.id, in: controller)
        try expect(controller.look.key == row.id, "a press on an agent looks closer at it")
        (controller.window as? ColosseumWindow)?.onStop?()
        try expect(asked == [row.title], "Command-period asks first, naming the chat")
        try expect(!feed.asked.contains { $0.hasPrefix("stop") }, "and sends nothing until the answer is yes")
        try expect(AgentsWords.stopQuestion(row.title).contains(row.title), "the question names the chat")
        proceed?()
        let stopped = await AgentsFixtures.wait { controller.actions.stopPhase(for: row.id) == .sent(.stop) }
        try expect(stopped && feed.asked.contains("stop:" + row.id), "a yes stops it, and the closer look says it was sent")
        controller.closeNow()
        try expect(!controller.look.isShown, "a closed window looks at nobody")
    }

    private static func theLongestWordsWrapWhole(_ expect: (Bool, String) throws -> Void) async throws {
        let title = String(String(repeating: "A very long title that keeps going ", count: 6).prefix(200))
        let command = String(String(repeating: "swift build -c release --product TailscodeMac && ", count: 12).prefix(600))
        for width in [1180, 460] as [CGFloat] {
            let feed = DemoFeed()
            feed.replace(AgentsFixtures.longBoard(title: title, command: command))
            let controller = AgentsFixtures.controller(feed, width: width)
            await AgentsFixtures.settle(controller)
            guard let card = feed.board.needsYou.first else { throw SelfTestFailure("agents: the long board asks") }
            let kinds = AgentsFixtures.controls(controller, of: card.id).map(\.kind)
            try expect(kinds.contains(.approve) != kinds.contains(.answer), "a command that long is either whole on the plate or has to be read first, at \(Int(width)): \(kinds)")
            try press(.agent, of: card.id, in: controller)
            let peek = await AgentsFixtures.look(controller)
            try expect(peek.askBlock.commandText == card.ask.object, "the closer look shows the whole command, word for word")
            let faults = AgentsFixtures.problems(in: peek.view, label: "closer look")
            try expect(faults.isEmpty, "and is whole itself: \(faults.prefix(2))")
            try expect(peek.texts.contains(title), "with the whole title")
            controller.closeNow()
        }
    }

    private static func anAwayMachineOffersNoAnswer(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        feed.replace(AgentsFixtures.awayBoard())
        let controller = AgentsFixtures.controller(feed)
        controller.context.lastHeard = { profile in profile == "p-away" ? Date().addingTimeInterval(-180) : nil }
        await AgentsFixtures.settle(controller)
        let away = controller.feed.news.wall.tiles.filter { $0.machine == "machine away" }
        try expect(!away.isEmpty && away.allSatisfy { !$0.state.isNeedsYou }, "a machine that stopped answering is away, never waiting: \(away.map(\.state))")
        for tile in away {
            let kinds = AgentsFixtures.controls(controller, of: tile.id).map(\.kind)
            try expect(kinds.allSatisfy { $0 == .agent }, "and offers no answer to press: \(kinds)")
        }
        controller.closeNow()
    }
}
