import Foundation

/// What a command does to the text once it is whole.
extension VimEngine {
    /// The text an operator takes: characters up to but not including an end, or whole lines.
    enum Region: Equatable, Sendable {
        case characters(VimPosition, VimPosition)
        case lines(ClosedRange<Int>)

        var start: VimPosition {
            switch self {
            case .characters(let start, _): return start
            case .lines(let lines): return VimPosition(lines.lowerBound, 0)
            }
        }
    }

    /// Settles what a motion's two ends mean to an operator, with vim's rule for a motion that
    /// stops before the first character of a line: it stops at the end of the line above instead,
    /// and takes whole lines when it also began before its own line's first word.
    private func region(
        _ given: VimLanding, for op: VimOperator
    ) -> (region: Region, keepsCell: Bool, stopsShort: Bool) {
        var landing = given
        if landing.reach == .exclusive, landing.end > cursor, landing.end.column > 0,
            landing.end.column == text.length(landing.end.line)
        {
            landing.reach = .inclusive
            landing.end.column -= 1
        }
        switch command.forced {
        case .visualLine: landing.reach = .lines
        case .visual: landing.reach = landing.reach == .exclusive ? .inclusive : .exclusive
        default: break
        }
        command.stopsShort = landing.reach == .exclusive
        let origin = landing.start ?? cursor
        let start = min(origin, landing.end)
        var end = max(origin, landing.end)
        switch landing.reach {
        case .lines:
            return (.lines(start.line...end.line), true, false)
        case .inclusive:
            if end.column < text.length(end.line) { end.column += 1 }
        case .exclusive:
            if end.column == 0, end.line > start.line, !landing.keepsBreak {
                if text.inIndent(start) { return (.lines(start.line...(end.line - 1)), false, true) }
                return (.characters(start, VimPosition(end.line - 1, text.length(end.line - 1))), true, true)
            }
        }
        if op == .delete, command.forced == nil, end.line > start.line, text.inIndent(start),
            text.lines[end.line][min(end.column, text.length(end.line))...].allSatisfy({ VimText.isBlank($0) })
        {
            return (.lines(start.line...end.line), true, false)
        }
        return (.characters(start, end), true, false)
    }

    func operate(_ op: VimOperator, over landing: VimLanding) {
        let (region, keepsCell, stopsShort) = region(landing, for: op)
        guard op != .surround else {
            wrapping = region
            return
        }
        let origin = landing.start ?? cursor
        cursor = min(origin, landing.end)
        remember(op, visual: nil)
        if op.takesLines, landing.reach != .lines, command.forced != .visualLine { wantedCell = landing.aim ?? wantedCell }
        run(op, on: region, keepsCell: keepsCell)
        if op == .format, stopsShort, cursor.line < text.lastLine {
            cursor = VimPosition(cursor.line + 1, text.firstNonBlank(cursor.line + 1))
            wantedCell = standingCell
        }
    }

    func operate(_ op: VimOperator, lines count: Int) {
        guard count == 1 || cursor.line < text.lastLine else { return }
        guard op != .surround else {
            let last = min(text.lastLine, cursor.line + count - 1)
            let end = text.lines[last].lastIndex { !VimText.isBlank($0) } ?? -1
            let start = text.isWhite(cursor.line) ? 0 : text.firstNonBlank(cursor.line)
            wrapping = .characters(VimPosition(cursor.line, start), VimPosition(last, end + 1))
            return
        }
        remember(op, visual: nil)
        let lines = cursor.line...min(text.lastLine, cursor.line + count - 1)
        if count == 1, ![.yank, .delete, .indent, .outdent].contains(op) {
            cursor.column = min(cursor.column, text.firstNonBlank(cursor.line))
        }
        run(op, on: .lines(lines), keepsCell: true)
    }

    /// Leaves visual mode with what was selected, and how much that was for `.` to take again. The
    /// caret goes to the first of it, which for whole lines is the front of the line the selection
    /// began on, or where the caret is when that comes first. `.` takes whole lines from the caret.
    func takeSelection(
        wholeLines: Bool = false
    ) -> (region: Region, first: VimPosition, last: VimPosition, shape: VimShape) {
        let linewise = mode == .visualLine || wholeLines
        let other = linewise && !isReplaying ? VimPosition(anchor.line, 0) : anchor
        let first = min(other, cursor)
        let last = max(anchor, cursor)
        let isPastEnd = last.column >= text.length(last.line)
        let edge = isPastEnd ? text.cell(of: last) : text.cell(of: VimPosition(last.line, last.column + 1)) - 1
        let shape = VimShape(
            lines: last.line - first.line,
            cells: last.line == first.line ? edge - text.cell(of: first) + 1 : edge,
            wholeLines: linewise, toLineEnd: wantedCell == .max && !linewise)
        if !isReplaying { lastShape = shape }
        leaveVisual()
        guard !linewise else { return (.lines(first.line...last.line), first, last, shape) }
        var end = last
        if end.column < text.length(end.line) {
            end.column += 1
        } else if end.line < text.lastLine {
            end = VimPosition(end.line + 1, 0)
        }
        return (.characters(first, end), first, last, shape)
    }

    func operateOnSelection(_ op: VimOperator, wholeLines: Bool = false) {
        let repeats = command.times
        command.origin = cursor
        let taken = takeSelection(wholeLines: wholeLines)
        cursor = taken.first
        remember(op, visual: taken.shape)
        let region = op.takesLines ? .lines(taken.first.line...taken.last.line) : taken.region
        run(op, on: region, keepsCell: true, shifts: op == .indent || op == .outdent ? repeats : 1)
    }

    private func run(_ op: VimOperator, on region: Region, keepsCell: Bool, shifts: Int = 1) {
        markChange(at: cursor)
        switch op {
        case .delete: delete(region, keepsCell: keepsCell)
        case .change: change(region)
        case .yank: yank(region)
        case .indent, .outdent: shift(region, by: op == .indent ? shifts : -shifts)
        case .align: shift(region, by: 0)
        case .lower: recase(region, VimEngine.lowered)
        case .upper: recase(region, VimEngine.raised)
        case .toggle: recase(region, VimEngine.toggled)
        case .rotate: recase(region, VimEngine.rotated)
        case .format, .formatInPlace: format(region, returningTo: op == .formatInPlace ? command.origin ?? cursor : nil)
        case .surround: break
        }
        settle()
        wantedCell = standingCell
    }

    /// What a region holds. A motion from the front of one line to the front of another takes whole
    /// lines, even where the text itself is taken as characters.
    private func take(_ region: Region) -> VimRegisters.Content {
        switch region {
        case .characters(let start, let end):
            if command.stopsShort, start.column == 0, end.column == 0, start.line < end.line {
                return VimRegisters.Content(lines: Array(text.lines[start.line..<end.line]), isLines: true)
            }
            return VimRegisters.Content(lines: text.copy(from: start, to: end), isLines: false)
        case .lines(let lines):
            return VimRegisters.Content(lines: Array(text.lines[lines]), isLines: true)
        }
    }

    private func yank(_ region: Region) {
        registers.store(take(region), in: command.register, isYank: true)
    }

    /// Takes text away. Nothing at all is not taken, so an empty draft leaves the clipboard be.
    private func delete(_ region: Region, keepsCell: Bool) {
        if case .characters(let start, let end) = region, start == end { return }
        guard !text.isEmpty else { return }
        registers.store(take(region), in: command.register, isYank: false)
        keepLines(outside: region)
        switch region {
        case .characters(let start, let end):
            _ = text.remove(from: start, to: end)
            cursor = start
        case .lines(let lines):
            text.lines.removeSubrange(lines)
            if text.lines.isEmpty { text.lines = [[]] }
            cursor.line = min(lines.lowerBound, text.lastLine)
            cursor.column = keepsCell
                ? text.column(on: cursor.line, cell: wantedCell, limit: max(0, text.length(cursor.line) - 1))
                : text.firstNonBlank(cursor.line)
        }
    }

    private func keepLines(outside region: Region) {
        switch region {
        case .characters(let start, let end): keepLines(above: start.line, below: text.lastLine - end.line)
        case .lines(let lines): keepLines(above: lines.lowerBound, below: text.lastLine - lines.upperBound)
        }
    }

    /// Takes the text away and types in its place. Whole lines leave one line, which keeps its
    /// indent, so what comes after them stays where it is.
    private func change(_ region: Region) {
        if case .characters(let start, let end) = region, start == end {
            cursor = start
            startTyping()
            return
        }
        guard !text.isEmpty else { return startTyping() }
        registers.store(take(region), in: command.register, isYank: false)
        keepLines(outside: region)
        switch region {
        case .characters(let start, let end):
            _ = text.remove(from: start, to: end)
            cursor = start
            startTyping()
        case .lines(let lines):
            let indent = Array(text.lines[lines.lowerBound].prefix(text.indent(lines.lowerBound)))
            if lines.count > 1 { history.move(mark: VimPosition(lines.lowerBound + 1, cursor.column)) }
            text.lines.replaceSubrange(lines, with: [indent])
            cursor = VimPosition(lines.lowerBound, indent.count)
            startTyping(indent: indent.count)
        }
    }

    static let shiftWidth = 4

    private func shift(_ region: Region, by steps: Int) {
        let lines: ClosedRange<Int>
        switch region {
        case .lines(let range): lines = range
        case .characters(let start, let end): lines = start.line...max(start.line, end.line)
        }
        for line in lines where !text.lines[line].isEmpty {
            let indent = text.indent(line)
            let cells = text.cell(of: VimPosition(line, indent))
            let wanted = max(0, cells + steps * VimEngine.shiftWidth)
            text.lines[line].replaceSubrange(0..<indent, with: Array(repeating: " ", count: wanted))
        }
        cursor.line = lines.lowerBound
        cursor.column = text.column(on: cursor.line, cell: wantedCell, limit: max(0, text.length(cursor.line) - 1))
    }

    private func recase(_ region: Region, _ turn: (Character) -> Character) {
        let start: VimPosition
        let end: VimPosition
        switch region {
        case .characters(let from, let to): (start, end) = (from, to)
        case .lines(let lines):
            (start, end) = (VimPosition(lines.lowerBound, 0), VimPosition(lines.upperBound, text.length(lines.upperBound)))
        }
        for line in start.line...end.line {
            let from = line == start.line ? start.column : 0
            let to = line == end.line ? end.column : text.length(line)
            guard from < to else { continue }
            text.lines[line].replaceSubrange(from..<to, with: text.lines[line][from..<to].map(turn))
        }
    }

    static func lowered(_ character: Character) -> Character {
        let turned = character.lowercased()
        return turned.count == 1 ? Character(turned) : character
    }

    /// A letter whose capital is written with two keeps its place as one: ß has a capital of its own.
    static func raised(_ character: Character) -> Character {
        let turned = character.uppercased()
        return turned.count == 1 ? Character(turned) : character == "ß" ? "ẞ" : character
    }

    static func toggled(_ character: Character) -> Character {
        character.isUppercase ? lowered(character) : character.isLowercase ? raised(character) : character
    }

    static func rotated(_ character: Character) -> Character {
        guard let value = character.asciiValue, character.isLetter else { return character }
        let base: UInt8 = value >= 97 ? 97 : 65
        return Character(UnicodeScalar((value - base + 13) % 26 + base))
    }

    /// `gq`: the lines of each paragraph joined into one, for words pasted with somebody else's
    /// line breaks in them. A box wraps by itself, so a line is as long as its paragraph. `gw` does
    /// the same and leaves the caret on the character it was on.
    private func format(_ region: Region, returningTo origin: VimPosition?) {
        if let given = command.origin { history.move(mark: given) }
        let range: ClosedRange<Int>
        switch region {
        case .lines(let lines): range = lines
        case .characters(let start, let end): range = start.line...end.line
        }
        var stood = origin
        var out: [[Character]] = []
        var inside = false
        for line in range {
            if text.isWhite(line) {
                out.append(text.lines[line])
                inside = false
                if origin?.line == line { stood?.line = range.lowerBound + out.count - 1 }
            } else if inside {
                let last = out.removeLast()
                let indent = text.indent(line)
                let gap = VimEngine.needsGap(after: last.last, before: text.lines[line][indent...]) ? 1 : 0
                if let origin, origin.line == line {
                    let column = columnJoined(origin.column, onto: last.count, dropping: indent - gap)
                    stood = VimPosition(range.lowerBound + out.count, column)
                }
                out.append(last + Array(repeating: " ", count: gap) + text.lines[line].dropFirst(indent))
            } else {
                out.append(text.lines[line])
                inside = true
                if origin?.line == line { stood?.line = range.lowerBound + out.count - 1 }
            }
        }
        text.lines.replaceSubrange(range, with: out)
        let last = range.lowerBound + out.count - 1
        if var stood {
            if let origin, origin.line > range.upperBound { stood.line -= range.count - out.count }
            cursor = stood
        } else {
            cursor = VimPosition(last, text.firstNonBlank(last))
        }
    }

    /// Where a column of a line ends up when the line is joined to one of `length` characters and
    /// `dropped` of the blanks it opens with go.
    private func columnJoined(_ column: Int, onto length: Int, dropping dropped: Int) -> Int {
        let moved = length - dropped
        if moved < 0, column <= -moved { return 0 }
        return column < dropped ? length : column + moved
    }

    func toggleCharacters() {
        let end = min(text.length(cursor.line), cursor.column + command.times)
        guard cursor.column < end else { return }
        remember(.toggle, visual: nil)
        markChange(at: cursor)
        recase(.characters(cursor, VimPosition(cursor.line, end)), VimEngine.toggled)
        cursor.column = end
        settle()
        wantedCell = standingCell
    }

    func replaceCharacters(with character: Character) {
        if mode.isVisual { return replaceSelection(with: character) }
        let end = cursor.column + command.times
        guard end <= text.length(cursor.line) else { return }
        remember(nil, visual: nil)
        markChange(at: cursor)
        if character == "\n" {
            _ = text.remove(from: cursor, to: VimPosition(cursor.line, end))
            while let next = text.character(at: cursor), VimText.isBlank(next) { text.lines[cursor.line].remove(at: cursor.column) }
            let indent = Array(text.lines[cursor.line].prefix(min(cursor.column, text.indent(cursor.line))))
            let isLast = cursor.column == text.length(cursor.line)
            cursor = text.insert([[], isLast ? [] : indent], at: cursor)
            lastTyped = cursor
            if isLast, !indent.isEmpty {
                wantedCell = text.cell(of: VimPosition(cursor.line - 1, indent.count))
                return
            }
            cursor.column = max(0, cursor.column - 1)
        } else {
            text.lines[cursor.line].replaceSubrange(
                cursor.column..<end, with: Array(repeating: character, count: command.times))
            cursor.column = end - 1
        }
        settle()
        wantedCell = standingCell
    }

    private func replaceSelection(with character: Character) {
        let taken = takeSelection()
        remember(nil, visual: taken.shape)
        markChange(at: taken.first)
        let linewise = taken.shape.wholeLines
        for line in taken.first.line...taken.last.line {
            let length = text.length(line)
            let from = line == taken.first.line && !linewise ? taken.first.column : 0
            let to = line == taken.last.line && !linewise ? min(taken.last.column + 1, length) : length
            guard from < to else { continue }
            text.lines[line].replaceSubrange(from..<to, with: Array(repeating: character, count: to - from))
        }
        if character == "\n" { text = VimText(text.string) }
        cursor = linewise ? VimPosition(taken.first.line, 0) : taken.first
        settle()
        wantedCell = standingCell
    }

    func joinLines(spaced: Bool) {
        guard cursor.line < text.lastLine else {
            guard command.times > 2 else { return }
            remember(nil, visual: nil)
            (cursor.column, wantedCell) = (0, 0)
            return
        }
        remember(nil, visual: nil)
        join(from: cursor.line, count: max(2, command.times), spaced: spaced)
    }

    func joinSelection(spaced: Bool) {
        let taken = takeSelection()
        cursor = taken.first
        settle()
        wantedCell = standingCell
        remember(nil, visual: taken.shape)
        join(from: taken.first.line, count: max(2, taken.shape.lines + 1), spaced: spaced)
    }

    private func join(from line: Int, count: Int, spaced: Bool) {
        guard line < text.lastLine else { return }
        markChange(at: cursor)
        let last = min(text.lastLine, line + count - 1)
        var joined = text.lines[line]
        var end = joined.last
        var column = joined.count
        for next in (line + 1)...max(line + 1, last) {
            var words = text.lines[next][...]
            if spaced { words = words.drop { VimText.isBlank($0) } }
            column = joined.count
            if spaced, !joined.isEmpty, VimEngine.needsGap(after: end, before: words) { joined.append(" ") }
            joined += words
            end = words.last
        }
        keepLines(above: line, below: text.lastLine - max(line + 1, last))
        text.lines.replaceSubrange(line...max(line + 1, last), with: [joined])
        cursor = VimPosition(line, column)
        settle()
        wantedCell = standingCell
    }

    /// Whether a space goes between a line and the words joined to it: not when the line ends in one
    /// already, nor in front of a closing bracket.
    private static func needsGap(after end: Character?, before words: ArraySlice<Character>) -> Bool {
        guard let first = words.first, first != ")" else { return false }
        return !VimText.isBlank(end)
    }

    /// A command borrowed from typing leaves the caret past what it pasted, for the typing to go on
    /// from there.
    func paste(after: Bool, staysAfter: Bool) {
        remember(nil, visual: nil)
        guard let content = registers.content(of: command.register) else { return }
        markChange(at: cursor)
        let isWords = !content.isLines && content.lines.count == 1
        put(content, after: after, count: command.times, staysAfter: staysAfter || (isWords && borrowed != nil))
    }

    /// Puts words or lines beside the caret and answers with the first and the last character put.
    @discardableResult
    private func put(
        _ content: VimRegisters.Content, after: Bool, count: Int, staysAfter: Bool
    ) -> (first: VimPosition, last: VimPosition) {
        guard content.string.count * count < 2_000_000 else { return (cursor, cursor) }
        var first = cursor
        var last = cursor
        if content.isLines {
            let line = after ? cursor.line + 1 : cursor.line
            let block = Array(repeating: content.lines, count: count).flatMap { $0 }
            keepLines(above: line, below: text.lines.count - line)
            text.lines.insert(contentsOf: block, at: line)
            first = VimPosition(line, 0)
            last = VimPosition(line + block.count - 1, max(0, (block.last?.count ?? 0) - 1))
            if staysAfter {
                cursor = VimPosition(line + block.count, 0)
                if cursor.line > text.lastLine { cursor = VimPosition(text.lastLine, 0) }
            } else {
                cursor = VimPosition(line, text.firstNonBlank(line))
            }
        } else {
            guard content.lines != [[]] else {
                settle()
                wantedCell = standingCell
                return (cursor, cursor)
            }
            var at = cursor
            if after { at.column = min(text.length(at.line), at.column + 1) }
            let start = at
            for _ in 0..<count { at = text.insert(content.lines, at: at) }
            first = start
            last = VimPosition(at.line, max(0, at.column - 1))
            if staysAfter {
                cursor = at
            } else if content.lines.count > 1 {
                cursor = VimPosition(start.line, min(start.column, max(0, text.length(start.line) - 1)))
            } else {
                cursor = last
            }
        }
        settle()
        wantedCell = standingCell
        return (first, last)
    }

    /// `p` over a selection: the selection goes where the pasted words came from, so a second `p`
    /// brings it back. `P` leaves the clipboard as it was. `.` takes as much away again and puts
    /// nothing, as Neovim has it, and `gv` then selects what was pasted. A register that was never
    /// given anything only takes the selection away.
    func pasteOverSelection(keepsRegister: Bool, staysAfter: Bool) {
        guard let content = registers.content(of: command.register) else {
            command.register = nil
            let isLines = mode == .visualLine
            operateOnSelection(.delete)
            if isLines { (cursor.column, wantedCell) = (0, 0) }
            return
        }
        let selected = mode
        let taken = takeSelection()
        cursor = taken.first
        let register = command.register
        command.register = keepsRegister ? "_" : nil
        command.keys = [VimKey(character: "d")]
        remember(.delete, visual: taken.shape)
        markChange(at: taken.first)
        let pasted: (first: VimPosition, last: VimPosition)
        switch taken.region {
        case .lines(let lines):
            pasted = putInPlace(of: lines, VimRegisters.Content(lines: content.lines, isLines: true), staysAfter: staysAfter)
        case .characters:
            let wasEmpty = text.isEmpty
            defer { if wasEmpty, content.isLines { text.lines.removeLast() } }
            delete(taken.region, keepsCell: true)
            cursor = taken.first
            if content.isLines {
                let tail = Array(text.lines[cursor.line][cursor.column...])
                text.lines[cursor.line].removeSubrange(cursor.column...)
                text.lines.insert(tail, at: cursor.line + 1)
            }
            pasted = put(content, after: content.isLines, count: command.times, staysAfter: staysAfter)
        }
        remember(selection: pasted.first, pasted.last, in: selected)
        command.register = register
        settle()
        wantedCell = standingCell
    }

    /// Puts lines where whole lines were.
    private func putInPlace(
        of lines: ClosedRange<Int>, _ content: VimRegisters.Content, staysAfter: Bool
    ) -> (first: VimPosition, last: VimPosition) {
        let endsDraft = lines.upperBound == text.lastLine
        delete(.lines(lines), keepsCell: false)
        let isAll = lines.lowerBound == 0 && endsDraft
        cursor = VimPosition(min(lines.lowerBound, text.lastLine), 0)
        let pasted = put(content, after: endsDraft && !isAll, count: command.times, staysAfter: staysAfter)
        if isAll {
            text.lines.removeLast()
            if cursor.line > text.lastLine { cursor = VimPosition(text.lastLine, max(0, text.length(text.lastLine) - 1)) }
        }
        return pasted
    }

    /// `v` and `V`. A count takes as much as the last selection did, that many times over, or that
    /// many characters or lines when there was none.
    func enterVisual(_ wanted: VimMode) {
        let cell = standingCell
        anchor = cursor
        mode = wanted
        guard command.isCounted else { return }
        if let shape = lastShape {
            mode = shape.wholeLines ? .visualLine : .visual
            let isTall = shape.wholeLines || shape.lines > 0
            if isTall { cursor.line = min(text.lastLine, cursor.line + (shape.lines + 1) * command.times - 1) }
            if !shape.wholeLines {
                let end = shape.toLineEnd ? .max : isTall ? shape.cells : cell + shape.cells * command.times - 1
                cursor.column = text.column(on: cursor.line, cell: end, limit: text.length(cursor.line))
            }
            settle()
            wantedCell = shape.toLineEnd ? .max : standingCell
        } else if wanted == .visual {
            cursor.column = min(text.length(cursor.line), cursor.column + command.times - 1)
            wantedCell = standingCell
        } else {
            cursor.line = min(text.lastLine, cursor.line + command.times - 1)
            cursor.column = text.column(on: cursor.line, cell: wantedCell, limit: text.length(cursor.line))
        }
    }

    func leaveVisual() {
        guard mode.isVisual else { return }
        places.selection = VimPlaces.Selection(mode: mode, anchor: anchor, cursor: cursor, aim: wantedCell)
        mode = .normal
    }

    /// `gv`: the last selection again, unless the lines it began on are gone.
    func reselect() {
        guard let last = places.selection, last.anchor.line <= text.lastLine else { return }
        let held = mode.isVisual ? VimPlaces.Selection(mode: mode, anchor: anchor, cursor: cursor, aim: wantedCell) : nil
        mode = last.mode
        anchor = clamped(last.anchor)
        cursor = clamped(last.cursor)
        wantedCell = last.aim
        if let held { places.selection = held }
    }

    private func clamped(_ place: VimPosition) -> VimPosition {
        let line = min(place.line, text.lastLine)
        return VimPosition(line, min(place.column, text.length(line)))
    }

    func undo() {
        wantedCell = standingCell
        guard let change = history.undo(leaving: places) else { return }
        bring(back: change.before, from: change.after, of: change)
    }

    func redo() {
        wantedCell = standingCell
        guard let change = history.redo(leaving: places) else { return }
        bring(back: change.after, from: change.before, of: change)
    }

    /// The caret goes where it stood when the change began if that is where the change was, and to
    /// the first line that changed otherwise. The marks and the last selection go back as well.
    private func bring(back wanted: VimText, from current: VimText, of change: VimHistory.Change) {
        let caret = change.caret
        let (top, bottom) = wanted.linesShared(with: current)
        text = wanted
        carryMarks(from: current)
        places.restore(change.places)
        settled = [.typing, .marks, .selection]
        let size = wanted.lines.count - bottom - top
        if change.isMarked || (caret.line >= top - 1 && caret.line <= top + size) {
            cursor = caret
        } else {
            let line = min(top, text.lastLine)
            cursor = VimPosition(line, text.column(on: line, cell: wantedCell, limit: max(0, text.length(line) - 1)))
        }
        settle()
        wantedCell = standingCell
    }
}
