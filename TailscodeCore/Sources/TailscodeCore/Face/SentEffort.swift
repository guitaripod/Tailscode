import CodingAgentKit
import Foundation

/// The effort each conversation's last message went out at from this device, which is the power its
/// agent wears everywhere: the level picked for the next message is only a plan until it is sent,
/// so a pick changes the box's ring and nothing else, and the agent powers up when the message
/// carrying the higher level goes. The server's own record of a session's effort lags a send until
/// it is listed again and files ultracode under the tier beneath it, so this device's record comes
/// first and the server's stands in for a conversation this device never sent to.
public enum SentEffort {
    static let storagePrefix = "tailscode.sentEffort."

    /// The key a conversation's record is kept under, the same one its picked level is.
    public static func key(profileID: String, sessionID: String) -> String { "\(profileID)/\(sessionID)" }

    public static func effort(forKey key: String) -> String? {
        UserDefaults.standard.string(forKey: storagePrefix + key)
    }

    /// What the server says a conversation's agent last ran at, for one this device never sent to
    /// or last sent to before it kept a record: ultracode when its latest turn ran at it, which the
    /// level the server records cannot say (ultracode goes out at the tier beneath with the word in
    /// the prompt), and that level otherwise.
    public static func served(by session: AgentSession) -> String? {
        session.ranUltracode == true ? Ultracode.effortLevel : session.reasoningEffort
    }

    /// The effort a message carrying `text` goes out at when it is sent at `effort`: ultracode's
    /// whenever the words summon it, whatever level the control says.
    public static func carried(by text: String, at effort: String?) -> String? {
        Ultracode.invokes(text) ? Ultracode.effortLevel : effort
    }

    /// A send that raised the agent's power: the transformation it plays and the form it left.
    public struct PowerUp: Sendable {
        public let move: AuraTransformation
        public let from: AuraForm
    }

    /// Records that a message went out at `effort`, and answers the power-up it sets off: a climb
    /// past the form the conversation's last message wore (or `fallback`, the server's record, for
    /// a conversation this device never sent to), or nil when the power held or fell.
    @discardableResult
    public static func record(_ effort: String?, forKey key: String, fallback: String? = nil) -> PowerUp? {
        let before = AuraForm.read(effort: Self.effort(forKey: key) ?? fallback)
        let defaults = UserDefaults.standard
        if let effort, !effort.isEmpty {
            defaults.set(effort, forKey: storagePrefix + key)
        } else {
            defaults.removeObject(forKey: storagePrefix + key)
        }
        return AuraTransformation.climb(from: before, to: AuraForm.read(effort: effort)).map {
            PowerUp(move: $0, from: before)
        }
    }
}
