import Foundation

/// A run of typing, from the key that began it to the Escape that ends it. The text view does the
/// typing itself; what was typed is read off the difference, so a count can repeat it and `.` can
/// type it again.
struct VimInsertion {
    /// The draft and the caret when the words now being typed began.
    var base: VimText
    var start: VimPosition
    var count: Int
    /// What has been typed so far, up to `base`.
    var typed: [VimTyped] = []
    /// `o` and `O` with a count open that many lines, each with the same words.
    var opensLines = false
    /// Blanks put down to line a new line up with the one before, taken back if nothing follows.
    var indent = 0
    /// Whether a letter was typed at all, even one taken back since: the blanks then stay.
    var isTouched = false
    /// The characters `R` has typed over, so backspace puts them back. Nothing stands for what was
    /// typed where there was none, which backspace takes away.
    var covered: [Character?] = []
    /// How far back Backspace has gone since `base` and how many letters ahead of the caret Delete has
    /// taken, where the text view does the typing: what they took and what was typed in its place are
    /// typing even when they are the same letters.
    var reach: Int?
    var taken = 0
    /// The caret was moved, or a borrowed command came between: what is typed next is a change of its
    /// own, and until something is, `.` still does what it did.
    var isMoved = false

    mutating func reachBack(to offset: Int) {
        reach = min(reach ?? offset, offset)
    }

    /// Whether taking back to a column of the new line leaves so little of its blanks that they are
    /// the person's own from then on.
    func isAtFront(_ column: Int) -> Bool { indent > 0 && column <= 1 }
}

/// One piece of typing that can be done again anywhere.
enum VimTyped {
    /// Words, and how much went from either side of the caret for them.
    case words(before: Int, after: Int, lines: [[Character]])
    /// One of the keys vim has for a hand that is typing.
    case key(VimKey)
}

/// A command borrowed from normal mode while typing: where the caret was, for the typing to go on
/// past a line's end when that is where it was.
struct VimBorrowed {
    var line: Int
    var wasAtEnd: Bool
    var mode: VimMode
}

/// How much a visual command took, for `.` to take as much again from the caret.
struct VimShape {
    /// How many lines below its first it ended.
    var lines: Int
    /// The cells it covered on its one line, or the cell it ended on when it covered several.
    var cells: Int
    var wholeLines: Bool
    var toLineEnd: Bool
}

/// The last change, for `.`.
struct VimRepeat {
    var keys: [VimKey]
    var count: Int?
    var register: Character?
    var visual: VimShape?
    var typed: [VimTyped] = []
    /// Whether anything was typed at all, even what was taken back again.
    var isTouched = false
}

extension VimEngine {
    /// Records the command being carried out as the one `.` repeats. A yank changes nothing and is
    /// not one.
    func remember(_ op: VimOperator?, visual: VimShape?) {
        guard !isReplaying, op != .yank else { return }
        lastChange = VimRepeat(
            keys: command.keys, count: command.isCounted ? command.times : nil, register: command.register,
            visual: visual)
    }

    func enterInsert(_ character: Character) {
        remember(nil, visual: nil)
        if character == "o" || character == "O" { markChange(at: cursor) }
        let count = command.times
        switch character {
        case "a": if text.length(cursor.line) > 0 { cursor.column += 1 }
        case "I": cursor.column = text.indent(cursor.line)
        case "A": cursor.column = text.length(cursor.line)
        case "o", "O":
            let indent = Array(text.lines[cursor.line].prefix(text.indent(cursor.line)))
            let line = character == "o" ? cursor.line + 1 : cursor.line
            keepLines(above: line, below: text.lines.count - line)
            text.lines.insert(indent, at: line)
            cursor = VimPosition(line, indent.count)
            startTyping(count: count, opensLines: true, indent: indent.count)
            return
        default: break
        }
        markChange(at: cursor)
        startTyping(count: count)
    }

    func enterReplace() {
        remember(nil, visual: nil)
        markChange(at: cursor)
        startTyping(count: command.times)
        mode = .replace
    }

    /// `I` types at the start of the selection's first line and `A` past the end of the selection.
    func insertBesideSelection(after: Bool) {
        let end = max(VimPosition(anchor.line, 0), cursor)
        let taken = takeSelection(wholeLines: true)
        remember(nil, visual: taken.shape)
        cursor = taken.first
        if after {
            let isWide = text.character(at: end).map { VimText.cells(of: $0, at: 0) > 1 } ?? false
            cursor = VimPosition(end.line, min(text.length(end.line), end.column + (end.column > 0 || isWide ? 1 : 0)))
        }
        markChange(at: cursor)
        startTyping(count: command.times)
    }

    func startTyping(count: Int = 1, opensLines: Bool = false, indent: Int = 0) {
        mode = .insert
        settle()
        insertion = VimInsertion(base: text, start: cursor, count: count, opensLines: opensLines, indent: indent)
    }

    func typingStep(_ key: VimKey) -> VimOutcome {
        if case .insertRegister = command.wait {
            cancel()
            guard !key.leaves, let name = key.character else { return .handled }
            putRegister(name)
            return .handled
        }
        hear()
        if key.leaves {
            let wasEmpty = text.isEmpty
            leaveTyping()
            return wasEmpty && text.isEmpty && history.isEmpty ? .leave : .handled
        }
        if key.control { return typingChord(key) }
        guard mode == .replace else { return .passThrough }
        return replaceStep(key)
    }

    /// The chords vim gives a hand that is typing: take back a word or the line, borrow one
    /// command, put a register in. Taking back a word or the line is a step of its own for `u`.
    private func typingChord(_ key: VimKey) -> VimOutcome {
        let before = (text: text, cursor: cursor)
        switch key.character {
        case "h": takeBack(to: cursor.column - 1)
        case "w":
            if !isReplaying { history.close(on: text, caret: cursor, stayingOpen: true) }
            var walker = VimWalker(text, at: cursor)
            _ = walker.previousWord(1)
            takeBack(to: walker.at.line == cursor.line ? walker.at.column : 0)
        case "u":
            if !isReplaying { history.close(on: text, caret: cursor, stayingOpen: true) }
            let indent = text.indent(cursor.line)
            takeBack(to: indent < cursor.column ? indent : 0)
        case "o":
            wantedCell = text.cell(of: cursor)
            keepForRepeat()
            dropUntouchedIndent()
            history.close(on: text, caret: cursor, stayingOpen: false)
            insertion = nil
            borrowed = VimBorrowed(line: cursor.line, wasAtEnd: cursor.column == text.length(cursor.line), mode: mode)
            mode = .normal
            if cursor.column > 0, cursor.column == text.length(cursor.line) { cursor.column -= 1 }
            return .handled
        case "r": command.wait = .insertRegister
        default: return .passThrough
        }
        if text != before.text || cursor != before.cursor {
            if insertion?.isAtFront(cursor.column) == true { insertion?.isTouched = true }
            note(.key(key))
        }
        return .handled
    }

    /// Goes back to a column: what insert mode typed goes, what replace mode typed over comes back.
    private func takeBack(to column: Int) {
        guard mode == .replace, cursor.column > 0 else { return mode == .replace ? uncover() : eraseBack(to: column) }
        while cursor.column > max(0, column) { uncover() }
    }

    /// Types what a register holds: over what is there in replace mode when it is part of a line, as
    /// Neovim does, and between the letters otherwise.
    private func putRegister(_ name: Character) {
        guard let content = registers.content(of: name) else { return }
        let lines = content.isLines ? content.lines + [[]] : content.lines
        if mode == .replace, lines.count == 1 {
            for character in lines[0] { _ = replaceStep(VimKey(character: character)) }
            return
        }
        let (before, stood) = (text, cursor)
        cursor = text.insert(lines, at: cursor)
        if mode == .replace { coverNothing(since: before, from: stood) }
    }

    /// Takes characters back from the caret, and the line break before it from a line's start.
    private func eraseBack(to column: Int) {
        guard cursor.column > 0 else {
            guard cursor.line > 0 else { return }
            let above = VimPosition(cursor.line - 1, text.length(cursor.line - 1))
            _ = text.remove(from: above, to: cursor)
            cursor = above
            return
        }
        let start = VimPosition(cursor.line, max(0, column))
        _ = text.remove(from: start, to: cursor)
        cursor = start
    }

    private func replaceStep(_ key: VimKey) -> VimOutcome {
        guard !key.isEnter, key.named == nil else { return .passThrough }
        let stood = cursor
        if key.isBackspace {
            uncover()
        } else if let character = key.character {
            typeOver(character)
        }
        if cursor != stood { note(.key(key)) }
        return .handled
    }

    /// One step back in replace mode: past what it typed it only moves.
    private func uncover() {
        let covered = insertion?.covered.popLast()
        guard cursor.column > 0 else {
            guard cursor.line > 0 else { return }
            let end = VimPosition(cursor.line - 1, text.length(cursor.line - 1))
            if case .some(.none) = covered { _ = text.remove(from: end, to: cursor) }
            cursor = end
            return
        }
        cursor.column -= 1
        guard let covered else { return }
        if let covered {
            text.lines[cursor.line][cursor.column] = covered
        } else {
            text.lines[cursor.line].remove(at: cursor.column)
        }
    }

    /// What the text view put in at the caret while `R` was typing, a line's end or a paste, lies over
    /// nothing. Any other change it made leaves nothing to put back.
    func coverNothing(since old: VimText, from stood: VimPosition) {
        let start = old.offset(of: stood)
        let added = text.offset(of: cursor) - start
        let (before, now) = (old.string, text.string)
        guard added >= 0, before.prefix(start) == now.prefix(start), added == 0 || now.count - before.count == added else {
            insertion?.covered = []
            return
        }
        insertion?.covered += Array(repeating: nil, count: added)
    }

    private func typeOver(_ character: Character) {
        if cursor.column < text.length(cursor.line) {
            insertion?.covered.append(text.lines[cursor.line][cursor.column])
            text.lines[cursor.line][cursor.column] = character
        } else {
            insertion?.covered.append(Optional<Character>.none)
            text.lines[cursor.line].append(character)
        }
        cursor.column += 1
    }

    /// Adds a piece to what has been typed and listens for the next from here.
    private func note(_ piece: VimTyped) {
        guard !isReplaying else { return }
        insertion?.typed.append(piece)
        insertion?.base = text
        insertion?.start = cursor
        insertion?.reach = nil
        insertion?.taken = 0
    }

    /// Reads what the text view has typed since vim last looked.
    private func hear() {
        guard let run = insertion, run.base != text || run.reach != nil || run.taken > 0, !isReplaying else { return }
        note(difference(from: run))
    }

    /// The caret is moved by an arrow or a press while typing: what was typed ends there, for `u` and
    /// for `.` both.
    func endRun() {
        hear()
        keepForRepeat()
    }

    /// Typing goes on where the caret was put: no count types it again, and `R` puts back nothing it
    /// covered anywhere else.
    func startAnotherRun() {
        history.close(on: text, caret: cursor, stayingOpen: true)
        insertion?.typed = []
        insertion?.covered = []
        insertion?.count = 1
        insertion?.start = cursor
        insertion?.isTouched = true
        insertion?.isMoved = true
    }

    /// The first letter after the caret was moved: from here on `.` types what comes now.
    func typeOnElsewhere() {
        insertion?.isMoved = false
        lastChange = VimRepeat(keys: [VimKey(character: "i")])
    }

    /// Hands `.` the words of a run of typing that ends here. One the caret was moved to and in which
    /// nothing was typed is none.
    private func keepForRepeat() {
        guard let run = insertion, !isReplaying else { return }
        if run.isMoved {
            guard !run.typed.isEmpty else { return }
            typeOnElsewhere()
        }
        lastChange?.typed = run.typed
        lastChange?.isTouched = run.isTouched
    }

    /// Escape out of typing: a count types the words again, blanks nobody typed after go, and the
    /// caret steps back onto the last character typed. Going up or down still aims for the end of
    /// blanks that went.
    func leaveTyping() {
        if let run = insertion {
            keepForRepeat()
            let times = run.typed.isEmpty && !run.opensLines ? 1 : run.count
            for _ in 1..<max(1, times) { typeAgain(run.typed, opening: run.opensLines, run.indent) }
        }
        wantedCell = text.cell(of: cursor)
        let dropped = dropUntouchedIndent()
        insertion = nil
        lastTyped = cursor
        mode = .normal
        borrowed = nil
        if cursor.column > 0 { cursor.column -= 1 }
        settle()
        if !dropped { wantedCell = standingCell }
    }

    /// Takes the blanks of a new line away when nobody typed after them, and says whether it did.
    @discardableResult
    private func dropUntouchedIndent() -> Bool {
        guard let run = insertion, run.indent > 0, !run.isTouched, text.isWhite(cursor.line) else { return false }
        text.lines[cursor.line] = []
        cursor.column = 0
        return true
    }

    private func typeAgain(_ typed: [VimTyped], opening: Bool = false, _ indent: Int = 0) {
        if opening {
            let blanks = Array(text.lines[cursor.line].prefix(indent))
            dropUntouchedIndent()
            cursor = text.insert([[], blanks], at: cursor)
        }
        let wasReplaying = isReplaying
        isReplaying = true
        defer { isReplaying = wasReplaying }
        for piece in typed {
            switch piece {
            case .key(let key):
                if typingStep(key) == .passThrough { typeAsWritten(key) }
            case .words(let before, let after, let lines):
                let offset = text.offset(of: cursor)
                let start = text.position(at: max(0, offset - before))
                _ = text.remove(from: start, to: text.position(at: offset + after))
                let (old, stood) = (text, start)
                cursor = text.insert(lines, at: start)
                if mode == .replace { coverNothing(since: old, from: stood) }
            }
        }
    }

    /// A letter or a Backspace that `R` took itself, typed again where the text view would take it.
    private func typeAsWritten(_ key: VimKey) {
        if key.isBackspace {
            eraseBack(to: cursor.column - 1)
        } else if let character = key.character {
            cursor = text.insert([[character]], at: cursor)
        }
    }

    /// The typing between two states of the draft, as an edit beside the caret, which stands behind
    /// everything typed.
    private func difference(from run: VimInsertion) -> VimTyped {
        let old = Array(run.base.string)
        let new = Array(text.string)
        let start = run.base.offset(of: run.start)
        let caret = text.offset(of: cursor)
        let reached = min(start, new.count, caret, run.reach ?? start)
        var head = 0
        while head < reached, old[head] == new[head] { head += 1 }
        var tail = 0
        while tail < min(old.count - start - run.taken, new.count - max(head, caret)), old[old.count - 1 - tail] == new[new.count - 1 - tail] {
            tail += 1
        }
        return .words(
            before: start - head, after: old.count - tail - start,
            lines: VimText(String(new[head..<max(head, new.count - tail)])).lines)
    }

    /// Types on once a borrowed command is done, past the line's end when the typing had been there
    /// or the command asked for it.
    func goBack(to place: VimBorrowed) {
        guard mode == .normal else {
            if mode.types { borrowed = nil }
            return
        }
        history.close(on: text, caret: cursor, stayingOpen: false)
        borrowed = nil
        mode = place.mode
        let asked = wantedCell > standingCell
        if (place.wasAtEnd && place.line == cursor.line) || asked, cursor.column == text.length(cursor.line) - 1 {
            cursor.column += 1
        }
        begin(typing: true)
        insertion?.isMoved = true
    }

    /// `.`: the last change again, from the caret, with this count in place of its own if one is
    /// given. A change made to a selection takes as much again and has no count.
    func repeatLast() {
        guard var last = lastChange, !isReplaying else { return }
        if command.isCounted, last.visual == nil {
            last.count = command.times
            lastChange?.count = last.count
        }
        isReplaying = true
        defer { isReplaying = false }
        if let shape = last.visual { select(shape) }
        command = VimCommand()
        command.count = last.count
        command.register = last.register
        for key in last.keys { _ = commandStep(key) }
        guard mode.types else { return }
        insertion?.isTouched = last.isTouched
        typeAgain(last.typed)
        insertion?.typed = last.typed
        leaveTyping()
    }

    private func select(_ shape: VimShape) {
        anchor = cursor
        let line = min(text.lastLine, cursor.line + shape.lines)
        if shape.wholeLines {
            mode = .visualLine
            cursor = VimPosition(line, min(cursor.column, text.length(line)))
        } else {
            mode = .visual
            wantedCell = shape.toLineEnd ? .max : shape.lines == 0 ? text.cell(of: cursor) + shape.cells - 1 : shape.cells
            cursor = VimPosition(line, text.column(on: line, cell: wantedCell, limit: text.length(line)))
        }
    }
}
