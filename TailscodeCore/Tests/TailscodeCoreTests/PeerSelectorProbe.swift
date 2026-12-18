import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct PeerSelectorProbe {
    struct Row: Decodable { let id: String; let name: String; let provider: String; let providerName: String; let refusal: ModelRefusal? }

    static func load(_ path: String) -> [ModelInfo] {
        guard let data = FileManager.default.contents(atPath: path),
            let rows = try? JSONDecoder().decode([Row].self, from: data)
        else { return [] }
        return rows.map { ModelInfo(id: $0.id, name: $0.name, providerID: $0.provider, agentName: $0.providerName, refusal: $0.refusal) }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["PEER_PROBE"] != nil)) func probe() {
        let base = ProcessInfo.processInfo.environment["PEER_PROBE"]!
        let mac = Self.load(base + "/mac-models.json")
        let arch = Self.load(base + "/arch-models.json")
        let servers = [
            PeerServerCatalog(server: PeerServerRef(id: "mac", name: "macbook"), models: mac, takesCalls: true),
            PeerServerCatalog(server: PeerServerRef(id: "arch", name: "arch", address: "http://arch:4098"), models: arch, takesCalls: true),
        ]
        let clock = ContinuousClock()
        var list: [PeerCandidate] = []
        let built = clock.measure { list = PeerCandidates.list(party: [], servers: servers, lead: nil) }
        var worst = Duration.zero
        var total = Duration.zero
        var count = 0
        for query in ["g", "gl", "glm", "q", "qw", "qwen", "k", "ki", "kim", "kimi", "d", "de", "dee", "deep", "o", "op", "opu", "opus", "s", "so", "son"] {
            let spent = clock.measure { _ = PeerMention.answer(query, in: list) }
            worst = max(worst, spent)
            total += spent
            count += 1
        }
        print("PROBE candidates=\(list.count) build=\(built) keystroke worst=\(worst) mean=\(total / count)")
        for query in ["glm", "qwen", "kimi", "deep", "grok"] {
            print("PROBE @\(query): " + PeerMention.answer(query, in: list).models.map { "\($0.candidate.title) [\($0.candidate.detail)]" }.joined(separator: " | "))
        }
    }
}
