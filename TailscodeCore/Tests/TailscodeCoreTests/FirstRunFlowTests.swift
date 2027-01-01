import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Testing

@testable import TailscodeCore

private let studio = "http://studio.tail1234.ts.net:4098"

private func link(
    host: String = "studio.tail1234.ts.net", agent: PairingAgent = .claude, port: Int = 4098,
    key: String? = nil
) -> String {
    PairingLink(host: host, port: port, agent: agent, name: "Studio", key: key)!.url.absoluteString
}

private func flow(
    _ platform: FirstRunPlatform = .iPhone, recorder: FirstRunRecorder,
    tailscale: TailscaleReading? = .up(address: "100.101.102.103"),
    mode: FirstRunState.Mode = .firstRun
) async -> FirstRunFlow {
    let flow = FirstRunFlow(platform: platform, mode: mode, environment: recorder.environment())
    if let tailscale { await flow.tailscale(tailscale) }
    return flow
}

private func computer(_ host: String = "studio.tail1234.ts.net", name: String = "Studio") throws -> PairingLink {
    try #require(PairingLink(host: host, port: 4098, agent: .claude, name: name))
}

private func foundAgent(_ id: String, added: Bool = false) -> MachineAgent {
    MachineAgent(id: id, name: id, source: "found", added: added, state: added ? .ready : .notAdded)
}

private func registryAgent(_ id: String) -> MachineAgent {
    MachineAgent(id: id, name: id, source: "registry", added: false, state: .notAdded)
}

private func isFound(_ state: FirstRunState) -> Bool {
    if case .found = state.machine { return true }
    return false
}

@Suite("First run flow")
struct FirstRunFlowTests {
    @Test("a link lands on a checklist with the agent chosen and the machine already probed")
    func linkProbesWithoutBeingAsked() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        let state = await settle(flow) { isFound($0) }
        #expect(state.agent == .claudeCode)
        #expect(state.way == .link)
        guard case .found(let found) = state.machine else {
            Issue.record("expected a found machine")
            return
        }
        #expect(found.version == "1.14.0")
        #expect(await recorder.probes.map(\.url.absoluteString) == [studio])
        #expect(await recorder.saves.isEmpty)
        let plan = await flow.plan
        #expect(plan.row(.tailscale)?.glyph == .proven)
        #expect(plan.row(.machine)?.glyph == .proven)
        #expect(plan.row(.connected) == nil)
        #expect(plan.primary?.title == "Connect to Studio")
    }

    @Test("nothing is saved until Connect, and a claude machine with no key saves with no password")
    func connectSavesAfterConfirmation() async throws {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        await recorder.setAuth(ServerAuth(loggedIn: true, email: "me@example.com"))
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        #expect(await recorder.saves.isEmpty)
        await flow.connect()
        let saves = await recorder.saves
        #expect(saves.count == 1)
        let (profile, password) = try #require(saves.first)
        #expect(profile.name == "Studio")
        #expect(profile.backend == .claudeCode)
        #expect(profile.baseURL.absoluteString == studio)
        #expect(profile.username == "claude")
        #expect(password == nil)
        let state = await flow.snapshot
        #expect(state.connection == .saved(name: "Studio"))
        #expect(state.claude == .signedIn(account: "me@example.com"))
        #expect(state.finished)
    }

    @Test("the key a link carries is not sent to the host before Connect, and is the password after it")
    func keyWaitsForConnect() async throws {
        let recorder = FirstRunRecorder()
        let omp = "http://studio.tail1234.ts.net:4099"
        await recorder.answer(omp, with: .authFailed(.password))
        let flow = await flow(recorder: recorder)
        await flow.paste(link(agent: .omp, port: 4099, key: "LINKKEY"))
        let held = await settle(flow) {
            if case .holdsKey = $0.machine { return true }
            return false
        }
        guard case .holdsKey(let label, let agent, _) = held.machine else {
            Issue.record("expected the machine to hold the key")
            return
        }
        #expect(label == "Studio")
        #expect(agent == .omp)
        #expect(await recorder.probes.allSatisfy { $0.password == nil })
        #expect(await recorder.saves.isEmpty)
        #expect(!held.passwordShown)
        let plan = await flow.plan
        #expect(plan.primary?.title == "Connect to Studio")

        await recorder.answer(omp, with: .ok(agentType: .omp, version: "0.8.0"))
        await flow.connect()
        let probes = await recorder.probes
        #expect(probes.last?.password == "LINKKEY")
        let saves = await recorder.saves
        #expect(saves.first?.1 == "LINKKEY")
        #expect(saves.first?.0.backend == .omp)
        #expect(await flow.snapshot.finished)
        #expect(!(await recorder.logs.joined(separator: "\n")).contains("LINKKEY"))
    }

    @Test("a key the machine rejects is a rejected password, and nothing is saved")
    func rejectedKey() async {
        let recorder = FirstRunRecorder()
        let url = "http://studio.tail1234.ts.net:4096"
        await recorder.answer(url, with: .authFailed(.password))
        let flow = await flow(recorder: recorder)
        await flow.paste(link(agent: .opencode, port: 4096, key: "STALE"))
        _ = await settle(flow) {
            if case .holdsKey = $0.machine { return true }
            return false
        }
        await flow.connect()
        let state = await flow.snapshot
        guard case .failed(let diagnosis) = state.machine else {
            Issue.record("expected a failure")
            return
        }
        #expect(diagnosis.title == "That password was rejected")
        #expect(state.connection == .notYet)
        #expect(await recorder.saves.isEmpty)
    }

    @Test("a link for a server that is already added opens it and probes nothing")
    func duplicateOpensExisting() async {
        let recorder = FirstRunRecorder()
        let existing = ConnectionProfile(
            id: "have", name: "Studio", backend: .claudeCode, baseURL: URL(string: studio)!)
        await recorder.setProfiles([existing])
        let flow = await flow(recorder: recorder, mode: .addition)
        await flow.paste(link())
        let state = await flow.snapshot
        #expect(state.outcome == .openExisting(profileID: "have"))
        #expect(await recorder.probes.isEmpty)
        #expect(state.link == nil)
    }

    @Test("a link for the bridge of a machine saved as an agent's own server moves that server and adds nothing")
    func bridgeLinkMovesTheSavedServer() async {
        let recorder = FirstRunRecorder()
        let own = ConnectionProfile(
            id: "oc", name: "Studio", backend: .openCode,
            baseURL: URL(string: "http://studio.example.ts.net:4096")!)
        await recorder.setProfiles([own])
        await recorder.setMovedOnto("oc")
        let flow = await flow(recorder: recorder, mode: .addition)
        await flow.paste(link())
        let state = await flow.snapshot
        #expect(state.outcome == .moved(profileID: "oc"))
        #expect(state.outcome?.profileID == "oc")
        #expect(await recorder.probes.isEmpty)
        #expect(await recorder.saves.isEmpty)
        #expect(state.link == nil)
    }

    @Test("a link for another machine, with servers already added, is probed for the confirmation")
    func additionIsProbed() async {
        let recorder = FirstRunRecorder()
        await recorder.setProfiles([
            ConnectionProfile(id: "x", name: "X", backend: .openCode, baseURL: URL(string: "http://x:4096")!)
        ])
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        let flow = await flow(recorder: recorder, mode: .addition)
        await flow.paste(link())
        let state = await settle(flow) { isFound($0) }
        #expect(state.link?.destination == .confirmAddition)
        let plan = await flow.plan
        #expect(plan.primary?.title == "Add Studio")
        #expect(plan.rows.map(\.id) == [.machine, .connected])
    }

    @Test("a host that is not on a tailnet is not probed until the person says to go on")
    func offTailnetWaits() async {
        let recorder = FirstRunRecorder()
        await recorder.answer("http://192.168.1.20:4098", with: .ok(agentType: .claudeCode, version: "1"))
        let flow = await flow(recorder: recorder)
        await flow.paste(link(host: "192.168.1.20"))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await recorder.probes.isEmpty)
        #expect(await flow.snapshot.link?.isOnTailnet == false)
        await flow.confirmOffTailnet()
        let state = await settle(flow) { isFound($0) }
        #expect(isFound(state))
        #expect(await recorder.probes.count == 1)
    }

    @Test("with Tailscale down nothing is probed, and it is when Tailscale comes up")
    func tailscaleGate() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        let flow = await flow(recorder: recorder, tailscale: .daemonDown)
        await flow.paste(link())
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await recorder.probes.isEmpty)
        #expect(await flow.snapshot.machine == .idle)
        await flow.tailscale(.up(address: "100.101.102.103"))
        let state = await settle(flow) { isFound($0) }
        #expect(isFound(state))
    }

    @Test("with Tailscale off, a machine on this device's own network is still reached")
    func homeNetworkWithoutTailscale() async {
        let recorder = FirstRunRecorder()
        await recorder.answer("http://192.168.1.20:4098", with: .ok(agentType: .claudeCode, version: "1"))
        let flow = await flow(recorder: recorder, tailscale: .daemonDown)
        await flow.paste(link(host: "192.168.1.20"))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await recorder.probes.isEmpty)
        await flow.confirmOffTailnet()
        let state = await settle(flow) { isFound($0) }
        #expect(isFound(state))
        #expect(state.tailnetWasMissing)
        #expect(await flow.plan.milestones == [.tailnetMissing, .found])
    }

    @Test("with Tailscale off, an address typed on the home network is probed and a tailnet one is not")
    func typedAddressesWithoutTailscale() async {
        let recorder = FirstRunRecorder()
        await recorder.answer("http://studio.local:4098", with: .ok(agentType: .claudeCode, version: "1"))
        let flow = await flow(recorder: recorder, tailscale: .daemonDown)
        await flow.paste("studio.local")
        let state = await settle(flow) { isFound($0) }
        #expect(isFound(state))
        await flow.back()
        await flow.paste("100.64.1.2")
        await flow.retry()
        let blocked = await settle(flow) {
            if case .failed = $0.machine { return true }
            return false
        }
        guard case .failed(let diagnosis) = blocked.machine else {
            Issue.record("a tailnet address with Tailscale off is the tailnet's failure")
            return
        }
        #expect(diagnosis.cause == .offTailnet)
        #expect(await recorder.probes.map(\.url.host) == ["studio.local"])
    }

    @Test("a computer without Tailscale reaches the server running on itself")
    func loopbackWithoutTailscale() async {
        let recorder = FirstRunRecorder()
        await recorder.answer("http://localhost:4098", with: .ok(agentType: .claudeCode, version: "1"))
        let flow = await flow(.linux, recorder: recorder, tailscale: .notInstalled)
        await flow.paste("localhost")
        let state = await settle(flow) { isFound($0) }
        #expect(isFound(state))
    }

    @Test("a machine on the home network that never replies is not blamed on Tailscale")
    func homeNetworkSilence() async {
        let recorder = FirstRunRecorder()
        await recorder.setReachability(.timedOut)
        let flow = await flow(.linux, recorder: recorder, tailscale: .loggedOut)
        await flow.paste("192.168.1.20")
        let state = await settle(flow) {
            if case .failed = $0.machine { return true }
            return false
        }
        guard case .failed(let diagnosis) = state.machine else {
            Issue.record("expected a failure")
            return
        }
        #expect(diagnosis.cause == .noAnswer)
        #expect(diagnosis.fix == .retry)
        #expect(await flow.plan.failure == .noAnswer)
    }

    @Test("an address typed or pasted is read as it always was, and the failure names the machine")
    func addressFailure() async {
        let recorder = FirstRunRecorder()
        await recorder.setReachability(.refused)
        let flow = await flow(.linux, recorder: recorder)
        await flow.paste("studio")
        let state = await settle(flow) {
            if case .failed = $0.machine { return true }
            return false
        }
        guard case .failed(let diagnosis) = state.machine else {
            Issue.record("expected a failure")
            return
        }
        #expect(state.way == .paste)
        #expect(await recorder.probes.first?.url.absoluteString == "http://studio:4098")
        #expect(diagnosis.detail.contains("studio"))
        #expect(!diagnosis.detail.localizedCaseInsensitiveContains("port"))
        #expect(diagnosis.fix == .retry)
    }

    @Test("a 401 with no key asks for the password and shows the rule for the kind")
    func passwordRequested() async {
        let recorder = FirstRunRecorder()
        await recorder.answer("http://studio:4096", with: .authFailed(.password))
        let flow = await flow(recorder: recorder)
        await flow.paste("studio:4096")
        let state = await settle(flow) { $0.passwordShown }
        #expect(state.passwordShown)
        #expect(state.passwordNote == ServerPasswordRule.summary)
        guard case .failed(let diagnosis) = state.machine else {
            Issue.record("expected a diagnosis")
            return
        }
        #expect(diagnosis.fix == .revealPassword)
        await recorder.answer("http://studio:4096", with: .ok(agentType: .openCode, version: "2.0"))
        await flow.setPassword("hunter2")
        let proven = await settle(flow) { isFound($0) }
        #expect(isFound(proven))
        #expect(await recorder.probes.last?.password == "hunter2")
        await flow.connect()
        #expect(await recorder.saves.first?.1 == "hunter2")
        #expect(await flow.snapshot.claude == .cannotSay)
        #expect(await flow.snapshot.finished)
    }

    @Test("a tailnet-only refusal sends the person to Tailscale and never reveals a password field")
    func tailnetOnly() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .authFailed(.tailnetOnly))
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        let state = await settle(flow) {
            if case .failed = $0.machine { return true }
            return false
        }
        guard case .failed(let diagnosis) = state.machine else { return }
        #expect(diagnosis.fix == .openTailscale)
        #expect(!state.passwordShown)
    }

    @Test("a signed-out Claude is read straight after saving and keeps first run open until it signs in")
    func signedOutClaude() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        await recorder.setAuth(ServerAuth(loggedIn: false))
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        var state = await flow.snapshot
        #expect(state.claude == .signedOut)
        #expect(!state.finished)
        #expect(await flow.saved?.profile.name == "Studio")
        let plan = await flow.plan
        #expect(plan.primary?.intent == .signIn)
        await flow.signInFinished(account: "me@example.com")
        state = await flow.snapshot
        #expect(state.claude == .signedIn(account: "me@example.com"))
        #expect(state.finished)
    }

    @Test("signing in later leaves first run with the server saved")
    func skipSignIn() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        await recorder.setAuth(ServerAuth(loggedIn: false))
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        await flow.skipSignIn()
        #expect(await flow.snapshot.finished)
        #expect(await recorder.saves.count == 1)
    }

    @Test("a bridge too old to say whether it is signed in is not called signed out")
    func oldBridge() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.0.0"))
        await recorder.setAuth(nil)
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        let state = await flow.snapshot
        #expect(state.claude == .cannotSay)
        #expect(state.finished)
        #expect(await recorder.accountCalls == 1)
    }

    @Test("a machine without Claude Code is never asked for Claude's sign-in: its found agents are added and first run ends on them")
    func machineWithoutClaudeCode() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.48.0"))
        await recorder.setAuth(ServerAuth(loggedIn: false))
        await recorder.setMachine(
            FirstRunMachine(hasClaudeCode: false, agents: [foundAgent("opencode"), registryAgent("goose")]))
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        let state = await flow.snapshot
        #expect(state.claude == .absent)
        #expect(state.finished)
        #expect(state.hosted.map(\.agent.id) == ["opencode"])
        #expect(state.hosted.allSatisfy { $0.agent.added && !$0.isBeingAdded })
        #expect(await recorder.added == [["opencode"]])
        #expect(await recorder.accountCalls == 0)
        let plan = await flow.plan
        #expect(plan.primary == nil)
        #expect(plan.row(.connected)?.glyph == .proven)
        guard case .agents(let rows) = plan.row(.connected)?.blocks.first else {
            Issue.record("expected the agents the machine runs")
            return
        }
        #expect(rows.map(\.title) == ["opencode"])
    }

    @Test("a machine with Claude Code reads the sign-in and adds what it found without anyone waiting for it")
    func machineWithClaudeCodeAndMore() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.48.0"))
        await recorder.setAuth(ServerAuth(loggedIn: true, email: "me@example.com"))
        await recorder.setMachine(
            FirstRunMachine(agents: [foundAgent("opencode"), foundAgent("omp", added: true)]))
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        let state = await settle(flow) { !$0.isAddingAgents }
        #expect(state.claude == .signedIn(account: "me@example.com"))
        #expect(state.finished)
        #expect(state.hosted.map(\.agent.id) == ["opencode", "omp"])
        #expect(state.hostsAnAgent)
        #expect(await recorder.added == [["opencode"]])
    }

    @Test("a machine with no agent at all holds on Connected, and checking again after one is installed finishes")
    func machineWithNoAgent() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.48.0"))
        await recorder.setMachine(FirstRunMachine(hasClaudeCode: false))
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        var state = await flow.snapshot
        #expect(state.claude == .absent)
        #expect(!state.finished)
        var plan = await flow.plan
        #expect(plan.primary?.intent == .recheck)
        #expect(plan.primary?.title == "Check again")
        #expect(plan.later == "Later")
        #expect(plan.row(.connected)?.glyph == .attention)
        #expect(plan.row(.connected)?.pill == "No agent yet")
        let installable = ["Claude Code", "Codex", "opencode", "Oh My Pi"]
        #expect(installable.allSatisfy { plan.row(.connected)?.detail?.contains($0) == true })
        await recorder.setMachine(FirstRunMachine(hasClaudeCode: false, agents: [foundAgent("omp")]))
        await flow.recheck()
        state = await flow.snapshot
        #expect(state.finished)
        #expect(state.hosted.map(\.agent.id) == ["omp"])
        plan = await flow.plan
        #expect(plan.primary == nil)
        #expect(plan.later == nil)
        #expect(await recorder.saves.count == 1)
    }

    @Test("an agent the server could not add leaves a machine without Claude Code asking for one")
    func addThatFails() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.48.0"))
        await recorder.setMachine(FirstRunMachine(hasClaudeCode: false, agents: [foundAgent("opencode")]))
        await recorder.setAddsSucceed(false)
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        let state = await flow.snapshot
        #expect(!state.finished)
        #expect(state.hosted.isEmpty)
        #expect(await flow.plan.primary?.intent == .recheck)
    }

    @Test("a server that does not say what it runs in time is read as it always was")
    func machineUnread() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        await recorder.setAuth(ServerAuth(loggedIn: true, email: "me@example.com"))
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        let state = await flow.snapshot
        #expect(state.claude == .signedIn(account: "me@example.com"))
        #expect(state.hosted.isEmpty)
        #expect(await recorder.added.isEmpty)
    }

    @Test("opencode is never asked who it is signed in as")
    func opencodeIsNotAsked() async {
        let recorder = FirstRunRecorder()
        let url = "http://studio.tail1234.ts.net:4096"
        await recorder.answer(url, with: .ok(agentType: .openCode, version: "2.0.0"))
        let flow = await flow(recorder: recorder)
        await flow.paste(link(agent: .opencode, port: 4096))
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        #expect(await recorder.accountCalls == 0)
        #expect(await flow.snapshot.finished)
    }

    @Test("a second server without Pro is a diagnosis with the one fix, and is not finished")
    func needsPro() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        await recorder.setSaveResult(.needsPro)
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        let state = await flow.snapshot
        guard case .failed(let diagnosis) = state.connection else {
            Issue.record("expected a failed connection")
            return
        }
        #expect(diagnosis.fix == .seePro)
        #expect(!state.finished)
    }

    @Test("a save that fails says why and leaves the machine proven")
    func saveFails() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        await recorder.setSaveResult(.failed("the keychain is locked"))
        let flow = await flow(recorder: recorder)
        await flow.paste(link())
        _ = await settle(flow) { isFound($0) }
        await flow.connect()
        let state = await flow.snapshot
        guard case .failed(let diagnosis) = state.connection else {
            Issue.record("expected a failed connection")
            return
        }
        #expect(diagnosis.detail == "the keychain is locked")
        #expect(isFound(state))
    }

    @Test("a first run opens on the one command with nothing probed, and a phone's one press is the scan")
    func opensOnTheCommand() async {
        let recorder = FirstRunRecorder()
        let flow = await flow(.iPhone, recorder: recorder)
        let state = await flow.snapshot
        #expect(state.way == .install)
        let plan = await flow.plan
        #expect(plan.primary?.intent == .scan)
        #expect(plan.back == nil)
        guard case .command(let card) = plan.row(.machine)?.blocks.first else {
            Issue.record("expected the command")
            return
        }
        #expect(card.command == BridgeInstall.installCommand)
        #expect(await recorder.probes.isEmpty)
    }

    @Test("a way taken from the command leads back to the command")
    func backToTheCommand() async {
        let recorder = FirstRunRecorder()
        let flow = await flow(.iPhone, recorder: recorder)
        await flow.choose(.link)
        #expect(await flow.snapshot.way == .paste)
        #expect(await flow.plan.back == "Back")
        await flow.back()
        #expect(await flow.snapshot.way == .install)
        #expect(await flow.plan.back == nil)
    }

    @Test("saying the machine is set up leads with the ways in, and going back returns to them")
    func sayingItIsSetUp() async {
        let recorder = FirstRunRecorder()
        let flow = await flow(.iPhone, recorder: recorder)
        await flow.alreadySetUp()
        var blocks = await flow.plan.row(.machine)?.blocks ?? []
        #expect(blocks.count == 1)
        await flow.choose(.install)
        await flow.back()
        blocks = await flow.plan.row(.machine)?.blocks ?? []
        guard case .ways(let ways) = blocks.first else {
            Issue.record("expected the ways in")
            return
        }
        #expect(ways.map(\.kind) == [.scan, .link, .install, .tailnet])
    }

    @Test("the demo is not offered by a flow whose app already holds the demo")
    func demoAlreadyHeld() async {
        var environment = FirstRunRecorder().environment()
        environment.offersDemo = false
        let flow = FirstRunFlow(platform: .iPhone, environment: environment)
        #expect(await flow.plan.demo == nil)
    }

    @Test("a link arriving while the install command is on screen takes over the checklist")
    func linkAfterInstall() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        let flow = await flow(.linux, recorder: recorder)
        await flow.choose(.install)
        await flow.paste(link())
        let state = await settle(flow) { isFound($0) }
        #expect(state.way == .link)
        #expect(isFound(state))
    }

    @Test("something that is not a link or an address says what a link looks like")
    func damagedLink() async {
        let recorder = FirstRunRecorder()
        let flow = await flow(recorder: recorder)
        await flow.paste("tailscode://connect?host=studio&port=70000&agent=claude")
        let state = await flow.snapshot
        #expect(state.way == .paste)
        #expect(state.notice?.title == "That link is damaged")
        #expect(await recorder.probes.isEmpty)
        await flow.paste("tailscode://settings")
        #expect(await flow.snapshot.notice?.title == "This link asks for something else")
    }

    @Test("the clipboard offers a link and takes it when asked")
    func clipboardOffer() async {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.14.0"))
        let flow = await flow(.linux, recorder: recorder)
        await flow.clipboard("nothing here")
        #expect(await flow.snapshot.clipboard == nil)
        await flow.clipboard("run it, then \(link())")
        #expect(await flow.snapshot.clipboard?.host == "studio.tail1234.ts.net")
        await flow.choose(.link)
        let paste = await flow.plan.row(.machine)?.blocks.compactMap { block -> FirstRunPlan.Paste? in
            if case .paste(let paste) = block { return paste }
            return nil
        }.first
        #expect(paste?.offer == "Add Studio from your clipboard")
        await flow.useClipboardLink()
        let state = await settle(flow) { isFound($0) }
        #expect(isFound(state))
    }

    @Test("a machine the tailnet scan found is taken as it stands")
    func adoptsScan() async {
        let recorder = FirstRunRecorder()
        let flow = await flow(.linux, recorder: recorder)
        let suggestion = TailnetScanner.Suggestion(
            id: "a", name: "arch", baseURL: URL(string: "http://arch:4096")!, backend: .openCode,
            version: "2.0.0", requiresAuth: false, recommendedProfileName: "arch", os: nil, lastSeen: nil)
        await flow.adopt(suggestion)
        let state = await flow.snapshot
        guard case .found(let found) = state.machine else {
            Issue.record("expected a found machine")
            return
        }
        #expect(found.agent == .openCode)
        #expect(await recorder.probes.isEmpty)
        await flow.connect()
        #expect(await recorder.saves.first?.0.name == "arch")
    }

    @Test("a scanned machine that wants a password is probed and asks for it")
    func adoptsLockedScan() async {
        let recorder = FirstRunRecorder()
        await recorder.answer("http://arch:4096", with: .authFailed(.password))
        let flow = await flow(.linux, recorder: recorder)
        let suggestion = TailnetScanner.Suggestion(
            id: "a", name: "arch", baseURL: URL(string: "http://arch:4096")!, backend: .openCode,
            version: nil, requiresAuth: true, recommendedProfileName: "arch", os: nil, lastSeen: nil)
        await flow.adopt(suggestion)
        let state = await settle(flow) {
            if case .failed = $0.machine { return true }
            return false
        }
        #expect(state.passwordShown)
    }

    @Test("back returns to the question and forgets what was half done")
    func back() async {
        let recorder = FirstRunRecorder()
        let flow = await flow(recorder: recorder)
        await flow.choose(.link)
        await flow.typeAddress("studio")
        await flow.setPassword("half")
        await flow.revealPassword()
        await flow.back()
        let state = await flow.snapshot
        #expect(!state.passwordShown && state.password.isEmpty)
        #expect(state.way == .install)
        #expect(state.typed.isEmpty)
        #expect(state.machine == .idle)
    }

    @Test("every plan the flow publishes is delivered in order, starting with the current one")
    func stream() async {
        let recorder = FirstRunRecorder()
        let flow = await flow(recorder: recorder)
        var plans = await flow.plans().makeAsyncIterator()
        let first = await plans.next()
        #expect(first?.row(.machine)?.glyph == .current)
        #expect(first?.row(.machine)?.pill == "Waiting")
        await flow.choose(.link)
        var sawPaste = false
        for _ in 0..<5 {
            guard let plan = await plans.next() else { break }
            if plan.row(.machine)?.blocks.contains(where: { if case .paste = $0 { true } else { false } }) == true {
                sawPaste = true
                break
            }
        }
        #expect(sawPaste)
    }

    @Test("a computer that calls a waiting phone is on its screen, asked whether it answers, and never saved by itself")
    func callIsShown() async throws {
        let recorder = FirstRunRecorder()
        await recorder.answer(studio, with: .ok(agentType: .claudeCode, version: "1.109.0"))
        let flow = await flow(recorder: recorder)
        await flow.listens(true)
        #expect(try await flow.call(from: computer()) == .taken)
        let state = await settle(flow, until: isFound)
        #expect(state.wasCalled)
        #expect(state.way == .link)
        #expect(await flow.plan.primary?.title == "Connect to Studio")
        #expect(await recorder.saves.isEmpty)
        await flow.connect()
        #expect(await recorder.saves.first?.0.name == "Studio")
    }

    @Test("a call is answered busy wherever the page is not waiting for one")
    func callDoesNotInterrupt() async throws {
        let recorder = FirstRunRecorder()
        let flow = await flow(recorder: recorder)
        #expect(try await flow.call(from: computer()) == .busy)
        await flow.listens(true)
        await flow.choose(.link)
        #expect(try await flow.call(from: computer()) == .busy)
        #expect(await flow.snapshot.link == nil)
        await flow.back()
        #expect(try await flow.call(from: computer()) == .taken)
        #expect(try await flow.call(from: computer("attic.tail1234.ts.net", name: "Attic")) == .busy)
        #expect(await flow.snapshot.link?.link.name == "Studio")
    }

    @Test("a computer sent away with Back is told to stop calling, and another one still gets through")
    func dismissedCaller() async throws {
        let recorder = FirstRunRecorder()
        let flow = await flow(recorder: recorder)
        await flow.listens(true)
        #expect(try await flow.call(from: computer()) == .taken)
        await flow.back()
        #expect(try await flow.call(from: computer()) == .taken)
        #expect(await flow.snapshot.link == nil)
        #expect(try await flow.call(from: computer("attic.tail1234.ts.net", name: "Attic")) == .taken)
        #expect(await flow.snapshot.link?.link.name == "Attic")
    }

    @Test("a computer this device already has changes nothing on screen when it calls")
    func callFromASavedMachine() async throws {
        let recorder = FirstRunRecorder()
        await recorder.setProfiles([
            ConnectionProfile(
                id: "saved", name: "Studio", backend: .claudeCode,
                baseURL: try #require(URL(string: studio)), username: "")
        ])
        await recorder.setMovedOnto("saved")
        let flow = await flow(recorder: recorder, mode: .addition)
        await flow.listens(true)
        #expect(try await flow.call(from: computer()) == .taken)
        let state = await flow.snapshot
        #expect(state.link == nil && state.outcome == nil && state.way == .choosing)
    }

    @Test("going on to the computer opens its step, and the ways in are one press further")
    func looksAhead() async {
        let recorder = FirstRunRecorder()
        let flow = await flow(recorder: recorder)
        await flow.listens(true)
        await flow.tailscale(.notInstalled)
        #expect(await flow.snapshot.waitsForTailscale)
        await flow.lookAhead()
        #expect(await !flow.snapshot.waitsForTailscale)
        await flow.choose(.known)
        #expect(await flow.snapshot.way == .choosing)
    }
}
