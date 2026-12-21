import AppKit
import CodingAgentKit
import TailscodeCore

/// What `--selftest` holds the Agents window to with no server: the arena reads the demo board and
/// gives every fighter its card, a verb in flight is off and never sent twice, Stop asks first, the
/// tower opens and closes without leaving a watch behind, the longest title and command a person can
/// make wrap whole and leave nothing ambiguous, and a machine that stopped answering offers no answer.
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
        step("theArenaReadsTheBoard")
        try await theArenaReadsTheBoard(expect)
        step("anEmptyArenaHasNoCards")
        try await anEmptyArenaHasNoCards(expect)
        step("aVerbInFlightIsOffAndSentOnce")
        try await aVerbInFlightIsOffAndSentOnce(expect)
        step("aFailureStaysInlineAndKeepsTheButtonsLive")
        try await aFailureStaysInlineAndKeepsTheButtonsLive(expect)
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
        step("theTowerOpensAndClosesWithTheWindow")
        try await theTowerOpensAndClosesWithTheWindow(expect)
        step("theRealPathApproves")
        try await theRealPathApproves(expect)
        step("theKeyboardWalksTheRoster")
        try await theKeyboardWalksTheRoster(expect)
        step("theObjectSitsUnderWhatItIsDoing")
        try await theObjectSitsUnderWhatItIsDoing(expect)
        step("aListedAgentSaysSo")
        try await aListedAgentSaysSo(expect)
        step("theShortcutOpensTheWindow")
        try await theShortcutOpensTheWindow(expect)
        step("theWatchWallDraws")
        try await theWatchWallDraws(expect)
        step("theWallGlidesToANewSize")
        try await theWallGlidesToANewSize(expect)
        step("anAskKeepsItsWholeCommandAndItsAnswers")
        try await anAskKeepsItsWholeCommandAndItsAnswers(expect)
        step("theWallObeysItsCadenceAndKeepsItsStyle")
        try await theWallObeysItsCadenceAndKeepsItsStyle(expect)
        step("aHoldDimAndGestureBehave")
        try await aHoldDimAndGestureBehave(expect)
        step("theWallPeeksAndLeaves")
        try await theWallPeeksAndLeaves(expect)
        return "\(checks) agents claims"
    }

    private static func theArenaReadsTheBoard(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        controller.startWatching()
        await AgentsFixtures.settle(controller)
        let board = feed.board
        let agents = board.needsYou.count + board.working.count + board.background.count
        let watched = board.needsYou.count
            + (board.working + board.background).filter { $0.isWatched || $0.isAway }.count
        let fighters = controller.arena.wall.tiles.count
        try expect(fighters == min(watched, AgentWall.maxTiles), "the arena reads every agent it watches as a fighter (\(fighters) of \(watched))")
        let stands = ArenaStands.seats(controller.arena.wall)
        try expect(fighters + stands.seats.count + stands.more == agents, "and every other running agent has a seat in the stands (\(fighters) + \(stands.seats.count) + \(stands.more) of \(agents))")
        try expect(controller.arena.roster.seatViews.count == stands.seats.count && !stands.seats.isEmpty, "a seat for each, after the fighters")
        let roster = await AgentsFixtures.roster(controller)
        let cards = AgentsFixtures.cards(in: controller)
        try expect(cards.count == roster.count && !cards.isEmpty, "a card for every fighter")
        try expect(cards.first?.isAsking == true, "the fighter waiting on the person stands first, asking")
        try expect(cards.first?.block.commandText == (board.needsYou.first?.ask.object ?? ""), "the command is shown word for word")
        try expect(cards.dropFirst().allSatisfy { !$0.isAsking }, "and only it asks")
        let faults = cards.flatMap { AgentsFixtures.problems(in: $0, label: "card") }
        try expect(faults.isEmpty, "the demo cards are whole: \(faults.prefix(3))")
        controller.stopWatching()
    }

    private static func anEmptyArenaHasNoCards(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        controller.startWatching()
        feed.replace(.empty)
        await AgentsFixtures.settle(controller)
        try expect(controller.arena.wall.tiles.isEmpty, "with nothing running the arena is empty")
        await AgentsFixtures.roster(controller)
        try expect(AgentsFixtures.cards(in: controller).isEmpty && controller.arena.roster.isHidden, "and its roster is gone")
        controller.stopWatching()
    }

    private static func askingCard(_ controller: AgentsWindowController) async throws -> AgentsArenaCard {
        await AgentsFixtures.roster(controller)
        guard let card = AgentsFixtures.cards(in: controller).first(where: \.isAsking) else {
            throw SelfTestFailure("agents: the arena has a card that asks")
        }
        return card
    }

    private static func aVerbInFlightIsOffAndSentOnce(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        feed.replyDelay = .milliseconds(200)
        let controller = AgentsFixtures.controller(feed)
        controller.startWatching()
        await AgentsFixtures.settle(controller)
        guard let card = feed.board.needsYou.first else { throw SelfTestFailure("agents: the demo board has a card") }
        var block = try await askingCard(controller).block
        try expect(block.buttons.allSatisfy(\.isEnabled), "a fresh card can be answered")
        (block.buttons.last as? NSButton)?.performClick(nil)
        controller.actions.decide(card.id, ask: card.ask, allow: true)
        block = try await askingCard(controller).block
        try expect(block.buttons.allSatisfy { !$0.isEnabled }, "Approve and Deny are off while the answer is out")
        try expect((block.buttons.last as? NSButton)?.title == Localized.text("Approving…"), "and the button says what it is doing")
        try await Task.sleep(for: .milliseconds(450))
        try expect(feed.asked.filter { $0.hasPrefix("approve") }.count == 1, "a double press sends one answer")
        block = try await askingCard(controller).block
        try expect((block.buttons.last as? NSButton)?.title == Localized.text("Approved"), "a sent answer shows as done, and the card stays until the board takes it away")
        try expect(block.buttons.allSatisfy { !$0.isEnabled }, "and cannot be sent again")
        controller.stopWatching()
    }

    private static func aFailureStaysInlineAndKeepsTheButtonsLive(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        feed.replyDelay = .milliseconds(50)
        feed.reply = .failed("the machine did not answer")
        let controller = AgentsFixtures.controller(feed)
        controller.startWatching()
        await AgentsFixtures.settle(controller)
        guard let card = feed.board.needsYou.first else { throw SelfTestFailure("agents: a card") }
        controller.actions.decide(card.id, ask: card.ask, allow: false)
        try await Task.sleep(for: .milliseconds(250))
        let block = try await askingCard(controller).block
        try expect(block.statusText.contains("the machine did not answer"), "a failure says why, on the card")
        try expect(block.buttons.allSatisfy(\.isEnabled), "and the buttons stay live")
        controller.stopWatching()
    }

    private static func aReplyThatNeedsTheChatOpensIt(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        feed.replyDelay = .milliseconds(30)
        feed.reply = .needsChat
        let controller = AgentsFixtures.controller(feed)
        var opened: [String] = []
        controller.onOpenChat = { opened.append($0) }
        controller.startWatching()
        await AgentsFixtures.settle(controller)
        guard let card = feed.board.needsYou.first else { throw SelfTestFailure("agents: a card") }
        controller.actions.decide(card.id, ask: card.ask, allow: true)
        try await Task.sleep(for: .milliseconds(200))
        try expect(opened == [card.id], "needsChat opens that session's chat and nothing else")
        controller.stopWatching()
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
        controller.startWatching()
        await AgentsFixtures.settle(controller)
        guard let row = feed.board.working.first else { throw SelfTestFailure("agents: a working row") }
        controller.select(key: row.id, from: .code)
        (controller.window as? AgentsWindow)?.onStop?()
        try expect(asked == [row.title], "Command-period asks first, naming the chat")
        try expect(!feed.asked.contains { $0.hasPrefix("stop") }, "and sends nothing until the answer is yes")
        try expect(AgentsWords.stopQuestion(row.title).contains(row.title), "the question names the chat")
        proceed?()
        try await Task.sleep(for: .milliseconds(200))
        try expect(feed.asked.contains("stop:" + row.id), "a yes stops it")
        try expect(controller.actions.stopPhase(for: row.id) == .sent(.stop), "and the peek says it was sent")
        controller.stopWatching()
    }

    private static func theLongestWordsWrapWhole(_ expect: (Bool, String) throws -> Void) async throws {
        let title = String(repeating: "A very long title that keeps going ", count: 6).prefix(200)
        let command = String(repeating: "swift build -c release --product TailscodeMac && ", count: 12).prefix(600)
        for width in [1180, 860] as [CGFloat] {
            let feed = DemoFeed()
            let controller = AgentsFixtures.controller(feed, width: width)
            controller.startWatching()
            feed.replace(AgentsFixtures.longBoard(title: String(title), command: String(command)))
            await AgentsFixtures.settle(controller)
            let card = try await askingCard(controller)
            let shown = card.block.commandText
            try expect(shown == feed.board.needsYou.first?.ask.object, "the card shows the whole ask, word for word, at \(Int(width))")
            try expect(shown.count >= 400, "the command is long enough to wrap (\(shown.count) characters)")
            let faults = AgentsFixtures.cards(in: controller).flatMap {
                AgentsFixtures.problems(in: $0, label: "card at \(Int(width))")
            }
            try expect(faults.isEmpty, "a 200-character title and a 600-character command sit on their cards without clipping or ambiguity: \(faults.prefix(2))")
            controller.select(key: feed.board.needsYou[0].id, from: .code)
            await AgentsFixtures.settle(controller)
            controller.peek.view.layoutSubtreeIfNeeded()
            let peekFaults = AgentsFixtures.problems(in: controller.peek.view, label: "peek at \(Int(width))")
            try expect(peekFaults.isEmpty, "the peek of the same ask is whole: \(peekFaults.prefix(2))")
            try expect(controller.peek.texts.contains(String(title)), "the peek carries the whole title")
            controller.stopWatching()
        }
    }

    private static func anAwayMachineOffersNoAnswer(_ expect: (Bool, String) throws -> Void) async throws {
        let feed = DemoFeed()
        let controller = AgentsFixtures.controller(feed)
        controller.context.lastHeard = { profile in profile == "p-away" ? Date().addingTimeInterval(-180) : nil }
        controller.startWatching()
        feed.replace(AgentsFixtures.awayBoard())
        await AgentsFixtures.settle(controller)
        let away = controller.arena.wall.tiles.filter { $0.machine == "machine away" }
        try expect(!away.isEmpty && away.allSatisfy { !$0.state.isNeedsYou }, "a machine that stopped answering is away on the wall, never waiting: \(away.map(\.state))")
        let roster = await AgentsFixtures.roster(controller)
        let cards = AgentsFixtures.cards(in: controller)
        let awayIDs = Set(away.map(\.id))
        for (card, view) in zip(roster, cards) where awayIDs.contains(card.id) {
            try expect(!view.isAsking, "and its card offers no answer to press")
        }
        controller.stopWatching()
    }
}
