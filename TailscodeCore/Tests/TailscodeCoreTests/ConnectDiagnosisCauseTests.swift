import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private func address(_ text: String) -> HostAddress {
    HostAddress(url: URL(string: text)!, portWasInferred: false)
}

private func diagnose(
    _ outcome: ConnectionProbe.Outcome, at url: String = "http://studio.tail1234.ts.net:4098",
    tailnet: String? = "100.101.102.103", sentPassword: Bool = false,
    reachability: PortReachability.Verdict? = nil, phone: Bool = false
) -> ConnectDiagnosis? {
    ConnectDiagnosis.make(
        outcome: outcome, address: address(url), tailnetAddress: tailnet, alternatePort: nil,
        sentPassword: sentPassword, reachability: reachability, offersLocalNetworkSettings: phone)
}

@Suite("Connect diagnosis causes")
struct ConnectDiagnosisCauseTests {
    @Test("every way a setup fails names its cause")
    func causes() {
        #expect(diagnose(.ok(agentType: .claudeCode, version: nil)) == nil)
        #expect(diagnose(.authFailed(.tailnetOnly))?.cause == .tailnetOnly)
        #expect(diagnose(.authFailed(.password))?.cause == .passwordMissing)
        #expect(diagnose(.authFailed(.password), sentPassword: true)?.cause == .passwordRejected)
        #expect(diagnose(.notAnAgentServer)?.cause == .notAnAgent)
        #expect(diagnose(.notAnAgentServer, at: "https://studio.tail1234.ts.net:4098")?.cause == .https)
        #expect(diagnose(.unreachable(""), tailnet: nil)?.cause == .offTailnet)
        #expect(diagnose(.unreachable(""), reachability: .refused)?.cause == .refused)
        #expect(diagnose(.unreachable(""), reachability: .listening)?.cause == .notAnAgent)
        #expect(diagnose(.unreachable(""), reachability: .nameNotResolved)?.cause == .nameNotResolved)
        #expect(diagnose(.unreachable(""), reachability: .timedOut)?.cause == .noAnswer)
        #expect(
            diagnose(.unreachable(""), at: "http://192.168.1.20:4098", reachability: .timedOut, phone: true)?.cause
                == .localNetwork)
    }
}
