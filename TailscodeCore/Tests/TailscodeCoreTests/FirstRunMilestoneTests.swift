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

    @Test("a machine saved with Claude signed out is paired, not failed")
    func signedOutIsPaired() {
        var state = walk()
        state.machine = .found(studio())
        state.connection = .saved(name: "Studio")
        state.claude = .signedOut
        #expect(FirstRunPlan.make(state).milestones == [.found, .paired])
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
