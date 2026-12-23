import Foundation

/// Letters laid over everything a pointer could press, so a hand on the keys presses any of it by
/// typing them. Shift on the last letter asks for the control's menu instead.
public struct KeyHints: Equatable, Sendable {
    public enum Answer: Equatable, Sendable {
        /// A letter was typed or taken back, and the labels that do not begin with the rest are out.
        case narrowed
        /// One control is meant, by its place in the list the hints were made for.
        case chosen(Int, menu: Bool)
        /// The letter begins no label that is left, so a slip presses nothing and changes nothing.
        case ignored
        /// The key was not one of the hints', which go.
        case left
    }

    /// How many seconds after the letters came up what is in sight is looked over once more. A list that was
    /// just putting its rows back had none to give letters to, and nobody has read any this soon, so all of
    /// them can still be given out anew.
    public static let secondLook = 0.2

    public let labels: [String]
    public private(set) var typed = ""

    public init(count: Int) { labels = Self.labels(count) }

    /// `written` holds, for each control, the letter that stands on it already because that key presses
    /// it, such as an answer to an approval. The same letter chooses it here and begins no other label,
    /// so nobody who types what they read on one control presses another. A letter that stands on two
    /// of them chooses neither.
    public init(written: [Character?]) { labels = Self.labels(around: written.map { $0.map { String($0).lowercased() } }) }

    /// Whether what is typed so far can still end in this control.
    public func remains(_ index: Int) -> Bool { labels[index].hasPrefix(typed) }

    public mutating func press(_ chord: KeyChord) -> Answer {
        guard !chord.control, !chord.alt else { return .left }
        if chord.keyval == Keymap.backspace, !typed.isEmpty {
            typed.removeLast()
            return .narrowed
        }
        guard chord.keyval < 0xFF00, let letter = Keymap.scalar(chord.keyval), letter.isLetter else { return .left }
        let next = typed + String(letter).lowercased()
        guard labels.contains(where: { $0.hasPrefix(next) }) else { return .ignored }
        typed = next
        return labels.firstIndex(of: next).map { .chosen($0, menu: chord.shift) } ?? .narrowed
    }

    /// The letters in the order a hand reaches them, the home row first.
    private static let letters = Array("asdfghjkleiruowtynvmcpqbxz")

    /// A label for each of `count` controls, none the beginning of another, so the last letter of one
    /// always presses it: one letter while they last, then the hardest letters each open into pairs.
    static func labels(_ count: Int, sparing spared: Set<String> = []) -> [String] {
        let letters = letters.map(String.init).filter { !spared.contains($0) }
        var labels = letters
        var opened = labels.count - 1
        while labels.count < count {
            let stem = labels.remove(at: opened)
            labels += letters.map { stem + $0 }
            opened = opened > 0 ? opened - 1 : labels.count - 1
        }
        return Array(labels.prefix(count))
    }

    private static func labels(around written: [String?]) -> [String] {
        let taken = Set(written.compactMap { $0 })
        guard !taken.isEmpty, taken.count < letters.count - 1 else { return labels(written.count) }
        let own = written.map { letter in written.filter { $0 == letter }.count == 1 ? letter : nil }
        var rest = labels(own.filter { $0 == nil }.count, sparing: taken).makeIterator()
        return own.map { $0 ?? rest.next() ?? "" }
    }

    /// When a control's turn comes for a label, the shortest and nearest letters going first.
    public enum Turn: Int, Comparable, Sendable {
        /// Nothing but the letters presses it.
        case first
        /// It is a detail of something that has letters itself, such as the mark box of a row.
        case detail
        /// A key of its own already does the same.
        case keyed
        /// One of the window's own buttons.
        case frame

        public static func < (one: Self, other: Self) -> Bool { one.rawValue < other.rawValue }
    }

    /// The order controls are given their labels in: turn by turn, and within one the way they are
    /// read, line by line.
    public static func order(_ frames: [SplitRect], turns: [Turn]) -> [Int] {
        var lines: [(middle: Double, members: [Int])] = []
        for index in frames.indices.sorted(by: { (frames[$0].midY, $0) < (frames[$1].midY, $1) }) {
            if let line = lines.last, frames[index].midY - line.middle <= sameLine {
                lines[lines.count - 1].members.append(index)
            } else {
                lines.append((frames[index].midY, [index]))
            }
        }
        let read = lines.flatMap { line in
            line.members.sorted { (frames[$0].x, $0) < (frames[$1].x, $1) }
        }
        return read.enumerated().sorted { (turns[$0.element], $0.offset) < (turns[$1.element], $1.offset) }.map(\.element)
    }

    /// How far apart two controls' middles may lie and still be read as standing on one line.
    private static let sameLine = 10.0
}
