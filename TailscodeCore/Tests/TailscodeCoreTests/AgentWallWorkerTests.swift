import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let epoch = Date(timeIntervalSince1970: 1_800_000_000)

private func crewman(
    _ id: String, started: TimeInterval = 100, moved: TimeInterval = 2, tool: String? = "Read",
    todos: (Int, Int)? = nil, current: String? = nil, at now: Date = epoch
) -> SubagentSummary {
    SubagentSummary(
        id: id, title: id.capitalized, updatedAt: now.addingTimeInterval(-moved), isActive: true,
        startedAt: now.addingTimeInterval(-started), toolCount: 6, currentTool: tool,
        todosDone: todos?.0, todosTotal: todos?.1, currentTodo: current)
}

private func session(
    _ id: String = "s", crew: [SubagentSummary], work: BackgroundWork? = nil,
    permissions: [PermissionRequest] = [], at now: Date = epoch
) -> AgentSource {
    let said = ChatMessage(
        id: "u", role: .user, agentType: .claudeCode,
        parts: [MessagePart(id: "p", kind: .text("go"))], createdAt: now.addingTimeInterval(-300))
    var messages = [said]
    if !permissions.isEmpty {
        let bash = ToolCall(
            id: "b", name: "Bash", status: .pending, input: .object(["command": .string("make")]))
        messages.append(
            ChatMessage(
                id: "a", role: .assistant, agentType: .claudeCode,
                parts: [MessagePart(id: "pb", kind: .tool(bash))],
                createdAt: now.addingTimeInterval(-200), isStreaming: true))
    }
    let state = ConversationState(
        messages: messages, status: .running, pendingPermissions: permissions,
        hasLoadedTranscript: true, backgroundWork: work)
    var listing = AgentSession(
        id: id, agentType: .claudeCode, title: "Chat \(id)", createdAt: now, updatedAt: now,
        isActive: true)
    listing.backgroundWork = work
    let stamps = (0..<40).map { now.addingTimeInterval(-Double($0) * 1.4) }
    return AgentSource(
        entry: SessionEntry(
            profileID: "p1", profileName: "studio", host: "studio", backendType: .claudeCode,
            session: listing),
        facts: AgentFacts.read(state: state, agents: crew, stamps: stamps, now: now),
        reachable: true, unread: false)
}

private func wall(_ sources: [AgentSource], now: Date = epoch, previous: AgentWall? = nil) -> AgentWall {
    AgentWall.read(board: AgentBoard.read(sources: sources, now: now), hour: nil, now: now, previous: previous)
}

private func crewOf(_ wall: AgentWall, _ id: String = "s") -> [WallWorker] {
    wall.tiles.first { $0.id == "p1/" + id }?.workers ?? []
}

@Suite struct WallWorkerReadingTests {
    @Test func aSessionsSubAgentsBecomeWorkersWithTheirWordsAndTodos() throws {
        let read = wall([
            session(crew: [
                crewman("explore", started: 190, tool: "Read", todos: (4, 6), current: "reading the retry paths")
            ])
        ])
        let explore = try #require(crewOf(read).first)
        #expect(explore.id == "p1/s#explore" && explore.kind == .agent)
        #expect(explore.title == "Explore" && explore.words == "reading the retry paths")
        #expect(explore.state == .working && explore.todosDone == 4 && explore.todosTotal == 6)
        #expect(explore.toolCount == 6 && explore.startedAt == epoch.addingTimeInterval(-190))
        #expect(explore.statusWord(at: epoch) == "Working")
    }

    @Test func anAgentWithNoTodoSaysWhichToolItHasOut() throws {
        let read = wall([session(crew: [crewman("plan", tool: "Grep")])])
        #expect(crewOf(read).first?.words == "Searching the code")
        #expect(crewOf(read).first?.todosTotal == 0)
    }

    @Test func backgroundWorkIsAWorkerAndTheLongestRunningComesFirst() throws {
        let work = BackgroundWork(
            tasks: 1, task: "swift test", since: epoch.addingTimeInterval(-1320), stalled: true)
        let read = wall([session(crew: [crewman("a"), crewman("b")], work: work)])
        let line = crewOf(read)
        #expect(line.map(\.title) == ["Running the tests", "A", "B"])
        #expect(line[0].state == .background(stuck: true) && line[0].kind == .background)
        #expect(line[0].words.isEmpty && line[0].statusWord(at: epoch) == "stuck")
    }

    @Test func workingAgentsKeepTheOrderOfWhoStartedFirst() {
        let read = wall([
            session(crew: [
                crewman("late", started: 30), crewman("early", started: 300), crewman("mid", started: 90),
            ])
        ])
        #expect(crewOf(read).map(\.title) == ["Early", "Mid", "Late"])
    }

    @Test(arguments: [(89.0, false), (90.0, true), (200.0, true)])
    func anAgentTheListingHasNotSeenMoveForNinetySecondsIsQuiet(moved: Double, quiet: Bool) {
        let worker = crewOf(wall([session(crew: [crewman("t", moved: moved)])])).first
        #expect((worker?.state == .quiet(since: epoch.addingTimeInterval(-moved))) == quiet)
    }

    @Test func aQuietAgentCountsFromWhenItLastMovedAndKeepsItsPlace() {
        let read = wall([session(crew: [crewman("busy", started: 400), crewman("stalled", moved: 200)])])
        #expect(crewOf(read).map(\.title) == ["Busy", "Stalled"])
        let stalled = crewOf(read).last
        #expect(stalled?.statusWord(at: epoch) == "quiet for 3m")
    }

    @Test func anAgentThatGoesQuietStaysWhereItWasAmongTheOthers() {
        let one = wall([session(crew: [crewman("a", started: 300), crewman("b", started: 200), crewman("c", started: 100)])])
        let later = epoch.addingTimeInterval(1)
        let two = wall(
            [
                session(
                    crew: [
                        crewman("a", started: 301, at: later), crewman("b", started: 201, moved: 300, at: later),
                        crewman("c", started: 101, at: later),
                    ], at: later)
            ], now: later, previous: one)
        #expect(crewOf(two).map(\.title) == ["A", "B", "C"])
        #expect(crewOf(two)[1].state.ordinal == 1)
    }

    @Test func nothingIsCalledQuietBehindAnAsk() {
        let request = PermissionRequest(id: "perm", sessionID: "s", title: "Bash", toolName: "Bash")
        let read = wall([session(crew: [crewman("t", moved: 400)], permissions: [request])])
        #expect(crewOf(read).first?.state == .working)
    }

    @Test func aSessionNobodyWatchesFirstHandHasNoWorkersButItsListingCount() {
        var listing = AgentSession(
            id: "x", agentType: .claudeCode, title: "Elsewhere", createdAt: epoch, updatedAt: epoch,
            isActive: true)
        listing.activeAgents = 2
        listing.agentTask = "Searching the footer"
        let source = AgentSource(
            entry: SessionEntry(
                profileID: "p1", profileName: "homelab", host: "homelab", backendType: .claudeCode,
                session: listing),
            facts: nil, reachable: true, unread: false)
        let read = wall([source])
        #expect(read.tiles.isEmpty)
        #expect(read.listed.first?.agents == 2)
    }

    @Test func theWallCountsSubAgentsAndSaysSoOnlyWhenThereAreSome() {
        let work = BackgroundWork(tasks: 1, task: "swift test", since: epoch, stalled: false)
        #expect(wall([session(crew: [])]).subagentsLine == nil)
        #expect(wall([session(crew: [crewman("a")])]).subagentsLine == "one sub-agent")
        let several = wall([session(crew: [crewman("a"), crewman("b"), crewman("c")], work: work)])
        #expect(several.subagents == 3 && several.subagentsLine == "3 sub-agents")
    }
}

@Suite struct WallWorkerLifetimeTests {
    private func read(_ crew: [SubagentSummary], at now: Date, after previous: AgentWall?) -> AgentWall {
        wall([session(crew: crew, at: now)], now: now, previous: previous)
    }

    @Test func anAgentThatLeavesTheRosterCoolsForHalfAMinuteThenGoes() throws {
        let one = read([crewman("a"), crewman("b")], at: epoch, after: nil)
        let leaving = epoch.addingTimeInterval(3)
        let two = read([crewman("a", at: leaving)], at: leaving, after: one)
        let gone = try #require(crewOf(two).first { $0.title == "B" })
        #expect(gone.state.isFinished && gone.stateSince == leaving && gone.fade == 0)
        #expect(gone.statusWord(at: leaving) == "Finished")
        let later = leaving.addingTimeInterval(15)
        let three = read([crewman("a", at: later)], at: later, after: two)
        let cooling = try #require(crewOf(three).first { $0.title == "B" })
        #expect(cooling.stateSince == leaving && cooling.fade == 0.5)
        let end = leaving.addingTimeInterval(30)
        let four = read([crewman("a", at: end)], at: end, after: three)
        #expect(crewOf(four).map(\.title) == ["A"])
    }

    @Test func aFinishedWorkerCoolsInItsOwnPlace() {
        let one = read([crewman("a", started: 500), crewman("b", started: 10)], at: epoch, after: nil)
        let next = epoch.addingTimeInterval(2)
        let two = read([crewman("b", started: 12, at: next)], at: next, after: one)
        #expect(crewOf(two).map(\.title) == ["A", "B"])
        #expect(crewOf(two).map(\.state.isFinished) == [true, false])
    }

    @Test func aWorkerThatComesBackIsWorkingAgainAndNotAlsoFinished() {
        let one = read([crewman("a")], at: epoch, after: nil)
        let gap = epoch.addingTimeInterval(2)
        let two = read([], at: gap, after: one)
        let back = epoch.addingTimeInterval(4)
        let three = read([crewman("a", at: back)], at: back, after: two)
        #expect(crewOf(three).count == 1 && crewOf(three).first?.state == .working)
    }

    @Test func aSessionThatEndsTakesItsWorkersWithIt() {
        let one = read([crewman("a")], at: epoch, after: nil)
        let next = epoch.addingTimeInterval(2)
        let two = wall([], now: next, previous: one)
        #expect(two.tiles.isEmpty && two.subagents == 0)
    }

    @Test func aFinishedWorkerIsNotCountedAsRunning() {
        let one = read([crewman("a"), crewman("b")], at: epoch, after: nil)
        let next = epoch.addingTimeInterval(2)
        let two = read([crewman("a", at: next)], at: next, after: one)
        #expect(two.subagents == 1)
    }
}

@Suite struct WallWorkerDemoTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func scene(_ name: String) -> AgentWall {
        AgentDemo.wallScenes(now: now).first { $0.name == name }!.wall
    }

    @Test func theSquadSceneHasEveryWorkerState() throws {
        let squad = scene("squad")
        let fixing = try #require(squad.tiles.first { $0.title == "Fix reconnect test" })
        #expect(
            fixing.workers.map(\.state) == [
                .background(stuck: true), .quiet(since: now.addingTimeInterval(-200)), .working,
                .finished, .working,
            ])
        let finished = try #require(fixing.workers.first { $0.state.isFinished })
        #expect(finished.title == "Lint sweep" && finished.fade > 0.3 && finished.fade < 0.5)
        #expect(squad.subagents == 5)
    }

    @Test func theCrowdedSceneHasOneSessionWithACrewOfFive() throws {
        let crowded = scene("crowded")
        let busy = try #require(crowded.tiles.first { $0.title == "Fix reconnect test" })
        #expect(busy.workers.count == 5)
        #expect(busy.workers.first?.title == "Test runner")
    }
}
