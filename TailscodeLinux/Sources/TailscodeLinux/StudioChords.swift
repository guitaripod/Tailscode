import TailscodeCore

/// The Studio's chords as a tooltip names them, beside what they do. What each of them means is
/// `ImageGenCommand`'s.
enum StudioChords {
    static let save = "Ctrl+S"
    static let again = "Ctrl+G"
    static let editThis = "Ctrl+Shift+E"
    static let enhance = "Ctrl+E"
    static let stop = "Ctrl+."

    static func chord(for action: ImageGenAction) -> String? {
        switch action {
        case .save: return save
        case .copy: return "Ctrl+C"
        case .open: return "Ctrl+O"
        case .again: return again
        case .several: return "Ctrl+Shift+G"
        case .reference: return editThis
        case .recall, .hide, .unhide, .share, .discard, .stage: return nil
        }
    }

    static func hint(_ words: String, _ chord: String?) -> String {
        [words, chord].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
