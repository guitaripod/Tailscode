import Foundation

/// The pairs vim-surround takes off, changes and puts on: `ds"`, `cs'(`, `ysiw)`, and `S` over a
/// selection. What is being asked is held here while the next key is waited for.
indirect enum VimSurround: Equatable, Sendable {
    /// `ds`, waiting for the pair to take off.
    case remove
    /// `cs`, waiting for the pair to change.
    case change
    /// `cs"`, waiting for what takes its place.
    case replace(Character)
    /// `ysiw`, waiting for what goes round those words.
    case wrap(VimEngine.Region)
    /// `S`, waiting for what goes round the selection.
    case selection
    /// A tag or a function being named for one of the others, until `>` or Enter.
    case name(Character, VimSurround)

    /// The surround an operator turns into when `s` follows it.
    init?(_ op: VimOperator) {
        switch op {
        case .delete: self = .remove
        case .change: self = .change
        default: return nil
        }
    }
}

/// The two halves of a pair. An opening bracket keeps a space inside it and a closing one does not.
struct VimPair {
    var before: String
    var after: String

    init(_ before: String, _ after: String) {
        self.before = before
        self.after = after
    }

    init?(_ character: Character) {
        let brackets = Array("b()B{}r[]a<>")
        if let index = brackets.firstIndex(of: character) {
            let open = index / 3 * 3 + 1
            let gap = index % 3 == 1 ? " " : ""
            self.init(String(brackets[open]) + gap, gap + String(brackets[open + 1]))
        } else if !(character.isASCII && character.isLetter), !character.isWhitespace {
            self.init(String(character), String(character))
        } else {
            return nil
        }
    }

    /// A pair whose name was typed out: an element of markup, or a call.
    init?(naming name: String, opener: Character) {
        guard !name.isEmpty else { return nil }
        guard "fF".contains(opener) else {
            let tag = name.hasSuffix("/") ? String(name.dropLast()) : name
            guard !name.hasSuffix("/") else {
                self.init("<\(tag) />", "")
                return
            }
            self.init("<\(tag)>", "</\(tag.prefix { $0 != " " })>")
            return
        }
        let gap = opener == "F" ? " " : ""
        self.init((name.hasSuffix("(") ? String(name.dropLast()) : name) + "(" + gap, gap + ")")
    }
}

extension VimEngine {
    func surroundStep(_ surround: VimSurround, _ character: Character) -> VimOutcome {
        switch surround {
        case .remove: swapPair(character, for: VimPair("", ""), trims: true)
        case .change:
            command.wait = .surround(.replace(character))
            return .handled
        case .replace, .wrap, .selection:
            if "tT<fF".contains(character) {
                command.wait = .surround(.name(character, surround))
                return .handled
            }
            if let pair = VimPair(character) { put(pair, for: surround) } else if mode.isVisual { leaveVisual() }
        case .name: break
        }
        cancel()
        return .handled
    }

    /// A key while a tag or a function is being named.
    func surroundNameStep(_ key: VimKey, opener: Character, for surround: VimSurround) -> VimOutcome {
        if key.isBackspace {
            guard !command.typed.isEmpty else {
                cancel()
                return .handled
            }
            command.typed.removeLast()
            command.shown.removeLast()
            command.keys.append(key)
            return .handled
        }
        let closes = key.character == ">" && !"fF".contains(opener)
        guard key.isEnter || closes else {
            guard !key.control, let character = key.character else { return .handled }
            command.keys.append(key)
            command.typed.append(character)
            command.shown.append(character)
            return .handled
        }
        command.keys.append(key)
        if let pair = VimPair(naming: command.typed, opener: opener) {
            put(pair, for: surround)
        } else if mode.isVisual {
            leaveVisual()
        }
        cancel()
        settle()
        return .handled
    }

    private func put(_ pair: VimPair, for surround: VimSurround) {
        switch surround {
        case .replace(let target): swapPair(target, for: pair, trims: false)
        case .wrap(let region):
            remember(nil, visual: nil)
            wrap(region, in: pair, isSelection: false)
        case .selection:
            let taken = takeSelection()
            cursor = taken.first
            remember(nil, visual: taken.shape)
            wrap(taken.region, in: pair, isSelection: true)
        case .remove, .change, .name: break
        }
    }

    /// Takes a pair from round the caret and puts another there, or none.
    private func swapPair(_ target: Character, for pair: VimPair, trims: Bool) {
        guard let held = pairHeld(by: target) else { return }
        var kept = text.copy(from: held.inner.lowerBound, to: held.inner.upperBound)
        guard kept != [[]] else { return }
        if "({[<".contains(target) {
            while let first = kept[0].first, VimText.isBlank(first) { kept[0].removeFirst() }
            while let last = kept[kept.count - 1].last, VimText.isBlank(last) { kept[kept.count - 1].removeLast() }
        }
        remember(nil, visual: nil)
        markChange(at: held.inner.lowerBound)
        cursor = held.outer.lowerBound
        _ = text.remove(from: held.outer.lowerBound, to: held.outer.upperBound)
        var at = text.insert([Array(pair.before)], at: cursor)
        at = text.insert(kept, at: at)
        text.insert([Array(pair.after)], at: at)
        settle()
        wantedCell = standingCell
    }

    /// Where a pair round the caret stands, and what it holds.
    private func pairHeld(
        by target: Character
    ) -> (outer: Range<VimPosition>, inner: Range<VimPosition>)? {
        let name: Character = target == "a" ? ">" : target == "r" ? "]" : target
        let finder = VimObjectFinder(text: text, cursor: cursor, anchor: nil, count: command.times)
        func range(_ landing: VimLanding?) -> Range<VimPosition>? {
            guard let landing, let start = landing.start else { return nil }
            var end = landing.end
            if landing.reach == .inclusive {
                end = end.column < text.length(end.line) ? VimPosition(end.line, end.column + 1) : VimPosition(end.line + 1, 0)
            }
            return start < end ? start..<end : start..<start
        }
        switch name {
        case "(", ")", "b", "{", "}", "B", "[", "]", "<", ">":
            guard let outer = range(finder.object(name, around: true)) else { return nil }
            let last = VimPosition(outer.upperBound.line, outer.upperBound.column - 1)
            return (outer, VimPosition(outer.lowerBound.line, outer.lowerBound.column + 1)..<last)
        case "t":
            guard let outer = range(finder.object(name, around: true)), let inner = range(finder.object(name, around: false))
            else { return nil }
            return (outer, inner)
        case "w", "W", "s":
            guard let inner = range(finder.object(name, around: false)) else { return nil }
            return (inner, inner)
        case "\"", "'", "`":
            guard let marks = finder.quotes(name) else { return nil }
            return pair(at: marks.open, marks.close)
        default:
            guard !name.isLetter, !name.isNumber, !name.isWhitespace else { return nil }
            let line = text.lines[cursor.line]
            let open = line[..<min(cursor.column, line.count)].lastIndex(of: name)
                ?? (cursor.column < line.count && line[cursor.column] == name ? cursor.column : nil)
            guard let open, let close = line[(open + 1)...].firstIndex(of: name) else { return nil }
            return pair(at: open, close)
        }
    }

    private func pair(at open: Int, _ close: Int) -> (outer: Range<VimPosition>, inner: Range<VimPosition>) {
        let line = cursor.line
        return (
            VimPosition(line, open)..<VimPosition(line, close + 1),
            VimPosition(line, open + 1)..<VimPosition(line, close)
        )
    }

    /// Puts a pair round a run of characters, whose last blanks stay outside it, or on lines of its
    /// own round whole lines. `gv` then selects the pair and all it holds.
    private func wrap(_ region: Region, in pair: VimPair, isSelection: Bool) {
        markChange(at: region.start)
        switch region {
        case .characters(let start, var end):
            while command.stopsShort, end.column == 0, end.line > start.line {
                end = VimPosition(end.line - 1, text.length(end.line - 1))
            }
            let blanks = text.lines[end.line][..<end.column].reversed().prefix { VimText.isBlank($0) }.count
            if !isSelection, end.line == start.line || blanks < end.column { end.column -= blanks }
            end = text.insert([Array(pair.after)], at: max(start, end))
            text.insert([Array(pair.before)], at: start)
            if end.line == start.line { end.column += pair.before.count }
            remember(selection: start, VimPosition(end.line, max(0, end.column - 1)), in: .visual)
            cursor = start
        case .lines(let lines):
            let held = wrapped(Array(text.lines[lines]), in: pair, indents: isSelection)
            keepLines(above: lines.lowerBound, below: text.lastLine - lines.upperBound)
            text.lines.replaceSubrange(lines, with: held)
            let last = lines.lowerBound + held.count - 1
            remember(
                selection: VimPosition(lines.lowerBound, 0), VimPosition(last, max(0, text.length(last) - 1)), in: .visualLine)
            cursor = VimPosition(lines.lowerBound, 0)
        }
        settle()
        wantedCell = standingCell
    }

    /// Whole lines with a pair round them. An empty line at either end is where the pair goes, and
    /// the lines of a selection move in by one step unless they began with one.
    private func wrapped(_ lines: [[Character]], in pair: VimPair, indents: Bool) -> [[Character]] {
        let indent = Array(lines[0].prefix { VimText.isBlank($0) })
        let opening = indent + pair.before.reversed().drop { $0 == " " }.reversed()
        var closing = indent + pair.after.drop { $0 == " " }
        var held = lines
        if indents, !held[0].isEmpty {
            held = held.map { $0.isEmpty ? $0 : Array(repeating: " ", count: VimEngine.shiftWidth) + $0 }
        }
        if held.count > 1, let last = held.last, last.allSatisfy({ VimText.isBlank($0) }) {
            closing = last + closing
            held.removeLast()
        }
        if held[0].isEmpty { held.removeFirst() }
        return [opening] + held + [closing]
    }
}
