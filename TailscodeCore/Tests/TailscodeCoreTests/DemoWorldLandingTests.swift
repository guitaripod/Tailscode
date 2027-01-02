import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Demo landing")
struct DemoWorldLandingTests {
    @Test("The welcome's landing session is demo-c1")
    func landingID() {
        #expect(DemoWorld.landingSessionID == "demo-c1")
        #expect(DemoWorld.landingSessionID.hasPrefix(DemoWorld.profilePrefix))
    }

    @Test("The landing session is a turn the demo world already lists and still runs")
    func landingIsListed() async throws {
        let sessions = try await DemoWorld.claude.listSessions()
        let landing = try #require(sessions.first { $0.id == DemoWorld.landingSessionID })
        #expect(landing.agentType == .claudeCode)
        #expect(landing.isActive == true)
        #expect(!landing.title.isEmpty)
    }

    /// A demo turn stands still for as long as it is looked at, which a client reads as a dead machine
    /// on any server that cannot say itself when one died.
    @Test("No demo turn is ever taken for one whose server stopped")
    func demoServersNeverStop() {
        #expect(DemoWorld.claude.capabilities.reportsInterruptions)
        #expect(DemoWorld.openCode.capabilities.reportsInterruptions)
    }
}
