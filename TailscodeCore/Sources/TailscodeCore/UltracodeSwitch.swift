import CodingAgentKit
import Foundation

/// The ultracode word: what a prompt asks for, never what a machine is set to.
///
/// Ultracode is the agents' own word: a prompt carrying it is answered by a fan-out of sub-agents
/// rather than one thread. opencode answers it from the server plugin that reads the word, Oh My
/// Pi from its own extension, and DeepSeek Harness from the system guidance the bridge gives it
/// for its workflow tool, so the word is the whole interface — there is nothing for the app to
/// configure on the machine, and a chat that was sent ultracode prompts remembers nothing it has
/// to unlearn when the level goes off.
///
/// The level belongs to the chat, exactly as its model does. A draft leaves with the word when the
/// level *this send* asks for is ``effortLevel``, so a chat sitting at high effort can never
/// inherit a fan-out because another chat on the same machine was left at ultracode.
public enum UltracodeSwitch {
    public static let word = SessionTitle.summoningWord
    /// The one word on the chip. The lit glyph is the state, so the word never changes.
    public static let label = "ultracode"

    /// The agents that answer the word themselves. Claude Code's bridge emulates it for a single
    /// turn from a keyword the prompt no longer carries, so it is not offered the level.
    public static func supports(_ agent: AgentType) -> Bool {
        agent == .openCode || agent == .omp
    }

    /// Hosted agents whose bridge teaches their own tools the word: opencode, Oh My Pi, and
    /// DeepSeek Harness, whose workflow tool fans out the subagents when its system guidance says
    /// ultracode asks for it.
    public static let hostedSupport: Set<String> = ["deepseek-harness"]

    /// Whether the word is answered where a model runs: on a server that is one of the two agents,
    /// or on a bridge that hosts one of them for that model. `door` is the provider the model is
    /// reached through, which for a hosted agent's model is the agent's own id — so the level is
    /// a fact of the chat's model, never of the server, and every model of opencode, Oh My Pi and
    /// DeepSeek Harness keeps it on a machine that also runs Claude Code.
    public static func supports(_ agent: AgentType?, hostedBy door: String?) -> Bool {
        if let agent, supports(agent) { return true }
        guard let door else { return false }
        let id = door.lowercased()
        return hostedSupport.contains(id) || AgentType.allCases.contains { supports($0) && $0.hostedID == id }
    }

    /// What sending a level means: ultracode is this app's word for the top of the machine's own
    /// scale, so a machine whose catalog has no such variant is asked for the hottest one it does
    /// take — the level it would have carried to — and the word travels in the prompt instead.
    public static func sending(_ level: String?, options: [String]) -> String? {
        guard level == Ultracode.effortLevel else { return level }
        return ModelEffort.carry(Ultracode.effortLevel, options: options.filter { $0 != Ultracode.effortLevel }).level
    }

    /// The prompt as it goes out. A command keeps its own grammar — a slash command is not a
    /// prompt and must never carry the word — and everything else that is typed, dictated or
    /// re-sent at this effort carries it on a line of its own after the words. It used to lead
    /// them, which put the mechanism into the first line the agent names a chat after, so every
    /// list read "Ultracode: …" beside a chip already saying the same; the end of the prompt is
    /// out of the name's way and the agents find the word wherever it is written.
    public static func prompt(_ text: String, effort: String?) -> String {
        guard effort == Ultracode.effortLevel, !text.hasPrefix("/"), !Ultracode.invokes(text)
        else { return text }
        return "\(text)\n\n\(word)"
    }
}
