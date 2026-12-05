import AgentTestSupport
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Testing

@testable import TailscodeCore

/// What follows a move on the machine itself: the agent's own server is turned off there, and a
/// second device of the same person still moves with nothing to run on the machine.
extension DeviceStores {
    @Suite("After the move: the former server is turned off, and a later device needs nothing of it")
    struct FormerServerRetirementTests {
        private func world() -> MoveWorld {
            ChatRehomingTests.fresh()
            ClientFeatures.declare([], to: [])
            return MoveWorld()
        }

        /// A bridge and opencode saved for one machine, the bridge able to say what opencode's
        /// own service is doing there.
        private func folding(_ state: FormerServerState?, agent: AgentType = .openCode) -> (MoveWorld, MockBackend) {
            let world = world()
            let hosted = agent.hostedID ?? "opencode"
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098, password: "bridge-key")
            world.save("own", agent, host: MoveWorld.studioAddress, port: 4096, name: "studio own")
            let bridge = MoveWorld.bridge(agent: hosted, chats: ["ses_a"])
            if let state { bridge.hold(formerServer: state, of: hosted) }
            world.serve(bridge, at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(agent, chats: ["ses_a"]), at: MoveWorld.studioAddress, 4096)
            return (world, bridge)
        }

        @Test("A folded opencode server is turned off on its machine, and the notice says so")
        func turnsOffAfterAFold() async throws {
            let (world, bridge) = folding(.running)
            let move = world.engine()
            await move.run()

            #expect(world.profiles.map(\.id) == ["bridge"])
            #expect(bridge.formerServerRetirements == ["opencode"])
            #expect(bridge.formerServer(of: "opencode") == .off)
            let notice = try #require(await move.board.notices.first)
            #expect(notice.retired == true)
            #expect(world.kept.owed.isEmpty)
            #expect(BridgeMoveReading.moved(notice).contains("old server is turned off"))
            #expect(BridgeMoveReading.detail(notice).contains("old server is turned off"))
            let day = MovingDay.make(servers: world.servers, board: await move.board)
            #expect(day.rows.first?.line == BridgeMoveReading.moved(notice))
        }

        @Test("omp-bridge is turned off the same way once Oh My Pi's chats are on the bridge")
        func turnsOffOmpBridge() async throws {
            let (world, bridge) = folding(.running, agent: .omp)
            await world.engine().run()
            #expect(bridge.formerServerRetirements == ["omp"])
            #expect(bridge.formerServer(of: "omp") == .off)
        }

        @Test("A bridge that cannot turn it off yet is asked again on a later look, and the notice is completed then")
        func owesWhatAnOlderBridgeCannotDo() async throws {
            let (world, bridge) = folding(nil)
            let move = world.engine()
            await move.run()

            let first = try #require(await move.board.notices.first)
            #expect(first.retired == nil)
            #expect(!BridgeMoveReading.moved(first).contains("turned off"))
            #expect(world.kept.owed.map(\.bridge) == ["bridge"])
            #expect(world.kept.owed.map(\.agent) == ["opencode"])
            #expect(world.kept.owed.map(\.from) == ["own"])

            bridge.hold(formerServer: .running, of: "opencode")
            await move.run()

            #expect(bridge.formerServer(of: "opencode") == .off)
            #expect(world.kept.owed.isEmpty)
            #expect(await move.board.notices.first?.retired == true)
            let asked = bridge.formerServerRetirements.count
            await move.run()
            #expect(bridge.formerServerRetirements.count == asked)
        }

        @Test("A server in the middle of a turn is left up, and the notice is completed once the bridge has turned it off")
        func waitsOutATurnInFlight() async throws {
            let (world, bridge) = folding(.busy)
            let move = world.engine()
            await move.run()

            #expect(world.profiles.map(\.id) == ["bridge"])
            #expect(bridge.formerServer(of: "opencode") == .busy)
            let first = try #require(await move.board.notices.first)
            #expect(first.retired == nil)
            #expect(!BridgeMoveReading.moved(first).contains("turned off"))
            #expect(world.kept.owed.map(\.agent) == ["opencode"])

            await move.run()
            #expect(world.kept.owed.count == 1)
            #expect(await move.board.notices.first?.retired == nil)

            bridge.hold(formerServer: .off, of: "opencode")
            await move.run()
            #expect(world.kept.owed.isEmpty)
            #expect(await move.board.notices.first?.retired == true)
        }

        @Test("What is owed survives a launch")
        func owedAcrossLaunches() async throws {
            let (world, bridge) = folding(nil)
            await world.engine().run()
            bridge.hold(formerServer: .running, of: "opencode")

            let relaunched = world.engine()
            await relaunched.run()

            #expect(bridge.formerServer(of: "opencode") == .off)
            #expect(world.kept.owed.isEmpty)
            #expect(await relaunched.board.notices.first?.retired == true)
        }

        @Test(
            "A server its owner set up themselves, and a machine with no such service, are settled with nothing said",
            arguments: [FormerServerState.kept, .absent])
        func settledWithoutAWord(state: FormerServerState) async throws {
            let (world, bridge) = folding(state)
            let move = world.engine()
            await move.run()
            #expect(bridge.formerServer(of: "opencode") == state)
            #expect(world.kept.owed.isEmpty)
            #expect(await move.board.notices.first?.retired == nil)
        }

        @Test("A debt is let go after a month, and when its bridge is no longer saved")
        func debtsEnd() async throws {
            let (world, bridge) = folding(nil)
            let move = world.engine()
            await move.run()
            #expect(world.kept.owed.count == 1)
            world.advance(days: 31)
            await move.run()
            #expect(world.kept.owed.isEmpty)
            bridge.hold(formerServer: .running, of: "opencode")
            await move.run()
            #expect(bridge.formerServer(of: "opencode") == .running)

            let (other, _) = folding(nil)
            let second = other.engine()
            await second.run()
            #expect(other.kept.owed.count == 1)
            try await other.environment().remove("bridge", "bridge")
            await second.run()
            #expect(other.kept.owed.isEmpty)
        }

        @Test("A move that did not happen turns nothing off")
        func nothingWithoutAMove() async throws {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.studio, port: 4098)
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            let bridge = MoveWorld.bridge(chats: ["ses_other"])
            bridge.hold(formerServer: .running, of: "opencode")
            world.serve(bridge, at: MoveWorld.studio, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a", "ses_b"]), at: MoveWorld.studio, 4096)
            await world.engine().run()
            #expect(world.profiles.map(\.id) == ["bridge", "oc"])
            #expect(bridge.formerServerRetirements.isEmpty)
            #expect(bridge.formerServer(of: "opencode") == .running)
        }

        @Test("Not now leaves the old server running")
        func declinedKeepsItRunning() async throws {
            let world = world()
            world.save("bridge", .claudeCode, host: MoveWorld.attic, port: 4098, name: "Attic")
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096)
            world.serve(MoveWorld.bridge(chats: []), at: MoveWorld.attic, 4098)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            let installed = MoveWorld.bridge(chats: ["ses_a"])
            installed.hold(formerServer: .running, of: "opencode")
            let move = world.engine()
            await move.run()
            await move.decline("oc")
            await move.run()
            #expect(installed.formerServerRetirements.isEmpty)
            #expect(world.profile("oc")?.backend == .openCode)
        }

        @Test("An install through the old server's terminal ends with that old server turned off")
        func turnsOffAfterAnInstall() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096, password: "opencode-key")
            let printed = "Installed tailscode-server 1.51.0\n\nTAILSCODE-PAIR \(MoveWorld.link().url.absoluteString)"
            world.serve(MoveWorld.ownServer(chats: ["ses_a"], installer: printed), at: MoveWorld.studio, 4096)
            let bridge = MoveWorld.bridge(chats: ["ses_a"])
            bridge.hold(formerServer: .running, of: "opencode")
            world.serve(bridge, at: MoveWorld.studio, 4198)
            let move = world.engine()
            await move.run()
            #expect(bridge.formerServerRetirements.isEmpty)

            await move.take("oc")

            #expect(world.profile("oc")?.backend == .claudeCode)
            #expect(bridge.formerServer(of: "opencode") == .off)
            let notice = try #require(await MoveWorld.wait { world.kept.notices.first })
            #expect(notice.retired == true)
        }

        @Test("A second device: the old server is already off and the bridge wants a password, and the old server's password lets it in")
        func aLaterDeviceIsLetInByItsFormerPassword() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096, password: "opencode-key")
            let bridge = MoveWorld.bridge(added: true, state: .ready, chats: ["ses_a"])
            bridge.hold(formerServer: .off, of: "opencode")
            world.serve(bridge, at: MoveWorld.studio, 4098)
            world.lock(
                MoveWorld.studio, 4098, with: "bridge-key",
                door: MoveWorld.door(key: "bridge-key", forFormerPassword: "opencode-key"))
            DraftStore.record("half a thought", for: .chat(profileID: "oc", sessionID: "ses_a"))

            let move = world.engine()
            await move.run()

            let now = try #require(world.profile("oc"))
            #expect(now.backend == .claudeCode)
            #expect(now.baseURL.port == 4098)
            #expect(world.password("oc") == "bridge-key")
            #expect(DraftStore.text(for: .chat(profileID: "oc", sessionID: "ses_a")) == "half a thought")
            let board = await move.board
            #expect(board.offers.isEmpty)
            #expect(board.notices.map(\.agent) == [.openCode])
            #expect(world.kept.owed.isEmpty)
        }

        @Test("The old server still up and lending a terminal: the former password moves the entry with nothing pressed")
        func theFormerPasswordComesBeforeAnyOffer() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096, password: "opencode-key")
            world.serve(MoveWorld.ownServer(chats: ["ses_a"]), at: MoveWorld.studio, 4096)
            let bridge = MoveWorld.bridge(chats: ["ses_a"])
            bridge.hold(formerServer: .running, of: "opencode")
            world.serve(bridge, at: MoveWorld.studio, 4098)
            world.lock(
                MoveWorld.studio, 4098, with: "bridge-key",
                door: MoveWorld.door(key: "bridge-key", forFormerPassword: "opencode-key"))

            let move = world.engine()
            await move.run()

            #expect(world.profile("oc")?.backend == .claudeCode)
            #expect(world.password("oc") == "bridge-key")
            #expect(await move.board.offers.isEmpty)
            #expect(bridge.formerServer(of: "opencode") == .off)
        }

        @Test(
            "A device that holds another password, or none, is offered the pairing link as before",
            arguments: ["not-the-password", nil] as [String?])
        func aWrongFormerPasswordIsNoKey(held: String?) async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096, password: held)
            world.serve(MoveWorld.ownServer(chats: ["ses_a"], terminal: false), at: MoveWorld.studio, 4096)
            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            world.lock(
                MoveWorld.studio, 4098, with: "bridge-key",
                door: MoveWorld.door(key: "bridge-key", forFormerPassword: "opencode-key"))

            let move = world.engine()
            await move.run()

            let offer = try #require(await move.board.offers.first)
            #expect(offer.way == .link)
            #expect(world.profile("oc")?.backend == .openCode)
            #expect(world.password("oc") == held)
        }

        @Test("I ran it, on a machine whose new bridge wants a password: the former password moves the entry and no link is asked for")
        func iRanItNeedsNoLink() async throws {
            let world = world()
            world.save("oc", .openCode, host: MoveWorld.studio, port: 4096, password: "opencode-key")
            world.serve(MoveWorld.ownServer(chats: ["ses_a"], terminal: false), at: MoveWorld.studio, 4096)
            let move = world.engine()
            await move.run()
            #expect(await move.board.offers.first?.way == .command)

            world.serve(MoveWorld.bridge(chats: ["ses_a"]), at: MoveWorld.studio, 4098)
            world.lock(
                MoveWorld.studio, 4098, with: "fresh-key",
                door: MoveWorld.door(key: "fresh-key", forFormerPassword: "opencode-key"))
            await move.take("oc")

            #expect(world.profile("oc")?.backend == .claudeCode)
            #expect(world.password("oc") == "fresh-key")
            #expect(await MoveWorld.wait { world.kept.notices.first } != nil)
        }

        @Test("What an earlier version remembered, with no debts in it, is read whole")
        func readsAnEarlierMemory() throws {
            let saved = """
                {"declined":{"oc":790000000},"notices":[{"id":"bridge","machine":"Studio","agent":"openCode","from":"oc"}]}
                """
            let memory = try JSONDecoder().decode(BridgeMoveMemory.self, from: Data(saved.utf8))
            #expect(memory.declined.keys.sorted() == ["oc"])
            #expect(memory.notices == [BridgeMoveNotice(id: "bridge", machine: "Studio", agent: .openCode, from: "oc")])
            #expect(memory.owed.isEmpty)
            var next = memory
            next.owed = [BridgeMoveDebt(bridge: "bridge", agent: "omp", from: "pi", since: Date(timeIntervalSince1970: 1_800_000_000))]
            next.notices[0].retired = true
            let again = try JSONDecoder().decode(BridgeMoveMemory.self, from: try JSONEncoder().encode(next))
            #expect(again == next)
        }
    }
}
