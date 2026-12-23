import Foundation

/// What a key means to an open menu or popover, the same in every one of them.
public enum MenuKey: Sendable, Equatable {
    case down
    case up
    case next
    case previous
    case first
    case last
    case press
    case close
    case hints
    /// Sideways is the control's: a slider in the menu moves by it.
    case across
    case nothing

    public init?(_ chord: KeyChord) {
        guard !chord.alt else { return nil }
        let letter = chord.keyval < 0xFF00 ? Keymap.scalar(chord.keyval).map(Character.init) : nil
        if chord.control {
            switch letter {
            case "n", "j": self = .down
            case "p", "k": self = .up
            default: return nil
            }
            return
        }
        switch chord.keyval {
        case Keymap.down: self = .down
        case Keymap.up: self = .up
        case Keymap.tab: self = chord.shift ? .previous : .next
        case Keymap.home: self = .first
        case Keymap.end: self = .last
        case Keymap.enter, 0x20: self = .press
        case Keymap.escape: self = .close
        case Keymap.left, Keymap.right: self = .across
        default:
            switch letter {
            case "j": self = .down
            case "k": self = .up
            case "g": self = chord.shift ? .last : .first
            case "l", "o": self = .press
            case "h", "q": self = .close
            case "s": self = .hints
            case .some: self = .nothing
            case nil: return nil
            }
        }
    }
}
