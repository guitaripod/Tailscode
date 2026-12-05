import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Synchronization

/// One naming convention for servers everywhere they appear: the machine name the user chose,
/// the agent spelled out where the entry is one agent's own server, and addresses without URL
/// scheme noise. A bridge runs every agent on its machine, so its entry is the machine and its
/// name stands alone; what names the agent there is the conversation (``agent(of:on:)``).
public enum ServerLabel {
    public static func agent(_ backend: AgentType) -> String {
        switch backend {
        case .openCode: return "opencode"
        case .claudeCode: return "Claude Code"
        case .omp: return "Oh My Pi"
        }
    }

    /// The program that answers at a server's address, whose version a probe reads: the bridge
    /// on a machine set up the one way, and an agent's own server on any other.
    public static func server(_ backend: AgentType) -> String {
        switch backend {
        case .openCode: return "opencode"
        case .claudeCode: return "tailscode-server"
        case .omp: return "omp-bridge"
        }
    }

    /// The agent a conversation is with: the one its server hosts for it, or the server's own.
    /// An agent this app knows is spelled this app's way whatever the server calls it.
    public static func agent(of session: AgentSession, on backend: AgentType) -> String {
        guard let hosted = session.agentID, !hosted.isEmpty else { return agent(backend) }
        return self.hosted(id: hosted, name: session.agentName)
    }

    /// An agent a server hosts, spelled this app's way where the app knows it and the server's
    /// way where it does not.
    public static func hosted(id: String, name: String?) -> String {
        if let known = AgentType.allCases.first(where: { $0.hostedID == id }) { return agent(known) }
        return name ?? id
    }

    /// Asked for every row a list draws, of a handful of servers, so each answer is kept: the
    /// case-insensitive search behind it was a tenth of Home's refresh on an iPhone XS.
    public static func display(name: String, backend: AgentType) -> String {
        guard backend != .claudeCode else { return name }
        return display(name: name, agent: agent(backend))
    }

    /// A machine and the agent a conversation on it is with, the agent left out where the name
    /// already says it.
    public static func display(name: String, agent: String) -> String {
        let key = "\(agent)\u{1}\(name)"
        if let known = displays.withLock({ $0[key] }) { return known }
        let label = name.range(of: agent, options: .caseInsensitive) == nil ? "\(name) · \(agent)" : name
        displays.withLock { cache in
            if cache.count > 64 { cache.removeAll() }
            cache[key] = label
        }
        return label
    }

    private static let displays = Mutex<[String: String]>([:])

    public static func display(_ profile: ConnectionProfile) -> String {
        display(name: profile.name, backend: profile.backend)
    }

    public static func address(_ profile: ConnectionProfile) -> String {
        guard let host = profile.baseURL.host else { return profile.baseURL.absoluteString }
        guard let port = profile.baseURL.port else { return host }
        return "\(host):\(port)"
    }
}
