import Foundation

/// A place power shows itself, which a person turns on or off, turns up or down and dresses in a
/// style of its own (`PowerSetting`). Every client asks for what an area wears rather than for what
/// a tier looks like, so a new place to show power is a case here and its row in Settings.
public enum PowerArea: String, Sendable, CaseIterable, Hashable {
    /// The faces on rows, cards, shelves and peeks.
    case lists
    /// The face at the head of an open chat.
    case chat
    /// The fighters' fires in the Colosseum.
    case arena
    /// The light round the prompt box.
    case box
    /// What the box does as a level is picked.
    case pick
    /// The levels as keys on the keyboard, and the light of the one chosen under the rest of them.
    case keys
    /// The agent lifted out of its chat to transform when a message goes out stronger.
    case send
    /// The light racing round the window's edge, and the window taking the blow.
    case window
    case sound
    case touch
    /// What each level is called, beside it and called out on the blow.
    case names

    /// The areas as a person meets them in Settings: where the agents stand, where they type, what
    /// happens as power rises, and the words for it.
    public enum Group: String, Sendable, CaseIterable {
        case agents, box, rising, words

        public var areas: [PowerArea] {
            switch self {
            case .agents: return [.lists, .chat, .arena]
            case .box: return [.box, .pick, .keys]
            case .rising: return [.send, .window, .sound, .touch]
            case .words: return [.names]
            }
        }

        public var title: String {
            switch self {
            case .agents: return Localized.text("The agents")
            case .box: return Localized.text("The message box")
            case .rising: return Localized.text("When the power rises")
            case .words: return Localized.text("Words")
            }
        }
    }

    public var title: String {
        switch self {
        case .lists: return Localized.text("Chats in your lists")
        case .chat: return Localized.text("The open chat")
        case .arena: return Localized.text("Colosseum")
        case .box: return Localized.text("The ring round the box")
        case .pick: return Localized.text("Picking a level")
        case .keys: return Localized.text("The keyboard")
        case .send: return Localized.text("The transformation")
        case .window: return Localized.text("The edge of the window")
        case .sound: return Localized.text("Sounds")
        case .touch: return Localized.text("Haptics")
        case .names: return Localized.text("Names of the levels")
        }
    }

    public var detail: String {
        switch self {
        case .lists: return Localized.text("The light round every agent's face")
        case .chat: return Localized.text("The light round the agent at the top of its chat")
        case .arena: return Localized.text("The light round each fighter")
        case .box: return Localized.text("Light turning round the box you type in, at the level it will send")
        case .pick: return Localized.text("What the box does as you change the effort")
        case .keys: return Localized.text("A row of levels on it, and their light under its keys")
        case .send: return Localized.text("The agent powers up when a message goes out at a higher level")
        case .window: return Localized.text("Light races round it and the blow shakes it")
        case .sound: return Localized.text("Hear the power rise and land")
        case .touch: return Localized.text("Feel the charge and the blow")
        case .names: return Localized.text("Beside each effort, and called out when the power lands")
        }
    }

    /// Whether how strongly it shows is a person's to set; a name is there or it is not.
    public var isGraded: Bool { self != .names }

    /// How far its strength may be turned, 1 being as its style was drawn. A sound has no more than
    /// its whole.
    public var range: ClosedRange<Double> { self == .sound ? 0.05...1 : 0.2...2 }

    /// What a key or an accessibility gesture moves the strength by.
    public static let step = 0.1
}
