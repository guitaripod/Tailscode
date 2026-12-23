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
    /// the prompt), and that level otherwise. A chat just made here has run at nothing: the level the
    /// server files with it is the one it was made to start at, a plan until its first message goes.
    public static func served(by session: AgentSession) -> String? {
        if unspoken.holds(session) { return nil }
        return session.ranUltracode == true ? Ultracode.effortLevel : session.reasoningEffort
    }

    /// The effort a message carrying `text` goes out at when it is sent at `effort`: ultracode's
    /// whenever the words summon it, whatever level the control says.
    public static func carried(by text: String, at effort: String?) -> String? {
        Ultracode.invokes(text) ? Ultracode.effortLevel : effort
    }

    /// A send its agent answers with a show: the transformation it plays, the tier it left, and
    /// whether the chat begins with it.
    public struct PowerUp: Sendable {
        public let move: PowerMoment
        public let from: PowerTier
        /// A chat's first message, which calls its agent up in its base form whatever level it goes
        /// out at, to be seen changing into it and flying home to the title (`FaceJourney`).
        public let begins: Bool
    }

    /// Chats started from this app that nothing has been said in yet.
    private static let unspoken = Unspoken()

    private final class Unspoken: @unchecked Sendable {
        private let lock = NSLock()
        private var ids: [String] = []

        func insert(_ id: String) {
            lock.withLock {
                ids.append(id)
                if ids.count > 64 { ids.removeFirst() }
            }
        }

        /// Whether `session` is still one of them. A turn running in it was begun from another device,
        /// so it is not, from then on.
        func holds(_ session: AgentSession) -> Bool {
            guard session.isActive == true || session.ranUltracode == true else {
                return lock.withLock { ids.contains(session.id) }
            }
            _ = take(session.id)
            return false
        }

        func take(_ id: String) -> Bool {
            lock.withLock {
                guard let index = ids.firstIndex(of: id) else { return false }
                ids.remove(at: index)
                return true
            }
        }
    }

    /// Notes that a chat has just been made, so its first message is known for what it is however
    /// the chat came to be opened and before anything of it has loaded.
    static func made(_ sessionID: String) { unspoken.insert(sessionID) }

    /// Records that a message went out at `effort`, and answers the show it sets off: a chat's first
    /// one brings its agent in from its base form (`Power.arrival`), whether the chat was made here a
    /// moment ago or `begins` says it was opened with nothing said in it, and a later one plays a climb
    /// past the tier the last message wore (or `fallback`, the server's record, for a conversation
    /// this device never sent to). Nil when the power held or fell.
    @discardableResult
    public static func record(
        _ effort: String?, forKey key: String, fallback: String? = nil, begins: Bool = false
    ) -> PowerUp? {
        let made = unspoken.take(String(key.drop { $0 != "/" }.dropFirst()))
        let before = PowerTier.read(effort: Self.effort(forKey: key) ?? fallback)
        let defaults = UserDefaults.standard
        if let effort, !effort.isEmpty {
            defaults.set(effort, forKey: storagePrefix + key)
        } else {
            defaults.removeObject(forKey: storagePrefix + key)
        }
        let power = Power.current, now = PowerTier.read(effort: effort)
        if made || begins { return power.arrival(at: now).map { PowerUp(move: $0, from: .rest, begins: true) } }
        return power.moment(from: before, to: now).map { PowerUp(move: $0, from: before, begins: false) }
    }
}
