import Foundation

/// Reading a command a key at a time, in normal and visual mode.
extension VimEngine {
    func commandStep(_ key: VimKey) -> VimOutcome {
        if key.leaves { return escape() }
        if let wait = command.wait { return answer(wait, with: key) }
        if key.isEnter {
            if mode == .normal, command.isIdle { return .send }
            return enter()
        }
        if key.control { return controlStep(key) }
        if key.isBackspace { return perform("\u{8}", key) }
        if let named = key.named {
            switch named {
            case .left: return perform("h", key)
            case .right: return perform("l", key)
            case .up: return perform("k", key)
            case .down: return perform("j", key)
            case .home: return perform("0", key, isCount: false)
            case .end: return perform("$", key)
            case .delete: return perform("x", key)
            }
        }
        guard let character = key.character else { return .handled }
        return perform(character, key)
    }

    /// Enter where it is not a send: the first word of the next line for an operator or a
    /// selection, and nothing for a half-typed command, which it cancels.
    private func enter() -> VimOutcome {
        guard command.op != nil || mode.isVisual else {
            cancel()
            return .handled
        }
        return perform("+", VimKey(isEnter: true))
    }

    private func escape() -> VimOutcome {
        if command.wait != nil {
            cancel()
            return .handled
        }
        if mode.isVisual {
            leaveVisual()
            cancel()
            settle()
            wantedCell = standingCell
            return .handled
        }
        guard command.isIdle else {
            cancel()
            return .handled
        }
        return .leave
    }

    /// `ctrl+r` brings back what `u` took. Over a selection the clipboard's own chords are the
    /// commands they stand for, so they leave vim where vim would be.
    private func controlStep(_ key: VimKey) -> VimOutcome {
        if mode.isVisual, let letter: Character = key.character == "c" ? "y" : key.character == "x" ? "d" : nil {
            return perform(letter, VimKey(character: letter))
        }
        guard key.character == "r", !mode.isVisual, command.op == nil else {
            cancel()
            return .handled
        }
        for _ in 0..<command.times { redo() }
        cancel()
        return .handled
    }

    private func perform(_ character: Character, _ key: VimKey, isCount: Bool = true) -> VimOutcome {
        if isCount, character.isASCII, let digit = character.wholeNumberValue, digit != 0 || command.count != nil {
            command.addDigit(digit)
            command.shown.append(character)
            return .handled
        }
        command.shown.append(character == "\u{8}" ? "h" : character)
        if character == "\"", command.op == nil {
            command.wait = .register
            return .handled
        }
        command.keys.append(key)
        if command.op != nil { return operatorStep(character) }
        return mode.isVisual ? visualStep(character) : normalStep(character)
    }

    /// The keys that wait for another whatever the mode is. Answers false for the rest.
    private func startsWait(_ character: Character) -> Bool {
        switch character {
        case "f": command.wait = .find(forward: true, till: false)
        case "F": command.wait = .find(forward: false, till: false)
        case "t": command.wait = .find(forward: true, till: true)
        case "T": command.wait = .find(forward: false, till: true)
        case "g": command.wait = .go
        case "/": command.wait = .search(forward: true)
        case "`": command.wait = .jumpToMark(lines: false)
        case "'": command.wait = .jumpToMark(lines: true)
        default: return false
        }
        return true
    }

    private func normalStep(_ character: Character) -> VimOutcome {
        if startsWait(character) { return .handled }
        if let op = VimOperator(character, afterG: false) {
            hold(op)
            return .handled
        }
        switch character {
        case "i", "a", "I", "A", "o", "O": enterInsert(character)
        case "v", "V": enterVisual(character == "v" ? .visual : .visualLine)
        case "R": enterReplace()
        case "x": shorthand(.delete, "l")
        case "X": shorthand(.delete, "h")
        case "s": shorthand(.change, "l")
        case "D": shorthand(.delete, "$")
        case "C": shorthand(.change, "$")
        case "Y": shorthand(.yank, "$")
        case "S": operate(.change, lines: command.times)
        case "p", "P": paste(after: character == "p", staysAfter: false)
        case "J": joinLines(spaced: true)
        case "~": toggleCharacters()
        case "r": return wait(.replace)
        case "u":
            for _ in 0..<command.times { undo() }
        case ".": repeatLast()
        case "m": return wait(.setMark)
        case "z", "Z", "q", "@", "[", "]": return wait(.skip)
        default: move(character)
        }
        cancel()
        return .handled
    }

    /// The keys that are an operator and its motion in one.
    private func shorthand(_ op: VimOperator, _ character: Character) {
        hold(op)
        land(on: motion(character))
    }

    private func wait(_ wait: VimCommand.Wait) -> VimOutcome {
        command.wait = wait
        return .handled
    }

    private func hold(_ op: VimOperator) {
        command.op = op
        command.origin = cursor
        command.opCount = command.count
        command.count = nil
    }

    private func visualStep(_ character: Character) -> VimOutcome {
        if startsWait(character) { return .handled }
        switch character {
        case "v", "V":
            let wanted: VimMode = character == "v" ? .visual : .visualLine
            if mode == wanted { leaveVisual() } else { mode = wanted }
            settle()
        case "o", "O":
            swap(&anchor, &cursor)
            wantedCell = standingCell
        case "i", "a": return wait(.object(around: character == "a"))
        case "d", "x": operateOnSelection(.delete)
        case "X", "D": operateOnSelection(.delete, wholeLines: true)
        case "c", "s": operateOnSelection(.change)
        case "C", "R": operateOnSelection(.change, wholeLines: true)
        case "S": return wait(.surround(.selection))
        case "y": operateOnSelection(.yank)
        case "Y": operateOnSelection(.yank, wholeLines: true)
        case "u": operateOnSelection(.lower)
        case "U": operateOnSelection(.upper)
        case "~": operateOnSelection(.toggle)
        case ">": operateOnSelection(.indent)
        case "<": operateOnSelection(.outdent)
        case "=": operateOnSelection(.align)
        case "J": joinSelection(spaced: true)
        case "p", "P": pasteOverSelection(keepsRegister: character == "P", staysAfter: false)
        case "r": return wait(.replace)
        case "I", "A": insertBesideSelection(after: character == "A")
        case "m": return wait(.setMark)
        case "z", "Z", "q", "@", "[", "]": return wait(.skip)
        default: move(character)
        }
        cancel()
        return .handled
    }

    private func operatorStep(_ character: Character) -> VimOutcome {
        guard let op = command.op else { return .handled }
        if op.isDoubled(by: character, afterG: false) || (character == "_" && command.forced == nil) {
            operate(op, lines: command.times)
            return finish()
        }
        if character == "s" {
            if let surround = VimSurround(op) { return wait(.surround(surround)) }
            if op == .yank {
                command.op = .surround
                return .handled
            }
        }
        if character == "i" || character == "a" { return wait(.object(around: character == "a")) }
        if character == "v" || character == "V" {
            command.forced = character == "v" ? .visual : .visualLine
            return .handled
        }
        if startsWait(character) { return .handled }
        land(on: motion(character))
        return finish()
    }

    /// Ends a command, unless it was `ys` and now wants to know what to put round what it took.
    private func finish() -> VimOutcome {
        guard let region = wrapping else {
            cancel()
            return .handled
        }
        wrapping = nil
        command.op = nil
        return wait(.surround(.wrap(region)))
    }

    /// What `character` moves over, on its own or as the end of an operator.
    private func move(_ character: Character) {
        guard let landing = motion(character) else { return }
        go(to: landing)
    }

    func go(to landing: VimLanding) {
        if mode.isVisual {
            anchor = landing.start ?? anchor
            mode = landing.selects ?? mode
        }
        let isStill = cursor == landing.end
        cursor = landing.end
        settle()
        if let aim = landing.aim {
            wantedCell = aim
        } else if !landing.keepsCell {
            if isStill { aimFromHere() } else { wantedCell = standingCell }
        }
    }

    private func answer(_ wait: VimCommand.Wait, with key: VimKey) -> VimOutcome {
        if case .search(let forward) = wait { return searchStep(key, forward: forward) }
        if case .surround(.name(let opener, let surround)) = wait {
            return surroundNameStep(key, opener: opener, for: surround)
        }
        let character = key.isEnter ? "\n" : key.control || key.isBackspace ? nil : key.character
        guard let character else {
            cancel()
            return .handled
        }
        command.wait = nil
        if wait != .register { command.keys.append(key) }
        command.shown.append(character == "\n" ? "⏎" : character)
        switch wait {
        case .register:
            guard VimRegisters.isRegister(character) else { break }
            command.register = character
            return .handled
        case .find(let forward, let till):
            let find = VimFind(target: character, forward: forward, till: till)
            lastFind = find
            land(on: landing(of: find, repeated: false))
        case .replace: replaceCharacters(with: character)
        case .go: return goStep(character)
        case .object(let around): takeObject(character, around: around)
        case .setMark: if character.isLetter { places.marks[character] = cursor }
        case .jumpToMark(let lines):
            if command.op == nil { aimFromHere() }
            land(on: mark(character, lines: lines))
        case .surround(let surround): return surroundStep(surround, character)
        case .insertRegister, .search, .skip: break
        }
        return finish()
    }

    /// Moves to a landing, or gives it to the operator that was waiting for one.
    private func land(on landing: VimLanding?) {
        guard let landing else { return }
        if let op = command.op, !landing.cancelsOperator {
            operate(op, over: landing)
        } else {
            go(to: landing)
        }
    }

    private func takeObject(_ name: Character, around: Bool) {
        let finder = VimObjectFinder(
            text: text, cursor: cursor, anchor: mode.isVisual ? anchor : nil, takesLines: mode == .visualLine,
            count: command.times)
        guard let landing = finder.object(name, around: around) else { return aimFromHere() }
        land(on: landing)
    }

    private func goStep(_ character: Character) -> VimOutcome {
        if let op = command.op, op.isDoubled(by: character, afterG: true) {
            operate(op, lines: command.times)
            return finish()
        }
        if command.op == nil, let op = VimOperator(character, afterG: true) {
            if mode.isVisual {
                operateOnSelection(op)
                cancel()
            } else {
                hold(op)
            }
            return .handled
        }
        switch character {
        case "J" where command.op == nil:
            if mode.isVisual { joinSelection(spaced: false) } else { joinLines(spaced: false) }
        case "p", "P":
            guard command.op == nil else { break }
            if mode.isVisual {
                pasteOverSelection(keepsRegister: false, staysAfter: true)
            } else {
                paste(after: character == "p", staysAfter: true)
            }
        case "v" where command.op == nil: reselect()
        case "i":
            if let at = lastTyped { cursor = VimPosition(min(at.line, text.lastLine), at.column) }
            cursor.column = min(cursor.column, text.length(cursor.line))
            guard command.op == nil, !mode.isVisual else {
                settle()
                wantedCell = standingCell
                break
            }
            command.keys = [VimKey(character: "i")]
            enterInsert("i")
        case "I" where command.op == nil:
            cursor.column = 0
            if mode.isVisual { wantedCell = 0 } else { enterInsert("i") }
        default: land(on: motion(afterG: character))
        }
        return finish()
    }

    private func searchStep(_ key: VimKey, forward: Bool) -> VimOutcome {
        if key.isBackspace {
            if command.typed.isEmpty { cancel() } else {
                command.typed.removeLast()
                command.shown.removeLast()
                command.keys.append(key)
            }
            return .handled
        }
        if key.isEnter {
            command.keys.append(key)
            command.wait = nil
            let pattern = command.typed.isEmpty ? lastSearch?.pattern ?? "" : command.typed
            lastSearch = VimSearch(pattern: pattern, forward: forward)
            land(on: landing(ofSearch: false))
            return finish()
        }
        guard !key.control, let character = key.character else { return .handled }
        command.keys.append(key)
        command.typed.append(character)
        command.shown.append(character)
        return .handled
    }

    func landing(of find: VimFind, repeated: Bool) -> VimLanding? {
        guard
            let at = text.find(
                find.target, from: cursor, forward: find.forward, till: find.till, count: command.times,
                repeated: repeated)
        else { return nil }
        return VimLanding(at, find.forward ? .inclusive : .exclusive)
    }

    private func landing(ofSearch reversed: Bool) -> VimLanding? {
        guard let search = lastSearch else { return nil }
        var at = cursor
        for _ in 0..<command.times {
            guard
                let next = text.search(
                    search.pattern, from: at, forward: search.forward != reversed, wholeWord: search.wholeWord,
                    matchCase: search.matchCase)
            else { return nil }
            at = next
        }
        return VimLanding(at, .exclusive)
    }

    private func mark(_ name: Character, lines: Bool) -> VimLanding? {
        let at: VimPosition? = switch name {
        case "<": places.selection.map { min($0.anchor, $0.cursor) }
        case ">": places.selection.map { max($0.anchor, $0.cursor) }
        case "^": lastTyped
        default: places.marks[name]
        }
        guard var at, at.line <= text.lastLine else { return nil }
        if lines { at.column = text.firstNonBlank(at.line) }
        at.column = min(at.column, max(0, text.length(at.line) - 1))
        return VimLanding(at, lines ? .lines : .exclusive)
    }

    private func vertical(_ lines: Int) -> VimLanding? {
        let line = max(0, min(text.lastLine, cursor.line + lines))
        guard line != cursor.line || lines == 0 else { return nil }
        let column = text.column(on: line, cell: wantedCell, limit: lastColumn(line))
        return VimLanding(VimPosition(line, column), .lines, keepsCell: true)
    }

    private func toLine(_ line: Int) -> VimLanding {
        let line = max(0, min(text.lastLine, line))
        let column = text.column(on: line, cell: wantedCell, limit: lastColumn(line))
        return VimLanding(VimPosition(line, column), .lines, keepsCell: true)
    }

    private func toFirstWord(_ lines: Int) -> VimLanding? {
        let line = max(0, min(text.lastLine, cursor.line + lines))
        guard line != cursor.line || lines == 0 else { return nil }
        return VimLanding(VimPosition(line, text.firstNonBlank(line)), .lines)
    }

    func motion(_ character: Character) -> VimLanding? {
        let count = command.times
        if command.op == nil, "wWbBeE(){}nN*#".contains(character) { aimFromHere() }
        switch character {
        case "h", "\u{8}": return left(count, wraps: character == "\u{8}")
        case "l", " ": return right(count, wraps: character == " ")
        case "j", "k": return goesByRow ? drawn(character == "j" ? 1 : -1) : vertical(character == "j" ? count : -count)
        case "+": return toFirstWord(count)
        case "-": return toFirstWord(-count)
        case "_": return command.op == .yank && count == 1 ? VimLanding(cursor, .lines) : toFirstWord(count - 1)
        case "w", "W": return wordForward(count, bigWord: character == "W")
        case "b", "B":
            return walk(.exclusive) { $0.bigWord = character == "B"; return $0.previousWord(count) }
        case "e", "E":
            return walk(.inclusive, forgives: true) { $0.bigWord = character == "E"; return $0.wordEnd(count) }
        case "0", "^":
            borrowed?.wasAtEnd = false
            return VimLanding(VimPosition(cursor.line, character == "0" ? 0 : text.firstNonBlank(cursor.line)), .exclusive)
        case "$": return lineEnd(count)
        case "|":
            let column = text.column(on: cursor.line, cell: count - 1, limit: lastColumn(cursor.line))
            return VimLanding(VimPosition(cursor.line, column), .exclusive, aim: count - 1)
        case "G": return toLine(command.isCounted ? count - 1 : text.lastLine)
        case "H": return toLine(min(count - 1, text.lastLine))
        case "L": return toLine(max(0, text.lastLine - count + 1))
        case "M": return toLine(text.lastLine / 2)
        case "%":
            guard !command.isCounted else {
                guard count <= 100 else { return nil }
                return toLine((count * text.lines.count + 99) / 100 - 1)
            }
            let column = min(cursor.column, max(0, text.length(cursor.line) - 1))
            return text.matchingBracket(from: VimPosition(cursor.line, column)).map { VimLanding($0, .inclusive) }
        case "{", "}":
            return text.paragraph(from: cursor.line, forward: character == "}", count: count)
                .map { VimLanding($0.at, $0.inclusive ? .inclusive : .exclusive) }
        case "(", ")":
            return text.sentence(from: cursor, forward: character == ")", count: count).map { VimLanding($0, .exclusive) }
        case ";", ",":
            guard var find = lastFind else { return nil }
            if character == "," { find.forward.toggle() }
            return landing(of: find, repeated: true)
        case "n", "N": return landing(ofSearch: character == "N")
        case "*", "#":
            guard mode.isVisual else { return searchWord(forward: character == "*", whole: true) }
            return searchSelection(forward: character == "*")
        default: return nil
        }
    }

    private func motion(afterG character: Character) -> VimLanding? {
        let count = command.times
        if command.op == nil, "eE*#".contains(character) { aimFromHere() }
        switch character {
        case "g": return toLine(count - 1)
        case "e", "E":
            return walk(.inclusive) { $0.bigWord = character == "E"; return $0.previousWordEnd(count) }
        case "_":
            guard count == 1 || cursor.line < text.lastLine else {
                wantedCell = .max
                return nil
            }
            let line = min(text.lastLine, cursor.line + count - 1)
            let last = text.lines[line].lastIndex { !VimText.isBlank($0) } ?? 0
            return VimLanding(VimPosition(line, last), .inclusive, aim: command.op == nil ? nil : .max)
        case "0": return motion("0")
        case "^": return motion("^")
        case "$":
            guard var landing = motion("$") else { return nil }
            let isPastEnd = landing.end.column >= text.length(landing.end.line)
            landing.aim = isPastEnd
                ? text.cell(of: landing.end) : text.cell(of: VimPosition(landing.end.line, landing.end.column + 1)) - 1
            return landing
        case "j", "k": return drawn(character == "j" ? count : -count)
        case "*", "#": return searchWord(forward: character == "*", whole: false)
        default: return nil
        }
    }

    /// Whether `j` and `k` go by the rows the box draws. A draft is prose that wraps, so on their own
    /// they step down what is seen; a count, an operator and whole selected lines mean real lines.
    private var goesByRow: Bool {
        drawnLine != nil && !command.isCounted && command.op == nil && mode != .visualLine
    }

    /// `gj` and `gk`: a row down or up as the box draws them, so one long paragraph is not one step.
    private func drawn(_ rows: Int) -> VimLanding? {
        guard let drawnLine else { return vertical(rows) }
        let toEnd = wantedCell == .max
        let aim = toEnd ? .infinity : drawnAim.flatMap { $0.at == cursor ? $0.aim : nil }
        guard let found = drawnLine(text.offset(of: cursor), rows, aim) else { return nil }
        var at = text.position(at: found.offset)
        at.column = min(at.column, lastColumn(at.line))
        drawnAim = (at, found.aim)
        return VimLanding(at, .exclusive, aim: toEnd ? .max : nil)
    }

    private func searchWord(forward: Bool, whole: Bool) -> VimLanding? {
        guard let found = text.wordUnder(cursor) else { return nil }
        lastSearch = VimSearch(pattern: found.word, forward: forward, wholeWord: whole)
        var at = found.at
        for _ in 0..<command.times {
            guard
                let next = text.search(
                    found.word, from: at, forward: forward, wholeWord: whole, matchCase: false)
            else { return nil }
            at = next
        }
        lastSearch?.matchCase = false
        return VimLanding(at, .exclusive)
    }

    /// `*` over a selection looks for what is selected and lets the selection go, which is
    /// Neovim's own default.
    private func searchSelection(forward: Bool) -> VimLanding? {
        let isPastStart = mode == .visualLine && cursor.line == anchor.line ? cursor.column > 0 : cursor > anchor
        let words = selectedWords
        leaveVisual()
        settle()
        guard !words.isEmpty else { return nil }
        lastSearch = VimSearch(pattern: words, forward: forward)
        command.count = command.times + (!forward && isPastStart ? 1 : 0)
        command.opCount = nil
        return landing(ofSearch: false)
    }

    /// What is selected, as words to look for: a line break at its very end is no part of them.
    private var selectedWords: String {
        let first = min(anchor, cursor)
        let last = max(anchor, cursor)
        guard mode == .visual else { return text.lines[first.line...last.line].map { String($0) }.joined(separator: "\n") }
        let end = VimPosition(last.line, min(last.column + 1, text.length(last.line)))
        return text.copy(from: first, to: end).map { String($0) }.joined(separator: "\n")
    }

    private func left(_ count: Int, wraps: Bool) -> VimLanding? {
        var at = cursor
        var joins = false
        for _ in 0..<count {
            if at.column > 0 {
                at.column -= 1
            } else if wraps, at.line > 0 {
                at.line -= 1
                let takesBreak = command.op == .delete || command.op == .change
                joins = joins || (takesBreak && text.length(at.line) > 0)
                at.column = takesBreak || mode.isVisual ? text.length(at.line) : lastColumn(at.line)
            } else {
                break
            }
        }
        guard at != cursor || command.op != nil else { return nil }
        var landing = VimLanding(at, .exclusive)
        landing.keepsBreak = joins
        return landing
    }

    private func right(_ count: Int, wraps: Bool) -> VimLanding? {
        var at = cursor
        let limit = { (line: Int) in
            self.command.op == nil && !self.mode.isVisual ? max(0, self.text.length(line) - 1) : self.text.length(line)
        }
        for _ in 0..<count {
            if at.column < limit(at.line) {
                at.column += 1
            } else if wraps, at.line < text.lastLine {
                at = VimPosition(at.line + 1, 0)
            } else {
                break
            }
        }
        if at == cursor, command.op == nil { return nil }
        return VimLanding(at, .exclusive)
    }

    private func lineEnd(_ count: Int) -> VimLanding? {
        let line = cursor.line + count - 1
        guard count == 1 || cursor.line < text.lastLine else {
            wantedCell = .max
            return nil
        }
        let landed = min(line, text.lastLine)
        let length = text.length(landed)
        let column = mode.isVisual && command.op == nil ? length : max(0, length - 1)
        return VimLanding(VimPosition(landed, column), .inclusive, aim: .max)
    }

    /// Runs one of the walker's word rules from the caret. A walk that ran out of draft still moves,
    /// but an operator waiting for it is let go, unless the rule forgives that.
    private func walk(
        _ reach: VimReach, forgives: Bool = false, _ rule: (inout VimWalker) -> Bool
    ) -> VimLanding? {
        var walker = VimWalker(text, at: cursor)
        let finished = rule(&walker)
        guard finished || walker.at != cursor else { return nil }
        var landing = VimLanding(walker.at, reach)
        landing.cancelsOperator = !finished && !forgives
        if reach == .inclusive, !mode.isVisual, walker.character == nil, walker.at.column > 0, cursor < walker.at {
            landing.end.column -= 1
        }
        return landing
    }

    /// `w`, with vim's two exceptions for an operator: `cw` on a word stops at its end like `ce`,
    /// and `dw` on a line's last word leaves the line break alone.
    private func wordForward(_ count: Int, bigWord: Bool) -> VimLanding? {
        var walker = VimWalker(text, at: cursor, bigWord: bigWord)
        if command.op == .change, let under = walker.character, !VimText.isBlank(under) {
            _ = walker.wordEnd(count, stopsInWord: true)
            if walker.character == nil, walker.at.column > 0 { walker.at.column -= 1 }
            return VimLanding(walker.at, .inclusive)
        }
        _ = walker.nextWord(count, stopsAtLineEnd: command.op != nil)
        guard walker.at != cursor || command.op != nil else { return nil }
        if command.op == nil, !mode.isVisual, walker.character == nil, walker.at.column > 0 { walker.at.column -= 1 }
        return VimLanding(walker.at, .exclusive)
    }
}
