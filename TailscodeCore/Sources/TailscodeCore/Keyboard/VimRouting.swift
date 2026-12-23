import Foundation

/// What becomes of a key pressed while a prompt box has the keyboard and vim is on.
public enum VimRoute: Equatable, Sendable {
    /// Vim reads it.
    case vim
    /// It is one of the app's own keys, or finishes one of its two-key sequences.
    case run(KeyAction)
    /// It begins one of the app's two-key sequences, which the next key is read with.
    case pending([KeyChord])
    /// It is the text view's: a chord neither vim nor the app has a meaning for while typing.
    case text
    /// It means nothing here and is dropped, so no letter ever types itself from normal mode.
    case nothing
}

extension VimEngine {
    /// Whose a key is while the box has the keyboard.
    ///
    /// Vim has every plain key, in the box and nowhere else: the app's own letters answer once the
    /// box lets go of the keyboard, so `x` deletes a character here and a chat there and never the
    /// other way round. The app keeps its chords, apart from the few vim has for a hand on the draft,
    /// and three plain keys that open something: `?`, `:` and Tab. `j` and `k` scroll the
    /// conversation behind a draft of one row, where they could go nowhere.
    public func route(_ key: VimKey, chord: KeyChord?, keys: ShortcutSet, pending: [KeyChord]) -> VimRoute {
        guard let chord else { return mode.types ? .text : .nothing }
        let app = appRoute(chord, keys: keys, pending: pending)
        if !pending.isEmpty { return key.leaves ? .nothing : app }
        if key.leaves || awaitsMore { return .vim }
        if chord.alt { return app }
        if chord.control { return vimHasChord(key, chord: chord, keys: keys) ? .vim : app }
        if key.isEnter || key.isBackspace { return .vim }
        guard key.character != nil || key.named != nil else { return app }
        guard mode == .normal else { return .vim }
        if let row = scrolls(key) { return key.named == nil ? app : .run(row) }
        return key.character.map { "?:".contains($0) } == true ? app : .vim
    }

    /// Whether these keys, pressed one after another while the box has the keyboard, end in this
    /// action of the app's.
    public func leads(_ chords: [KeyChord], to action: KeyAction, keys: ShortcutSet) -> Bool {
        var pending: [KeyChord] = []
        for chord in chords {
            switch route(VimKey(chord), chord: chord, keys: keys, pending: pending) {
            case .pending(let held): pending = held
            case .run(let found): return found == action && chord == chords.last
            case .vim, .text, .nothing: return false
            }
        }
        return false
    }

    /// The app's answer to a chord, in the table for what a letter does in this mode.
    private func appRoute(_ chord: KeyChord, keys: ShortcutSet, pending: [KeyChord]) -> VimRoute {
        let context: KeyContext = mode.types ? .insert : .normal
        switch keys.resolve(chord, context: context, pending: pending, awaitingApproval: false) {
        case .run(let action): return .run(action)
        case .pending(let chords): return .pending(chords)
        case .unbound: return mode.types && pending.isEmpty ? .text : .nothing
        }
    }

    /// Whether a control chord is one of vim's in this mode. One the person has bound for writing
    /// is theirs, whatever vim would have made of it.
    private func vimHasChord(_ key: VimKey, chord: KeyChord, keys: ShortcutSet) -> Bool {
        guard let character = key.character, !chord.shift else { return key.isEnter && !mode.types }
        let bound = keys.resolve(chord, context: .insert, pending: [], awaitingApproval: false)
        guard bound == .unbound else { return false }
        switch mode {
        case .insert, .replace: return "hwuor".contains(character)
        case .normal: return "rax".contains(character)
        case .visual, .visualLine: return "cxa".contains(character)
        }
    }

    /// Which way `j`, `k` and the arrows scroll the conversation when the draft is drawn on one row.
    private func scrolls(_ key: VimKey) -> KeyAction? {
        let down = key.character == "j" || key.named == .down
        guard down || key.character == "k" || key.named == .up, isOneRow else { return nil }
        return down ? .scrollDown : .scrollUp
    }

    private var isOneRow: Bool {
        guard let drawnLine else { return text.lines.count == 1 }
        let offset = text.offset(of: cursor)
        return drawnLine(offset, 1, nil) == nil && drawnLine(offset, -1, nil) == nil
    }
}

extension VimKey {
    /// The key a chord is pressed with, its letter a capital when Shift is held.
    init(_ chord: KeyChord) {
        let letter = chord.keyval < 0xFF00 ? Keymap.scalar(chord.keyval) : nil
        self.init(
            keyval: chord.keyval, control: chord.control,
            character: letter.flatMap { chord.shift ? String($0).uppercased().first : $0 })
    }

    /// A key as GDK numbers it, which is how both desktops name one. `character` is what the toolkit
    /// says the key writes; without it the number itself is read. A dead key counts as the mark
    /// printed on it, since in normal mode there is no letter coming for it to sit on.
    public init(keyval pressed: UInt32, control: Bool, character: Character? = nil) {
        let keyval = Keymap.offKeypad(pressed)
        let named = Self.names[keyval]
        let written: Character?
        if let mark = Self.marks[keyval] {
            written = mark
        } else if (0xFE00...0xFFFF).contains(keyval) {
            written = nil
        } else {
            written = character ?? Keymap.scalar(keyval > 0x0100_0000 ? keyval - 0x0100_0000 : keyval)
        }
        self.init(
            character: written, isEscape: keyval == Keymap.escape,
            isEnter: keyval == Keymap.enter,
            isBackspace: keyval == Keymap.backspace, control: control, named: named)
    }

    /// The keys that move or delete.
    private static let names: [UInt32: Named] = [
        Keymap.left: .left, Keymap.right: .right, Keymap.up: .up, Keymap.down: .down,
        Keymap.home: .home, Keymap.end: .end, Keymap.delete: .delete,
    ]

    /// What dead keys write.
    private static let marks: [UInt32: Character] = [
        0xFE50: "`", 0xFE51: "'", 0xFE52: "^", 0xFE53: "~", 0xFE57: "\"",
    ]
}
