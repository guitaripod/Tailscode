import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct ColosseumNewsTests {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    @Test func nobodyIsAnnouncedOnTheFirstReadingAndEachAskOnce() {
        var news = ColosseumNews()
        news.board = AgentDemo.board(now: now)
        #expect(news.read(now: now).isEmpty)
        news.board = .empty
        #expect(news.read(now: now + 1).isEmpty)
        news.board = AgentDemo.board(now: now)
        let asked = news.read(now: now + 2)
        #expect(asked.map(\.id) == news.board.needsYou.map(\.id))
        #expect(news.read(now: now + 3).isEmpty)
    }

    @Test func nothingIsSaidToBeQuietBeforeAnybodyHasAnswered() {
        var news = ColosseumNews()
        news.isHeard = false
        news.read(now: now)
        #expect(news.wall.calm == nil && news.wall.tiles.isEmpty)
        #expect(news.wall.headline != AgentWall.empty.headline)
        news.isHeard = true
        news.read(now: now)
        #expect(news.wall.calm != nil && news.wall.headline == AgentWall.empty.headline)
    }

    @Test func onlyWhatNoRuleCouldReadIsSaidByTheModel() {
        let odd = "./deploy-edge --region eu", now = now
        var news = ColosseumNews()
        news.board = AgentDemo.colosseumBoard(now: now, beat: 6)
        news.says = { command, _ in command == odd ? "Deploying to the edge" : nil }
        news.read(now: now)
        let plain = news.wall.tiles.map(\.words)
        news.says = { _, _ in "Something else" }
        news.read(now: now + 1)
        for (tile, words) in zip(news.wall.tiles, plain) {
            #expect(tile.words == (tile.rewritable == nil ? words : "Something else"), "\(tile.title)")
        }
        news.says = nil
        news.read(now: now + 2)
        #expect(news.wall.tiles.map(\.words) == plain)
    }

    /// Whose command it is decides which model may read it.
    @Test func theModelIsToldWhichMachineACommandRunsOn() {
        var news = ColosseumNews()
        news.board = AgentBoard.read(sources: ["studio", "attic"].map(deploying), now: now)
        news.says = { command, machine in "\(machine): \(command)" }
        news.read(now: now)
        #expect(Set(news.wall.tiles.map(\.words)) == ["studio: ./deploy-edge", "attic: ./deploy-edge"])
    }

    private func deploying(on machine: String) -> AgentSource {
        let call = ToolCall(id: "c", name: "Bash", status: .running, input: .object(["command": .string("./deploy-edge")]))
        let turn = ChatMessage(
            id: "a", role: .assistant, agentType: .claudeCode, parts: [MessagePart(id: "p", kind: .tool(call))],
            createdAt: now.addingTimeInterval(-60), isStreaming: true)
        let state = ConversationState(messages: [turn], status: .running, hasLoadedTranscript: true)
        let session = AgentSession(
            id: machine + "-chat", agentType: .claudeCode, title: "Edge deploy", createdAt: now.addingTimeInterval(-120),
            updatedAt: now, isActive: true)
        return AgentSource(
            entry: SessionEntry(
                profileID: machine, profileName: machine, host: machine, backendType: .claudeCode, session: session),
            facts: AgentFacts.read(state: state, agents: [], seen: [:], stamps: [], now: now), reachable: true,
            unread: false)
    }

    @Test func everyFighterOfTheDemoHasAChatToOpen() async throws {
        var chats: Set<String> = []
        for backend in DemoWorld.profiles.compactMap({ DemoWorld.backend(for: $0.id) }) { chats.formUnion(try await backend.listSessions().map(\.id)) }
        let tiles = AgentDemo.colosseumWall(now: Date(), beat: 0).tiles
        let opened = tiles.compactMap { $0.id.split(separator: "/").last.flatMap { AgentDemo.chat(behind: String($0)) } }
        #expect(tiles.count == 6 && Set(opened).count == 6 && chats.isSuperset(of: opened), "\(opened)")
        #expect(AgentDemo.chat(behind: "0b2f6a1e") == nil)
    }

    @Test("an agent of the demo goes on as soon as it is answered, and never does what it was refused", arguments: [true, false])
    func theDemoTakesAnAnswer(allow: Bool) async throws {
        let war = AgentDemoWar(since: Date().addingTimeInterval(-250), pace: 100)
        let key = AgentDemo.studio + "/opus-0"
        func now() async throws -> AgentFacts {
            var facts = war.facts(key).makeAsyncIterator()
            return try #require(await facts.next() ?? nil)
        }
        #expect(try await now().phase == .needsYou)
        war.answer(AgentDemo.studio + "/fable-0", allow: true)
        #expect(try await now().phase == .needsYou, "an answer is nobody else's")
        war.answer(key, allow: allow)
        let after = try await now()
        #expect(after.phase == .working && after.ask == nil)
        #expect(after.steps.contains { "\($0)".contains("gh run watch") } == allow, "\(after.steps)")
    }

    @Test func everySettingCanBeChosenAndIsReadBack() {
        for setting in ColosseumSetting.allCases {
            let count = setting.choices.isEmpty ? 2 : setting.choices.count
            for index in 0..<count {
                let style = setting.choosing(index, in: .standard)
                #expect(setting.chosen(in: style) == index, "\(setting) \(index)")
                #expect(!setting.value(in: style).isEmpty)
                #expect(ColosseumStyle.decoded(style.encoded()) == style)
            }
            #expect(setting.choosing(99, in: .standard) == .standard)
        }
        #expect(ColosseumSetting.Group.allCases.flatMap(\.settings) == ColosseumSetting.allCases)
        #expect(ColosseumSetting.room.choices.count == ColosseumRoom.allCases.count)
        #expect(ColosseumRoom.allCases.allSatisfy { ColosseumSetting.room.value(in: ColosseumStyle(room: $0)) == $0.title })
    }

    @Test func aFingerCarriesTheGlobeAndLetsGoOfItWithoutAStep() {
        let screen = ColosseumScreen(width: 390, height: 844, scale: 3)
        let orb = ColosseumRect(x: 340, y: 60, width: 36, height: 36)
        var passage = ColosseumPassage()
        passage.enter(from: orb, at: 10)
        #expect(passage.isOpen(at: 12))
        passage.hold(0.5, aside: ColosseumPoint(x: -60, y: 140), at: 12)
        let held = passage.iris(at: 12, on: screen)
        passage.release(opening: false, speed: -1, flung: ColosseumPoint(x: 0, y: 400), at: 12)
        let freed = passage.iris(at: 12.0001, on: screen)
        #expect(abs(held.center.x - freed.center.x) < 0.5 && abs(held.center.y - freed.center.y) < 0.5)
        #expect(abs(held.radius - freed.radius) < 0.5)
        #expect(!passage.isClosed(at: 12.1) && passage.isClosed(at: 12.8))
        let home = passage.iris(at: 12.8, on: screen)
        #expect(abs(home.center.x - orb.midX) < 6 && abs(home.center.y - orb.midY) < 6 && home.radius < 26)
    }

    @Test func theWayOutIsShortAndTheWayInEndsAllTheWayOpen() {
        var passage = ColosseumPassage()
        #expect(passage.isClosed(at: 0))
        passage.enter(from: nil, at: 1)
        #expect(!passage.isClosed(at: 1.1) && !passage.isOpen(at: 1.1))
        #expect(passage.isOpen(at: 2.4))
        passage.leave(to: nil, at: 5)
        #expect(passage.isClosed(at: 5.56), "gone in about half a second")
        passage.enter(from: nil, at: 5.6)
        #expect(passage.opens && passage.openness(at: 6.2) > 0.9)
    }
}
