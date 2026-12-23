import Foundation

/// How much a motion takes when an operator is waiting for it: up to its end, its end as well, or
/// whole lines.
enum VimReach: Sendable { case exclusive, inclusive, lines }

/// Where a motion or a text object lands. A text object also says where it starts.
struct VimLanding: Sendable {
    var start: VimPosition?
    var end: VimPosition
    var reach: VimReach
    /// The motion went up or down, so the cell it aims for is the one remembered and not the one
    /// it landed on.
    var keepsCell = false
    /// The cell going up or down aims for after this, when it is not the one landed on: `$` asks for
    /// the end of every line.
    var aim: Int?
    /// The line break this ends on goes too: `d` and backspace at a line's front joins it to the one
    /// above.
    var keepsBreak = false
    /// The visual mode a text object leaves the selection in, nil when it keeps the one it had.
    var selects: VimMode?
    /// The motion ran out of draft before it was done: the caret goes as far as it got, and an
    /// operator waiting for it does nothing.
    var cancelsOperator = false

    init(
        _ end: VimPosition, _ reach: VimReach, from start: VimPosition? = nil, keepsCell: Bool = false,
        aim: Int? = nil
    ) {
        self.start = start
        self.end = end
        self.reach = reach
        self.keepsCell = keepsCell
        self.aim = aim
    }
}

extension VimText {
    static let brackets: [Character: Character] = ["(": ")", "[": "]", "{": "}"]

    /// `}` and `{`: the next line with nothing on it after some that have something.
    func paragraph(from start: Int, forward: Bool, count: Int) -> (at: VimPosition, inclusive: Bool)? {
        var line = start
        for left in (0..<count).reversed() {
            var passedWords = false
            var first = true
            while true {
                if !lines[line].isEmpty { passedWords = true }
                if !first, passedWords, lines[line].isEmpty { break }
                let next = line + (forward ? 1 : -1)
                guard lines.indices.contains(next) else {
                    if left > 0 { return nil }
                    break
                }
                line = next
                first = false
            }
        }
        if forward, line == lastLine, length(line) > 0 {
            return (VimPosition(line, length(line) - 1), true)
        }
        return (VimPosition(line, 0), false)
    }

    /// `)` and `(`: the start of the next sentence or of this one. A sentence ends at a stop with
    /// a space or a line's end after it, or at an empty line.
    func sentence(from start: VimPosition, forward: Bool, count: Int) -> VimPosition? {
        var walker = VimWalker(self, at: start)
        var left = count
        while left > 0 {
            left -= 1
            let before = walker.at
            var landed = false
            if walker.character == nil {
                repeat {
                    if step(&walker, forward: forward) == .stuck { break }
                } while walker.character == nil
                landed = forward
            } else if !forward {
                walker.backSkippingEnds()
            }
            var trailing = true
            if !landed {
                rewindOverEnding(&walker, forward: forward)
                let line = walker.at.line
                search: while true {
                    guard let character = walker.character else {
                        if !forward, walker.at.line != line { walker.at = VimPosition(walker.at.line + 1, 0) }
                        break
                    }
                    if ".!?".contains(character), let after = pastEnding(walker) {
                        walker.at = after
                        break search
                    }
                    if step(&walker, forward: forward) == .stuck {
                        if left > 0 { return nil }
                        trailing = false
                        break
                    }
                }
            }
            while trailing, VimText.isBlank(walker.character) {
                if walker.forwardSkippingEnds() == .stuck { break }
            }
            if walker.at == before {
                let moved = forward ? walker.forwardSkippingEnds() : walker.backSkippingEnds()
                if moved == .stuck {
                    if left > 0 { return nil }
                    break
                }
                left += 1
            }
        }
        return walker.at
    }

    @discardableResult
    private func step(_ walker: inout VimWalker, forward: Bool) -> VimWalker.Step {
        forward ? walker.forwardSkippingEnds() : walker.backSkippingEnds()
    }

    /// Steps back over the blanks, quotes and closing brackets a sentence ends in, so a search that
    /// starts between two sentences belongs to the first.
    private func rewindOverEnding(_ walker: inout VimWalker, forward: Bool) {
        var foundStop = false
        while let character = walker.character, VimText.isBlank(character) || ".!?)]\"'".contains(character) {
            var before = walker
            if before.backSkippingEnds() == .stuck || (lines[before.at.line].isEmpty && forward) { return }
            if foundStop { return }
            if ".!?".contains(character) { foundStop = true }
            if ")]\"'".contains(character), !(before.character.map { ".!?)]\"'".contains($0) } ?? false) { return }
            walker = before
        }
    }

    /// The place just past a stop and what closes with it, when a space or the line's end follows.
    private func pastEnding(_ start: VimWalker) -> VimPosition? {
        var walker = start
        var stuck = false
        repeat {
            stuck = walker.forward() == .stuck
        } while !stuck && (walker.character.map { ")]\"'".contains($0) } ?? false)
        guard stuck || walker.character == nil || VimText.isBlank(walker.character) else { return nil }
        if walker.character == nil { _ = walker.forward() }
        return walker.at
    }

    /// `%`: the bracket that answers the first one at or after a place on its line.
    func matchingBracket(from start: VimPosition) -> VimPosition? {
        let line = lines[start.line]
        guard let column = line.indices.first(where: { $0 >= start.column && "()[]{}".contains(line[$0]) })
        else { return nil }
        let at = VimPosition(start.line, column)
        let character = line[column]
        if let close = VimText.brackets[character] {
            return unclosed(from: at, open: character, close: close, forward: true)
        }
        guard let open = VimText.brackets.first(where: { $0.value == character })?.key else { return nil }
        return unclosed(from: at, open: open, close: character, forward: false)
    }

    /// The bracket that closes or opens the block a place is in, not counting the place itself.
    func unclosed(
        from start: VimPosition, open: Character, close: Character, forward: Bool
    ) -> VimPosition? {
        var walker = VimWalker(self, at: start)
        var depth = 0
        while (forward ? walker.forward() : walker.back()) != .stuck {
            guard let character = walker.character else { continue }
            if character == (forward ? close : open) {
                if depth == 0 { return walker.at }
                depth -= 1
            } else if character == (forward ? open : close) {
                depth += 1
            }
        }
        return nil
    }

    /// `f`, `F`, `t` and `T`: the count'th time a character comes on its line. A repeated `t` that
    /// already stands beside its character looks past it.
    func find(
        _ target: Character, from start: VimPosition, forward: Bool, till: Bool, count: Int, repeated: Bool = false
    ) -> VimPosition? {
        let line = lines[start.line]
        var column = start.column
        var left = count
        if repeated, till, count == 1 {
            let beside = column + (forward ? 1 : -1)
            if line.indices.contains(beside), line[beside] == target { column = beside }
        }
        while left > 0 {
            repeat {
                column += forward ? 1 : -1
                guard line.indices.contains(column) else { return nil }
            } while line[column] != target
            left -= 1
        }
        return VimPosition(start.line, till ? column + (forward ? -1 : 1) : column)
    }

    /// The next place a run of characters stands, wrapping round the draft. Small letters match
    /// either case and a capital asks for itself, the way `ignorecase` with `smartcase` reads.
    func search(
        _ pattern: String, from start: VimPosition, forward: Bool, wholeWord: Bool = false, matchCase: Bool? = nil
    ) -> VimPosition? {
        let exact = matchCase ?? pattern.contains { $0.isUppercase }
        let folded: (Character) -> Character = { exact ? $0 : $0.lowercased().first ?? $0 }
        let needle = VimText(pattern).lines.map { $0.map(folded) }
        guard needle != [[]] else { return nil }
        let hay = lines.map { $0.map(folded) }
        var places: [VimPosition] = []
        for line in hay.indices where line + needle.count <= hay.count {
            for column in columns(of: needle, in: hay, on: line) {
                if wholeWord, !standsAlone(lines[line], column, needle[0].count) { continue }
                places.append(VimPosition(line, column))
            }
        }
        return forward
            ? places.first { $0 > start } ?? places.first
            : places.last { $0 < start } ?? places.last
    }

    /// Where words that may run over several lines begin on one: anywhere when they stay on it, and
    /// at the one place that reaches its end when they go on.
    private func columns(of needle: [[Character]], in hay: [[Character]], on line: Int) -> [Int] {
        let first = needle[0]
        guard hay[line].count >= first.count else { return [] }
        guard needle.count > 1 else {
            return (0...(hay[line].count - first.count)).filter { hay[line][$0..<($0 + first.count)].elementsEqual(first) }
        }
        let goesOn = hay[line].suffix(first.count).elementsEqual(first)
            && needle.indices.dropFirst().dropLast().allSatisfy { hay[line + $0] == needle[$0] }
            && hay[line + needle.count - 1].starts(with: needle[needle.count - 1])
        return goesOn ? [hay[line].count - first.count] : []
    }

    private func standsAlone(_ line: [Character], _ column: Int, _ count: Int) -> Bool {
        let word = VimCharacterClass.word
        let before = column > 0 ? VimCharacterClass.of(line[column - 1], bigWord: false) : 0
        let after = column + count < line.count ? VimCharacterClass.of(line[column + count], bigWord: false) : 0
        let head = VimCharacterClass.of(line[column], bigWord: false)
        let tail = VimCharacterClass.of(line[column + count - 1], bigWord: false)
        return !(head == word && before == word) && !(tail == word && after == word)
    }

    /// The word `*` searches for: the one under a place, or the next one on its line.
    func wordUnder(_ start: VimPosition) -> (word: String, at: VimPosition)? {
        let line = lines[start.line]
        for wanted in [VimCharacterClass.word, VimCharacterClass.mark] {
            var column = start.column
            func kind(_ at: Int) -> Int {
                line.indices.contains(at) ? VimCharacterClass.of(line[at], bigWord: false) : VimCharacterClass.blank
            }
            func fits(_ at: Int) -> Bool {
                let kind = kind(at)
                return wanted == VimCharacterClass.word ? kind >= wanted : kind == wanted
            }
            while column < line.count, !fits(column) { column += 1 }
            guard column < line.count else { continue }
            let here = kind(column)
            while column > 0, kind(column - 1) == here { column -= 1 }
            var end = column
            while end < line.count, kind(end) == here { end += 1 }
            return (String(line[column..<end]), VimPosition(start.line, column))
        }
        return nil
    }
}
