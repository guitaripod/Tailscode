import Foundation

/// A key that belongs to one control of one surface, such as the one that saves the picture a viewer
/// shows. Nobody rebinds it, so the control is named after the key itself, and that is what it wears.
public struct SurfaceKey: Sendable, Equatable {
    /// When the key does what its control does.
    public enum Moment: String, Sendable, CaseIterable {
        /// While no words are being typed.
        case commanding
        /// Only while words are being typed on its own surface: the keys of a search field.
        case typing
        /// Whether or not words are being typed on its surface.
        case always
        /// While there are no words to leave first: the Escape that closes a window, which takes the
        /// keyboard off words being typed before it does.
        case leaving
    }

    public let chord: KeyChord
    public let moment: Moment

    /// A key as `KeySpec` writes it, or nothing when it is not one key.
    public init?(_ spec: String, _ moment: Moment = .commanding) {
        guard let parsed = KeySpec.parse(spec), parsed.chords.count == 1, let chord = parsed.chords.first else { return nil }
        self.chord = chord
        self.moment = moment
    }

    private static let mark = "key."

    /// What a control is tagged with in place of a shortcut's name.
    public var name: String { "\(Self.mark)\(moment.rawValue) \(chord.spec)" }

    /// The key a tag stands for, when it stands for one rather than for a shortcut.
    public init?(name: String) {
        guard name.hasPrefix(Self.mark), let gap = name.firstIndex(of: " ") else { return nil }
        guard let moment = Moment(rawValue: String(name[..<gap].dropFirst(Self.mark.count))) else { return nil }
        self.init(String(name[name.index(after: gap)...]), moment)
    }

    /// Whether it works now. `typesHere` says that words are being typed on the control's surface,
    /// `typesElsewhere` that they are being typed on another one, and `hasWords` that there are some
    /// there already.
    public func works(typesHere: Bool, typesElsewhere: Bool, hasWords: Bool = true) -> Bool {
        switch moment {
        case .commanding: return !typesHere && !typesElsewhere
        case .typing: return typesHere
        case .always: return !typesElsewhere
        case .leaving: return !(typesHere || typesElsewhere) || !hasWords
        }
    }
}
