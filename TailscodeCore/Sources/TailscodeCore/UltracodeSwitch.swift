import CodingAgentKit
import Foundation

/// The ultracode switch: one bit per machine, and the word this app puts in front of every prompt
/// while it is on.
///
/// Ultracode is the agents' own word: a prompt carrying it is answered by a fan-out of sub-agents
/// rather than one thread. opencode answers it from the server plugin that reads the word, and Oh
/// My Pi from its own extension, so the word is the whole interface — there is nothing for the app
/// to configure on the machine, and a chat that was sent ultracode prompts remembers nothing it
/// has to unlearn when the switch goes off.
///
/// The bit is this device's, one per server, because that is the machine a person is deciding
/// about: turn it on for the Mac and the phone's chats with the Mac carry the word too.
public enum UltracodeSwitch {
    public static let word = "ultracode"
    /// The one word on the chip. The lit glyph is the state, so the word never changes.
    public static let label = "ultracode"

    /// The two agents that answer the word themselves. Claude Code's bridge emulates it for a
    /// single turn from a keyword the prompt no longer carries, so it is not offered the switch.
    public static func supports(_ agent: AgentType) -> Bool {
        agent == .openCode || agent == .omp
    }

    public static func key(serverID: String) -> String {
        "tailscode.ultracode." + serverID
    }

    public static func isOn(serverID: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: key(serverID: serverID))
    }

    /// Remembers what the person just chose and returns it, so a caller never reads the bit back
    /// to know what it now says.
    @discardableResult
    public static func set(_ on: Bool, serverID: String, defaults: UserDefaults = .standard)
        -> Bool
    {
        defaults.set(on, forKey: key(serverID: serverID))
        return on
    }

    @discardableResult
    public static func toggle(serverID: String, defaults: UserDefaults = .standard) -> Bool {
        set(!isOn(serverID: serverID, defaults: defaults), serverID: serverID, defaults: defaults)
    }

    /// What the picker says under the word, which is the state as this device knows it.
    public static func details(on: Bool) -> String {
        on
            ? "On: every prompt this app sends is a fan-out until it is turned off"
            : "Every prompt this app sends becomes a fan-out until it is turned off"
    }

    /// The level to send for a level the dial shows: ultracode is this app's word for the top of
    /// the machine's own scale, so a machine whose catalog has no such variant is asked for the
    /// hottest one it does take — the level it would have carried to — and the word travels in the
    /// prompt instead.
    public static func sending(_ level: String?, options: [String]) -> String? {
        guard level == Ultracode.effortLevel else { return level }
        return ModelEffort.carry(Ultracode.effortLevel, options: options.filter { $0 != Ultracode.effortLevel }).level
    }

    /// The prompt as it goes out. A command keeps its own grammar — a slash command is not a
    /// prompt and must never carry the word — and everything else that is typed, dictated or
    /// re-sent while the switch is on leads with it.
    public static func prompt(_ text: String, on: Bool) -> String {
        guard on, !text.hasPrefix("/"), !text.hasPrefix(word) else { return text }
        return "\(word): \(text)"
    }
}
