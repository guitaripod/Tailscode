import Foundation

/// A vim editor over a plain string, with no toolkit in it at all: a prompt box hands it the text
/// and the caret, it answers with the text and the caret. Everything vim-shaped lives here so it
/// can be reasoned about, and tested against a real Neovim, without a window.
public enum VimMode: String, Sendable {
    case insert
    case normal
    case visual
    case visualLine
    case replace

    public var label: String {
        switch self {
        case .insert: return "INSERT"
        case .normal: return "NORMAL"
        case .visual: return "VISUAL"
        case .visualLine: return "V-LINE"
        case .replace: return "REPLACE"
        }
    }

    public var isVisual: Bool { self == .visual || self == .visualLine }

    /// Whether letters become words in this mode rather than commands.
    public var types: Bool { self == .insert || self == .replace }
}

/// How the caret is drawn, which is how vim says whether a letter types or commands.
public enum VimCaret: Sendable {
    case beam
    case block
    case underline
}

/// One keystroke as the engine wants it: a character, or one of the few keys that have none.
public struct VimKey: Equatable, Sendable {
    public enum Named: String, Sendable { case left, right, up, down, home, end, delete }

    public let character: Character?
    public let isEscape: Bool
    public let isEnter: Bool
    public let isBackspace: Bool
    public let control: Bool
    public let named: Named?

    public init(
        character: Character? = nil, isEscape: Bool = false, isEnter: Bool = false,
        isBackspace: Bool = false, control: Bool = false, named: Named? = nil
    ) {
        self.character = character
        self.isEscape = isEscape
        self.isEnter = isEnter
        self.isBackspace = isBackspace
        self.control = control
        self.named = named
    }

    /// Escape under either of its names: the key, or `ctrl+[`.
    public var leaves: Bool { isEscape || (control && character == "[") }

    /// Whether a hand that is typing changes the draft with it, rather than moving the caret.
    var writes: Bool { named == nil || named == .delete }

    /// Whether it goes to one end of the line, which ends a run of typing even from that very end.
    var goesToEdge: Bool { named == .home || named == .end }
}

/// What the box must do after a keystroke.
public enum VimOutcome: Equatable, Sendable {
    /// The engine took the key; the text and the caret are whatever the document now says.
    case handled
    /// The key belongs to the text view: ordinary typing.
    case passThrough
    /// Enter in normal mode: send what is written.
    case send
    /// Escape with nothing left to cancel: the box lets go of the keyboard and the app's own keys
    /// answer again.
    case leave
}

public struct VimDocument: Equatable, Sendable {
    public var text: String
    public var cursor: Int

    public init(text: String, cursor: Int) {
        self.text = text
        self.cursor = max(0, min(cursor, text.count))
    }
}

public final class VimEngine {
    public internal(set) var mode: VimMode = .insert
    /// The draft as vim last read it. While words are being typed the text view is ahead of it.
    var text = VimText("")
    private var source = ""
    /// The draft and the caret at the last letter typed, to notice a caret that moved since, and
    /// whether that key ends the run of typing wherever it leaves the caret.
    private var heard = (text: "", cursor: 0, isOver: false)
    var cursor = VimPosition(0, 0)
    var anchor = VimPosition(0, 0)
    /// The screen cell `j` and `k` aim for, kept while going through shorter lines.
    var wantedCell = 0
    var command = VimCommand()
    /// What `ys` took, until it is told what to put round it.
    var wrapping: Region?
    var registers = VimRegisters()
    var history = VimHistory()
    var insertion: VimInsertion?
    var lastChange: VimRepeat?
    var lastFind: VimFind?
    var lastSearch: VimSearch?
    var places = VimPlaces()
    /// How much the last command on a selection took, which a count before `v` multiplies.
    var lastShape: VimShape?
    /// Where typing last stopped, for `gi`.
    var lastTyped: VimPosition? { didSet { settled.insert(.typing) } }
    /// The places the key being taken has itself put where they belong, which the change it made
    /// then does not move.
    var settled: VimSettled = []
    /// How many lines above and below a change are the ones they were, as the command that made it
    /// knows them. Nothing for a change that has to be read off the text.
    private var untouched: (above: Int, below: Int)?
    var isReplaying = false
    /// One command borrowed from normal mode with `ctrl+o`, after which typing goes on.
    var borrowed: VimBorrowed?

    /// Where a caret some rows below an offset would land as the box draws the text, wrapped, and
    /// how far across the box it was aiming, which comes back with the next step so going through a
    /// short row does not forget it. Nothing when there is no such row. A box that cannot say
    /// leaves `j` and `gj` meaning the same line.
    public var drawnLine: ((_ offset: Int, _ rows: Int, _ aim: Double?) -> (offset: Int, aim: Double)?)?
    /// Where the last step by a drawn row stood and what it was aiming for.
    var drawnAim: (at: VimPosition, aim: Double)?

    /// What the last keystroke put on the clipboard, for the box to hand to the system.
    public private(set) var copied: String?

    public init() { begin(typing: true) }

    /// The text and the caret as the engine has them.
    public var document: VimDocument { VimDocument(text: text.string, cursor: text.offset(of: cursor)) }

    /// The visual selection as a range of characters, or nil outside visual modes. The character
    /// under the caret is part of it.
    public var selection: Range<Int>? {
        guard mode.isVisual else { return nil }
        let first = min(anchor, cursor)
        let last = max(anchor, cursor)
        if mode == .visualLine {
            return text.offset(of: VimPosition(first.line, 0))
                ..< text.offset(of: VimPosition(last.line, text.length(last.line))) + (last.line < text.lastLine ? 1 : 0)
        }
        let end = text.offset(of: last)
        return text.offset(of: first)..<min(end + 1, text.offset(of: VimPosition(text.lastLine, text.length(text.lastLine))))
    }

    public var caret: VimCaret {
        switch mode {
        case .insert: return .beam
        case .replace: return .underline
        case .normal, .visual, .visualLine: return command.op == nil ? .block : .underline
        }
    }

    /// The command typed so far, for the mode's badge: `2d`, `"a`, `/word`.
    public var pending: String { command.shown }

    /// True while a command is half-typed, which is when the next key belongs to vim no matter what
    /// else wants it.
    public var awaitsMore: Bool { !command.isIdle }

    /// Whether Escape gives the keyboard back from the mode the box is in, for a box that holds `words`,
    /// rather than going to normal mode first. A command half typed is not looked at: it is over with the
    /// next key, and what is written about Escape need not blink for it.
    public func leavesOnEscape(holding words: String) -> Bool {
        switch mode {
        case .normal: borrowed == nil
        case .insert, .replace: words.isEmpty && history.isEmpty
        case .visual, .visualLine: false
        }
    }

    /// Whether the next key is read as the letter it writes, one to look for or to put in the draft,
    /// rather than as a command. It is what a keyboard with another alphabet on it asks.
    public var readsText: Bool {
        switch command.wait {
        case .find, .replace, .search, .surround: return true
        case .register, .insertRegister, .go, .object, .setMark, .jumpToMark, .skip, nil: return mode.types && command.isIdle
        }
    }

    /// Takes a new text from outside, keeping nothing of the old one: a draft restored, a chat
    /// switched, a message sent.
    public func reset(to text: String, cursor: Int, mode: VimMode) {
        self.text = VimText(text)
        source = text
        self.cursor = self.text.position(at: cursor)
        self.mode = mode
        command = VimCommand()
        history = VimHistory()
        insertion = nil
        borrowed = nil
        places = VimPlaces()
        lastShape = nil
        lastTyped = nil
        settle()
        wantedCell = standingCell
        begin(typing: mode.types)
        heard = (source, cursor, false)
    }

    /// Takes an edit made outside vim, a paste or a dictation, as one change `u` can take back.
    public func syncFromEditor(text: String, cursor: Int) {
        adopt(text, cursor)
        history.close(on: self.text, caret: self.cursor, stayingOpen: mode.types)
        heard = (text, cursor, false)
    }

    /// Takes what a pointer did in the box while letters are commands: a press moves the caret, and a
    /// drag is a selection the next key works on, `cursor` being the end of it the drag stopped at.
    /// While letters type, the caret is read with the next of them.
    public func followPointer(text string: String, cursor offset: Int, selected: Range<Int>?) {
        guard !mode.types, string == source else { return }
        guard let selected, !selected.isEmpty else {
            guard mode.isVisual || offset != text.offset(of: cursor) else { return }
            cancel()
            leaveVisual()
            return place(text.position(at: offset))
        }
        guard selected != selection else { return }
        cancel()
        let first = text.position(at: selected.lowerBound)
        let last = text.position(at: selected.upperBound - 1)
        mode = .visual
        anchor = offset == selected.lowerBound ? last : first
        place(offset == selected.lowerBound ? first : last)
    }

    /// Takes what the box made of the last command's words as what that command did, a model's chip
    /// put back twice being kept once: `u` then goes back past both, rather than to words the box
    /// would only mend again.
    public func amendFromEditor(text string: String, cursor offset: Int) {
        let old = text
        text = VimText(string)
        source = string
        history.amend(old, to: text)
        place(text.position(at: offset))
        heard = (string, text.offset(of: cursor), false)
    }

    /// A pointer is about to put the caret somewhere while letters are being typed: the draft and the
    /// caret it finds, by which the next letter tells that typing went on in another place.
    public func awaitPointer(text: String, cursor: Int) {
        guard mode.types else { return }
        heard = (text, cursor, false)
    }

    /// Hands the engine what the system clipboard holds, before a key that would read it.
    public func offerClipboard(_ words: String?) {
        registers.adoptClipboard(words)
    }

    /// Whether this key would paste what the system clipboard holds, so the box can read it first:
    /// some desktops only answer that question later.
    public func readsClipboard(_ key: VimKey) -> Bool {
        guard !key.isEscape, let character = key.character else { return false }
        switch command.wait {
        case .insertRegister: return VimRegisters.isClipboard(character)
        case .go: return !key.control && "pP".contains(character) && VimRegisters.isClipboard(command.register)
        case nil:
            return !key.control && !mode.types && command.op == nil && "pP".contains(character)
                && VimRegisters.isClipboard(command.register)
        default: return false
        }
    }

    public func handle(_ key: VimKey, text: String, cursor: Int) -> VimOutcome {
        copied = nil
        if mode.types { noticeMove(text, cursor) }
        if types(key, text, cursor) { return .passThrough }
        adopt(text, cursor)
        if !mode.types, command.isIdle { openChange() }
        let wasBorrowed = borrowed != nil
        let before = self.text
        settled = []
        untouched = nil
        var outcome = mode.types ? typingStep(key) : commandStep(key)
        carryMarks(from: before)
        if wasBorrowed, let borrowed, command.isIdle {
            goBack(to: borrowed)
            if mode.types, outcome == .leave { outcome = .handled }
        }
        if !mode.types, command.isIdle { history.close(on: self.text, caret: self.cursor, stayingOpen: false) }
        copied = registers.takeCopied()
        source = self.text.string
        heard = (source, self.text.offset(of: self.cursor), key.goesToEdge)
        return outcome
    }

    /// Looks for a caret that moved since the last key with nothing typed, by an arrow or a pointer.
    /// The words before it are read with the caret where they left it.
    private func noticeMove(_ string: String, _ offset: Int) {
        guard heard.isOver || offset != heard.cursor, string == heard.text else { return }
        adopt(string, heard.cursor)
        endRun()
        place(text.position(at: offset))
        startAnotherRun()
    }

    /// A letter in insert mode is the text view's and costs next to nothing here: the draft is read
    /// when the typing ends.
    private func types(_ key: VimKey, _ string: String, _ offset: Int) -> Bool {
        guard mode == .insert, command.isIdle, !key.leaves, !key.control else { return false }
        if insertion?.isMoved == true, key.writes, !key.isBackspace || offset > 0 { typeOnElsewhere() }
        if let run = insertion, !run.isTouched,
            !key.isBackspace || (run.indent > 0 && run.isAtFront(VimText(string).position(at: offset).column - 1))
        {
            insertion?.isTouched = true
        }
        if key.isBackspace, offset > 0 { insertion?.reachBack(to: offset - 1) }
        if key.named == .delete, offset < string.count { insertion?.taken += 1 }
        heard = (string, offset, key.goesToEdge)
        return true
    }

    /// Reads the box as it is now. An edit the engine did not make is remembered as a change of its
    /// own, and a caret the pointer moved is taken where it was put, except that a visual selection
    /// keeps the engine's own end of it: a text view reports the selection's edge, which is not
    /// where vim stands.
    private func adopt(_ string: String, _ offset: Int) {
        guard string == source else {
            let fresh = VimText(string)
            if !mode.types {
                openChange()
                history.close(on: fresh, caret: fresh.position(at: offset), stayingOpen: false)
            }
            let before = text
            let stood = cursor
            text = fresh
            source = string
            settled = []
            untouched = nil
            carryMarks(from: before)
            if mode.isVisual { mode = .normal }
            place(fresh.position(at: offset))
            if mode == .replace { coverNothing(since: before, from: stood) }
            return
        }
        let given = text.position(at: offset)
        guard given != cursor else { return }
        if let selection {
            if offset == selection.lowerBound || offset == selection.upperBound { return }
            mode = .normal
        }
        place(given)
    }

    private func openChange() {
        history.open(text: text, caret: cursor, places: places)
    }

    /// Marks where a command is about to change the text, which is where `u` puts the caret back.
    func markChange(at position: VimPosition) {
        history.mark(position, places: places)
    }

    /// Makes `gv` select what a command has just put in place of the selection.
    func remember(selection first: VimPosition, _ last: VimPosition, in mode: VimMode) {
        places.selection = VimPlaces.Selection(
            mode: mode, anchor: first, cursor: last, aim: places.selection?.aim ?? text.cell(of: last))
        settled.insert(.selection)
    }

    /// Says which lines a change leaves alone, counted from either end of the draft before it.
    func keepLines(above: Int, below: Int) {
        untouched = (min(above, untouched?.above ?? above), min(below, untouched?.below ?? below))
    }

    /// Moves the marks under a change along with their lines and forgets the ones whose lines went.
    /// The last selection is never forgotten: an end of it that went stands where its line was.
    func carryMarks(from before: VimText) {
        let grown = text.lines.count - before.lines.count
        guard grown != 0, lastTyped != nil || !places.isEmpty else { return }
        let (top, bottom) = untouched ?? text.linesShared(with: before)
        let end = text.lines.count - bottom
        func carried(_ place: VimPosition) -> VimPosition? {
            if place.line < top { return place }
            if place.line >= before.lines.count - bottom { return VimPosition(place.line + grown, place.column) }
            return place.line < end ? place : nil
        }
        if !settled.contains(.typing) { lastTyped = lastTyped.flatMap(carried) }
        if !settled.contains(.marks) { places.marks = places.marks.compactMapValues(carried) }
        if let last = places.selection, !settled.contains(.selection) {
            places.selection?.anchor = carried(last.anchor) ?? VimPosition(end, last.anchor.column)
            places.selection?.cursor = carried(last.cursor) ?? VimPosition(end, last.cursor.column)
        }
    }

    private func place(_ position: VimPosition) {
        cursor = position
        settle()
        wantedCell = standingCell
    }

    /// The cell the caret is drawn on, which going up or down then aims for: a tab holds it at its
    /// far end, except at the front of a selection.
    var standingCell: Int {
        let cell = text.cell(of: cursor)
        guard text.character(at: cursor) == "\t", !mode.types, !(mode.isVisual && cursor <= anchor) else { return cell }
        return cell + VimText.cells(of: "\t", at: cell) - 1
    }

    /// Goes on from where the caret is, after a motion that got nowhere. A tab a selection has only
    /// just begun on keeps the cell it was aiming for.
    func aimFromHere() {
        guard !mode.isVisual || cursor != anchor || text.character(at: cursor) != "\t" else { return }
        wantedCell = standingCell
    }

    /// Keeps the caret where the mode lets it stand: on a character in normal mode, one past the
    /// last in the others and while a command is borrowed from typing.
    func settle() {
        cursor.line = max(0, min(cursor.line, text.lastLine))
        cursor.column = max(0, min(cursor.column, lastColumn(cursor.line)))
    }

    func begin(typing: Bool) {
        guard typing else { return }
        openChange()
        insertion = VimInsertion(base: text, start: cursor, count: 1)
    }

    /// The last column of a line the caret may stand on in this mode.
    func lastColumn(_ line: Int) -> Int {
        mode == .normal && borrowed == nil ? max(0, text.length(line) - 1) : text.length(line)
    }

    func cancel() {
        command = VimCommand()
    }
}

/// A command as it is being typed: the register, the counts, the operator, and what the next key
/// is an answer to.
struct VimCommand {
    enum Wait: Equatable {
        case register
        case insertRegister
        case find(forward: Bool, till: Bool)
        case replace
        case go
        case object(around: Bool)
        case search(forward: Bool)
        case setMark
        case jumpToMark(lines: Bool)
        case surround(VimSurround)
        case skip
    }

    var register: Character?
    var count: Int?
    /// Where the caret stood when the operator was pressed, which `gw` goes back to.
    var origin: VimPosition?
    var op: VimOperator?
    var opCount: Int?
    /// `v` or `V` between an operator and its motion: take it as characters, or as whole lines,
    /// whatever the motion would have taken.
    var forced: VimMode?
    /// Whether the motion an operator was given stops short of where it lands.
    var stopsShort = false
    var wait: Wait?
    var typed = ""
    var shown = ""
    /// The keys that say what to do, without the counts and the register, for `.`.
    var keys: [VimKey] = []

    var isIdle: Bool { register == nil && count == nil && op == nil && wait == nil }

    /// How many times, both counts multiplied the way `2d3w` is six words.
    var times: Int { min(9999, max(1, (opCount ?? 1) * (count ?? 1))) }
    var isCounted: Bool { opCount != nil || count != nil }

    mutating func addDigit(_ digit: Int) {
        count = min(99999, (count ?? 0) * 10 + digit)
    }
}

enum VimOperator: Equatable, Sendable {
    case delete, change, yank, indent, outdent, align, lower, upper, toggle, rotate, format, formatInPlace
    /// `ys`: what the motion takes gets a pair put round it.
    case surround

    init?(_ character: Character, afterG: Bool) {
        switch (character, afterG) {
        case ("d", false): self = .delete
        case ("c", false): self = .change
        case ("y", false): self = .yank
        case (">", false): self = .indent
        case ("<", false): self = .outdent
        case ("=", false): self = .align
        case ("u", true): self = .lower
        case ("U", true): self = .upper
        case ("~", true): self = .toggle
        case ("?", true): self = .rotate
        case ("q", true): self = .format
        case ("w", true): self = .formatInPlace
        default: return nil
        }
    }

    /// The key that, pressed again, makes the operator take its own line. `gw` asks for its own `g`
    /// first, because `w` alone after it is the word.
    func isDoubled(by character: Character, afterG: Bool) -> Bool {
        switch self {
        case .delete: return character == "d"
        case .change: return character == "c"
        case .yank: return character == "y"
        case .indent: return character == ">"
        case .outdent: return character == "<"
        case .align: return character == "="
        case .lower: return character == "u"
        case .upper: return character == "U"
        case .toggle: return character == "~"
        case .rotate: return character == "?"
        case .format: return character == "q"
        case .formatInPlace: return afterG && character == "w"
        case .surround: return character == "s"
        }
    }

    /// Operators that only know whole lines, whatever was selected.
    var takesLines: Bool {
        switch self {
        case .indent, .outdent, .align, .format, .formatInPlace: return true
        default: return false
        }
    }
}

struct VimFind: Sendable {
    var target: Character
    var forward: Bool
    var till: Bool
}

struct VimSearch: Sendable {
    var pattern: String
    var forward: Bool
    var wholeWord = false
    var matchCase: Bool?
}

/// The places vim remembers until they are asked for: the marks by their letters, and the last
/// selection, for `gv`.
struct VimPlaces {
    /// A selection and the screen cell its moving end was aiming for.
    struct Selection {
        var mode: VimMode
        var anchor: VimPosition
        var cursor: VimPosition
        var aim: Int
    }

    var marks: [Character: VimPosition] = [:]
    var selection: Selection?

    var isEmpty: Bool { marks.isEmpty && selection == nil }

    /// Brings back what stood here before a change, keeping what was named since.
    mutating func restore(_ old: VimPlaces) {
        marks.merge(old.marks) { $1 }
        selection = old.selection ?? selection
    }
}

/// Which of the remembered places a command has already seen to.
struct VimSettled: OptionSet {
    let rawValue: Int

    static let typing = VimSettled(rawValue: 1)
    static let marks = VimSettled(rawValue: 2)
    static let selection = VimSettled(rawValue: 4)
}

/// A change `u` takes back and `ctrl+r` brings again: the text on both sides of it, and where the
/// caret stood when it began.
struct VimHistory {
    /// Whether there is anything `u` could bring back.
    var isEmpty: Bool { done.isEmpty }

    struct Change {
        var before: VimText
        var after: VimText
        let caret: VimPosition
        /// Whether a command made the change, and so stood where it began.
        let isMarked: Bool
        /// The marks and the last selection on the side of the change that is not showing.
        var places: VimPlaces
    }

    private(set) var done: [Change] = []
    private(set) var undone: [Change] = []
    private var pending: (text: VimText, caret: VimPosition, isMarked: Bool, places: VimPlaces)?
    static let limit = 500

    mutating func open(text: VimText, caret: VimPosition, places: VimPlaces) {
        guard pending == nil else { return }
        pending = (text, caret, false, places)
    }

    /// Where vim would say the caret was: at the front of what a command is about to change.
    mutating func mark(_ caret: VimPosition, places: VimPlaces) {
        guard let held = pending, !held.isMarked else { return }
        pending = (held.text, caret, true, places)
    }

    /// A change of several lines puts the caret on the second of them when it is taken back.
    mutating func move(mark caret: VimPosition) {
        pending?.caret = caret
        pending?.isMarked = true
    }

    mutating func close(on text: VimText, caret: VimPosition, stayingOpen: Bool) {
        let places = pending?.places ?? VimPlaces()
        if let held = pending, held.text != text {
            done.append(Change(before: held.text, after: text, caret: held.caret, isMarked: held.isMarked, places: places))
            if done.count > VimHistory.limit { done.removeFirst() }
            undone = []
        }
        pending = stayingOpen ? (text, caret, false, places) : nil
    }

    /// Puts `new` where the changes on either side of now, and the one being made, hold `old`.
    mutating func amend(_ old: VimText, to new: VimText) {
        if let last = done.indices.last, done[last].after == old { done[last].after = new }
        if let last = undone.indices.last, undone[last].before == old { undone[last].before = new }
        if pending?.text == old { pending?.text = new }
    }

    /// Takes the last change back. The places as they are now go with it, for `ctrl+r`.
    mutating func undo(leaving places: VimPlaces) -> Change? {
        guard let change = done.popLast() else { return nil }
        undone.append(change)
        undone[undone.count - 1].places = places
        pending = nil
        return change
    }

    mutating func redo(leaving places: VimPlaces) -> Change? {
        guard let change = undone.popLast() else { return nil }
        done.append(change)
        done[done.count - 1].places = places
        pending = nil
        return change
    }
}

/// What was cut or copied, by name. The clipboard is the register that has no name, the way
/// `clipboard=unnamedplus` reads: what vim takes, any other app can paste, and the other way round.
struct VimRegisters {
    struct Content: Equatable {
        var lines: [[Character]]
        var isLines: Bool

        var string: String { lines.map { String($0) }.joined(separator: "\n") + (isLines ? "\n" : "") }
    }

    private var clipboard: Content?
    private var named: [Character: Content] = [:]
    private var copied: String?

    static func isClipboard(_ name: Character?) -> Bool {
        guard let name else { return true }
        return name == "+" || name == "*" || name == "\""
    }

    /// Every name vim has a register for. The ones it fills by itself are empty here, so asking for
    /// one puts nothing rather than the clipboard.
    static func isRegister(_ name: Character) -> Bool {
        isClipboard(name) || (name.isASCII && (name.isLetter || name.isNumber || "_-.:/%#".contains(name)))
    }

    /// Keeps what was taken. Nothing at all is not kept, so a command that found nothing leaves the
    /// clipboard as it was. Register 0 is the last yank that named no register of its own.
    mutating func store(_ content: Content, in name: Character?, isYank: Bool) {
        guard name != "_", content.isLines || content.lines != [[]] else { return }
        guard let name, !VimRegisters.isClipboard(name) else {
            clipboard = content
            copied = content.string
            if isYank, name == nil || name == "\"" { named["0"] = content }
            return
        }
        let key = Character(name.lowercased())
        guard name.isUppercase, var held = named[key] else {
            named[key] = content
            return
        }
        if held.isLines || content.isLines {
            held.lines += content.lines
            held.isLines = true
        } else {
            let first = content.lines.first ?? []
            held.lines[held.lines.count - 1] += first
            held.lines += content.lines.dropFirst()
        }
        named[key] = held
    }

    /// What a register holds. An empty clipboard is no words at all rather than nothing to put.
    func content(of name: Character?) -> Content? {
        guard let name, !VimRegisters.isClipboard(name) else { return clipboard ?? Content(lines: [[]], isLines: false) }
        return named[Character(name.lowercased())]
    }

    /// Words copied elsewhere since vim last took any are whole lines when they end in a line break.
    mutating func adoptClipboard(_ words: String?) {
        guard let words, words != clipboard?.string else { return }
        guard !words.isEmpty else {
            clipboard = nil
            return
        }
        var lines = VimText(words).lines
        let isLines = lines.count > 1 && lines.last?.isEmpty == true
        if isLines { lines.removeLast() }
        clipboard = Content(lines: lines, isLines: isLines)
    }

    mutating func takeCopied() -> String? {
        defer { copied = nil }
        return copied
    }
}
