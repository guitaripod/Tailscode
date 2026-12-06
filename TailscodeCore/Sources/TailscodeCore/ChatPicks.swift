import CodingAgentKit
import Foundation
import Synchronization

/// The model and effort this device picked for each chat, as a walk reads them: once per chat
/// until a pick is written, then once again.
///
/// A walk weighs every row's model to find the one most chats run (``ChatListVocabulary``), and
/// asking the defaults twice for each of 1,800 chats doubled what making the rows cost. The answer
/// for a chat with no pick is kept as well, which is most of them. Anything that writes a pick
/// says so through ``forget()``: the two stores' setters, a chat moving to another server, and on
/// Linux the settings file, which is the one other path into the defaults there. Not every change
/// to the defaults lets go, because something writes them on most list pushes and the memo would
/// then hold nothing.
public enum ChatPicks {
    struct Pick: Sendable {
        let model: String?
        let effort: String?
    }

    private struct Memo {
        var generation = 0
        var picks: [String: [String: Pick]] = [:]
    }

    private static let memo = Mutex(Memo())

    /// What this device picked for the chat, read from the defaults only the first time it is asked.
    /// A read that a write overtook is answered and not kept.
    static func pick(for entry: SessionEntry) -> Pick {
        let profileID = entry.profileID
        let sessionID = entry.session.id
        let (kept, generation) = memo.withLock { ($0.picks[profileID]?[sessionID], $0.generation) }
        if let kept { return kept }
        let key = "\(profileID)/\(sessionID)"
        let pick = Pick(
            model: ModelPreferenceStore.model(forKey: key)?.modelID,
            effort: EffortPreferenceStore.effort(forKey: key))
        memo.withLock { memo in
            guard memo.generation == generation else { return }
            memo.picks[profileID, default: [:]][sessionID] = pick
        }
        return pick
    }

    /// Lets go of every kept answer, so the next walk reads the defaults again.
    public static func forget() {
        memo.withLock { memo in
            memo.generation &+= 1
            memo.picks.removeAll()
        }
    }
}
