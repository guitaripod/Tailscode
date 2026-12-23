import Foundation

/// What the badge beside a prompt box says about where a letter goes: into the words, to vim, or,
/// when the box has let go of the keyboard, to the app.
public struct VimBadge: Equatable, Sendable {
    public enum Tone: Sendable, CaseIterable {
        case typing
        case commanding
        case selecting
        case app
    }

    public let words: String
    /// The command typed so far, `2d` or `"a`, so a half-finished one is never a surprise.
    public let command: String
    /// What the badge reads: the command while one is half typed, else the mode. One in place of the
    /// other, so what stands beside the badge does not shift with every `d`.
    public var face: String { command.isEmpty ? words : command }
    /// How many letters wide the badge is at least, which holds every mode a hand moves between.
    public static let width = 7
    public let tone: Tone
    public let help: String

    public init(_ engine: VimEngine, hasKeyboard: Bool) {
        guard hasKeyboard else {
            words = Localized.text("KEYS")
            command = ""
            tone = .app
            help = Localized.text("Keys work the app. Press i to write.")
            return
        }
        words = engine.mode.label
        command = engine.pending
        switch engine.mode {
        case .insert, .replace:
            tone = .typing
            help = Localized.text("Letters type. Esc turns them into commands.")
        case .normal:
            tone = .commanding
            help = Localized.text("Letters are vim commands on the draft. i types, Esc gives the keys back to the app.")
        case .visual, .visualLine:
            tone = .selecting
            help = Localized.text("Moving selects. Esc lets the selection go.")
        }
    }
}

/// The words the app uses to say which keys do what, read off the keys that are actually bound.
public enum KeyboardReading {
    /// What an empty prompt box says once a key has taken the keyboard out of it, or nothing when
    /// neither key is bound.
    public static func awayFromTheBox(_ keys: ShortcutSet) -> String? {
        let write = keys.effective["composer.write"]?.first
        let help = keys.effective["help.toggle"]?.first
        switch (write, help) {
        case (let write?, let help?): return Localized.text("%@ to write, %@ for every key", write, help)
        case (let write?, nil): return Localized.text("%@ to write", write)
        case (nil, let help?): return Localized.text("%@ for every key", help)
        case (nil, nil): return nil
        }
    }

    /// The letters that put a hand into the box the way vim's do: `i` where the caret was, `a` past
    /// it, `o` on a new line. Any other key bound to writing means `i`.
    public static func entry(for keyval: UInt32) -> VimKey {
        let key = VimKey(keyval: keyval, control: false)
        return key.character.map { "iIaAoO".contains($0) } == true ? key : VimKey(character: "i")
    }
}

extension KeyAction {
    /// Whether this takes a person to another chat, so a box they were commanding from lets go of
    /// the keyboard first: the next one of these has to be a key too, and not a letter in a draft.
    public var changesChat: Bool {
        switch self {
        case .selectNext, .selectPrevious, .selectFirst, .selectLast, .openSelected, .chatBack, .chatForward,
            .openChat:
            return true
        default: return false
        }
    }
}
