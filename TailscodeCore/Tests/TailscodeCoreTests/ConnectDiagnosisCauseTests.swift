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

    @Test("off the tailnet, a machine on this network is told apart from one only the tailnet reaches")
    func offTailnetHomeNetwork() {
        let home = diagnose(.unreachable(""), at: "http://192.168.1.20:4098", tailnet: nil, reachability: .timedOut)
        #expect(home?.cause == .noAnswer)
        #expect(home?.fix == .retry)
        #expect(home?.detail.contains("tailnet") == false)
        let refused = diagnose(.unreachable(""), at: "http://studio.local:4098", tailnet: nil, reachability: .refused)
        #expect(refused?.cause == .refused)
        let tailnetOnly = diagnose(.unreachable(""), at: "http://100.64.1.2:4098", tailnet: nil, reachability: .timedOut)
        #expect(tailnetOnly?.cause == .offTailnet)
    }

    @Test("this computer, private ranges and .local names are reachable without a tailnet, and nothing else is")
    func reachableOffTailnet() {
        for url in [
            "http://192.168.1.20:4098", "http://10.0.0.5:4098", "http://172.20.1.1:4098", "http://studio.local:4098",
            "http://localhost:4098", "http://127.0.0.1:4098", "http://[::1]:4098",
        ] {
            #expect(address(url).isReachableOffTailnet, "\(url)")
        }
        for url in [
            "http://100.64.1.2:4098", "http://studio.tail1234.ts.net:4098", "http://studio:4098",
            "http://172.32.0.1:4098", "http://8.8.8.8:4098",
        ] {
            #expect(!address(url).isReachableOffTailnet, "\(url)")
        }
    }
}
