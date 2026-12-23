import Foundation

/// The text objects: what `iw`, `a(`, `i"` and `ip` stand for around the caret. Each follows
/// Neovim's own rule step for step, and in visual mode grows the selection already there.
struct VimObjectFinder {
    let text: VimText
    let cursor: VimPosition
    /// The other end of the visual selection, nil outside visual mode.
    let anchor: VimPosition?
    var takesLines = false
    let count: Int

    /// Whether more than the character under the caret is selected, which an object then adds to.
    private var selects: Bool { anchor.map { $0 != cursor } ?? false }

    func object(_ name: Character, around: Bool) -> VimLanding? {
        switch name {
        case "w": return word(around: around, bigWord: false)
        case "W": return word(around: around, bigWord: true)
        case "s": return sentence(around: around)
        case "p": return paragraph(around: around)
        case "(", ")", "b": return block("(", ")", around: around)
        case "{", "}", "B": return block("{", "}", around: around)
        case "[", "]": return block("[", "]", around: around)
        case "<", ">": return block("<", ">", around: around)
        case "\"", "'", "`": return quote(name, around: around)
        case "t": return tag(around: around)
        default: return nil
        }
    }

    /// A landing that leaves the selection's other end and its mode alone.
    private func growing(to end: VimPosition) -> VimLanding { VimLanding(end, .inclusive) }

    private func taking(
        _ start: VimPosition, _ end: VimPosition, _ reach: VimReach = .inclusive, selects mode: VimMode = .visual
    ) -> VimLanding {
        var landing = VimLanding(end, reach, from: start)
        landing.selects = mode
        return landing
    }

    private func word(around: Bool, bigWord: Bool) -> VimLanding? {
        var walker = VimWalker(text, at: cursor, bigWord: bigWord)
        var start = anchor ?? cursor
        var inclusive = true
        var takesBlanks = false
        var left = count
        if !selects {
            walker.startOfRun()
            start = walker.at
            if (walker.kind == VimCharacterClass.blank) == around {
                guard walker.wordEnd(1, stopsInWord: true, stopsOnEmptyLine: true)
                else { return failing(at: walker.at, from: anchor ?? cursor) }
            } else {
                _ = walker.nextWord(1, stopsAtLineEnd: true)
                if walker.at.column == 0 { walker.backSkippingEnds() } else { walker.at.column -= 1 }
                takesBlanks = around
            }
            left -= 1
        }
        while left > 0 {
            inclusive = true
            if let anchor, walker.at < anchor {
                guard growBack(&walker, around: around) else { return failing(at: walker.at, from: start) }
            } else {
                guard walker.forwardSkippingEnds() != .stuck else { return failing(at: walker.at, from: start) }
                if around != (walker.kind == VimCharacterClass.blank) {
                    if !walker.nextWord(1, stopsAtLineEnd: true), left > 1 { return failing(at: walker.at, from: start) }
                    if walker.at.column > 0 { walker.at.column -= 1 } else { inclusive = false }
                } else {
                    guard walker.wordEnd(1, stopsInWord: true, stopsOnEmptyLine: true)
                    else { return failing(at: walker.at, from: start) }
                }
            }
            left -= 1
        }
        if takesBlanks, walker.kind != VimCharacterClass.blank || (walker.at.column == 0 && !inclusive) {
            var before = VimWalker(text, at: start, bigWord: bigWord)
            if before.at.column > 0 {
                before.at.column -= 1
                before.startOfRun()
                if before.kind == VimCharacterClass.blank, before.at.column > 0 { start = before.at }
            }
        }
        return taking(start, walker.at, inclusive ? .inclusive : .exclusive)
    }

    /// An object that ran out of draft: an operator lets go, and the caret or the selection stops
    /// where it got to.
    private func failing(at place: VimPosition, from start: VimPosition) -> VimLanding {
        var landing = VimLanding(place, .inclusive, from: anchor == nil ? nil : start)
        landing.cancelsOperator = true
        return landing
    }

    /// One more word or run of blanks onto the front of a selection whose caret is at its start.
    private func growBack(_ walker: inout VimWalker, around: Bool) -> Bool {
        guard walker.backSkippingEnds() != .stuck else { return false }
        if around != (walker.kind != VimCharacterClass.blank) { return walker.previousWord(1, stopsInWord: true) }
        guard walker.previousWordEnd(1, stopsAtLineEnd: true) else { return false }
        walker.forwardSkippingEnds()
        return true
    }

    private func next(_ at: VimPosition) -> VimPosition { text.sentence(from: at, forward: true, count: 1) ?? at }
    private func previous(_ at: VimPosition) -> VimPosition { text.sentence(from: at, forward: false, count: 1) ?? at }

    private func before(_ at: VimPosition) -> VimPosition {
        var walker = VimWalker(text, at: at)
        walker.backSkippingEnds()
        return walker.at
    }

    private func blank(_ at: VimPosition) -> Bool { VimText.isBlank(text.character(at: at)) }

    private func sentence(around: Bool) -> VimLanding? {
        let following = next(cursor)
        guard !selects else { return growSentence(from: cursor, past: cursor, to: following, around: around) }
        var walker = VimWalker(text, at: cursor)
        while VimText.isBlank(walker.character) { walker.forwardSkippingEnds() }
        let startsBlank = walker.at == following
        var start = startsBlank ? firstBlank(before: cursor) : previous(following)
        let from = startsBlank ? following : start
        let steps = around ? count * 2 : count - (startsBlank ? 1 : 0)
        var end = steps > 0 ? runSentences(from: from, count: steps, atStart: true) : before(from)
        if around {
            if startsBlank {
                end = firstBlank(before: end)
                if blank(end) { end = before(end) }
            } else if !blank(end) {
                start = firstBlank(before: start)
            }
        }
        if anchor != nil {
            return start == end ? growSentence(from: start, past: walker.at, to: end, around: around) : taking(start, end)
        }
        var past = VimWalker(text, at: end)
        return past.forwardSkippingEnds() == .stuck ? taking(start, end) : taking(start, past.at, .exclusive)
    }

    /// Another sentence, or the blanks beside one, onto a selection. `start` is the end that grows,
    /// `given` the first character past the blanks there, and `reached` where the next sentence was
    /// found: a selection of one character comes here once it is known to have no more to it.
    private func growSentence(
        from start: VimPosition, past given: VimPosition, to reached: VimPosition, around: Bool
    ) -> VimLanding? {
        guard let anchor else { return nil }
        let steps = around ? count * 2 : count
        guard start < anchor else {
            return growing(to: growSentenceForward(steps, from: start, past: given, to: reached))
        }
        var at = reached
        var atStart = true
        var walker = VimWalker(text, at: before(given))
        while walker.at < at {
            if !VimText.isBlank(walker.character) {
                atStart = false
                break
            }
            walker.forwardSkippingEnds()
        }
        if !atStart {
            at = previous(at)
            if at == start { atStart = true } else { at = next(at) }
        }
        for _ in 0..<steps {
            if atStart { at = firstBlank(before: at) }
            if !atStart || (!around && !blank(at)) { at = previous(at) }
            atStart.toggle()
        }
        return growing(to: at)
    }

    private func growSentenceForward(
        _ steps: Int, from start: VimPosition, past given: VimPosition, to reached: VimPosition
    ) -> VimPosition {
        var at = reached
        var walker = VimWalker(text, at: given)
        walker.forwardSkippingEnds()
        var inSentence = true
        if walker.at != at {
            inSentence = false
            while walker.at < at {
                if !VimText.isBlank(walker.character) {
                    inSentence = true
                    break
                }
                walker.forwardSkippingEnds()
            }
            at = inSentence ? previous(at) : start
        }
        return runSentences(from: at, count: steps, atStart: inSentence)
    }

    /// Back over the blanks that end at a place, to the first of them.
    private func firstBlank(before place: VimPosition) -> VimPosition {
        var walker = VimWalker(text, at: place)
        while walker.backSkippingEnds() != .stuck {
            if !VimText.isBlank(walker.character) {
                walker.forwardSkippingEnds()
                break
            }
        }
        return walker.at
    }

    /// Over sentences and the blanks between them in turn, ending on the last character taken.
    private func runSentences(from start: VimPosition, count: Int, atStart: Bool) -> VimPosition {
        var at = start
        var atStart = atStart
        for left in (0..<count).reversed() {
            at = next(at)
            if atStart { at = firstBlank(before: at) }
            if left == 0 || atStart { at = before(at) }
            atStart.toggle()
        }
        return at
    }

    private func paragraph(around: Bool) -> VimLanding? {
        if let anchor, anchor.line != cursor.line { return growParagraph(back: cursor.line < anchor.line, around: around) }
        var first = cursor.line
        let startsWhite = text.isWhite(first)
        while first > 0, text.isWhite(first - 1) == startsWhite { first -= 1 }
        var last = first
        while last <= text.lastLine, text.isWhite(last) { last += 1 }
        last -= 1
        var left = count - (!around && startsWhite ? 1 : 0)
        while left > 0 {
            left -= 1
            guard last < text.lastLine else { return nil }
            let white = around ? false : text.isWhite(last + 1)
            if around || !white {
                last += 1
                while last < text.lastLine, !text.isWhite(last + 1) { last += 1 }
            }
            if left == 0, startsWhite, around { break }
            if around || white {
                while last < text.lastLine, text.isWhite(last + 1) { last += 1 }
            }
        }
        if !startsWhite, last >= 0, !text.isWhite(last), around {
            while first > 0, text.isWhite(first - 1) { first -= 1 }
        }
        if takesLines, first == cursor.line { return growParagraph(back: false, around: around) }
        let start = anchor.map { $0.line == first ? $0 : VimPosition(first, 0) } ?? VimPosition(first, 0)
        return taking(start, VimPosition(last, 0), .lines, selects: .visualLine)
    }

    private func growParagraph(back: Bool, around: Bool) -> VimLanding? {
        let step = back ? -1 : 1
        let limit = back ? 0 : text.lastLine
        var line = cursor.line
        for _ in 0..<count where line != limit {
            var before: Bool?
            for _ in 0..<2 {
                line += step
                let white = text.isWhite(line)
                if before == white {
                    line -= step
                    break
                }
                while line != limit, text.isWhite(line + step) == white { line += step }
                if !around || line == limit { break }
                before = white
            }
        }
        return growing(to: VimPosition(line, 0))
    }

    private func block(_ open: Character, _ close: Character, around: Bool) -> VimLanding? {
        var from = cursor
        var oldStart = cursor
        var oldEnd = cursor
        if !selects {
            if open == "{" {
                while text.inIndent(from, extra: 1), from.column < text.length(from.line) { from.column += 1 }
            }
            if text.character(at: from) == open { from.column += 1 }
        } else if let anchor, anchor < cursor {
            oldStart = anchor
            from = anchor
        } else if let anchor {
            oldEnd = anchor
        }
        guard var start = opening(open, close, from: from),
            var end = text.unclosed(from: start, open: open, close: close, forward: true)
        else { return nil }
        guard !around else { return taking(start, end) }
        while true {
            var inside = VimWalker(text, at: start)
            inside.forwardSkippingEnds()
            var last = VimWalker(text, at: end)
            var takesBreak = end.column == 0
            last.backSkippingEnds()
            while text.inIndent(last.at, extra: 1) {
                takesBreak = true
                if last.backSkippingEnds() != .moved { break }
            }
            if anchor != nil, inside.at == end { return nil }
            if anchor != nil, inside.at >= oldStart, oldEnd >= last.at, inside.at != last.at {
                guard let wider = text.unclosed(from: before(oldStart), open: open, close: close, forward: false),
                    let end2 = text.unclosed(from: wider, open: open, close: close, forward: true)
                else { return nil }
                start = wider
                end = end2
                continue
            }
            if anchor != nil {
                if takesBreak, text.character(at: last.at) != nil { _ = last.forward() }
                return taking(inside.at, last.at)
            }
            if takesBreak {
                last.forwardSkippingEnds()
                return taking(inside.at, last.at, .exclusive)
            }
            return inside.at <= last.at ? taking(inside.at, last.at) : taking(inside.at, inside.at, .exclusive)
        }
    }

    /// The bracket that opens the block a place is in, `count` blocks out, or the next one along
    /// when it is in none.
    private func opening(_ open: Character, _ close: Character, from start: VimPosition) -> VimPosition? {
        let ahead = text.unclosed(from: start, open: open, close: close, forward: false) == nil
        var at = start
        for _ in 0..<count {
            let found = ahead
                ? text.unclosed(from: at, open: close, close: open, forward: true)
                : text.unclosed(from: at, open: open, close: close, forward: false)
            guard let found else { return nil }
            at = found
        }
        return at
    }

    /// The two marks of the quote round the caret, or of the next one on its line.
    func quotes(_ mark: Character) -> (open: Int, close: Int)? {
        let line = text.lines[cursor.line]
        guard cursor.column < line.count, line[cursor.column] == mark else {
            let back = previousMark(mark, in: line, before: cursor.column, escapes: true)
            let open = line.indices.contains(back) && line[back] == mark ? back : nextMark(mark, in: line, from: back, escapes: false)
            guard let open, let close = nextMark(mark, in: line, from: open + 1, escapes: true) else { return nil }
            return (open, close)
        }
        return pair(mark, in: line, holding: cursor.column)
    }

    /// The pair of marks a place is in, counted from the line's start, which is the only way to
    /// tell an opening mark from a closing one.
    private func pair(_ mark: Character, in line: [Character], holding place: Int) -> (open: Int, close: Int)? {
        var from = 0
        while let open = nextMark(mark, in: line, from: from, escapes: false), open <= place {
            guard let close = nextMark(mark, in: line, from: open + 1, escapes: true) else { return nil }
            if place <= close { return (open, close) }
            from = close + 1
        }
        return nil
    }

    private func nextMark(_ mark: Character, in line: [Character], from: Int, escapes: Bool) -> Int? {
        var at = from
        while at < line.count {
            if escapes, line[at] == "\\" {
                at += 1
                if at >= line.count { return nil }
            } else if line[at] == mark {
                return at
            }
            at += 1
        }
        return nil
    }

    private func previousMark(_ mark: Character, in line: [Character], before: Int, escapes: Bool) -> Int {
        var at = before
        while at > 0 {
            at -= 1
            var slashes = 0
            while escapes, at - slashes > 0, line[at - slashes - 1] == "\\" { slashes += 1 }
            if slashes % 2 == 1 {
                at -= slashes
            } else if at < line.count, line[at] == mark {
                break
            }
        }
        return at
    }

    private func quote(_ mark: Character, around: Bool) -> VimLanding? {
        let line = text.lines[cursor.line]
        func holds(_ column: Int) -> Bool { line.indices.contains(column) && line[column] == mark }
        guard let anchor, selects else {
            guard var (open, close) = quotes(mark) else { return nil }
            let marks = around || count > 1
            if around { widen(&open, &close, in: line) }
            let start = VimPosition(cursor.line, marks ? open : open + 1)
            guard anchor != nil || marks || close > open + 1 else { return taking(start, start, .exclusive) }
            return taking(start, VimPosition(cursor.line, marks ? close : close - 1))
        }
        guard anchor.line == cursor.line else { return nil }
        let ahead = anchor < cursor
        let low = min(anchor.column, cursor.column)
        let high = max(anchor.column, cursor.column)
        let inside = holds(low - 1) && low > 0 && high < line.count && holds(high + 1)
        let hasMark = (low...high).contains(where: holds)
        var open: Int
        var close: Int
        if holds(cursor.column) {
            if ahead {
                guard let next = nextMark(mark, in: line, from: cursor.column + 1, escapes: false) else { return nil }
                let end = nextMark(mark, in: line, from: next + 1, escapes: true)
                (open, close) = end.map { (next, $0) } ?? (cursor.column, next)
            } else {
                close = previousMark(mark, in: line, before: cursor.column, escapes: false)
                guard holds(close) else { return nil }
                open = previousMark(mark, in: line, before: close, escapes: true)
                if !holds(open) { (open, close) = (close, cursor.column) }
            }
        } else {
            let place = ahead
                ? nextMark(mark, in: line, from: cursor.column, escapes: false)
                : previousMark(mark, in: line, before: cursor.column, escapes: false)
            guard let place, let held = pair(mark, in: line, holding: place) else { return nil }
            (open, close) = held
        }
        if around { widen(&open, &close, in: line) }
        if !around, count < 2, !inside { open += 1 }
        let takesClose = around || count > 1 || inside
        let end = VimPosition(cursor.line, takesClose ? close : close - 1)
        guard ahead else {
            let resets = inside || (!hasMark && !holds(anchor.column) && !holds(anchor.column + 1))
            return taking(resets ? end : anchor, VimPosition(cursor.line, open))
        }
        let resets = !hasMark && (inside || (!holds(anchor.column) && !holds(anchor.column - 1)))
        return taking(resets ? VimPosition(cursor.line, open) : anchor, end)
    }

    /// `a"` takes the blanks after the closing mark, or the ones before the opening one if none are.
    private func widen(_ open: inout Int, _ close: inout Int, in line: [Character]) {
        guard close + 1 < line.count, VimText.isBlank(line[close + 1]) else {
            while open > 0, VimText.isBlank(line[open - 1]) { open -= 1 }
            return
        }
        while close + 1 < line.count, VimText.isBlank(line[close + 1]) { close += 1 }
    }

    private struct Tag {
        var start: Int
        var end: Int
        var name: String
        var closes: Bool
    }

    /// `it` and `at`: what an element of markup holds, or the element with its tags.
    private func tag(around: Bool) -> VimLanding? {
        let flat = Array(text.string)
        let tags = tags(in: flat)
        let caret = text.offset(of: cursor)
        var from = caret
        var oldStart = caret
        var oldEnd = anchor == nil ? max(0, caret - 1) : caret
        if !selects {
            var place = cursor
            while text.inIndent(place, extra: 1), place.column + 1 < text.length(place.line) { place.column += 1 }
            from = text.offset(of: place)
            if let under = tags.first(where: { $0.start <= from && from <= $0.end }) {
                if under.closes {
                    from = under.start - 1
                    oldEnd = from
                } else {
                    from = under.end
                }
            }
        } else if let anchor {
            let other = text.offset(of: anchor)
            if other < caret {
                oldStart = other
                from = other
            } else {
                oldEnd = other
            }
        }
        var takesTags = around
        var steps = count
        while true {
            guard let open = opening(of: tags, before: from, steps: steps) else { return nil }
            guard let close = closing(open, in: tags), close.start >= oldEnd else {
                steps = 1
                from = open.start
                continue
            }
            let start = takesTags ? open.start : open.end + 1
            let end = takesTags ? close.end : close.start - 1
            if !takesTags, anchor != nil, start == oldStart, end == oldEnd {
                takesTags = true
                from = oldStart
                steps = count
                continue
            }
            let first = text.position(at: start)
            guard end >= start else { return taking(first, first, anchor == nil ? .exclusive : .inclusive) }
            return taking(first, text.position(at: end))
        }
    }

    private func opening(of tags: [Tag], before place: Int, steps: Int) -> Tag? {
        var at = place
        var found: Tag?
        for _ in 0..<steps {
            var depth = 0
            found = nil
            for tag in tags.reversed() where tag.start < at {
                if tag.closes {
                    depth += 1
                } else if depth == 0 {
                    found = tag
                    break
                } else {
                    depth -= 1
                }
            }
            guard let found else { return nil }
            at = found.start
        }
        return found
    }

    private func closing(_ open: Tag, in tags: [Tag]) -> Tag? {
        var depth = 0
        for tag in tags where tag.start > open.start && tag.name.lowercased() == open.name.lowercased() {
            if !tag.closes {
                depth += 1
            } else if depth == 0 {
                return tag
            } else {
                depth -= 1
            }
        }
        return nil
    }

    /// Every tag in the draft but the ones that close themselves.
    private func tags(in flat: [Character]) -> [Tag] {
        var out: [Tag] = []
        var at = 0
        while at < flat.count {
            guard flat[at] == "<", at + 1 < flat.count, let close = flat[at...].firstIndex(of: ">"), close > at + 1 else {
                at += 1
                continue
            }
            let closes = flat[at + 1] == "/"
            let body = flat[(at + (closes ? 2 : 1))..<close]
            let name = String(body.prefix { !$0.isWhitespace })
            guard closes || (!name.isEmpty && !name.contains("!") && !name.contains("/") && flat[close - 1] != "/"),
                !body.contains("<")
            else {
                at += 1
                continue
            }
            out.append(Tag(start: at, end: close, name: name, closes: closes))
            at = close + 1
        }
        return out
    }
}
