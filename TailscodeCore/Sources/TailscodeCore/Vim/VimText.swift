import Foundation

/// Where vim stands: a line, and a character on it. A column equal to the line's length is the
/// place after its last character, where insert mode types and where a visual selection takes the
/// line break with it.
struct VimPosition: Comparable, Sendable {
    var line: Int
    var column: Int

    init(_ line: Int, _ column: Int) {
        self.line = line
        self.column = column
    }

    static func < (left: VimPosition, right: VimPosition) -> Bool {
        left.line == right.line ? left.column < right.column : left.line < right.line
    }
}

/// A draft the way vim holds one, as lines of characters rather than one long string, because
/// nearly everything vim does is a rule about lines.
struct VimText: Equatable, Sendable {
    var lines: [[Character]]

    init(_ text: String) {
        lines = [[]]
        for character in text {
            if VimText.breaksLine(character) {
                lines.append([])
            } else {
                lines[lines.count - 1].append(character)
            }
        }
    }

    static func breaksLine(_ character: Character) -> Bool {
        character == "\n" || character == "\r\n" || character == "\r"
    }

    var string: String { lines.map { String($0) }.joined(separator: "\n") }

    var isEmpty: Bool { lines.count == 1 && lines[0].isEmpty }

    /// How many lines at the top and at the bottom two drafts have in common.
    func linesShared(with other: VimText) -> (above: Int, below: Int) {
        let shorter = min(other.lines.count, lines.count)
        var above = 0
        while above < shorter, other.lines[above] == lines[above] { above += 1 }
        var below = 0
        while below < shorter - above, other.lines[other.lastLine - below] == lines[lastLine - below] { below += 1 }
        return (above, below)
    }

    var lastLine: Int { lines.count - 1 }

    func length(_ line: Int) -> Int { lines[line].count }

    /// The place `offset` characters into the draft, a line break counting as one.
    func position(at offset: Int) -> VimPosition {
        var left = max(0, offset)
        for (index, line) in lines.enumerated() {
            if left <= line.count { return VimPosition(index, left) }
            left -= line.count + 1
        }
        return VimPosition(lastLine, length(lastLine))
    }

    func offset(of position: VimPosition) -> Int {
        lines[..<min(position.line, lines.count)].reduce(0) { $0 + $1.count + 1 } + position.column
    }

    /// The character at a place, nil past a line's end, where vim sees the line break.
    func character(at position: VimPosition) -> Character? {
        guard lines.indices.contains(position.line) else { return nil }
        let line = lines[position.line]
        return line.indices.contains(position.column) ? line[position.column] : nil
    }

    static func isBlank(_ character: Character?) -> Bool { character == " " || character == "\t" }

    /// The column of a line's first character that is not a space, or its last when it is all
    /// spaces, which is where vim's `^` lands.
    func firstNonBlank(_ line: Int) -> Int {
        let characters = lines[line]
        return characters.firstIndex { !VimText.isBlank($0) } ?? max(0, characters.count - 1)
    }

    /// How many blanks a line opens with, all of it when it is only blanks.
    func indent(_ line: Int) -> Int {
        lines[line].firstIndex { !VimText.isBlank($0) } ?? length(line)
    }

    /// Whether a place is at or before the first character of its line that is not a space.
    func inIndent(_ position: VimPosition, extra: Int = 0) -> Bool {
        indent(position.line) >= position.column + extra
    }

    func isWhite(_ line: Int) -> Bool { lines[line].allSatisfy { VimText.isBlank($0) } }

    /// How many cells of a fixed-width screen a character takes at `cell`: a tab runs to the next
    /// stop, and the scripts and pictures that are drawn double count two.
    static func cells(of character: Character, at cell: Int) -> Int {
        if character == "\t" { return 8 - cell % 8 }
        guard let first = character.unicodeScalars.first, first.value >= 0x1100 else { return 1 }
        if first.properties.isEmojiPresentation { return 2 }
        switch first.value {
        case 0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF,
            0xA000...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F, 0xFF00...0xFF60,
            0xFFE0...0xFFE6, 0x20000...0x3FFFD:
            return 2
        default:
            return 1
        }
    }

    /// The screen cell a place starts at, which is what `j` and `k` remember rather than a count
    /// of characters.
    func cell(of position: VimPosition) -> Int {
        var cell = 0
        for character in lines[position.line].prefix(position.column) {
            cell += VimText.cells(of: character, at: cell)
        }
        return cell
    }

    /// The column on `line` that covers a screen cell, at most `limit`.
    func column(on line: Int, cell wanted: Int, limit: Int) -> Int {
        guard wanted != .max else { return limit }
        var cell = 0
        for (column, character) in lines[line].enumerated() {
            let width = VimText.cells(of: character, at: cell)
            if wanted < cell + width { return min(column, limit) }
            cell += width
        }
        return limit
    }

    /// Takes what lies from `start` up to `end` out and hands it back as lines.
    mutating func remove(from start: VimPosition, to end: VimPosition) -> [[Character]] {
        guard start < end else { return [[]] }
        if start.line == end.line {
            let taken = Array(lines[start.line][start.column..<end.column])
            lines[start.line].removeSubrange(start.column..<end.column)
            return [taken]
        }
        var taken = [Array(lines[start.line][start.column...])]
        taken += lines[(start.line + 1)..<end.line]
        taken.append(Array(lines[end.line][..<end.column]))
        let joined = Array(lines[start.line][..<start.column]) + lines[end.line][end.column...]
        lines.replaceSubrange(start.line...end.line, with: [joined])
        return taken
    }

    func copy(from start: VimPosition, to end: VimPosition) -> [[Character]] {
        var other = self
        return other.remove(from: start, to: end)
    }

    /// Puts lines of characters in at a place, the first joining what stands before it and the
    /// last what stands after, and answers with the place just past them.
    @discardableResult
    mutating func insert(_ piece: [[Character]], at start: VimPosition) -> VimPosition {
        guard let first = piece.first, let last = piece.last else { return start }
        if piece.count == 1 {
            lines[start.line].insert(contentsOf: first, at: start.column)
            return VimPosition(start.line, start.column + first.count)
        }
        let tail = Array(lines[start.line][start.column...])
        var fresh = piece
        fresh[0] = Array(lines[start.line][..<start.column]) + first
        fresh[fresh.count - 1] = last + tail
        lines.replaceSubrange(start.line...start.line, with: fresh)
        return VimPosition(start.line + piece.count - 1, last.count)
    }
}

/// What kind of character vim takes one for when it decides where a word ends: blanks, marks,
/// the letters of a word, and the scripts that are written without spaces, each its own kind.
enum VimCharacterClass {
    static let blank = 0
    static let mark = 1
    static let word = 2
    static let picture = 3

    static func of(_ character: Character?, bigWord: Bool) -> Int {
        guard let character, !VimText.isBlank(character) else { return blank }
        let kind = kind(of: character)
        return kind != blank && bigWord ? mark : kind
    }

    private static func kind(of character: Character) -> Int {
        guard let scalar = character.unicodeScalars.first else { return blank }
        let value = scalar.value
        if value < 0x100 {
            if value == 0xA0 { return blank }
            if character == "_" || (0x30...0x39).contains(value) { return word }
            if value < 0x80 { return scalar.properties.isAlphabetic ? word : mark }
            return value >= 0xC0 ? word : (scalar.properties.isAlphabetic ? word : mark)
        }
        switch value {
        case 0x2000...0x200B, 0x2028...0x2029, 0x202F, 0x205F, 0x3000: return blank
        case 0x3040...0x309F: return 0x3040
        case 0x30A0...0x30FF: return 0x30A0
        case 0x3300...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F: return 0x4E00
        case 0xAC00...0xD7A3: return 0xAC00
        case 0x2070...0x207F: return 0x2070
        case 0x2080...0x2094: return 0x2080
        default: break
        }
        if scalar.properties.isEmojiPresentation { return picture }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
            .decimalNumber, .letterNumber, .otherNumber, .nonspacingMark, .spacingMark,
            .enclosingMark:
            return word
        default:
            return mark
        }
    }
}

/// A place walked over a draft a character at a time, line breaks included, the way vim's own
/// word and sentence rules are written: each step says whether it stayed on its line, crossed to
/// another, or could not be taken.
struct VimWalker {
    enum Step { case moved, reachedEnd, crossed, stuck }

    let text: VimText
    var at: VimPosition
    var bigWord = false

    init(_ text: VimText, at: VimPosition, bigWord: Bool = false) {
        self.text = text
        self.at = at
        self.bigWord = bigWord
    }

    var character: Character? { text.character(at: at) }

    var kind: Int { VimCharacterClass.of(character, bigWord: bigWord) }

    var onEmptyLine: Bool { text.lines[at.line].isEmpty }

    /// One character forward, the line's end being a place of its own.
    mutating func forward() -> Step {
        let length = text.length(at.line)
        if at.column < length {
            at.column += 1
            return at.column < length ? .moved : .reachedEnd
        }
        guard at.line < text.lastLine else { return .stuck }
        at = VimPosition(at.line + 1, 0)
        return .crossed
    }

    mutating func back() -> Step {
        if at.column > 0 {
            at.column -= 1
            return .moved
        }
        guard at.line > 0 else { return .stuck }
        at = VimPosition(at.line - 1, text.length(at.line - 1))
        return .crossed
    }

    /// One character forward that never rests on a line's end unless the line is empty.
    @discardableResult
    mutating func forwardSkippingEnds() -> Step {
        let step = forward()
        if step == .crossed || step == .reachedEnd, at.column > 0 { return forward() }
        return step
    }

    @discardableResult
    mutating func backSkippingEnds() -> Step {
        let step = back()
        if step == .crossed, at.column > 0 { return back() }
        return step
    }

    /// Runs over every character of one kind, and says whether the draft ended first.
    private mutating func skip(_ kind: Int, forward isForward: Bool) -> Bool {
        while self.kind == kind {
            if (isForward ? forward() : back()) == .stuck { return true }
        }
        return false
    }

    /// `w`. With `stopsAtLineEnd`, the last word counted stops at its line's end rather than
    /// running on to the next line's first, which is how `dw` keeps a line whole.
    mutating func nextWord(_ count: Int, stopsAtLineEnd: Bool) -> Bool {
        var left = count
        while left > 0 {
            left -= 1
            let kind = self.kind
            let onLastLine = at.line == text.lastLine
            var step = forward()
            if step == .stuck || (onLastLine && step != .moved) { return false }
            if step != .moved, stopsAtLineEnd, left == 0 { return true }
            if kind != VimCharacterClass.blank {
                while self.kind == kind {
                    step = forward()
                    if step == .stuck || (step != .moved && stopsAtLineEnd && left == 0) { return true }
                }
            }
            while self.kind == VimCharacterClass.blank {
                if at.column == 0, onEmptyLine { break }
                step = forward()
                if step == .stuck || (step != .moved && stopsAtLineEnd && left == 0) { return true }
            }
        }
        return true
    }

    /// `b`.
    mutating func previousWord(_ count: Int, stopsInWord: Bool = false) -> Bool {
        var stops = stopsInWord
        for _ in 0..<count {
            let kind = self.kind
            if back() == .stuck { return false }
            var finished = false
            if !stops || kind == self.kind || kind == VimCharacterClass.blank {
                while self.kind == VimCharacterClass.blank {
                    if at.column == 0, onEmptyLine {
                        finished = true
                        break
                    }
                    if back() == .stuck { return true }
                }
                if !finished, skip(self.kind, forward: false) { return true }
            }
            if !finished { _ = forward() }
            stops = false
        }
        return true
    }

    /// `e`. `stopsInWord` leaves a word already stood on the end of, and `stopsOnEmptyLine` ends
    /// the run at a line with nothing on it.
    mutating func wordEnd(_ count: Int, stopsInWord: Bool = false, stopsOnEmptyLine: Bool = false) -> Bool {
        var stops = stopsInWord
        for _ in 0..<count {
            let kind = self.kind
            if forward() == .stuck { return false }
            var finished = false
            if self.kind == kind, kind != VimCharacterClass.blank {
                if skip(kind, forward: true) { return false }
            } else if !stops || kind == VimCharacterClass.blank {
                while self.kind == VimCharacterClass.blank {
                    if stopsOnEmptyLine, at.column == 0, onEmptyLine {
                        finished = true
                        break
                    }
                    if forward() == .stuck { return false }
                }
                if !finished, skip(self.kind, forward: true) { return false }
            }
            if !finished { _ = back() }
            stops = false
        }
        return true
    }

    /// `ge`.
    mutating func previousWordEnd(_ count: Int, stopsAtLineEnd: Bool = false) -> Bool {
        for _ in 0..<count {
            let kind = self.kind
            var step = back()
            if step == .stuck { return false }
            if stopsAtLineEnd, step == .crossed { return true }
            if kind != VimCharacterClass.blank {
                while self.kind == kind {
                    step = back()
                    if step == .stuck || (stopsAtLineEnd && step == .crossed) { return true }
                }
            }
            while self.kind == VimCharacterClass.blank {
                if at.column == 0, onEmptyLine { break }
                step = back()
                if step == .stuck || (stopsAtLineEnd && step == .crossed) { return true }
            }
        }
        return true
    }

    /// Back to where the run of one kind of character this place is in begins, on its own line.
    mutating func startOfRun() {
        let kind = self.kind
        while at.column > 0 {
            at.column -= 1
            if self.kind != kind {
                at.column += 1
                break
            }
        }
    }
}
