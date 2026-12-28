import CodingAgentKit
import Foundation

/// Whether a model is named with the agent that runs it in front, as in "OpenCode · Sonnet".
///
/// Off unless the person asks for it. A pill and a chip have room for one name, and the name a
/// person looks for is the model's: the agent is the same word on every chat with that agent, it
/// is said by the picker's own headings, by a row's origin where a list holds more than one agent
/// and by the pill on hover, and in front of the model it pushes the one word that differs off the
/// end of the pill. Someone who runs one model through several agents can have it back. One key
/// on every client, like the theme.
public enum ModelNaming {
    public static let defaultsKey = "tailscode.modelNaming.agent"
    public static let didChange = Notification.Name("tailscode.modelNaming.didChange")

    private static let flag = HeldFlag(defaultsKey)

    public static var namesAgent: Bool { flag.isOn }

    public static func setNamesAgent(_ value: Bool) {
        if value {
            UserDefaults.standard.set(true, forKey: defaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        }
        flag.turned(to: value)
        StoreNotice.post(didChange)
    }

    public static var title: String { Localized.text("Agent before the model") }
    public static var explanation: String {
        Localized.text(
            "A model is named by itself, as in Sonnet. Turned on, the agent that runs it comes first wherever a model is named, as in OpenCode · Sonnet.")
    }
}

/// What the composer's pill wears for the model a send would use, and what it says in full.
public struct ModelPillWord: Equatable, Sendable {
    /// The pill's own word: the name the person gave the model in their party, or the model's.
    public let shown: String
    /// The same for a pointer resting on the pill and for a screen reader, where a given name is
    /// followed by the model it stands for.
    public let said: String

    public init(shown: String, said: String) {
        self.shown = shown
        self.said = said
    }
}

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
