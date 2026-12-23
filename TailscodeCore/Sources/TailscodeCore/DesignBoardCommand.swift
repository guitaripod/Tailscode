import Foundation

/// What a key does on an open board, the same on every desktop. A mock is a page and may well have fields of its
/// own, so none of these is asked for while the keyboard is in it.
public enum DesignBoardCommand: Sendable, Equatable {
    case previous
    case next
    /// The artboard at this place, the first one being zero.
    case pick(Int)
    case notes
    case build
    case close

    public static func command(for chord: KeyChord) -> DesignBoardCommand? {
        guard !chord.control, !chord.alt, !chord.shift else { return nil }
        switch chord.keyval {
        case Keymap.left: return .previous
        case Keymap.right: return .next
        case Keymap.enter: return .build
        case Keymap.escape: return .close
        default: break
        }
        switch Keymap.scalar(chord.keyval) {
        case "h": return .previous
        case "l": return .next
        case "n": return .notes
        case let digit?: return digit.wholeNumberValue.flatMap { (1...9).contains($0) ? .pick($0 - 1) : nil }
        case nil: return nil
        }
    }

    /// The key the control for an artboard wears, for as many of them as have one.
    public static func key(ofArtboard index: Int) -> String? { (0..<9).contains(index) ? "\(index + 1)" : nil }
}

extension DesignBoardState {
    /// Shows what a key asks to see, and says whether it asked for that: what is built or closed is the window's to
    /// do. A number past the last artboard shows nothing new.
    public mutating func show(_ command: DesignBoardCommand) -> Bool {
        switch command {
        case .previous: step(-1)
        case .next: step(1)
        case .pick(let index): if index < artboards.count { select(index) }
        case .notes: showsNotes.toggle()
        case .build, .close: return false
        }
        return true
    }
}
