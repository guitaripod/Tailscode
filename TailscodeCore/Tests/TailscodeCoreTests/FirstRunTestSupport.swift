import CodingAgentKit
import CodingAgentKitApple
import Foundation

@testable import TailscodeCore

actor FirstRunRecorder {
    struct Probe: Sendable, Equatable {
        let url: URL
        let password: String?
        let agent: AgentType
        let interactive: Bool
    }

    var probes: [Probe] = []
    var saves: [(ConnectionProfile, String?)] = []
    var logs: [String] = []
    var answers: [String: ConnectionProbe.Outcome] = [:]
    var fallback: ConnectionProbe.Outcome = .unreachable("")
    var reachability: PortReachability.Verdict?
    var saveResult: FirstRunSave = .saved
    var auth: ServerAuth?
    var profiles: [ConnectionProfile] = []
    var movedOnto: String?
    var accountCalls = 0
    var machine: FirstRunMachine?
    var added: [[String]] = []
    var addsSucceed = true

    func answer(_ url: String, with outcome: ConnectionProbe.Outcome) {
        answers[url] = outcome
    }

    func setFallback(_ outcome: ConnectionProbe.Outcome) { fallback = outcome }
    func setSaveResult(_ result: FirstRunSave) { saveResult = result }
    func setAuth(_ value: ServerAuth?) { auth = value }
    func setProfiles(_ value: [ConnectionProfile]) { profiles = value }
    func setMovedOnto(_ value: String?) { movedOnto = value }
    func setReachability(_ value: PortReachability.Verdict?) { reachability = value }
    func setMachine(_ value: FirstRunMachine?) { machine = value }
    func setAddsSucceed(_ value: Bool) { addsSucceed = value }

    /// The server's answer to an add: each agent run and proved, or left as it was found.
    func add(_ agents: [MachineAgent]) -> [MachineAgent] {
        added.append(agents.map(\.id))
        guard addsSucceed else { return agents }
        return agents.map { found in
            var agent = found
            agent.added = true
            agent.state = .ready
            return agent
        }
    }

    func record(_ probe: Probe) -> FirstRunProbe {
        probes.append(probe)
        let outcome = answers[probe.url.absoluteString] ?? fallback
        return FirstRunProbe(url: probe.url, outcome: outcome, reachability: reachability)
    }

    func record(_ profile: ConnectionProfile, _ password: String?) -> FirstRunSave {
        saves.append((profile, password))
        return saveResult
    }

    func note(_ line: String) { logs.append(line) }
    func currentAuth() -> ServerAuth? {
        accountCalls += 1
        return auth
    }

    nonisolated func environment(offersTailnetScan: Bool = true) -> FirstRunEnvironment {
        FirstRunEnvironment(
            offersTailnetScan: offersTailnetScan,
            profiles: { await self.profiles },
            save: { await self.record($0, $1) },
            probe: { address, password, agent, interactive in
                await self.record(
                    Probe(url: address.url, password: password, agent: agent, interactive: interactive))
            },
            account: { _, _ in await self.currentAuth() },
            machine: { _, _ in await self.machine },
            addAgents: { _, _, agents in await self.add(agents) },
            move: { _ in await self.movedOnto },
            log: { line in Task { await self.note(line) } },
            typingDelay: .zero)
    }
}

func settle(_ flow: FirstRunFlow, until condition: @Sendable (FirstRunState) -> Bool) async -> FirstRunState {
    for _ in 0..<400 {
        let state = await flow.snapshot
        if condition(state) { return state }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return await flow.snapshot
}
