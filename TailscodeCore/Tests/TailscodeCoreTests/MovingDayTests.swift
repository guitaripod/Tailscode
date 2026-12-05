import AgentTestSupport
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Synchronization
import Testing

@testable import TailscodeCore

/// The first launch after the app stopped talking to an agent's own server: the bridge that is
/// too old is updated by the move itself, every reason a machine was left is kept for the one
/// screen that shows them all, and that screen's one press never installs twice on one machine.
extension DeviceStores {
    @Suite("The moving day")
    struct MovingDayTests {
        private func world() -> MoveWorld {
            ChatRehomingTests.fresh()
            ClientFeatures.declare([], to: [])
            return MoveWorld()
        }

        private func oldBridgeAndOpencode(_ world: MoveWorld) {
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"], version: "1.44.0"), at: MoveWorld.studio, 4098)
        }

        @Test("A saved bridge too old to host the agent is offered its update, and one press updates it and moves")
        func updatesTheBridgeThenMoves() async throws {
            let world = world()
            oldBridgeAndOpencode(world)
            let asked = Mutex<[String]>([])
            world.update { bridgeID, step in
                asked.withLock { $0.append(bridgeID) }
                step("Downloading tailscode-server 1.50.0")
                step("Downloading tailscode-server 1.50.0")
                step("Restarting")
                try? await Task.sleep(for: .milliseconds(40))
                world.serve(MoveWorld.bridge(chats: ["ses_a"], version: "1.50.0"), at: MoveWorld.studio, 4098)
                return nil
            }
            let move = world.engine()
            await move.run()

            let offer = try #require(await move.board.offers.first)
            #expect(offer.id == "oc")
            #expect(offer.way == .update)
            #expect(offer.phase == .offered)
            #expect(offer.canWait)
            #expect(await move.board.stalled.isEmpty)
            let card = try #require(MachineNews.first(board: await move.board))
            #expect(card.title == "Move Studio to one server")
            #expect(card.detail.contains("needs an update before it can run opencode"))
            #expect(card.primary == "Update and move")
            #expect(card.secondary == "Not now")
            #expect(card.command == nil)

            await move.take("oc")

            #expect(asked.withLock { $0 } == ["bridge"])
            #expect(world.profiles.map(\.id) == ["bridge"])
            let board = await move.board
            #expect(board.offers.isEmpty)
            #expect(board.notices.map(\.from) == ["oc"])
            #expect(board.notices.map(\.id) == ["bridge"])
            let said = world.boards.compactMap { seen -> [String]? in
                guard case .running(let lines)? = seen.offers.first?.phase else { return nil }
                return lines
            }
            #expect(said.contains(["Downloading tailscode-server 1.50.0", "Restarting"]))
            #expect(!said.contains { $0.count > 2 })
        }

        @Test("An update the machine refuses is said in the update's own words, changes nothing, and can be tried again")
        func updateRefused() async throws {
            let world = world()
            oldBridgeAndOpencode(world)
            let refuses = Mutex(true)
            world.update { _, _ in
                if refuses.withLock({ $0 }) { return "Studio has changes nobody committed, so it was left alone." }
                world.serve(MoveWorld.bridge(chats: ["ses_a"], version: "1.50.0"), at: MoveWorld.studio, 4098)
                return nil
            }
            let move = world.engine()
            await move.run()
            await move.take("oc")

            let failed = try #require(await move.board.offers.first)
            #expect(failed.way == .update)
            #expect(failed.phase == .failed(reason: "Studio has changes nobody committed, so it was left alone.", lines: []))
            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
            #expect(MachineNews.first(board: await move.board)?.primary == "Try again")

            await move.run()
            #expect(await move.board.offers.first?.phase == failed.phase)

            refuses.withLock { $0 = false }
            await move.take("oc")
            #expect(world.profiles.map(\.id) == ["bridge"])
            #expect(await move.board.offers.isEmpty)
        }

        @Test("A bridge already holding its update until its machine is free is waited for with nothing to press, on no card")
        func busyBridgeAsksNothing() async throws {
            let world = world()
            oldBridgeAndOpencode(world)
            let pressed = Mutex(0)
            world.update(held: { _ in true }) { _, _ in
                pressed.withLock { $0 += 1 }
                return nil
            }
            let move = world.engine()
            await move.run()

            let board = await move.board
            #expect(board.isEmpty)
            #expect(MachineNews.first(board: board) == nil)
            let waiting = try #require(board.stalled.first)
            #expect(waiting.wait == .busy)
            #expect(waiting.movesByItself)
            #expect(BridgeMoveReading.title(waiting) == "Studio will move by itself")
            #expect(BridgeMoveReading.detail(waiting) == BridgeMoveReading.waiting(.busy, agent: .openCode))
            #expect(BridgeMoveReading.savedLine(board.offer(for: "oc")) == BridgeMoveReading.waiting(.busy, agent: .openCode))

            let day = MovingDay.make(servers: world.servers, board: board)
            #expect(day.rows.map(\.state) == [.waiting])
            #expect(day.rows.first?.actions.isEmpty == true)
            #expect(day.primary == MovingDay.Button(answer: .finish, title: "Continue"))
            #expect(day.secondary == nil)
            #expect(pressed.withLock { $0 } == 0)
        }

        @Test("A press the machine answers by holding the update ends as a wait, never as a move that failed")
        func pressOnABusyMachineWaits() async throws {
            let world = world()
            oldBridgeAndOpencode(world)
            let holds = Mutex(false)
            world.update(held: { _ in holds.withLock { $0 } }) { _, _ in
                holds.withLock { $0 = true }
                return nil
            }
            let move = world.engine()
            await move.run()
            #expect(await move.board.offers.map(\.way) == [.update])

            await move.take("oc")

            let board = await move.board
            #expect(board.offers.isEmpty)
            #expect(board.stalled.map(\.wait) == [.busy])
            #expect(!world.boards.contains { $0.offers.contains { if case .failed = $0.phase { true } else { false } } })
            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
        }

        @Test("A busy machine is looked at again by the move itself, and its chats follow the update with no press")
        func busyMachineMovesOnceItIsFree() async throws {
            let world = world()
            oldBridgeAndOpencode(world)
            let asked = Mutex(0)
            world.update(held: { _ in
                let count = asked.withLock { value -> Int in
                    value += 1
                    return value
                }
                guard count >= 3 else { return true }
                world.serve(MoveWorld.bridge(chats: ["ses_a"], version: "1.50.0"), at: MoveWorld.studio, 4098)
                return false
            }) { _, _ in nil }
            var environment = world.environment()
            environment.busyLook = .milliseconds(5)
            environment.pause = { try? await Task.sleep(for: $0) }
            let move = BridgeMove(environment: environment, memory: world.store)
            await move.run()
            #expect(await move.board.stalled.map(\.wait) == [.busy])

            for _ in 0..<400 where world.profiles.count > 1 {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(world.profiles.map(\.id) == ["bridge"])
            #expect(await move.board.stalled.isEmpty)
            #expect(await move.board.notices.map(\.from) == ["oc"])
            #expect(!world.boards.contains { !$0.offers.isEmpty })
        }

        @Test("A machine that stopped holding and is still too old after its restart is offered its update again")
        func busyEndsInAnOfferWhenTheUpdateWasNotEnough() async throws {
            let world = world()
            oldBridgeAndOpencode(world)
            let holds = Mutex(true)
            world.update(held: { _ in holds.withLock { $0 } }) { _, _ in nil }
            let move = world.engine()
            await move.run()
            #expect(await move.board.stalled.map(\.wait) == [.busy])

            holds.withLock { $0 = false }
            for _ in 0..<BridgeMove.settlingLooks {
                await move.run()
                #expect(await move.board.stalled.map(\.wait) == [.busy])
                #expect(await move.board.offers.isEmpty)
            }
            await move.run()
            #expect(await move.board.stalled.isEmpty)
            #expect(await move.board.offers.map(\.way) == [.update])
        }

        @Test("A too old bridge that keeps itself current is updated by the look itself, and its chats move with nothing pressed")
        func selfUpdatingBridgeMovesWithNoPress() async throws {
            let world = world()
            oldBridgeAndOpencode(world)
            let asked = Mutex<[String]>([])
            world.update(keepsItselfCurrent: true) { bridgeID, _ in
                asked.withLock { $0.append(bridgeID) }
                world.serve(MoveWorld.bridge(chats: ["ses_a"], version: "1.50.0"), at: MoveWorld.studio, 4098)
                return nil
            }
            let move = world.engine()
            await move.run()

            for _ in 0..<400 where world.profiles.count > 1 {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(world.profiles.map(\.id) == ["bridge"])
            #expect(asked.withLock { $0 } == ["bridge"])
            #expect(!world.boards.contains { $0.offers.contains { $0.phase == .offered } })
        }

        @Test("A self-updating bridge that refuses its update is offered the press with the refusal, and is not updated unasked again")
        func selfUpdatingBridgeThatRefusesIsOffered() async throws {
            let world = world()
            oldBridgeAndOpencode(world)
            let asked = Mutex(0)
            world.update(keepsItselfCurrent: true) { _, _ in
                asked.withLock { $0 += 1 }
                return "The machine has no room for the download."
            }
            let move = world.engine()
            await move.run()
            for _ in 0..<400 where asked.withLock({ $0 }) == 0 {
                try await Task.sleep(for: .milliseconds(10))
            }
            for _ in 0..<400 {
                if case .failed = await move.board.offers.first?.phase { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            let refused = try #require(await move.board.offers.first)
            #expect(refused.way == .update)
            #expect(refused.phase == .failed(reason: "The machine has no room for the download.", lines: []))

            await move.run()
            await move.run()
            try await Task.sleep(for: .milliseconds(50))
            #expect(asked.withLock { $0 } == 1)
            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
        }

        @Test("A self-updating bridge the press finds busy is waited for, and never shows an offer")
        func selfUpdatingBusyBridgeWaits() async throws {
            let world = world()
            oldBridgeAndOpencode(world)
            let holds = Mutex(false)
            world.update(held: { _ in holds.withLock { $0 } }, keepsItselfCurrent: true) { _, _ in
                holds.withLock { $0 = true }
                return nil
            }
            let move = world.engine()
            await move.run()
            for _ in 0..<400 {
                if await move.board.stalled.map(\.wait) == [.busy] { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(await move.board.stalled.map(\.wait) == [.busy])
            #expect(await move.board.offers.isEmpty)
            #expect(!world.boards.contains { $0.offers.contains { $0.phase == .offered } })
        }

        @Test("A reason said by a look is put away by Not now like any offer")
        func notNowPutsAwayAMoveThatDidNotHappen() async throws {
            let world = world()
            world.save("attic", .claudeCode, host: MoveWorld.attic, port: 4098, name: "Attic")
            world.serve(MoveWorld.bridge(chats: []), at: MoveWorld.attic, 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"], version: "1.44.0"), at: MoveWorld.studio, 4098)
            let move = world.engine()
            await move.run()
            let said = try #require(await move.board.offers.first)
            #expect(said.way == .wait)
            #expect(said.canWait)

            await move.decline("oc")
            await move.run()

            #expect(await move.board.offers.isEmpty)
            #expect(await move.board.putOff.map(\.id) == ["oc"])
            #expect(MachineNews.first(board: await move.board) == nil)
        }

        @Test("A client that cannot update a server waits for an old bridge as before")
        func noUpdateDeskWaits() async {
            let world = world()
            oldBridgeAndOpencode(world)
            let move = world.engine()
            await move.run()
            #expect(await move.board.offers.isEmpty)
            #expect(await move.board.stalled.map(\.way) == [.wait])
        }

        @Test("A reason nothing can press away is kept off the cards and on the board, for the one screen that shows every machine")
        func quietReasonsAreKept() async {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.save("far", .omp, host: "cabin", port: 4099, name: "Cabin")
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"], found: false), at: MoveWorld.studio, 4098)
            let move = world.engine()
            await move.run()

            let board = await move.board
            #expect(board.isEmpty)
            #expect(MachineNews.first(board: board) == nil)
            #expect(board.stalled.map(\.id) == ["oc", "far"])
            #expect(board.stalled.first?.phase == .failed(reason: BridgeMoveReading.waiting(.agentNotFound, agent: .openCode), lines: []))
            #expect(board.stalled.last?.phase == .failed(reason: BridgeMoveReading.waiting(.away, agent: .omp), lines: []))

            let day = MovingDay.make(servers: world.servers, board: board)
            #expect(day.rows.map(\.state) == [.waiting, .waiting])
            #expect(day.rows.map(\.title) == ["Cabin · Oh My Pi", "Studio · opencode"])
            #expect(day.primary == MovingDay.Button(answer: .finish, title: "Continue"))
            #expect(day.secondary == nil)
            #expect(day.footnote != nil)
        }

        @Test("The one press on a machine with two servers and no bridge installs once and folds the second into the first")
        func oneInstallForTwoServers() async {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.save("pi", .omp, host: MoveWorld.studio, port: 4099)
            let printed = "Installed tailscode-server 1.50.0\n\nTAILSCODE-PAIR \(MoveWorld.link().url.absoluteString)"
            world.serve(MoveWorld.ownServer(chats: ["ses_a"], installer: printed), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.ownServer(.omp, chats: ["0199"], installer: printed), at: MoveWorld.studio, 4099)
            let bridge = MockBackend(
                agentType: .claudeCode,
                sessions: [MoveWorld.chat("ses_a", .claudeCode, agent: "opencode"), MoveWorld.chat("0199", .claudeCode, agent: "omp")],
                health: ServerHealth(healthy: true, version: "1.50.0"),
                capabilities: BackendCapabilities(
                    supportsFileBrowsing: true, supportsDiffs: false, supportsPermissions: true,
                    supportsMultipleSessions: true, supportsModelSelection: true, supportsAttachments: true,
                    supportsMachineAgents: true, listsAgentSessions: true),
                machineAgents: MachineAgentsReport(
                    agents: ["opencode", "omp"].map {
                        MachineAgent(
                            id: $0, name: $0, source: "found", added: false, state: .notAdded,
                            models: [MachineAgent.Choice(id: "m", name: "M")])
                    }, brains: []))
            world.serve(bridge, at: MoveWorld.studio, 4198)
            let move = world.engine()
            await move.run()
            #expect(await move.board.offers.map(\.way) == [.terminal, .terminal])
            let before = MovingDay.make(servers: world.servers, board: await move.board)
            #expect(before.rows.map(\.state) == [.ready, .ready])
            #expect(before.primary == MovingDay.Button(answer: .moveEverything, title: "Move everything"))
            #expect(before.secondary == MovingDay.Button(answer: .later, title: "Not now"))

            await move.takeEverything()

            #expect(world.profiles.map(\.id) == ["oc"])
            #expect(world.profile("oc")?.backend == .claudeCode)
            #expect(world.profile("oc")?.baseURL.port == 4198)
            let board = await move.board
            #expect(board.offers.isEmpty)
            #expect(Set(board.notices.compactMap(\.from)) == ["oc", "pi"])
            let after = MovingDay.make(servers: world.servers, board: board)
            #expect(after.isDone)
            #expect(after.title == "Everything moved")
            #expect(after.rows.map(\.title) == ["Studio · Oh My Pi", "Studio · opencode"])
            #expect(after.primary == MovingDay.Button(answer: .finish, title: "Continue"))
            #expect(after.secondary == nil)

            await move.acknowledgeAll()
            #expect(await move.board.notices.isEmpty)
            #expect(world.kept.notices.isEmpty)
        }

        @Test("Every face of the day: what is still looked at, what one press moves, what is under way, what the person runs, what is done")
        func faces() throws {
            let looking = try #require(MovingDayFixtures.day(named: "looking"))
            #expect(looking.rows.map(\.state) == [.looking, .looking, .looking])
            #expect(looking.primary == nil)
            #expect(looking.secondary?.answer == .later)
            #expect(looking.points.count == 3)
            #expect(!looking.isDone)

            let ready = try #require(MovingDayFixtures.day(named: "ready"))
            #expect(ready.rows.map(\.title) == ["Attic · opencode", "Studio · Oh My Pi", "Studio · opencode"])
            #expect(ready.rows.map(\.state) == [.ready, .moved, .ready])
            #expect(ready.rows.map(\.isPressable) == [true, false, true])
            #expect(ready.primary?.title == "Move everything")

            let running = try #require(MovingDayFixtures.day(named: "running"))
            #expect(running.isBusy)
            #expect(running.primary == nil)
            #expect(running.secondary == nil)
            #expect(running.rows.first { $0.state == .running }?.line == "Downloading tailscode-server 1.50.0")

            let mixed = try #require(MovingDayFixtures.day(named: "mixed"))
            #expect(mixed.rows.map(\.state) == [.manual, .waiting, .moved, .failed])
            let manual = try #require(mixed.rows.first)
            #expect(manual.command == BridgeInstall.installCommand)
            #expect(manual.actions.map(\.act) == [.copyCommand, .take, .pasteLink])
            #expect(mixed.primary == MovingDay.Button(answer: .moveEverything, title: "Try again"))
            #expect(mixed.secondary?.answer == .later)

            let done = try #require(MovingDayFixtures.day(named: "done"))
            #expect(done.isDone)
            #expect(done.rows.count == 3)
            #expect(done.primary?.answer == .finish)

            #expect(MovingDayFixtures.names.allSatisfy { MovingDayFixtures.day(named: $0) != nil })
            #expect(MovingDayFixtures.day(named: "nothing") == nil)
        }

        @Test("A row the person runs a line for that did not work offers another try of its own")
        func manualRetry() {
            var board = BridgeMoveBoard()
            board.offers = [
                BridgeMoveOffer(
                    id: "oc", machine: "Studio", agent: .openCode, way: .command,
                    phase: .failed(reason: BridgeMoveReading.notAnswering, lines: []))
            ]
            let day = MovingDay.make(servers: [], board: board)
            #expect(day.rows.first?.state == .failed)
            #expect(day.rows.first?.actions == [MovingDay.RowAction(act: .take, title: "Try again")])
            #expect(day.rows.first?.isPressable == false)
            #expect(day.primary?.answer == .finish)
        }

        @Test("The screen is owed once: at a launch that finds a former server in use, until it is closed")
        func owedOnce() async throws {
            let suite = "moving-day-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            let moveDesk = BridgeMoveDesk()
            let desk = MovingDayDesk(move: moveDesk, defaults: defaults)
            #expect(!desk.isDue(servers: world.servers))

            world.save("rest", .omp, host: MoveWorld.attic, port: 4099, resting: true)
            #expect(!desk.isDue(servers: world.servers))

            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            #expect(desk.isDue(servers: world.servers))
            #expect(desk.day(servers: world.servers).rows.map(\.state) == [.looking])

            moveDesk.start(world.environment(), profiles: world.profiles, memory: world.store)
            _ = await MoveWorld.wait { moveDesk.board.notices.isEmpty ? nil : true }
            let day = desk.day(servers: world.servers)
            #expect(day.isDone)
            #expect(desk.isDue(servers: world.servers) == false)

            #expect(!desk.press(.moveEverything))
            #expect(desk.press(.finish))
            _ = await MoveWorld.wait { moveDesk.board.notices.isEmpty ? true : nil }
            #expect(moveDesk.board.notices.isEmpty)
            #expect(defaults.bool(forKey: MovingDayDesk.seenKey))
            world.save("late", .openCode, host: MoveWorld.attic, port: 4096)
            #expect(!desk.isDue(servers: world.servers))
        }

        @Test("A desk stood on a fixture is owed whatever is saved, and closing it remembers nothing")
        func staged() throws {
            let suite = "moving-day-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let desk = MovingDayDesk(move: BridgeMoveDesk(), defaults: defaults)
            let day = try #require(MovingDayFixtures.day(named: "ready"))
            desk.stand(on: day)
            #expect(desk.isDue(servers: []))
            #expect(desk.day(servers: []) == day)
            #expect(desk.press(.later))
            #expect(!defaults.bool(forKey: MovingDayDesk.seenKey))
        }

        @Test("The move reads an update's end from what the update desk wrote down")
        func updateEndings() {
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let readings = UpdateFixtures.readings(now: now)
            let current = readings.first { if case .current = $0.verdict { return true } else { return false } }
            let working = readings.first { $0.verdict.isBusy }
            let failed = readings.first { if case .failed = $0.verdict { return true } else { return false } }
            #expect(current != nil && working != nil && failed != nil)
            #expect(BridgeMoveUpdating.refusal(of: current) == nil)
            #expect(BridgeMoveUpdating.refusal(of: failed)?.isEmpty == false)
            #expect(BridgeMoveUpdating.refusal(of: working)?.isEmpty == false)
            #expect(BridgeMoveUpdating.refusal(of: nil) == "The server did not say how its update went.")
            #expect(BridgeMoveUpdating.activity(of: working)?.isEmpty == false)
            #expect(BridgeMoveUpdating.activity(of: current) == nil)
        }
    }
}
