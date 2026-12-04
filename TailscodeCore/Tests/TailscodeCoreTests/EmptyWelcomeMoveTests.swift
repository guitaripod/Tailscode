import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Testing

@testable import TailscodeCore

@Suite("the empty window of a person whose only saved server is a former one")
struct EmptyWelcomeMoveTests {
    private func profile(_ id: String, _ backend: AgentType) -> ConnectionProfile {
        ConnectionProfile(
            id: id, name: id, backend: backend, baseURL: URL(string: "http://\(id).example.ts.net:4098")!)
    }

    private func offer(
        _ way: BridgeMoveOffer.Way, phase: BridgeMoveOffer.Phase = .offered
    ) -> BridgeMoveOffer {
        BridgeMoveOffer(id: "studio", machine: "Studio", agent: .openCode, way: way, phase: phase, canWait: false)
    }

    @Test("a former server with nothing connected waits for the move, and a stranger or a connected person does not")
    func whoWaits() {
        let former = profile("studio", .openCode)
        let bridge = profile("attic", .claudeCode)
        #expect(EmptyWelcome.waitsForTheMove(connected: [], saved: [former]))
        #expect(EmptyWelcome.waitsForTheMove(connected: DemoWorld.profiles, saved: [former] + DemoWorld.profiles))
        #expect(!EmptyWelcome.waitsForTheMove(connected: [], saved: []))
        #expect(!EmptyWelcome.waitsForTheMove(connected: [bridge], saved: [former, bridge]))
        #expect(EmptyWelcome.waitsForTheMove(connected: [], saved: [former, bridge]))
    }

    @Test("a machine that lends a terminal is one press away, with the three agents named and no line to run")
    func oneClick() {
        let welcome = EmptyWelcome.make(moving: offer(.terminal))
        #expect(welcome.title == "Move Studio to one server")
        #expect(welcome.primary?.intent == .move)
        #expect(welcome.primary?.title == "Move")
        #expect(welcome.secondary.isEmpty)
        #expect(welcome.step.title == "Studio")
        #expect(welcome.step.detail == BridgeMoveReading.formerLine)
        #expect(welcome.step.command == nil)
        #expect(welcome.step.fix == nil)
        #expect(welcome.agents.map(\.agent) == [.claudeCode, .openCode, .omp])
        #expect(welcome.moving?.id == "studio")
    }

    @Test("a machine that lends none shows the line to run, the press that copies it and the paste of the link it prints")
    func commandToRun() {
        let welcome = EmptyWelcome.make(moving: offer(.command))
        #expect(welcome.step.command == BridgeInstall.installCommand)
        #expect(welcome.step.fix?.intent == .copyCommand)
        #expect(welcome.primary?.intent == .move)
        #expect(welcome.primary?.title == "I ran it")
        #expect(welcome.secondary.map(\.intent) == [.pasteLink])
        #expect(welcome.actions.allSatisfy { !$0.help.isEmpty })
    }

    @Test("a machine whose bridge wants a password is asked for its pairing line, and the paste is the one press")
    func linkToOpen() {
        let welcome = EmptyWelcome.make(moving: offer(.link))
        #expect(welcome.step.command == BridgeMoveCommands.pair)
        #expect(welcome.primary?.intent == .pasteLink)
        #expect(welcome.secondary.isEmpty)
    }

    @Test("a move under way has nothing to press and one that failed is tried again")
    func underWayAndFailed() {
        let running = EmptyWelcome.make(moving: offer(.terminal, phase: .running(lines: ["Installing"])))
        #expect(running.title == "Moving Studio to one server")
        #expect(running.detail == "Installing")
        #expect(running.actions.isEmpty)
        #expect(running.agents.isEmpty)
        let failed = EmptyWelcome.make(
            moving: offer(.command, phase: .failed(reason: BridgeMoveReading.timedOut, lines: [])))
        #expect(failed.title == "Studio was not moved")
        #expect(failed.detail == BridgeMoveReading.timedOut)
        #expect(failed.primary?.title == "Try again")
        #expect(failed.step.command == nil)
        #expect(failed.secondary.map(\.intent) == [.pasteLink])
    }

    @Test("a bridge that cannot take the chats yet says why, with another try and nothing to run or paste")
    func bridgeNotReady() {
        let reason = BridgeMoveReading.waiting(.tooOld, agent: .openCode)
        let welcome = EmptyWelcome.make(moving: offer(.wait, phase: .failed(reason: reason, lines: [])))
        #expect(welcome.title == "Studio was not moved")
        #expect(welcome.detail == reason)
        #expect(welcome.primary?.intent == .move)
        #expect(welcome.primary?.title == "Try again")
        #expect(welcome.secondary.isEmpty)
        #expect(welcome.step.command == nil)
        #expect(welcome.agents.isEmpty)
    }

    @Test("the board's move under way stands before one only offered, and the chat list names it")
    func whichOfferStands() {
        var board = BridgeMoveBoard()
        #expect(EmptyWelcome.moving(board) == nil)
        #expect(EmptyWelcome.sidebarLine(moving: board) == nil)
        var attic = offer(.terminal)
        attic.id = "attic"
        attic.machine = "Attic"
        board.offers = [attic, offer(.terminal, phase: .running(lines: []))]
        #expect(EmptyWelcome.standingOffer(board)?.id == "studio")
        #expect(EmptyWelcome.sidebarLine(moving: board) == "Moving Studio to one server")
    }

    @Test("an offer that is all the app has stays until it is answered")
    func staysUntilAnswered() {
        #expect(MachineNews(offer(.terminal)).staysUntilAnswered)
        var patient = offer(.terminal)
        patient.canWait = true
        #expect(!MachineNews(patient).staysUntilAnswered)
        #expect(MachineNews(offer(.terminal)).secondary == nil)
    }
}
