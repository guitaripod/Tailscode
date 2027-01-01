import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("First run install command")
struct FirstRunInstallTests {
    @Test("one command sets up a machine whichever agent it runs, and it carries no password")
    func oneCommandForEveryAgent() {
        #expect(BridgeInstall.installCommand == "curl -fsSL https://midgarcorp.cc/ts.sh | bash")
        #expect(!BridgeInstall.installCommand.contains("PASSWORD"))
        for platform in FirstRunPlatform.allCases {
            let card = FirstRunReading.commandCard(FirstRunState(platform: platform))
            #expect(card.command == BridgeInstall.installCommand)
            #expect(card.agents.map(\.name) == (platform.isPhone ? [] : ["Claude Code", "opencode", "Oh My Pi"]))
            #expect(card.sharedMessage.contains(SetupHandoff.pageURL))
        }
    }

    @Test("a password the setup minted is still read back out of what a person pastes")
    func passwordInPaste() {
        let line = "BRIDGE_PASSWORD=pw9 tailscode-server"
        #expect(BridgeInstall.password(in: line) == "pw9")
    }

    @Test("the agent a link names maps onto the agent the app talks to, both ways")
    func agentMapping() {
        for agent in PairingAgent.allCases {
            #expect(agent.agentType.pairingAgent == agent)
        }
        for agent in AgentType.allCases {
            #expect(agent.pairingAgent.agentType == agent)
        }
    }
}

@Suite("Launch link arguments")
struct LaunchLinkTests {
    private let link = "tailscode://connect?v=1&host=studio&port=4098&agent=claude"

    @Test("a bare tailscode:// argument is a link, as a desktop hands one over")
    func bareArgument() {
        #expect(LaunchLink.request(arguments: ["tailscode", link]) == .link(link))
        #expect(LaunchLink.request(arguments: ["/usr/bin/tailscode", "TAILSCODE://connect?x=1"]) == .link("TAILSCODE://connect?x=1"))
    }

    @Test("--connect with a link is a link, and --connect with an address stays the headless save")
    func connectFlag() {
        #expect(LaunchLink.request(arguments: ["tailscode", "--connect", link]) == .link(link))
        #expect(LaunchLink.request(arguments: ["tailscode", "--connect", "100.64.0.9:4098"]) == .none)
        #expect(LaunchLink.isHeadlessConnect(arguments: ["tailscode", "--connect", "100.64.0.9"]))
        #expect(!LaunchLink.isHeadlessConnect(arguments: ["tailscode", "--connect", link]))
        #expect(!LaunchLink.isHeadlessConnect(arguments: ["tailscode", "--ask"]))
    }

    @Test("nothing else on the command line is a link")
    func otherArguments() {
        #expect(LaunchLink.request(arguments: ["tailscode"]) == .none)
        #expect(LaunchLink.request(arguments: []) == .none)
        #expect(LaunchLink.request(arguments: ["tailscode", "--ask"]) == .none)
        #expect(LaunchLink.request(arguments: ["tailscode", "--demo"]) == .none)
        #expect(LaunchLink.request(arguments: ["tailscode", "https://example.com"]) == .none)
        #expect(LaunchLink.request(arguments: ["tailscode", "--connect"]) == .none)
    }

    @Test("a value that happens to look like a link is not a link when a flag owns it")
    func flagValues() {
        #expect(LaunchLink.request(arguments: ["tailscode", "--password", link]) == .none)
        #expect(LaunchLink.request(arguments: ["tailscode", "--name", link, "--ask"]) == .none)
    }

    @Test("the first link wins and flags around it do not hide it")
    func firstWins() {
        #expect(LaunchLink.request(arguments: ["tailscode", "--demo", link, "tailscode://connect?other"]) == .link(link))
    }

    @Test("a link argument is read by the same handler a paste goes through")
    func argumentReachesTheHandler() throws {
        guard case .link(let argument) = LaunchLink.request(arguments: ["tailscode", link]) else {
            Issue.record("expected a link")
            return
        }
        #expect(try #require(ConnectLink.read(argument).link).host == "studio")
    }
}
