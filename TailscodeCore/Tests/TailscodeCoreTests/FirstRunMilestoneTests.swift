import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private func walk(_ platform: FirstRunPlatform = .iPhone) -> FirstRunState {
    var state = FirstRunState(platform: platform)
    state.tailscale = .up(address: "100.101.102.103")
    return state
}

private func studio() -> FirstRunState.Found {
    FirstRunState.Found(
        agent: .claudeCode, version: "1.14.0", url: URL(string: "http://studio.tail1234.ts.net:4098")!, label: "Studio")
}

private func refused() throws -> ConnectDiagnosis {
    try #require(
        ConnectDiagnosis.make(
            outcome: .unreachable(""), address: HostAddress(url: URL(string: "http://studio:4098")!, portWasInferred: false),
            tailnetAddress: "100.1.1.1", alternatePort: nil, sentPassword: false, reachability: .refused))
}

@Suite("First run milestones")
struct FirstRunMilestoneTests {
    @Test("a walk that has not reached a machine has reached nothing, on every client")
    func nothingYet() {
        for platform in FirstRunPlatform.allCases {
            #expect(FirstRunPlan.make(walk(platform)).milestones.isEmpty)
        }
        var looking = walk()
        looking.machine = .looking(label: "studio")
        #expect(FirstRunPlan.make(looking).milestones.isEmpty)
    }

    @Test("a machine reached is found and not yet paired")
    func found() {
        var state = walk()
        state.machine = .found(studio())
        #expect(FirstRunPlan.make(state).milestones == [.found])
    }

    @Test("a machine saved is found and paired")
    func paired() {
        var state = walk()
        state.machine = .found(studio())
        state.connection = .saved(name: "Studio")
        #expect(FirstRunPlan.make(state).milestones == [.found, .paired])
        state.finished = true
        #expect(FirstRunPlan.make(state).milestones == [.found, .paired])
    }

    @Test("a machine that turned the walk down, or a save that failed, is a failure")
    func failed() throws {
        var machine = walk()
        machine.way = .paste
        machine.typed = "studio"
        machine.machine = .failed(try refused())
        #expect(FirstRunPlan.make(machine).milestones == [.failed])

        var connection = walk()
        connection.machine = .found(studio())
        connection.connection = .failed(try refused())
        #expect(FirstRunPlan.make(connection).milestones.contains(.failed))
        #expect(!FirstRunPlan.make(connection).milestones.contains(.paired))
    }

    @Test("a machine saved with Claude signed out is paired and waits on the sign-in, not failed")
    func signedOutIsPaired() {
        var state = walk()
        state.machine = .found(studio())
        state.connection = .saved(name: "Studio")
        state.claude = .signedOut
        #expect(FirstRunPlan.make(state).milestones == [.found, .paired, .agentSignedOut])
        state.claude = .signedIn(account: "me")
        #expect(FirstRunPlan.make(state).milestones == [.found, .paired, .agentReady])
    }

    @Test("a saved machine's agent is ready, missing, or not yet known while it is read or added")
    func agentStanding() {
        var state = walk()
        state.machine = .found(studio())
        state.connection = .saved(name: "Studio")
        state.claude = .checking
        #expect(FirstRunPlan.make(state).milestones == [.found, .paired])
        state.claude = .cannotSay
        #expect(FirstRunPlan.make(state).milestones.contains(.agentReady))
        state.claude = .absent
        #expect(FirstRunPlan.make(state).milestones == [.found, .paired, .agentMissing])
        let codex = MachineAgent(id: "codex", name: "Codex", source: "found", added: false, state: .notAdded)
        state.hosted = [FirstRunState.Hosted(agent: codex, isBeingAdded: true)]
        #expect(FirstRunPlan.make(state).milestones == [.found, .paired])
        var added = codex
        added.added = true
        added.state = .ready
        state.hosted = [FirstRunState.Hosted(agent: added)]
        #expect(FirstRunPlan.make(state).milestones == [.found, .paired, .agentReady])
    }

    @Test("a device off the tailnet during the walk is counted, and so is joining it")
    func tailnetMissingThenJoined() {
        var state = walk()
        state.tailscale = .daemonDown
        state.tailnetWasMissing = true
        #expect(FirstRunPlan.make(state).milestones == [.tailnetMissing])
        state.tailscale = .up(address: "100.101.102.103")
        #expect(FirstRunPlan.make(state).milestones == [.tailnetMissing, .tailnetJoined])
        #expect(FirstRunPlan.make(walk()).milestones.isEmpty)
    }

    @Test("a failure found by a probe made while the person paused typing is no failed pairing")
    func typingFailureIsNotCounted() throws {
        var state = walk()
        state.way = .paste
        state.typed = "stud"
        state.machine = .failed(try refused())
        state.machineFailureIsSettled = false
        #expect(FirstRunPlan.make(state).milestones.isEmpty)
        #expect(FirstRunPlan.make(state).failure == nil)
        state.machineFailureIsSettled = true
        #expect(FirstRunPlan.make(state).milestones == [.failed])
    }

    @Test("the plan names why the walk fails, and nothing once it does not")
    func failureCause() throws {
        var state = walk()
        #expect(FirstRunPlan.make(state).failure == nil)
        state.machine = .failed(try refused())
        #expect(FirstRunPlan.make(state).failure == .refused)
        state.machine = .found(studio())
        state.connection = .failed(ConnectDiagnosis.offTailnet(deviceName: "This iPhone"))
        #expect(FirstRunPlan.make(state).failure == .offTailnet)
    }

    @Test("Tailscale down on a computer is not a pairing that failed")
    func tailscaleIsNotThePairing() {
        var state = walk(.mac)
        state.tailscale = .daemonDown
        #expect(!FirstRunPlan.make(state).milestones.contains(.failed))
    }

    @Test("opening a machine this device already had is no pairing")
    func existingIsNoPairing() {
        var state = walk()
        state.machine = .found(studio())
        state.connection = .saved(name: "Studio")
        state.finished = true
        state.outcome = .openExisting(profileID: "studio")
        #expect(!FirstRunPlan.make(state).milestones.contains(.paired))
    }
}
