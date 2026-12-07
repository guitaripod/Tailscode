import CodingAgentKit
import Foundation

/// The model and the effort a chat is filed under when the list is narrowed by them. A model is
/// filed by its family, the word a pill wears with no catalog behind it, so `opus`, `opus[1m]` and
/// `claude-opus-4-8` are one Opus and a local model is its own name; an effort by the level the
/// chat asked for, lower-cased, with opencode's `default` filed nowhere since it names no level.
public enum ChatModelFacet {
    public static func model(of run: ChatListVocabulary.ModelRun?) -> String? {
        guard let raw = run?.model.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
            !unnamed.contains(raw.lowercased())
        else { return nil }
        return ModelBadge.shortName(raw)
    }

    public static func effort(of run: ChatListVocabulary.ModelRun?) -> String? {
        ModelBadge.shownEffort(run?.effort)?.lowercased()
    }

    /// What an agent records for a chat left to the server's own pick, which names no model.
    static let unnamed: Set<String> = ["default", "auto"]

    /// The levels from least to most thinking, which is the order a control lists them in.
    static let ladder = ["minimal", "low", "medium", "high", "xhigh", "max", "ultracode"]

    /// Whether a level is worth offering: every level of the ladder that any chat runs at, and an
    /// agent's own word for one only once a few chats use it, so a level a single chat was sent
    /// with by hand does not sit in the control for good.
    public static func offers(effort: String, count: Int) -> Bool {
        ladder.contains(effort) ? count > 0 : count >= 3
    }

    public static func ordered(efforts: Set<String>) -> [String] {
        efforts.sorted { lhs, rhs in
            let left = ladder.firstIndex(of: lhs) ?? ladder.count
            let right = ladder.firstIndex(of: rhs) ?? ladder.count
            return left != right ? left < right : lhs < rhs
        }
    }

    public static func ordered(models: Set<String>) -> [String] {
        models.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
