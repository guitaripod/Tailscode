import CodingAgentKit
import Foundation

/// The pill names one thing. A slot of the party the person renamed is that name, because a name
/// they chose is how they think of it; anything else is the model's own word, with the agent in
/// front only where ``ModelNaming`` says so. No model picked is the server choosing.
public enum ModelPill {
    public static func word(
        for selection: ModelSelection?, effort: String?, in models: [ModelInfo],
        profileID: String? = nil
    ) -> ModelPillWord {
        guard let selection else {
            let auto = Localized.text("Auto")
            return ModelPillWord(shown: auto, said: auto)
        }
        return named(
            ModelBadge.word(for: selection, in: models), for: selection, effort: effort,
            profileID: profileID)
    }

    /// The same for a composer that already worked out the model's own word, which is what it
    /// wears unless the party holds a name for that model at that level.
    public static func named(
        _ word: String, for selection: ModelSelection?, effort: String?, profileID: String? = nil
    ) -> ModelPillWord {
        guard let name = ModelParty.name(of: selection, effort: effort, on: profileID),
            name.caseInsensitiveCompare(word) != .orderedSame
        else { return ModelPillWord(shown: word, said: word) }
        return ModelPillWord(shown: name, said: Localized.text("%@ · %@", name, word))
    }

    /// What a pill's word depends on beyond the pick itself: the party's names and the naming
    /// setting. A composer redraws its pill on each.
    public static let changes: [Notification.Name] = [ModelParty.didChange, ModelNaming.didChange]
}
