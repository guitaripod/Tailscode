/// What a key means to the place where a new shortcut is pressed. Almost every key can be one, so
/// almost every key is written down. The few that are not are what lets a person finish without a
/// pointer: Escape closes, Backspace takes back, Tab goes on to the buttons, and Enter goes ahead once
/// there is something to go ahead with. Each of them can still be bound by being typed.
public enum KeyCapture: Equatable, Sendable {
    case record
    case take
    case clear
    case close
    case leave

    /// `holds` is whether something has been pressed already. Until then Enter is a key like any other.
    public init(_ chord: KeyChord, holds: Bool) {
        let isHeld = chord.control || chord.alt
        switch chord.keyval {
        case Keymap.tab where !isHeld: self = .leave
        case Keymap.escape where !isHeld && !chord.shift: self = .close
        case Keymap.backspace where !isHeld && !chord.shift: self = .clear
        case Keymap.enter where !isHeld && !chord.shift && holds: self = .take
        default: self = .record
        }
    }
}
